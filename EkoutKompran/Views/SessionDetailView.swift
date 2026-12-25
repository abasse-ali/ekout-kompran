import SwiftUI
import UIKit

/// A recording: its text, or what the AI makes of it.
struct SessionDetailView: View {
    let sessionID: UUID

    @Environment(SessionStore.self) private var store
    @Environment(PreciseEngine.self) private var precise
    @Environment(AutoTitler.self) private var titler
    @Environment(\.dismiss) private var dismiss

    private enum Page: Hashable { case text, ai }

    @State private var page: Page = .text
    @State private var player = AudioPlayerModel()
    @State private var usePrecise = true
    @State private var search: String
    @State private var showSpeakers = false
    @State private var showRename = false
    @State private var newTitle = ""
    @State private var confirmDelete = false

    init(sessionID: UUID, search: String = "") {
        self.sessionID = sessionID
        _search = State(initialValue: search)
    }

    var body: some View {
        if let session = store.session(sessionID) {
            content(session)
        } else {
            ContentUnavailableView("Enregistrement introuvable", systemImage: "questionmark.folder")
        }
    }

    private func content(_ session: RecordingSession) -> some View {
        Group {
            switch page {
            case .text:
                TranscriptPane(session: session, player: player, usePrecise: $usePrecise, search: $search, rename: askTitle)
                    .safeAreaBar(edge: .bottom) {
                        if player.isAvailable { PlayerBar(player: player) }
                    }
            case .ai:
                AIPane(session: session, rename: askTitle)
            }
        }
        .background(Look.ground.ignoresSafeArea())
        .navigationTitle(session.title)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .principal) {
                Picker("Affichage", selection: $page) {
                    Text("Texte").tag(Page.text)
                    Text("IA").tag(Page.ai)
                }
                .pickerStyle(.segmented)
                .frame(width: 180)
            }
            ToolbarItem(placement: .topBarTrailing) {
                menu(session)
                    .tint(.primary)
            }
        }
        .onAppear { player.load(store.audioURL(for: session)) }
        .onChange(of: session.audioFile) { player.load(store.audioURL(for: session), goingOn: true) }
        .onDisappear { player.stop() }
        .sheet(isPresented: $showSpeakers) {
            SpeakersSheet(sessionID: sessionID)
        }
        .alert("Renommer", isPresented: $showRename) {
            TextField("Titre", text: $newTitle)
            Button("Enregistrer") { rename(to: newTitle) }
            Button("Annuler", role: .cancel) {}
        }
        .alert("Supprimer cet enregistrement ?", isPresented: $confirmDelete) {
            Button("Supprimer", role: .destructive) {
                player.stop()
                precise.cancel(sessionID)
                store.delete(sessionID)
                dismiss()
            }
            Button("Annuler", role: .cancel) {}
        } message: {
            Text("L'audio, la transcription et les documents de l'IA seront effacés.")
        }
    }

    private func askTitle() {
        newTitle = store.session(sessionID)?.title ?? ""
        showRename = true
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
        Menu("Actions", systemImage: "ellipsis") {
            Section {
                Button("Renommer", systemImage: "pencil", action: askTitle)
                Button("Titre automatique", systemImage: "textformat") {
                    store.update(session.id) { $0.titleIsCustom = false }
                    titler.refresh(session.id, force: true)
                }
                .disabled(session.bestSegments.isEmpty || titler.working.contains(session.id))
                if !session.speakerKeys.isEmpty {
                    Button("Nommer les voix", systemImage: "person.2") { showSpeakers = true }
                }
                if !precise.isPending(session.id), !session.isUnfinishedImport {
                    Button(
                        session.preciseSegments == nil ? "Lancer la transcription précise" : "Refaire la transcription précise",
                        systemImage: "waveform.badge.magnifyingglass"
                    ) {
                        precise.enqueue(session.id)
                    }
                }
            }
            Section("Partager") {
                if !session.bestSegments.isEmpty {
                    ShareLink(item: TranscriptFormatter.export(session, precise: usePrecise), subject: Text(session.title)) {
                        Label("Le texte", systemImage: "doc.plaintext")
                    }
                }
                if FileManager.default.fileExists(atPath: store.audioURL(for: session).path) {
                    ShareLink(item: store.audioURL(for: session)) {
                        Label("L'audio", systemImage: "waveform")
                    }
                }
            }
            Section {
                Button("Supprimer", systemImage: "trash", role: .destructive) { confirmDelete = true }
            }
        }
    }
}

/// What the recording is about, and when it was made. Touching the title changes it.
struct RecordingHeader: View {
    let session: RecordingSession
    let rename: () -> Void
    @Environment(AutoTitler.self) private var titler

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Button(action: rename) {
                Text(session.title)
                    .font(.title2.bold())
                    .multilineTextAlignment(.leading)
                    .foregroundStyle(Color.primary)
            }
            .buttonStyle(PressStyle())
            .accessibilityHint("Touche deux fois pour renommer")
            HStack(spacing: 8) {
                Text(detail)
                if titler.working.contains(session.id) {
                    ProgressView()
                        .controlSize(.small)
                        .accessibilityLabel("Titre en cours")
                }
            }
            .font(.subheadline)
            .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 4)
    }

    private var detail: String {
        var parts = [Fmt.dateTime.string(from: session.createdAt)]
        if session.duration > 0 { parts.append(Fmt.duration(session.duration)) }
        let voices = session.speakerKeys.count
        if voices > 1 { parts.append("\(voices) voix") }
        if let model = session.preciseModel, session.preciseSegments != nil { parts.append(model) }
        return parts.joined(separator: " · ")
    }
}

// MARK: - Transcript

struct TranscriptPane: View {
    let session: RecordingSession
    let player: AudioPlayerModel
    @Binding var usePrecise: Bool
    @Binding var search: String
    let rename: () -> Void

    @Environment(PreciseEngine.self) private var precise
    @Environment(AppSettings.self) private var settings
    /// The passage heard now.
    @State private var current: UUID?
    /// The page goes along with the sound until a finger moves it.
    @State private var following = true

    private var isSearching: Bool { !SessionSearch.words(search).isEmpty }

    var body: some View {
        let lines = TranscriptLine.build(
            (usePrecise ? session.preciseSegments : nil) ?? session.liveSegments, of: session, query: search)
        ScrollViewReader { proxy in
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    RecordingHeader(session: session, rename: rename)
                    PreciseStatus(session: session)
                    chips
                    if isSearching { found(lines.count) }
                    if lines.isEmpty {
                        if !isSearching { emptyNote }
                    } else {
                        LazyVStack(spacing: 0) {
                            ForEach(lines) { line in
                                TranscriptRow(
                                    line: line,
                                    query: isSearching ? search : "",
                                    scale: settings.textScale,
                                    isCurrent: line.id == current
                                ) {
                                    following = true
                                    player.seek(to: line.segment.start)
                                }
                            }
                        }
                        .card(padding: 6)
                    }
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 12)
                .column()
            }
            .onScrollPhaseChange { _, phase in
                if phase == .interacting { following = false }
            }
            .onChange(of: current) { _, id in
                guard following, player.isPlaying, let id else { return }
                withAnimation(.smooth) { proxy.scrollTo(id, anchor: .center) }
            }
            .onChange(of: player.isPlaying) { _, playing in
                if playing { following = true }
            }
        }
        .background(PlaybackWatcher(player: player, lines: lines, current: $current))
        .searchable(text: $search, placement: .navigationBarDrawer(displayMode: .automatic), prompt: "Chercher dans le texte")
    }

    private var emptyNote: some View {
        Text(precise.isPending(session.id)
             ? "Le texte arrive dès que la transcription est terminée."
             : "Pas encore de texte.")
            .foregroundStyle(.secondary)
            .card()
    }

    private func found(_ count: Int) -> some View {
        HStack {
            Text(count == 0 ? "Rien pour « \(search) »" : "\(count) passage\(count > 1 ? "s" : "") avec « \(search) »")
                .foregroundStyle(.secondary)
            Spacer(minLength: 12)
            Button("Tout afficher") { search = "" }
        }
        .font(.subheadline)
        .padding(.horizontal, 4)
    }

    /// The two versions of the text, and the moments flagged while recording.
    @ViewBuilder private var chips: some View {
        let hasBoth = session.preciseSegments != nil && !session.liveSegments.isEmpty
        if hasBoth || !session.markers.isEmpty {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    if hasBoth {
                        Menu {
                            Picker("Version", selection: $usePrecise) {
                                Text("Texte précis").tag(true)
                                Text("Texte du direct").tag(false)
                            }
                        } label: {
                            Label(usePrecise ? "Texte précis" : "Texte du direct", systemImage: "chevron.up.chevron.down")
                        }
                        .menuStyle(.button)
                        .buttonStyle(ChipStyle())
                    }
                    ForEach(session.markers) { marker in
                        Button(Fmt.clock(marker.time), systemImage: "flag") {
                            following = true
                            player.seek(to: max(0, marker.time - 5))
                        }
                        .monospacedDigit()
                        .buttonStyle(ChipStyle())
                        .accessibilityLabel("Repère à \(Fmt.clock(marker.time))")
                    }
                }
            }
            .scrollClipDisabled()
        }
    }
}

/// Reads the clock of the player on its own: the page is not drawn again five times a second.
private struct PlaybackWatcher: View {
    let player: AudioPlayerModel
    let lines: [TranscriptLine]
    @Binding var current: UUID?

    var body: some View {
        Color.clear
            .onChange(of: player.currentTime) { update() }
            .onChange(of: player.isPlaying) { update() }
    }

    private func update() {
        let started = player.isPlaying || player.currentTime > 0
        let heard = started ? TranscriptLine.heard(at: player.currentTime, in: lines) : nil
        if heard != current { current = heard }
    }
}

/// A passage. Touching it plays the recording from there.
private struct TranscriptRow: View {
    let line: TranscriptLine
    let query: String
    let scale: Double
    let isCurrent: Bool
    let play: () -> Void

    private var time: String { Fmt.clock(line.segment.start) }

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            if let speaker = line.speaker {
                SpeakerDisc(name: speaker)
                    .opacity(line.startsTurn ? 1 : 0)
                    .frame(height: line.startsTurn ? nil : 0, alignment: .top)
            }
            VStack(alignment: .leading, spacing: 3) {
                if let speaker = line.speaker, line.startsTurn {
                    HStack(alignment: .firstTextBaseline) {
                        Text(speaker)
                            .fontWeight(.semibold)
                        Spacer(minLength: 8)
                        Text(time)
                            .font(.caption)
                            .monospacedDigit()
                            .foregroundStyle(.secondary)
                    }
                    .font(.subheadline)
                }
                Text(SessionSearch.highlighted(line.segment.text, query))
                    .font(.system(size: 17 * scale))
                    .lineSpacing(2)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            if line.speaker == nil {
                Text(time)
                    .font(.caption)
                    .monospacedDigit()
                    .foregroundStyle(.secondary)
                    .padding(.top, 3)
            }
        }
        .padding(.horizontal, 10)
        .padding(.top, line.startsTurn ? 10 : 4)
        .padding(.bottom, 6)
        .background(isCurrent ? Color.accentColor.opacity(0.14) : .clear, in: .rect(cornerRadius: 18))
        .contentShape(.rect)
        .onTapGesture(perform: play)
        .contextMenu {
            Button("Écouter à partir de \(time)", systemImage: "play", action: play)
            Button("Copier", systemImage: "doc.on.doc") { UIPasteboard.general.string = line.segment.text }
        }
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isButton)
        .accessibilityHint("Écouter ce passage")
    }
}

/// The precise pass of this recording: under way, failed, or still to be asked for.
private struct PreciseStatus: View {
    let session: RecordingSession
    @Environment(PreciseEngine.self) private var precise
    @Environment(SessionStore.self) private var store

    var body: some View {
        if let job = precise.current, job.sessionID == session.id {
            VStack(alignment: .leading, spacing: 10) {
                ProgressLine(title: job.stage, value: job.progress)
                HStack {
                    Text("Tu peux verrouiller l'iPhone, ça continue.")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                    Spacer(minLength: 12)
                    Button("Arrêter") { precise.cancel(session.id) }
                        .font(.subheadline)
                }
            }
            .card()
        } else if precise.isPending(session.id) {
            HStack {
                Label("En attente de transcription précise", systemImage: "clock")
                Spacer(minLength: 12)
                Button("Annuler") { precise.cancel(session.id) }
            }
            .font(.subheadline)
            .foregroundStyle(.secondary)
            .card()
        } else if session.isUnfinishedImport {
            TroubleLabel(text: session.lastError ?? "Import interrompu. Importe de nouveau le fichier.")
                .card()
        } else if session.preciseSegments != nil {
            // It was made again, and failed: the text of the first time is still there.
            if let error = session.lastError {
                VStack(alignment: .leading, spacing: 12) {
                    TroubleLabel(text: error)
                    HStack(spacing: 20) {
                        Button("Recommencer") { precise.enqueue(session.id) }
                            .fontWeight(.semibold)
                        Button("Fermer") { store.update(session.id) { $0.lastError = nil } }
                    }
                    .font(.subheadline)
                }
                .card()
            }
        } else {
            VStack(alignment: .leading, spacing: 12) {
                if let error = session.lastError {
                    TroubleLabel(text: error)
                }
                Text("La transcription précise réécoute tout sur l'iPhone, sans internet : plus fidèle que le direct, elle distingue aussi les voix.")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                Button {
                    precise.enqueue(session.id)
                } label: {
                    Label("Transcrire", systemImage: "waveform")
                        .font(.headline)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 4)
                }
                .buttonStyle(.borderedProminent)
                .buttonBorderShape(.capsule)
            }
            .card()
        }
    }
}

// MARK: - Player

struct PlayerBar: View {
    let player: AudioPlayerModel

    var body: some View {
        VStack(spacing: 6) {
            Position(player: player)
            HStack {
                speed
                    .frame(width: 56, alignment: .leading)
                Spacer()
                Button("Reculer de 15 secondes", systemImage: "gobackward.15") { player.skip(-15) }
                    .font(.title2)
                Button(player.isPlaying ? "Pause" : "Lecture", systemImage: player.isPlaying ? "pause.fill" : "play.fill") {
                    player.toggle()
                }
                .font(.title)
                .contentTransition(.symbolEffect(.replace))
                .frame(width: 72, height: 44)
                Button("Avancer de 15 secondes", systemImage: "goforward.15") { player.skip(15) }
                    .font(.title2)
                Spacer()
                Color.clear.frame(width: 56, height: 1)
            }
            .labelStyle(.iconOnly)
            .foregroundStyle(Color.primary)
            .buttonStyle(PressStyle())
        }
        .padding(.horizontal, 18)
        .padding(.top, 12)
        .padding(.bottom, 8)
        .glassEffect(.regular, in: .rect(cornerRadius: 30))
        .frame(maxWidth: 560)
        .padding(.horizontal, 12)
        .padding(.bottom, 8)
    }

    private var speed: some View {
        Menu {
            Picker("Vitesse", selection: Binding(get: { player.rate }, set: { player.rate = $0 })) {
                ForEach([1, 1.25, 1.5, 2] as [Float], id: \.self) { value in
                    Text("\(Double(value), specifier: "%g")×").tag(value)
                }
            }
        } label: {
            Text("\(Double(player.rate), specifier: "%g")×")
                .font(.subheadline.weight(.semibold))
                .monospacedDigit()
                .frame(minWidth: 44, minHeight: 44, alignment: .leading)
                .contentShape(.rect)
        }
        .accessibilityLabel("Vitesse de lecture")
    }

    /// On its own: it moves five times a second.
    private struct Position: View {
        let player: AudioPlayerModel

        var body: some View {
            HStack(spacing: 10) {
                Text(Fmt.clock(player.currentTime))
                Slider(
                    value: Binding(get: { player.currentTime }, set: { player.seek(to: $0, play: player.isPlaying) }),
                    in: 0...max(player.duration, 1))
                .accessibilityLabel("Position")
                Text(Fmt.clock(player.duration))
            }
            .font(.caption)
            .monospacedDigit()
            .foregroundStyle(.secondary)
        }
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
                            HStack(alignment: .top, spacing: 12) {
                                SpeakerDisc(name: name(key))
                                VStack(alignment: .leading, spacing: 4) {
                                    TextField(
                                        Self.number(key),
                                        text: Binding(get: { names[key] ?? "" }, set: { names[key] = $0 }))
                                    .font(.body.weight(.semibold))
                                    .submitLabel(.done)
                                    // Their own words, to know who it is.
                                    if let words = session.preciseSegments?.first(where: { $0.speaker == key })?.text {
                                        Text("« \(words) »")
                                            .font(.footnote)
                                            .foregroundStyle(.secondary)
                                            .lineLimit(2)
                                    }
                                }
                            }
                            .padding(.vertical, 2)
                        }
                    } footer: {
                        Text("Ces noms servent dans le texte, les partages et les documents de l'IA.")
                    }
                }
            }
            .navigationTitle("Qui parle ?")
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

    private func name(_ key: String) -> String {
        let typed = names[key]?.trimmingCharacters(in: .whitespaces) ?? ""
        return typed.isEmpty ? Self.number(key) : typed
    }

    /// "S2" → "Intervenant 2"
    private static func number(_ key: String) -> String { "Intervenant \(key.drop { !$0.isNumber })" }
}
