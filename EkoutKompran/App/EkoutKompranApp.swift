import SwiftUI

@main
struct EkoutKompranApp: App {
    @State private var model = AppModel()

    var body: some Scene {
        WindowGroup {
            RootView()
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

    init() {
        let store = SessionStore()
        let settings = AppSettings()
        let precise = PreciseEngine(store: store, settings: settings)
        self.store = store
        self.settings = settings
        self.precise = precise
        self.recorder = RecordingController(store: store, settings: settings, precise: precise)
        self.ai = AIService(store: store, settings: settings)
    }
}

struct RootView: View {
    @Environment(RecordingController.self) private var recorder
    @State private var path: [UUID] = []
    @State private var showSettings = false
    @State private var showLive = false

    var body: some View {
        NavigationStack(path: $path) {
            HomeView(showSettings: $showSettings) {
                showLive = true
            }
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
