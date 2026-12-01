import Foundation
import Observation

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
    var errors: [UUID: String] = [:]

    private let store: SessionStore
    private let settings: AppSettings
    @ObservationIgnored private var tasks: [UUID: Task<Void, Never>] = [:]

    init(store: SessionStore, settings: AppSettings) {
        self.store = store
        self.settings = settings
    }

    func generate(_ kind: AIKind, for id: UUID) {
        start(kind: kind, id: id)
    }

    func ask(_ question: String, for id: UUID) {
        let text = question.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty, jobs[id] == nil else { return }
        store.update(id) { $0.chat.append(AIChatMessage(role: "user", content: text)) }
        start(kind: .answer, id: id)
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
        errors[id] = nil
        guard settings.hasAPIKey else {
            errors[id] = "Ajoute ta clé API NVIDIA dans Réglages (icône ⚙︎)."
            return
        }
        guard let session = store.session(id) else { return }
        let transcript = TranscriptFormatter.forAI(session)
        guard !transcript.isEmpty else {
            errors[id] = "La transcription est vide."
            return
        }
        let client = NvidiaClient(
            apiKey: settings.apiKey.trimmingCharacters(in: .whitespacesAndNewlines),
            model: settings.aiModel.trimmingCharacters(in: .whitespacesAndNewlines))
        jobs[id] = AIJob(kind: kind)

        tasks[id] = Task { [weak self] in
            guard let self else { return }
            do {
                let content: String
                do {
                    content = try await self.produce(kind: kind, id: id, transcript: transcript, client: client, forceNotes: false)
                } catch let error as AIError where error.isContextOverflow {
                    content = try await self.produce(kind: kind, id: id, transcript: transcript, client: client, forceNotes: true)
                }
                self.save(content, kind: kind, id: id, model: client.model)
            } catch is CancellationError {
                // Stopped by the user.
            } catch let error as URLError where error.code == .cancelled {
                // Stopped by the user.
            } catch let error as URLError {
                self.errors[id] = "Problème de connexion : \(error.localizedDescription)"
            } catch {
                self.errors[id] = error.localizedDescription
            }
            self.jobs[id] = nil
            self.tasks[id] = nil
        }
    }

    private func produce(kind: AIKind, id: UUID, transcript: String, client: NvidiaClient, forceNotes: Bool) async throws -> String {
        let source = try await makeSource(for: id, transcript: transcript, client: client, forceNotes: forceNotes)
        let title = store.session(id)?.title ?? ""
        let messages: [AIChatMessage]
        if kind == .answer {
            messages = AIPrompts.chatMessages(source: source, title: title, chat: store.session(id)?.chat ?? [])
        } else {
            messages = AIPrompts.documentMessages(kind: kind, source: source, title: title)
        }
        return try await stream(client: client, messages: messages, id: id, phase: "Rédaction…", showText: true, maxTokens: 8192)
    }

    /// The transcript itself, or (when too long) detailed notes taken part by part.
    private func makeSource(for id: UUID, transcript: String, client: NvidiaClient, forceNotes: Bool) async throws -> AISource {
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
            let text = try await stream(
                client: client, messages: messages, id: id,
                phase: "Lecture de la partie \(index + 1)/\(parts.count)…", showText: false, maxTokens: 4096)
            notes.append("### Partie \(index + 1)\n\n\(text)")
        }
        let joined = notes.joined(separator: "\n\n")
        store.update(id) { session in
            session.aiNotes = joined
            session.aiNotesKey = key
        }
        return AISource(text: joined, isNotes: true)
    }

    private func stream(
        client: NvidiaClient, messages: [AIChatMessage], id: UUID, phase: String, showText: Bool, maxTokens: Int
    ) async throws -> String {
        jobs[id]?.phase = phase
        jobs[id]?.text = ""
        jobs[id]?.thinking = false
        var raw = ""
        var lastRefresh = Date.distantPast
        do {
            for try await event in client.stream(messages: messages, maxTokens: maxTokens) {
                switch event {
                case .reasoning:
                    if jobs[id]?.thinking == false { jobs[id]?.thinking = true }
                case .content(let piece):
                    raw += piece
                    if showText, Date().timeIntervalSince(lastRefresh) > 0.08 {
                        jobs[id]?.text = AIText.clean(raw)
                        jobs[id]?.thinking = false
                        lastRefresh = Date()
                    }
                }
            }
        } catch let error as AIError where error.isMaxTokensProblem && maxTokens > 2048 {
            return try await stream(
                client: client, messages: messages, id: id, phase: phase, showText: showText, maxTokens: maxTokens / 2)
        }
        let cleaned = AIText.clean(raw)
        guard !cleaned.isEmpty else { throw AIError.empty }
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
