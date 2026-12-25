import SwiftUI
import UIKit

/// What the AI writes about a recording: documents, and answers to questions.
struct AIPane: View {
    let session: RecordingSession
    let rename: () -> Void

    @Environment(AIService.self) private var ai
    @Environment(AppSettings.self) private var settings
    @State private var question = ""
    @State private var showKey = false

    private var job: AIJob? { ai.jobs[session.id] }
    private var trouble: AITrouble? { ai.troubles[session.id] }
    /// The app was closed, or the answer refused, before it came.
    private var isLeftUnanswered: Bool { job == nil && session.chat.last?.isUser == true }

    var body: some View {
        ScrollViewReader { proxy in
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    RecordingHeader(session: session, rename: rename)
                    if !settings.hasAPIKey { keyCard }
                    AIActions(session: session, isBusy: job != nil)
                    if let job, job.kind != .answer {
                        JobCard(title: job.kind.title, job: job) { ai.cancel(session.id) }
                    }
                    if let trouble, trouble.kind != .answer { card(trouble) }
                    ForEach(session.documents) { document in
                        DocumentCard(document: document, session: session) {
                            withAnimation { ai.deleteDocument(document.id, in: session.id) }
                        }
                    }
                    chat
                    Color.clear.frame(height: 1).id("end")
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 12)
                .column()
            }
            .scrollDismissesKeyboard(.interactively)
            .onChange(of: session.chat.count) {
                withAnimation { proxy.scrollTo("end", anchor: .bottom) }
            }
            .onChange(of: trouble) {
                guard trouble?.kind == .answer else { return }
                withAnimation { proxy.scrollTo("end", anchor: .bottom) }
            }
        }
        .safeAreaBar(edge: .bottom) { questionBar }
        .sheet(isPresented: $showKey) { SettingsView(page: .ai) }
    }

    private var keyCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Il manque la clé de l'IA")
                .font(.headline)
            Text("Elle est gratuite et se crée une seule fois, sur le site de NVIDIA.")
                .font(.subheadline)
                .foregroundStyle(.secondary)
            Button("Ajouter la clé") { showKey = true }
                .font(.headline)
                .buttonStyle(.borderedProminent)
                .buttonBorderShape(.capsule)
        }
        .card()
    }

    private func card(_ trouble: AITrouble) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            TroubleLabel(text: trouble.message)
            HStack(spacing: 20) {
                Button("Réessayer") { ai.generate(trouble.kind, for: session.id) }
                    .fontWeight(.semibold)
                Button("Fermer") { ai.dismissTrouble(session.id) }
            }
            .font(.subheadline)
        }
        .card()
    }

    // MARK: Questions

    @ViewBuilder private var chat: some View {
        if !session.chat.isEmpty || job?.kind == .answer {
            HStack {
                Text("Questions")
                    .font(.title3.bold())
                Spacer()
                if job == nil {
                    Button("Effacer") {
                        withAnimation {
                            ai.clearChat(session.id)
                            ai.dismissTrouble(session.id)
                        }
                    }
                    .font(.subheadline)
                }
            }
            .padding(.horizontal, 4)
            .padding(.top, 8)
            ForEach(session.chat) { message in
                ChatBubble(message: message)
            }
            if let job, job.kind == .answer {
                JobCard(title: nil, job: job) { ai.cancel(session.id) }
            } else if let trouble, trouble.kind == .answer {
                card(trouble)
            } else if isLeftUnanswered {
                Button("Redemander la réponse", systemImage: "arrow.clockwise") { ai.generate(.answer, for: session.id) }
                    .font(.subheadline)
                    .padding(.horizontal, 4)
            }
        }
    }

    private var canSend: Bool {
        !question.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && job == nil
    }

    private var questionBar: some View {
        HStack(alignment: .bottom, spacing: 4) {
            TextField("Pose une question, demande un texte…", text: $question, axis: .vertical)
                .lineLimit(1...5)
                .submitLabel(.send)
                .onSubmit(send)
                .padding(.leading, 18)
                .padding(.vertical, 13)
            Button("Envoyer", systemImage: "arrow.up", action: send)
                .labelStyle(.iconOnly)
                .font(.headline)
                .buttonStyle(.borderedProminent)
                .buttonBorderShape(.circle)
                .disabled(!canSend)
                .padding(6)
        }
        .glassEffect(.regular.interactive(), in: .rect(cornerRadius: 25))
        .frame(maxWidth: 560)
        .padding(.horizontal, 12)
        .padding(.bottom, 8)
    }

    private func send() {
        guard canSend else { return }
        let text = question.trimmingCharacters(in: .whitespacesAndNewlines)
        question = ""
        // The keyboard leaves its place to the answer.
        UIApplication.shared.sendAction(#selector(UIResponder.resignFirstResponder), to: nil, from: nil, for: nil)
        ai.ask(text, for: session.id)
    }
}

/// The documents to ask for, and requests ready to send.
private struct AIActions: View {
    let session: RecordingSession
    let isBusy: Bool

    @Environment(AIService.self) private var ai
    @Environment(AppSettings.self) private var settings
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        let layout = typeSize.isAccessibilitySize ? AnyLayout(VStackLayout(spacing: 10)) : AnyLayout(HStackLayout(spacing: 10))
        VStack(alignment: .leading, spacing: 12) {
            layout {
                ForEach(AIKind.documentKinds) { kind in
                    Button {
                        ai.generate(kind, for: session.id)
                    } label: {
                        VStack(alignment: .leading, spacing: 10) {
                            Image(systemName: kind.icon)
                                .font(.title3.weight(.medium))
                                .foregroundStyle(.tint)
                                .frame(height: 26)
                            Text(kind.title)
                                .font(.subheadline.weight(.semibold))
                                .foregroundStyle(Color.primary)
                                .multilineTextAlignment(.leading)
                                .lineLimit(2, reservesSpace: true)
                                .minimumScaleFactor(0.8)
                        }
                        .card(padding: 14)
                    }
                    .buttonStyle(PressStyle())
                }
            }
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    ForEach(AIGuide.current.ideas) { idea in
                        Button(idea.title, systemImage: idea.icon) { ai.ask(idea.question, for: session.id) }
                            .buttonStyle(ChipStyle())
                    }
                }
            }
            .scrollClipDisabled()
            if session.preciseSegments == nil, !session.liveSegments.isEmpty {
                Text("L'IA est plus juste avec la transcription précise.")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .padding(.horizontal, 4)
            }
        }
        .disabled(isBusy || !settings.hasAPIKey)
    }
}

/// A text being written.
private struct JobCard: View {
    let title: String?
    let job: AIJob
    let cancel: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 10) {
                ProgressView()
                VStack(alignment: .leading, spacing: 2) {
                    if let title {
                        Text(title).font(.headline)
                    }
                    Text(job.thinking ? "Réflexion…" : job.phase)
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }
                Spacer(minLength: 8)
                Button("Arrêter", action: cancel)
                    .font(.subheadline)
            }
            if !job.text.isEmpty {
                MarkdownView(text: job.text)
            }
        }
        .card()
    }
}

private struct DocumentCard: View {
    let document: AIDocument
    let session: RecordingSession
    let delete: () -> Void

    @State private var isOpen = true
    @State private var copied = false
    @State private var confirmDelete = false

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 14) {
                Button {
                    withAnimation(.snappy) { isOpen.toggle() }
                } label: {
                    HStack(spacing: 8) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(document.title)
                                .font(.title3.bold())
                                .foregroundStyle(Color.primary)
                            Text("\(Fmt.moment.string(from: document.createdAt)) · \(ModelPicker.shortName(document.model))")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                                .lineLimit(1)
                        }
                        Spacer(minLength: 0)
                        Image(systemName: "chevron.down")
                            .font(.footnote.weight(.semibold))
                            .foregroundStyle(.secondary)
                            .rotationEffect(.degrees(isOpen ? 180 : 0))
                    }
                }
                .buttonStyle(PressStyle())
                .accessibilityHint(isOpen ? "Replier" : "Déplier")
                Button(copied ? "Copié" : "Copier", systemImage: copied ? "checkmark" : "doc.on.doc", action: copy)
                    .contentTransition(.symbolEffect(.replace))
                Menu("Plus", systemImage: "ellipsis") {
                    ShareLink(item: TranscriptFormatter.export(document, session: session), subject: Text(document.title)) {
                        Label("Partager", systemImage: "square.and.arrow.up")
                    }
                    Button("Supprimer", systemImage: "trash", role: .destructive) { confirmDelete = true }
                }
            }
            .labelStyle(.iconOnly)
            .font(.body.weight(.medium))
            .tint(.primary)
            if isOpen {
                Divider()
                MarkdownView(text: document.content)
            }
        }
        .card()
        .sensoryFeedback(.success, trigger: copied) { _, now in now }
        .alert("Supprimer « \(document.title) » ?", isPresented: $confirmDelete) {
            Button("Supprimer", role: .destructive, action: delete)
            Button("Annuler", role: .cancel) {}
        }
    }

    private func copy() {
        UIPasteboard.general.string = document.content
        copied = true
        Task {
            try? await Task.sleep(for: .seconds(1.5))
            copied = false
        }
    }
}

private struct ChatBubble: View {
    let message: AIChatMessage

    var body: some View {
        Group {
            if message.isUser {
                Text(message.content)
                    .foregroundStyle(.white)
                    .padding(.horizontal, 16)
                    .padding(.vertical, 11)
                    .background(.tint, in: .rect(cornerRadius: 20))
                    .frame(maxWidth: .infinity, alignment: .trailing)
                    .padding(.leading, 48)
            } else {
                MarkdownView(text: message.content)
                    .card()
            }
        }
        .contextMenu {
            Button("Copier", systemImage: "doc.on.doc") { UIPasteboard.general.string = message.content }
        }
    }
}
