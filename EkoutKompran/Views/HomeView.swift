import SwiftUI

/// Every recording, month by month.
struct HomeView: View {
    @Environment(SessionStore.self) private var store
    @Environment(PreciseEngine.self) private var precise
    @Environment(Hub.self) private var hub
    @Environment(AudioImporter.self) private var importer
    let openSettings: (SettingsPage) -> Void
    let startRecording: () -> Void

    @State private var pendingDelete: RecordingSession?
    @State private var showImporter = false
    @State private var query = ""
    @State private var isSearchOpen = false
    @State private var hits: [SessionSearch.Hit] = []
    /// The words `hits` were found for: "no result" is not said before the search is done.
    @State private var searched = ""

    /// Searched again when the words change, and when the recordings do.
    private struct Search: Equatable {
        var query: String
        var revision: Int
    }

    private var isSearching: Bool { !SessionSearch.words(query).isEmpty }

    var body: some View {
        List {
            if isSearching {
                results
            } else {
                SetupSection(openSettings: openSettings)
                recordings
            }
        }
        .listSectionSpacing(20)
        // Kept by hand: without a line to show, the list would turn white.
        .scrollContentBackground(.hidden)
        .background(Look.ground)
        .overlay {
            if isSearching, hits.isEmpty, searched == query {
                ContentUnavailableView.search(text: query)
            }
        }
        // At the top: the bottom of the screen belongs to the two buttons.
        .searchable(
            text: $query,
            isPresented: $isSearchOpen,
            placement: .navigationBarDrawer(displayMode: store.sessions.count > 2 ? .always : .automatic),
            prompt: "Titre ou mots prononcés")
        .task(id: Search(query: query, revision: isSearching ? store.revision : 0)) {
            // Out of the main thread: hours of transcripts are read again at each change.
            try? await Task.sleep(for: .milliseconds(200))
            guard !Task.isCancelled else { return }
            let (words, sessions) = (query, store.sessions)
            let found = await Task.detached { SessionSearch.find(words, in: sessions) }.value
            guard !Task.isCancelled else { return }
            hits = found
            searched = words
        }
        .navigationTitle("Ekout Kompran")
        .toolbar {
            ToolbarItem(placement: .topBarLeading) {
                Button("Mes Applis", systemImage: "square.grid.2x2") { hub.requestLauncher() }
                    .tint(.primary)
            }
            ToolbarItem(placement: .topBarTrailing) {
                Button("Réglages", systemImage: "gearshape") { openSettings(.all) }
                    .tint(.primary)
            }
        }
        .safeAreaBar(edge: .bottom) {
            // The place goes to what is found.
            if !isSearchOpen { actions }
        }
        .fileImporter(
            isPresented: $showImporter,
            allowedContentTypes: AudioImporter.contentTypes,
            allowsMultipleSelection: true
        ) { result in
            switch result {
            case .success(let urls):
                importer.importFiles(urls)
            case .failure(let error):
                importer.errorMessage = "Import impossible : \(error.localizedDescription)"
            }
        }
        .alert(
            "Import",
            isPresented: Binding(get: { importer.errorMessage != nil }, set: { if !$0 { importer.errorMessage = nil } })
        ) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(importer.errorMessage ?? "")
        }
        .alert(
            "Supprimer cet enregistrement ?",
            isPresented: Binding(get: { pendingDelete != nil }, set: { if !$0 { pendingDelete = nil } }),
            presenting: pendingDelete
        ) { session in
            Button("Supprimer", role: .destructive) {
                precise.cancel(session.id)
                withAnimation { store.delete(session.id) }
            }
            Button("Annuler", role: .cancel) {}
        } message: { session in
            Text("« \(session.title) » : l'audio, la transcription et les documents de l'IA seront effacés.")
        }
    }

    private var actions: some View {
        GlassEffectContainer(spacing: 12) {
            HStack(spacing: 12) {
                Button {
                    showImporter = true
                } label: {
                    label("Importer", "square.and.arrow.down")
                        .foregroundStyle(Color.primary)
                }
                .buttonStyle(.glass)

                Button(action: startRecording) {
                    label("Enregistrer", "mic.fill")
                }
                .buttonStyle(.glassProminent)
            }
            .controlSize(.large)
        }
        .frame(maxWidth: 480)
        .padding(.horizontal)
        .padding(.bottom, 8)
    }

    private func label(_ title: LocalizedStringKey, _ icon: String) -> some View {
        Label(title, systemImage: icon)
            .font(.headline)
            .lineLimit(1)
            .minimumScaleFactor(0.8)
            .frame(maxWidth: .infinity)
            .padding(.vertical, 6)
    }

    private var results: some View {
        Section {
            ForEach(hits) { hit in
                NavigationLink(value: SessionRoute(id: hit.id, search: hit.excerpt == nil ? "" : query)) {
                    VStack(alignment: .leading, spacing: 8) {
                        SessionRow(session: hit.session, showsMonth: true)
                        if let excerpt = hit.excerpt, let time = hit.time {
                            Text("\(Text(Fmt.clock(time)).monospacedDigit().foregroundStyle(.tint))  \(Text(SessionSearch.highlighted(excerpt, query)).foregroundStyle(.secondary))")
                                .font(.footnote)
                        }
                    }
                }
            }
        }
    }

    @ViewBuilder private var recordings: some View {
        if store.sessions.isEmpty {
            Section {
                ContentUnavailableView(
                    "Aucun enregistrement",
                    systemImage: "waveform",
                    description: Text("« Enregistrer » écrit ce qui se dit, en direct. « Importer » transcrit un fichier audio ou vidéo."))
                .listRowBackground(Color.clear)
            }
        }
        ForEach(RecordingMonth.group(store.sessions)) { month in
            Section(month.title) {
                ForEach(month.sessions) { session in
                    row(session)
                }
            }
        }
    }

    @ViewBuilder private func row(_ session: RecordingSession) -> some View {
        if let progress = importer.progress(of: session.id) {
            SessionRow(session: session, importing: progress)
        } else {
            NavigationLink(value: SessionRoute(id: session.id)) {
                SessionRow(session: session)
            }
            .swipeActions {
                Button("Supprimer", systemImage: "trash") { pendingDelete = session }
                    .tint(.red)
            }
        }
    }
}

/// What is left to set up, each line leading to its own page of the settings.
private struct SetupSection: View {
    @Environment(AppSettings.self) private var settings
    @Environment(PreciseEngine.self) private var precise
    let openSettings: (SettingsPage) -> Void

    var body: some View {
        if !settings.preciseModelsReady || !settings.hasAPIKey {
            Section("Pour bien démarrer") {
                if !settings.preciseModelsReady {
                    Button {
                        openSettings(.precise)
                    } label: {
                        if let download = precise.download {
                            ProgressLine(title: download.label, value: download.fraction)
                        } else {
                            MenuRow(
                                icon: "arrow.down.circle", title: "Télécharger la transcription précise",
                                detail: "Une seule fois, en Wi-Fi. Elle marche ensuite sans internet.")
                        }
                    }
                }
                if !settings.hasAPIKey {
                    Button {
                        openSettings(.ai)
                    } label: {
                        MenuRow(
                            icon: "key", title: "Ajouter la clé de l'IA",
                            detail: "Gratuite, pour les résumés et les questions.")
                    }
                }
            }
        }
    }
}

/// The day of a recording, like a page of a calendar.
private struct DayTile: View {
    let date: Date
    let showsMonth: Bool

    var body: some View {
        VStack(spacing: 0) {
            Text((showsMonth ? Fmt.month : Fmt.weekday).string(from: date))
                .font(.caption2.weight(.medium))
                .foregroundStyle(.secondary)
            Text(Fmt.dayNumber.string(from: date))
                .font(.title3.weight(.semibold))
                .monospacedDigit()
        }
        .lineLimit(1)
        .minimumScaleFactor(0.6)
        .padding(4)
        .frame(width: 46, height: 46)
        .background(Look.fill, in: .rect(cornerRadius: 13))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Fmt.fullDate.string(from: date))
    }
}

struct SessionRow: View {
    let session: RecordingSession
    /// How far its import is; nil once it is there.
    var importing: Double?
    /// Out of the sections by month, the tile says the month.
    var showsMonth = false
    @Environment(PreciseEngine.self) private var precise

    var body: some View {
        HStack(alignment: .top, spacing: 14) {
            DayTile(date: session.createdAt, showsMonth: showsMonth)
            VStack(alignment: .leading, spacing: 3) {
                Text(session.title)
                    .font(.body.weight(.semibold))
                    .lineLimit(2)
                    .fixedSize(horizontal: false, vertical: true)
                Text(detail)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                status
            }
        }
        .padding(.vertical, 4)
    }

    private var detail: String {
        var parts = [Fmt.time.string(from: session.createdAt)]
        if session.duration > 0 { parts.append(Fmt.duration(session.duration)) }
        let voices = session.speakerKeys.count
        if voices > 1 { parts.append("\(voices) voix") }
        if session.isImported { parts.append("importé") }
        return parts.joined(separator: " · ")
    }

    /// Said only when there is something to say: a job under way, a failure, no text yet.
    @ViewBuilder private var status: some View {
        if let importing {
            ProgressLine(title: "Import", value: importing)
        } else if let job = precise.current, job.sessionID == session.id {
            ProgressLine(title: "Transcription précise", value: job.progress)
        } else if precise.isPending(session.id) {
            note("En attente de transcription")
        } else if session.state == .recording {
            note("Enregistrement en cours", trouble: true)
        } else if session.isUnfinishedImport {
            note("Import interrompu", trouble: true)
        } else if session.state == .failed {
            note("Échec de la transcription précise", trouble: true)
        } else if session.bestSegments.isEmpty, session.preciseSegments == nil {
            note("Pas encore transcrit")
        }
    }

    private func note(_ text: LocalizedStringKey, trouble: Bool = false) -> some View {
        Text(text)
            .font(.subheadline)
            .foregroundStyle(trouble ? AnyShapeStyle(.red) : AnyShapeStyle(.secondary))
    }
}
