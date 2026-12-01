import SwiftUI

struct SessionDetailView: View {
    let sessionID: UUID

    @Environment(SessionStore.self) private var store
    @Environment(PreciseEngine.self) private var precise
    @Environment(AutoTitler.self) private var titler
    @Environment(\.dismiss) private var dismiss

    private enum Tab: Hashable { case transcript, ai }

    @State private var tab: Tab = .transcript
    @State private var player = AudioPlayerModel()
    @State private var usePrecise = true
    @State private var search = ""
    @State private var showSpeakers = false
    @State private var showRename = false
    @State private var newTitle = ""
    @State private var confirmDelete = false

    var body: some View {
        if let session = store.session(sessionID) {
            content(session)
        } else {
            ContentUnavailableView("Enregistrement introuvable", systemImage: "questionmark.folder")
        }
    }

    private func content(_ session: RecordingSession) -> some View {
        VStack(spacing: 0) {
            Picker("Affichage", selection: $tab) {
                Text("Transcription").tag(Tab.transcript)
                Text("IA").tag(Tab.ai)
            }
            .pickerStyle(.segmented)
            .padding(.horizontal)
            .padding(.vertical, 8)

            switch tab {
            case .transcript:
                TranscriptPane(session: session, player: player, usePrecise: $usePrecise, search: $search)
            case .ai:
                AIPane(session: session)
            }
        }
        .navigationTitle(titleBinding)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            if titler.working.contains(sessionID) {
                ToolbarItem(placement: .topBarTrailing) {
                    ProgressView()
                        .accessibilityLabel("Titre en cours")
                }
            }
            ToolbarItem(placement: .topBarTrailing) {
                menu(session)
            }
        }
        .safeAreaInset(edge: .bottom) {
            if tab == .transcript && player.isAvailable {
                PlayerBar(player: player)
            }
        }
        .onAppear { player.load(store.audioURL(for: session)) }
        .onChange(of: session.audioFile) { player.load(store.audioURL(for: session)) }
        .onDisappear { player.stop() }
        .sheet(isPresented: $showSpeakers) {
            SpeakersSheet(sessionID: sessionID)
        }
        .alert("Renommer", isPresented: $showRename) {
            TextField("Titre", text: $newTitle)
            Button("Enregistrer") {
                rename(to: newTitle)
            }
            Button("Annuler", role: .cancel) {}
        }
        .confirmationDialog("Supprimer cet enregistrement ?", isPresented: $confirmDelete, titleVisibility: .visible) {
            Button("Supprimer", role: .destructive) {
                player.stop()
                precise.cancel(sessionID)
                store.delete(sessionID)
                dismiss()
            }
        } message: {
            Text("L'audio, la transcription et les documents IA seront effacés.")
        }
    }

    /// Tapping the title in the bar lets the user rename the recording.
    private var titleBinding: Binding<String> {
        Binding(
            get: { store.session(sessionID)?.title ?? "" },
            set: { rename(to: $0) })
    }

    private func rename(to value: String) {
        let title = value.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !title.isEmpty, title != store.session(sessionID)?.title else { return }
        store.update(sessionID) { session in
            session.title = title
            session.titleIsCustom = true
        }
    }

    private func menu(_ session: RecordingSession) -> some View {
        Menu {
            Button {
                newTitle = session.title
                showRename = true
            } label: {
                Label("Renommer", systemImage: "pencil")
            }
            Button {
                store.update(session.id) { $0.titleIsCustom = false }
                titler.refresh(session.id, force: true)
            } label: {
                Label("Titre automatique", systemImage: "sparkles")
            }
            .disabled(session.bestSegments.isEmpty || titler.working.contains(session.id))
            if !session.speakerKeys.isEmpty {
                Button {
                    showSpeakers = true
                } label: {
                    Label("Nommer les intervenants", systemImage: "person.2")
                }
            }
            if !precise.isPending(session.id) {
                Button {
                    precise.enqueue(session.id)
                } label: {
                    Label(session.preciseSegments == nil ? "Lancer la transcription précise" : "Refaire la transcription précise",
                          systemImage: "waveform.badge.magnifyingglass")
                }
            }
            Section("Partager") {
                ShareLink(item: TranscriptFormatter.export(session, precise: usePrecise),
                          subject: Text(session.title)) {
                    Label("Transcription (texte)", systemImage: "doc.plaintext")
                }
                if FileManager.default.fileExists(atPath: store.audioURL(for: session).path) {
                    ShareLink(item: store.audioURL(for: session)) {
                        Label("Fichier audio", systemImage: "waveform")
                    }
                }
            }
            Button(role: .destructive) {
                confirmDelete = true
            } label: {
                Label("Supprimer", systemImage: "trash")
            }
        } label: {
            Image(systemName: "ellipsis.circle")
        }
        .accessibilityLabel("Actions")
    }
}

// MARK: - Transcript

struct TranscriptPane: View {
    let session: RecordingSession
    let player: AudioPlayerModel
    @Binding var usePrecise: Bool
    @Binding var search: String

    @Environment(PreciseEngine.self) private var precise
    @Environment(AppSettings.self) private var settings

    private var segments: [TranscriptSegment] {
        (usePrecise ? session.preciseSegments : nil) ?? session.liveSegments
    }

    private var filtered: [TranscriptSegment] {
        let query = search.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !query.isEmpty else { return segments }
        return segments.filter { $0.text.localizedCaseInsensitiveContains(query) }
    }

    var body: some View {
        let currentID = player.isPlaying
            ? segments.last(where: { $0.start <= player.currentTime })?.id
            : nil
        List {
            Section {
                PreciseStatus(session: session)
                if session.preciseSegments != nil && !session.liveSegments.isEmpty {
                    Picker("Version", selection: $usePrecise) {
                        Text("Précise").tag(true)
                        Text("Direct").tag(false)
                    }
                    .pickerStyle(.segmented)
                }
                if !session.markers.isEmpty {
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack {
                            ForEach(session.markers) { marker in
                                Button {
                                    player.seek(to: max(0, marker.time - 5))
                                } label: {
                                    Label(Fmt.clock(marker.time), systemImage: "star.fill")
                                        .font(.caption.monospacedDigit())
                                }
                                .buttonStyle(.bordered)
                                .tint(.yellow)
                            }
                        }
                    }
                }
            }

            Section {
                if segments.isEmpty {
                    Text(precise.isPending(session.id)
                         ? "La transcription précise est en cours…"
                         : session.isImported
                            ? "Fichier importé : lance la transcription précise ci-dessus."
                            : "Aucun texte. Lance la transcription précise depuis le menu ⋯.")
                        .foregroundStyle(.secondary)
                } else if filtered.isEmpty {
                    Text("Aucun résultat pour « \(search) ».")
                        .foregroundStyle(.secondary)
                }
                ForEach(filtered) { segment in
                    SegmentRow(
                        segment: segment,
                        speaker: session.speakerLabel(segment.speaker),
                        speakerIndex: session.speakerKeys.firstIndex(of: segment.speaker ?? "") ?? 0,
                        scale: settings.textScale,
                        isCurrent: segment.id == currentID
                    ) {
                        player.seek(to: segment.start)
                    }
                }
            }
        }
        .listStyle(.plain)
        .searchable(text: $search, prompt: "Rechercher dans la transcription")
    }
}

private struct SegmentRow: View {
    let segment: TranscriptSegment
    let speaker: String?
    let speakerIndex: Int
    let scale: Double
    let isCurrent: Bool
    let onTap: () -> Void

    private static let palette: [Color] = [.blue, .orange, .green, .purple, .pink, .teal, .brown, .indigo]

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 10) {
            Button(action: onTap) {
                Text(Fmt.clock(segment.start))
                    .font(.caption.monospacedDigit())
            }
            .buttonStyle(.borderless)
            VStack(alignment: .leading, spacing: 2) {
                if let speaker {
                    Text(speaker)
                        .font(.caption.weight(.bold))
                        .foregroundStyle(Self.palette[speakerIndex % Self.palette.count])
                }
                Text(segment.text)
                    .font(.system(size: 17 * scale))
                    .textSelection(.enabled)
            }
        }
        .listRowBackground(isCurrent ? Color.accentColor.opacity(0.12) : Color.clear)
    }
}

private struct PreciseStatus: View {
    let session: RecordingSession
    @Environment(PreciseEngine.self) private var precise
    @Environment(AppSettings.self) private var settings

    var body: some View {
        if let job = precise.current, job.sessionID == session.id {
            VStack(alignment: .leading, spacing: 6) {
                ProgressView(value: job.progress) {
                    Text(job.stage).font(.subheadline)
                }
                HStack {
                    Text("Tu peux verrouiller l'iPhone, le traitement continue.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    Spacer()
                    Button("Annuler", role: .cancel) { precise.cancel(session.id) }
                        .font(.caption)
                }
            }
        } else if precise.isPending(session.id) {
            Label("En attente de la transcription précise…", systemImage: "clock")
                .font(.subheadline)
                .foregroundStyle(.secondary)
        } else if let model = session.preciseModel, session.preciseSegments != nil {
            let speakers = session.speakerKeys.count
            Label(speakers > 1 ? "Transcription précise · \(model) · \(speakers) intervenants" : "Transcription précise · \(model)",
                  systemImage: "checkmark.seal.fill")
                .font(.caption)
                .foregroundStyle(.green)
        } else {
            VStack(alignment: .leading, spacing: 8) {
                if let error = session.lastError {
                    Text(error)
                        .font(.caption)
                        .foregroundStyle(.orange)
                }
                Button {
                    precise.enqueue(session.id)
                } label: {
                    Label("Lancer la transcription précise", systemImage: "waveform.badge.magnifyingglass")
                }
                .buttonStyle(.borderedProminent)
                Text("Retranscrit tout l'audio sur l'iPhone avec Parakeet, plus fidèle que le direct (et sépare les voix).")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
    }
}

// MARK: - Player

struct PlayerBar: View {
    let player: AudioPlayerModel

    var body: some View {
        VStack(spacing: 4) {
            Slider(
                value: Binding(get: { player.currentTime }, set: { player.seek(to: $0, play: player.isPlaying) }),
                in: 0...max(player.duration, 1))
            HStack {
                Text(Fmt.clock(player.currentTime))
                    .font(.caption.monospacedDigit())
                Spacer()
                Button { player.skip(-15) } label: { Image(systemName: "gobackward.15") }
                Button { player.toggle() } label: {
                    Image(systemName: player.isPlaying ? "pause.circle.fill" : "play.circle.fill")
                        .font(.system(size: 36))
                }
                Button { player.skip(15) } label: { Image(systemName: "goforward.15") }
                Spacer()
                Menu {
                    ForEach([1.0, 1.25, 1.5, 2.0], id: \.self) { value in
                        Button("\(value, specifier: "%g")×") { player.rate = Float(value) }
                    }
                } label: {
                    Text("\(Double(player.rate), specifier: "%g")×")
                        .font(.caption.weight(.semibold).monospacedDigit())
                }
            }
            .buttonStyle(.borderless)
        }
        .padding(.horizontal)
        .padding(.top, 8)
        .padding(.bottom, 4)
        .background(.bar)
    }
}

// MARK: - Speakers

struct SpeakersSheet: View {
    let sessionID: UUID
    @Environment(SessionStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    @State private var names: [String: String] = [:]

    var body: some View {
        NavigationStack {
            Form {
                if let session = store.session(sessionID) {
                    Section {
                        ForEach(session.speakerKeys, id: \.self) { key in
                            TextField(
                                session.speakerLabel(key) ?? key,
                                text: Binding(get: { names[key] ?? "" }, set: { names[key] = $0 }))
                        }
                    } footer: {
                        Text("Les noms sont utilisés dans la transcription, les exports et les documents IA.")
                    }
                }
            }
            .navigationTitle("Intervenants")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Annuler") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("OK") {
                        store.update(sessionID) { session in
                            for (key, value) in names {
                                session.speakerNames[key] = value.trimmingCharacters(in: .whitespacesAndNewlines)
                            }
                        }
                        dismiss()
                    }
                }
            }
            .onAppear {
                names = store.session(sessionID)?.speakerNames ?? [:]
            }
        }
        .presentationDetents([.medium, .large])
    }
}
