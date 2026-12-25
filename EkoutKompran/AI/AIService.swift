import Foundation
import Observation
import UIKit

struct AIJob: Equatable {
    var kind: AIKind
    var text: String = ""
    var phase: String = "Connexion à NVIDIA…"
    var thinking = false
}

/// Summaries, reports, study sheets and free questions, written by a model of the NVIDIA API catalog.
@MainActor
@Observable
final class AIService {
    private(set) var jobs: [UUID: AIJob] = [:]
    private(set) var errors: [UUID: String] = [:]
    /// What was asked when it failed, to ask it again without typing anything.
    @ObservationIgnored private var failed: [UUID: AIKind] = [:]

    private let store: SessionStore
    private let settings: AppSettings
    private let router: ModelRouter
    /// Goes on writing with the phone locked or another app open.
    private let background: ContinuedWork
    @ObservationIgnored private var tasks: [UUID: Task<Void, Never>] = [:]

    init(store: SessionStore, settings: AppSettings, router: ModelRouter) {
        self.store = store
        self.settings = settings
        self.router = router
        self.background = ContinuedWork(name: "ai")
    }

    func generate(_ kind: AIKind, for id: UUID) {
        start(kind: kind, id: id)
    }

    /// The summary written by itself after the precise transcription (when the setting asks for it).
    func summarizeIfWanted(_ id: UUID) {
        guard settings.autoSummary, settings.hasAPIKey, let session = store.session(id),
              !session.documents.contains(where: { $0.kind == .summary }),
              TranscriptFormatter.forAI(session).count > 200
        else { return }
        start(kind: .summary, id: id)
    }

    func ask(_ question: String, for id: UUID) {
        let text = question.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty, jobs[id] == nil else { return }
        store.update(id) { $0.chat.append(AIChatMessage(role: "user", content: text)) }
        start(kind: .answer, id: id)
    }

    /// Asks again what failed, or the last question if it never got an answer.
    func retry(_ id: UUID) {
        start(kind: failed[id] ?? .answer, id: id)
    }

    func dismissError(_ id: UUID) {
        errors[id] = nil
        failed[id] = nil
    }

    func cancel(_ id: UUID) {
        tasks[id]?.cancel()
    }

    func clearChat(_ id: UUID) {
        store.update(id) { $0.chat.removeAll() }
    }

    // MARK: Running

    private func start(kind: AIKind, id: UUID) {
        guard jobs[id] == nil else { return }
        dismissError(id)
        guard settings.hasAPIKey else {
            fail(id, kind, "Ajoute d'abord ta clé API NVIDIA (gratuite).")
            return
        }
        guard let session = store.session(id) else { return }
        let transcript = TranscriptFormatter.forAI(session)
        guard !transcript.isEmpty else {
            fail(id, kind, "Il n'y a pas encore de texte à lire dans cet enregistrement.")
            return
        }
        jobs[id] = AIJob(kind: kind)
        background.begin(title: "Rédaction par l'IA")

        tasks[id] = Task { [weak self] in
            guard let self else { return }
            do {
                let written: Written
                do {
                    written = try await self.produce(kind: kind, id: id, transcript: transcript, forceNotes: false)
                } catch let error as AIError where error.isContextOverflow {
                    written = try await self.produce(kind: kind, id: id, transcript: transcript, forceNotes: true)
                }
                self.save(written.text, kind: kind, id: id, model: written.model)
                Notifier.tellIfAway(
                    id: "ai-\(id.uuidString)", title: "\(kind.title) : c'est prêt", body: self.store.session(id)?.title ?? "")
            } catch is CancellationError {
                // Stopped by the user.
            } catch let error as URLError where error.code == .cancelled {
                // Stopped by the user.
            } catch let error as URLError {
                self.fail(id, kind, "Problème de connexion : \(error.localizedDescription)")
            } catch {
                self.fail(id, kind, error.localizedDescription)
            }
            self.jobs[id] = nil
            self.tasks[id] = nil
            if self.jobs.isEmpty { self.background.end(success: true) }
        }
    }

    private func fail(_ id: UUID, _ kind: AIKind, _ message: String) {
        errors[id] = message
        failed[id] = kind
    }

    /// A text, and the model that wrote it.
    private struct Written {
        var text: String
        var model: String
    }

    private func produce(kind: AIKind, id: UUID, transcript: String, forceNotes: Bool) async throws -> Written {
        let source = try await makeSource(for: id, transcript: transcript, forceNotes: forceNotes)
        let title = store.session(id)?.title ?? ""
        let messages: [AIChatMessage]
        if kind == .answer {
            messages = AIPrompts.chatMessages(source: source, title: title, chat: store.session(id)?.chat ?? [])
        } else {
            messages = AIPrompts.documentMessages(kind: kind, source: source, title: title)
        }
        return try await stream(messages: messages, id: id, phase: "Rédaction…", showText: true, maxTokens: 16_384)
    }

    /// The transcript itself, or (when too long) detailed notes taken part by part.
    private func makeSource(for id: UUID, transcript: String, forceNotes: Bool) async throws -> AISource {
        if !forceNotes && transcript.count <= AIPrompts.directLimit {
            return AISource(text: transcript, isNotes: false)
        }
        let key = AIPrompts.fingerprint(transcript)
        if let session = store.session(id), session.aiNotesKey == key, let notes = session.aiNotes, !notes.isEmpty {
            return AISource(text: notes, isNotes: true)
        }
        let size = forceNotes && transcript.count <= AIPrompts.directLimit ? AIPrompts.chunkSize / 2 : AIPrompts.chunkSize
        let parts = AIPrompts.split(transcript, size: size)
        var notes: [String] = []
        for (index, part) in parts.enumerated() {
            try Task.checkCancellation()
            let messages = AIPrompts.notesMessages(part: part, index: index + 1, count: parts.count)
            let written = try await stream(
                messages: messages, id: id,
                phase: "Lecture de la partie \(index + 1)/\(parts.count)…", showText: false, maxTokens: 4096)
            notes.append("### Partie \(index + 1)\n\n\(written.text)")
        }
        let joined = notes.joined(separator: "\n\n")
        store.update(id) { session in
            session.aiNotes = joined
            session.aiNotesKey = key
        }
        return AISource(text: joined, isNotes: true)
    }

    /// Asks the models in turn until one answers (see ModelRouter).
    private func stream(
        messages: [AIChatMessage], id: UUID, phase: String, showText: Bool, maxTokens: Int
    ) async throws -> Written {
        let answer = try await router.run(report: { message in
            self.jobs[id]?.phase = message
            self.jobs[id]?.text = ""
            self.jobs[id]?.thinking = false
        }) { client in
            try await self.read(client: client, messages: messages, id: id, phase: phase, showText: showText, maxTokens: maxTokens)
        }
        return Written(text: answer.output, model: answer.model)
    }

    private func read(
        client: NvidiaClient, messages: [AIChatMessage], id: UUID, phase: String, showText: Bool, maxTokens: Int
    ) async throws -> String {
        jobs[id]?.phase = phase
        jobs[id]?.text = ""
        jobs[id]?.thinking = false
        background.update(subtitle: phase, fraction: 0.02)
        var raw = ""
        var truncated = false
        var lastRefresh = Date.distantPast
        do {
            for try await event in client.stream(messages: messages, maxTokens: maxTokens) {
                switch event {
                case .reasoning:
                    if jobs[id]?.thinking == false { jobs[id]?.thinking = true }
                case .truncated:
                    truncated = true
                case .content(let piece):
                    raw += piece
                    // The length of the text is not known: the bar gets closer to its end, never there.
                    background.update(subtitle: phase, fraction: 1 - exp(-Double(raw.utf8.count) / 5_000))
                    if showText, Date().timeIntervalSince(lastRefresh) > 0.08 {
                        jobs[id]?.text = AIText.clean(raw)
                        jobs[id]?.thinking = false
                        lastRefresh = Date()
                    }
                }
            }
        } catch let error as AIError where error.isMaxTokensProblem && maxTokens > 2048 {
            return try await read(
                client: client, messages: messages, id: id, phase: phase, showText: showText, maxTokens: maxTokens / 2)
        }
        Lab.log("texte de l'IA terminé, app \(UIApplication.shared.applicationState == .active ? "à l'écran" : "hors de l'écran")")
        var cleaned = AIText.clean(raw)
        guard !cleaned.isEmpty else { throw AIError.empty }
        if truncated && showText {
            cleaned += "\n\n*Le texte s'arrête ici : longueur maximale du modèle atteinte. Demande la suite dans les questions.*"
        }
        if showText { jobs[id]?.text = cleaned }
        return cleaned
    }

    private func save(_ content: String, kind: AIKind, id: UUID, model: String) {
        if kind == .answer {
            store.update(id) { $0.chat.append(AIChatMessage(role: "assistant", content: content)) }
        } else {
            let document = AIDocument(kind: kind, title: kind.title, content: content, model: model)
            store.update(id) { $0.documents.insert(document, at: 0) }
        }
    }

    func deleteDocument(_ documentID: UUID, in id: UUID) {
        store.update(id) { $0.documents.removeAll { $0.id == documentID } }
    }
}
