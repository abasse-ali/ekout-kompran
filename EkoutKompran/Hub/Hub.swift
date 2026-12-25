import Foundation
import Observation

enum HubScreen: Equatable {
    case launcher
    case ekout
    case webtrad
}

/// One app installed on the iPhone, several apps inside: the menu shown at each launch
/// decides which one really starts. Only one runs at a time (except an Ekout recording,
/// which keeps going in the background).
@MainActor
@Observable
final class Hub {
    var screen: HubScreen = .launcher
    var confirmLeaveWebTrad = false
    var notice: String?
    var noticeTitle = "Pas maintenant"
    /// A shortcut asked for a recording: Ekout Kompran starts it as it opens.
    var wantsRecording = false
    /// A recording chosen in the menu: Ekout Kompran opens on it.
    var wantsSession: UUID?
    private(set) var isClosingWebTrad = false

    private let recorder: RecordingController

    init(recorder: RecordingController) {
        self.recorder = recorder
    }

    func open(_ target: HubScreen) {
        switch target {
        case .launcher:
            requestLauncher()
        case .ekout:
            screen = .ekout
        case .webtrad:
            guard !recorder.isRecording else {
                noticeTitle = "Pas maintenant"
                notice = "Un enregistrement est en cours dans Ekout Kompran. Arrête-le avant d'ouvrir WebTrad : les deux se disputeraient le son de l'iPhone."
                return
            }
            guard WebTradContainer.shared.isBundled else {
                noticeTitle = "Pas maintenant"
                notice = "WebTrad n'est pas inclus dans cette version de l'app."
                return
            }
            screen = .webtrad
        }
    }

    /// Starts a recording, or shows the one under way.
    func record() {
        wantsRecording = true
        screen = .ekout
    }

    func open(session id: UUID) {
        wantsSession = id
        screen = .ekout
    }

    /// Back to the menu (three-finger long press, or the button in Ekout).
    func requestLauncher() {
        switch screen {
        case .launcher:
            return
        case .ekout:
            screen = .launcher
        case .webtrad:
            // WebTrad is showing its own window (in-app browser…): it must be closed first.
            guard !WebTradContainer.shared.isPresentingSomething, !isClosingWebTrad else { return }
            confirmLeaveWebTrad = true
        }
    }

    /// What a shortcut asked for: no menu in between, and no question (WebTrad keeps its chapters).
    func perform(_ action: ShortcutRequest.Action) async {
        switch action {
        case .record:
            if screen == .webtrad { await leaveWebTrad() }
            record()
        case .open(let target):
            guard target != screen else { return }
            if screen == .webtrad { await leaveWebTrad() }
            open(target)
        }
    }

    func inform(_ title: String, _ message: String) {
        noticeTitle = title
        notice = message
    }

    func leaveWebTrad() async {
        guard !isClosingWebTrad else { return }
        isClosingWebTrad = true
        await WebTradContainer.shared.close()
        screen = .launcher
        isClosingWebTrad = false
    }
}
