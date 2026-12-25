import AppIntents
import Observation

/// What a shortcut asked for (Siri, the Shortcuts app, Spotlight, the Action button), taken by the
/// menu as soon as the app is on screen.
@MainActor
@Observable
final class ShortcutRequest {
    static let shared = ShortcutRequest()

    enum Action {
        case record
        case open(HubScreen)
    }

    var action: Action?
}

struct RecordIntent: AppIntent {
    static let title: LocalizedStringResource = "Enregistrer et transcrire"
    static let description = IntentDescription("Ouvre Ekout Kompran et lance tout de suite un enregistrement.")
    static let openAppWhenRun = true

    @MainActor
    func perform() async throws -> some IntentResult {
        ShortcutRequest.shared.action = .record
        return .result()
    }
}

struct OpenEkoutIntent: AppIntent {
    static let title: LocalizedStringResource = "Ouvrir Ekout Kompran"
    static let description = IntentDescription("Ouvre Ekout Kompran sans passer par le menu.")
    static let openAppWhenRun = true

    @MainActor
    func perform() async throws -> some IntentResult {
        ShortcutRequest.shared.action = .open(.ekout)
        return .result()
    }
}

struct OpenWebTradIntent: AppIntent {
    static let title: LocalizedStringResource = "Ouvrir WebTrad"
    static let description = IntentDescription("Ouvre WebTrad sans passer par le menu.")
    static let openAppWhenRun = true

    @MainActor
    func perform() async throws -> some IntentResult {
        ShortcutRequest.shared.action = .open(.webtrad)
        return .result()
    }
}

/// Offered by iOS without any setup. In the Shortcuts app, each can become an icon on the home screen.
struct MesApplisShortcuts: AppShortcutsProvider {
    static var appShortcuts: [AppShortcut] {
        AppShortcut(
            intent: RecordIntent(),
            phrases: ["Enregistre avec \(.applicationName)", "Lance un enregistrement avec \(.applicationName)"],
            shortTitle: "Enregistrer",
            systemImageName: "mic.fill")
        AppShortcut(
            intent: OpenWebTradIntent(),
            phrases: ["Ouvre WebTrad avec \(.applicationName)"],
            shortTitle: "WebTrad",
            systemImageName: "book.fill")
        AppShortcut(
            intent: OpenEkoutIntent(),
            phrases: ["Ouvre Ekout Kompran avec \(.applicationName)"],
            shortTitle: "Ekout Kompran",
            systemImageName: "waveform")
    }
}
