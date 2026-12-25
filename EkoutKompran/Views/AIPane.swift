import SwiftUI
import UIKit

struct AIPane: View {
    let session: RecordingSession

    @Environment(AIService.self) private var ai
    @Environment(AppSettings.self) private var settings
    @State private var question = ""
    @FocusState private var questionFocused: Bool

    private var job: AIJob? { ai.jobs[session.id] }

    var body: some View {
        ScrollViewReader { proxy in
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    if !settings.hasAPIKey {
                        Label("Ajoute ta clé API NVIDIA dans Réglages (⚙︎ sur l'accueil) pour utiliser l'IA.",
                              systemImage: "key.fill")
                            .font(.subheadline)
                            .padding()
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .background(Color.orange.opacity(0.15), in: RoundedRectangle(cornerRadius: 12))
                    }
                    if session.preciseSegments == nil && !session.liveSegments.isEmpty {
                        Text("Astuce : l'IA est plus fiable avec la transcription précise.")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }

                    actions

                    if let job, job.kind != .answer {
                        JobCard(job: job) { ai.cancel(session.id) }
                    }
                    if let error = ai.errors[session.id] {
                        Label(error, systemImage: "exclamationmark.triangle.fill")
                            .font(.subheadline)
                            .foregroundStyle(.red)
                            .onTapGesture { ai.errors[session.id] = nil }
                    }

                    ForEach(session.documents) { document in
                        DocumentCard(document: document, session: session) {
                            ai.deleteDocument(document.id, in: session.id)
                        }
                    }

                    chat
                    Color.clear.frame(height: 1).id("end")
                }
                .padding()
            }
            .scrollDismissesKeyboard(.interactively)
            .onChange(of: session.chat.count) {
                withAnimation { proxy.scrollTo("end", anchor: .bottom) }
            }
        }
        .safeAreaInset(edge: .bottom) {
            questionBar
        }
    }

    // MARK: Actions

    private var actions: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Générer")
                .font(.headline)
            HStack(spacing: 10) {
                ForEach(AIKind.documentKinds) { kind in
                    Button {
                        ai.generate(kind, for: session.id)
                    } label: {
                        VStack(spacing: 6) {
                            Image(systemName: kind.icon)
                                .font(.title2)
                            Text(kind.title)
                                .font(.caption.weight(.semibold))
                                .multilineTextAlignment(.center)
                                .lineLimit(2)
                                .minimumScaleFactor(0.8)
                        }
                        .frame(maxWidth: .infinity, minHeight: 64)
                    }
                    .buttonStyle(.bordered)
                    .disabled(job != nil)
                }
            }
            ideas
        }
    }

    /// Requests ready to send, answered in the questions below.
    private var ideas: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(AIGuide.current.ideas) { idea in
                    Button {
                        ai.ask(idea.question, for: session.id)
                    } label: {
                        Label(idea.title, systemImage: idea.icon)
                            .font(.caption.weight(.medium))
                    }
                    .buttonStyle(.bordered)
                    .buttonBorderShape(.capsule)
                }
            }
        }
        .scrollClipDisabled()
        .disabled(job != nil || !settings.hasAPIKey)
    }

    // MARK: Chat

    @ViewBuilder private var chat: some View {
        if !session.chat.isEmpty || job?.kind == .answer {
            VStack(alignment: .leading, spacing: 12) {
                HStack {
                    Text("Questions")
                        .font(.headline)
                    Spacer()
                    if !session.chat.isEmpty && job == nil {
                        Button("Effacer") { ai.clearChat(session.id) }
                            .font(.caption)
                    }
                }
                ForEach(session.chat) { message in
                    ChatBubble(message: message)
                }
                if let job, job.kind == .answer {
                    VStack(alignment: .leading, spacing: 6) {
                        if job.text.isEmpty {
                            HStack(spacing: 8) {
                                ProgressView()
                                Text(job.thinking ? "Réflexion…" : job.phase)
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                        } else {
                            MarkdownView(text: job.text)
                        }
                        Button("Arrêter") { ai.cancel(session.id) }
                            .font(.caption)
                    }
                    .padding(12)
                    .background(Color(.secondarySystemBackground), in: RoundedRectangle(cornerRadius: 14))
                }
            }
        }
    }

    private var questionBar: some View {
        HStack(spacing: 8) {
            TextField("Pose une question, demande un texte…", text: $question, axis: .vertical)
                .lineLimit(1...4)
                .textFieldStyle(.roundedBorder)
                .focused($questionFocused)
                .submitLabel(.send)
                .onSubmit(send)
            Button(action: send) {
                Image(systemName: "arrow.up.circle.fill")
                    .font(.system(size: 30))
            }
            .disabled(question.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || job != nil)
        }
        .padding(.horizontal)
        .padding(.vertical, 8)
        .background(.bar)
    }

    private func send() {
        let text = question.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty, job == nil else { return }
        question = ""
        questionFocused = false
        ai.ask(text, for: session.id)
    }
}

private struct JobCard: View {
    let job: AIJob
    let onCancel: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                ProgressView()
                Text("\(job.kind.title) — \(job.thinking ? "réflexion…" : job.phase)")
                    .font(.subheadline.weight(.semibold))
                Spacer()
                Button("Arrêter", action: onCancel)
                    .font(.caption)
            }
            if !job.text.isEmpty {
                MarkdownView(text: job.text)
            }
        }
        .padding()
        .background(Color(.secondarySystemBackground), in: RoundedRectangle(cornerRadius: 14))
    }
}

private struct DocumentCard: View {
    let document: AIDocument
    let session: RecordingSession
    let onDelete: () -> Void

    @State private var expanded = true
    @State private var copied = false
    @State private var confirmDelete = false

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Button {
                    withAnimation { expanded.toggle() }
                } label: {
                    HStack {
                        Image(systemName: document.kind.icon)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(document.title)
                                .font(.headline)
                            Text("\(Fmt.dateTime.string(from: document.createdAt)) · \(document.model)")
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                                .lineLimit(1)
                        }
                        Spacer()
                        Image(systemName: expanded ? "chevron.up" : "chevron.down")
                            .foregroundStyle(.secondary)
                    }
                }
                .buttonStyle(.plain)
                Menu {
                    Button {
                        UIPasteboard.general.string = document.content
                        copied = true
                    } label: {
                        Label(copied ? "Copié" : "Copier", systemImage: "doc.on.doc")
                    }
                    ShareLink(item: TranscriptFormatter.export(document, session: session),
                              subject: Text(document.title)) {
                        Label("Partager", systemImage: "square.and.arrow.up")
                    }
                    Button(role: .destructive) {
                        confirmDelete = true
                    } label: {
                        Label("Supprimer", systemImage: "trash")
                    }
                } label: {
                    Image(systemName: "ellipsis.circle")
                        .font(.title3)
                }
            }
            if expanded {
                MarkdownView(text: document.content)
            }
        }
        .padding()
        .background(Color(.secondarySystemBackground), in: RoundedRectangle(cornerRadius: 14))
        .confirmationDialog("Supprimer ce document ?", isPresented: $confirmDelete, titleVisibility: .visible) {
            Button("Supprimer", role: .destructive, action: onDelete)
        }
    }
}

private struct ChatBubble: View {
    let message: AIChatMessage

    var body: some View {
        HStack {
            if message.isUser { Spacer(minLength: 40) }
            Group {
                if message.isUser {
                    Text(message.content)
                        .foregroundStyle(.white)
                        .textSelection(.enabled)
                } else {
                    MarkdownView(text: message.content)
                }
            }
            .padding(12)
            .background(
                message.isUser ? Color.accentColor : Color(.secondarySystemBackground),
                in: RoundedRectangle(cornerRadius: 14))
            if !message.isUser { Spacer(minLength: 0) }
        }
        .contextMenu {
            Button {
                UIPasteboard.general.string = message.content
            } label: {
                Label("Copier", systemImage: "doc.on.doc")
            }
        }
    }
}
