import SwiftUI

struct HomeView: View {
    @Environment(SessionStore.self) private var store
    @Environment(AppSettings.self) private var settings
    @Environment(PreciseEngine.self) private var precise
    @Environment(Hub.self) private var hub
    @Environment(AudioImporter.self) private var importer
    @Binding var showSettings: Bool
    let startRecording: () -> Void

    @State private var pendingDelete: RecordingSession?
    @State private var showImporter = false

    var body: some View {
        List {
            if !settings.preciseModelsReady || !settings.hasAPIKey {
                Section {
                    SetupCard(showSettings: $showSettings)
                }
            }
            if !importer.jobs.isEmpty {
                Section("Import en cours") {
                    ForEach(importer.jobs) { job in
                        VStack(alignment: .leading, spacing: 6) {
                            Label(job.name, systemImage: "square.and.arrow.down")
                                .lineLimit(1)
                            ProgressView(value: job.progress)
                        }
                        .padding(.vertical, 2)
                    }
                }
            }
            Section {
                ForEach(store.sessions) { session in
                    NavigationLink(value: session.id) {
                        SessionRow(session: session)
                    }
                    .swipeActions {
                        Button(role: .destructive) {
                            pendingDelete = session
                        } label: {
                            Label("Supprimer", systemImage: "trash")
                        }
                    }
                }
            }
        }
        .overlay {
            if store.sessions.isEmpty {
                ContentUnavailableView(
                    "Aucun enregistrement",
                    systemImage: "waveform",
                    description: Text("« Enregistrer » lance une transcription en direct. « Importer » transcrit un fichier audio ou vidéo."))
            }
        }
        .navigationTitle("Ekout Kompran")
        .toolbar {
            ToolbarItem(placement: .topBarLeading) {
                Button {
                    hub.requestLauncher()
                } label: {
                    Image(systemName: "square.grid.2x2")
                }
                .accessibilityLabel("Mes applis")
            }
            ToolbarItem(placement: .topBarTrailing) {
                Button {
                    showSettings = true
                } label: {
                    Image(systemName: "gearshape")
                }
                .accessibilityLabel("Réglages")
            }
        }
        .safeAreaInset(edge: .bottom) {
            HStack(spacing: 12) {
                Button {
                    showImporter = true
                } label: {
                    Label("Importer", systemImage: "square.and.arrow.down")
                        .font(.headline)
                        .lineLimit(1)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 6)
                }
                .buttonStyle(.glass)

                Button(action: startRecording) {
                    Label("Enregistrer", systemImage: "mic.fill")
                        .font(.headline)
                        .lineLimit(1)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 6)
                }
                .buttonStyle(.glassProminent)
                .tint(.red)
            }
            .controlSize(.large)
            .padding(.horizontal)
            .padding(.bottom, 8)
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
        .confirmationDialog(
            "Supprimer cet enregistrement ?",
            isPresented: Binding(get: { pendingDelete != nil }, set: { if !$0 { pendingDelete = nil } }),
            titleVisibility: .visible,
            presenting: pendingDelete
        ) { session in
            Button("Supprimer « \(session.title) »", role: .destructive) {
                precise.cancel(session.id)
                store.delete(session.id)
            }
        } message: { _ in
            Text("L'audio, la transcription et les documents IA seront effacés.")
        }
    }
}

private struct SetupCard: View {
    @Environment(AppSettings.self) private var settings
    @Binding var showSettings: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Label("À configurer", systemImage: "checklist")
                .font(.headline)
            if !settings.preciseModelsReady {
                Text("• Télécharge le modèle de transcription précise (une fois, en Wi-Fi).")
            }
            if !settings.hasAPIKey {
                Text("• Ajoute ta clé API NVIDIA pour les résumés et la rédaction IA.")
            }
            Button("Ouvrir les réglages") { showSettings = true }
                .buttonStyle(.bordered)
        }
        .font(.subheadline)
        .padding(.vertical, 4)
    }
}

struct SessionRow: View {
    let session: RecordingSession
    @Environment(PreciseEngine.self) private var precise

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(session.title)
                .font(.headline)
                .lineLimit(2)
            HStack(spacing: 8) {
                if session.isImported {
                    Image(systemName: "square.and.arrow.down")
                        .accessibilityLabel("Importé")
                }
                Text(Fmt.dateTime.string(from: session.createdAt))
                Text("·")
                Text(Fmt.duration(session.duration))
            }
            .font(.caption)
            .foregroundStyle(.secondary)
            badge
        }
        .padding(.vertical, 2)
    }

    @ViewBuilder private var badge: some View {
        if let job = precise.current, job.sessionID == session.id {
            Label("Transcription précise… \(Int(job.progress * 100)) %", systemImage: "waveform.badge.magnifyingglass")
                .font(.caption2)
                .foregroundStyle(.blue)
        } else if precise.isPending(session.id) {
            Label("En attente de transcription précise", systemImage: "clock")
                .font(.caption2)
                .foregroundStyle(.secondary)
        } else if session.preciseSegments != nil {
            Label("Transcription précise", systemImage: "checkmark.seal.fill")
                .font(.caption2)
                .foregroundStyle(.green)
        } else if session.state == .failed {
            Label("Échec de la transcription précise", systemImage: "exclamationmark.triangle.fill")
                .font(.caption2)
                .foregroundStyle(.orange)
        } else if session.state == .recording {
            Label("Enregistrement en cours", systemImage: "record.circle")
                .font(.caption2)
                .foregroundStyle(.red)
        }
    }
}
