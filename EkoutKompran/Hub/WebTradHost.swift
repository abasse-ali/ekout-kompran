import AVFoundation
import Capacitor
import SwiftUI
import UIKit
import WebKit

/// The WebTrad iPhone app (Capacitor: its web code in `public/`, its native plugins linked in),
/// hosted inside this app. Created when opened, fully unloaded when left.
@MainActor
final class WebTradContainer {
    static let shared = WebTradContainer()

    private(set) var controller: CAPBridgeViewController?

    /// The web code and Capacitor configuration were packed into the app at build time.
    var isBundled: Bool {
        Bundle.main.url(forResource: "index", withExtension: "html", subdirectory: "public") != nil
            && Bundle.main.url(forResource: "capacitor.config", withExtension: "json") != nil
    }

    var isPresentingSomething: Bool {
        controller?.presentedViewController != nil
    }

    func makeController() -> CAPBridgeViewController {
        if let controller { return controller }
        let created = CAPBridgeViewController()
        controller = created
        return created
    }

    /// Stops WebTrad cleanly: its "keep alive" silent audio and volume-button watch would
    /// otherwise keep taking the iPhone's audio session (and cut an Ekout recording).
    func close() async {
        guard let controller else { return }
        // Its in-app browser would stay on screen, over the menu.
        if controller.presentedViewController != nil { controller.dismiss(animated: false) }
        if let webView = controller.webView {
            await withCheckedContinuation { (continuation: CheckedContinuation<Void, Never>) in
                webView.evaluateJavaScript(WebTradContainer.stopScript) { _, _ in
                    continuation.resume()
                }
            }
            try? await Task.sleep(for: .milliseconds(400))
            webView.stopLoading()
            webView.configuration.userContentController.removeAllScriptMessageHandlers()
            webView.loadHTMLString("", baseURL: nil)
        }
        try? AVAudioSession.sharedInstance().setActive(false, options: [.notifyOthersOnDeactivation])
        self.controller = nil
    }

    static let background = UIColor(red: 15 / 255, green: 14 / 255, blue: 20 / 255, alpha: 1)

    private static let stopScript = """
    (function () {
      try {
        var C = window.Capacitor;
        if (C && typeof C.nativePromise === 'function') {
          C.nativePromise('WebTradBrowser', 'keepAlive', { on: false }).catch(function () {});
          C.nativePromise('WebTradBrowser', 'volumeButtons', { on: false }).catch(function () {});
        } else if (C && C.Plugins && C.Plugins.WebTradBrowser) {
          C.Plugins.WebTradBrowser.keepAlive({ on: false });
          C.Plugins.WebTradBrowser.volumeButtons({ on: false });
        }
      } catch (e) {}
      return true;
    })();
    """
}

struct WebTradScreen: View {
    var body: some View {
        WebTradRepresentable()
            .ignoresSafeArea()
            .background(Color(uiColor: WebTradContainer.background).ignoresSafeArea())
    }
}

private struct WebTradRepresentable: UIViewControllerRepresentable {
    func makeUIViewController(context: Context) -> CAPBridgeViewController {
        WebTradContainer.shared.makeController()
    }

    func updateUIViewController(_ controller: CAPBridgeViewController, context: Context) {}
}
