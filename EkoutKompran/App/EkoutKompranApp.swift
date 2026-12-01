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
        }
    }
}

@MainActor
final class AppModel {
    let store: SessionStore
    let settings: AppSettings
    let precise: PreciseEngine
    let recorder: RecordingController
    let ai: AIService
    let hub: Hub

    init() {
        let store = SessionStore()
        let settings = AppSettings()
        let precise = PreciseEngine(store: store, settings: settings)
        let recorder = RecordingController(store: store, settings: settings, precise: precise)
        self.store = store
        self.settings = settings
        self.precise = precise
        self.recorder = recorder
        self.ai = AIService(store: store, settings: settings)
        self.hub = Hub(recorder: recorder)
    }
}

/// Root of the app: the menu, or the app chosen in it.
struct HubRootView: View {
    @Environment(Hub.self) private var hub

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
        .alert(
            "Pas maintenant",
            isPresented: Binding(get: { hub.notice != nil }, set: { if !$0 { hub.notice = nil } })
        ) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(hub.notice ?? "")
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

/// Ekout Kompran's own root.
struct RootView: View {
    @Environment(RecordingController.self) private var recorder
    @State private var path: [UUID] = []
    @State private var showSettings = false
    @State private var showLive = false

    var body: some View {
        NavigationStack(path: $path) {
            HomeView(showSettings: $showSettings, startRecording: { showLive = true })
                .navigationDestination(for: UUID.self) { id in
                    SessionDetailView(sessionID: id)
                }
        }
        .sheet(isPresented: $showSettings) {
            SettingsView()
        }
        .fullScreenCover(isPresented: $showLive) {
            LiveView { finished in
                showLive = false
                if let finished { path = [finished] }
            }
        }
        .onAppear {
            if recorder.isRecording { showLive = true }
        }
    }
}
