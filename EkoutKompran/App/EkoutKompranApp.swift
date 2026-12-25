import SwiftUI

@main
struct MesApplisApp: App {
    @State private var model = AppModel()

    var body: some Scene {
        WindowGroup {
            HubRootView()
                .environment(model.hub)
                .environment(model.store)
                .environment(model.settings)
                .environment(model.precise)
                .environment(model.recorder)
                .environment(model.ai)
                .environment(model.titler)
                .environment(model.importer)
                .environment(model.router)
                .environment(model.updates)
        }
    }
}

@MainActor
final class AppModel {
    let store: SessionStore
    let settings: AppSettings
    let precise: PreciseEngine
    let recorder: RecordingController
    let router: ModelRouter
    let ai: AIService
    let hub: Hub
    let titler: AutoTitler
    let importer: AudioImporter
    let updates = UpdateWatch()

    init() {
        let store = SessionStore()
        let settings = AppSettings()
        let router = ModelRouter(settings: settings)
        let titler = AutoTitler(store: store, settings: settings, router: router)
        let precise = PreciseEngine(store: store, settings: settings, titler: titler)
        let recorder = RecordingController(store: store, settings: settings, precise: precise, titler: titler)
        self.store = store
        self.settings = settings
        self.titler = titler
        self.precise = precise
        self.recorder = recorder
        self.router = router
        let ai = AIService(store: store, settings: settings, router: router)
        self.ai = ai
        precise.onReady = { [weak ai] id in ai?.summarizeIfWanted(id) }
        self.hub = Hub(recorder: recorder)
        self.importer = AudioImporter(store: store, settings: settings, precise: precise)
    }
}

/// Root of the app: the menu, or the app chosen in it.
struct HubRootView: View {
    @Environment(Hub.self) private var hub
    @Environment(AudioImporter.self) private var importer
    @Environment(UpdateWatch.self) private var updates
    @Environment(\.scenePhase) private var scenePhase

    private var request: ShortcutRequest { .shared }

    var body: some View {
        @Bindable var bindableHub = hub
        Group {
            switch hub.screen {
            case .launcher:
                LauncherView()
            case .ekout:
                RootView()
            case .webtrad:
                WebTradScreen()
            }
        }
        .background(
            WindowGestureInstaller { hub.requestLauncher() }
                .frame(width: 0, height: 0)
        )
        .alert("Revenir au menu ?", isPresented: $bindableHub.confirmLeaveWebTrad) {
            Button("Fermer WebTrad", role: .destructive) {
                Task { await hub.leaveWebTrad() }
            }
            Button("Rester", role: .cancel) {}
        } message: {
            Text("WebTrad sera fermé. Une traduction en cours sera interrompue (tes chapitres restent enregistrés).")
        }
        // An audio or video file sent from Files, Voice Memos, Mail… ("Open in Mes Applis").
        .onOpenURL { url in
            guard url.isFileURL else { return }
            importer.importFile(url)
            switch hub.screen {
            case .launcher:
                hub.open(.ekout)
            case .ekout:
                break
            case .webtrad:
                hub.inform("Import en cours", "« \(url.lastPathComponent) » est importé dans Ekout Kompran : sa transcription précise démarre.")
            }
        }
        .alert(
            hub.noticeTitle,
            isPresented: Binding(get: { hub.notice != nil }, set: { if !$0 { hub.notice = nil } })
        ) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(hub.notice ?? "")
        }
        // A shortcut (Siri, Spotlight, the Action button…), whether the app was open or not.
        .onChange(of: request.action != nil, initial: true) { _, asked in
            guard asked, let action = request.action else { return }
            request.action = nil
            Task { await hub.perform(action) }
        }
        .onChange(of: scenePhase, initial: true) { _, phase in
            guard phase == .active else { return }
            Signature.planReminders()
            Task { await updates.look() }
            Task { await AIGuide.refresh() }
        }
        .overlay {
            if hub.isClosingWebTrad {
                ProgressView("Fermeture de WebTrad…")
                    .padding()
                    .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 12))
            }
        }
    }
}

/// A recording to open, with the words that were looked for.
struct SessionRoute: Hashable {
    let id: UUID
    var search = ""
}

/// Ekout Kompran's own root.
struct RootView: View {
    @Environment(RecordingController.self) private var recorder
    @Environment(Hub.self) private var hub
    @State private var path: [SessionRoute] = []
    @State private var showSettings = false
    @State private var showLive = false

    var body: some View {
        NavigationStack(path: $path) {
            HomeView(showSettings: $showSettings, startRecording: { showLive = true })
                .navigationDestination(for: SessionRoute.self) { route in
                    SessionDetailView(sessionID: route.id, search: route.search)
                }
        }
        .sheet(isPresented: $showSettings) {
            SettingsView()
        }
        .fullScreenCover(isPresented: $showLive) {
            LiveView { finished in
                showLive = false
                if let finished { path = [SessionRoute(id: finished)] }
            }
        }
        .onAppear {
            if recorder.isRecording { showLive = true }
        }
        .onChange(of: hub.wantsRecording, initial: true) { _, wanted in
            guard wanted else { return }
            hub.wantsRecording = false
            showSettings = false
            showLive = true
        }
    }
}
