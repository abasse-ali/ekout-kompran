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
        let created = WebTradController()
        controller = created
        return created
    }

    /// Until its first screen is drawn; never more than a few seconds, whatever its page does.
    func waitUntilDrawn() async {
        let start = Date()
        while !Task.isCancelled, Date().timeIntervalSince(start) < 8 {
            if let webView = controller?.webView {
                let count = try? await webView.evaluateJavaScript("(document.getElementById('root') || {}).childElementCount || 0")
                if let count = count as? Int, count > 0 { break }
            }
            try? await Task.sleep(for: .milliseconds(80))
        }
        // Its styles are applied, its first image shown.
        try? await Task.sleep(for: .milliseconds(120))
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

/// Around the page and before it: the background WebTrad itself has, light or dark.
private final class WebTradController: CAPBridgeViewController {
    override func capacitorDidLoad() {
        super.capacitorDidLoad()
        webView?.backgroundColor = .systemGroupedBackground
        webView?.scrollView.backgroundColor = .systemGroupedBackground
    }
}

struct WebTradScreen: View {
    @State private var isDrawn = false

    var body: some View {
        WebTradRepresentable()
            .ignoresSafeArea()
            .overlay {
                if !isDrawn {
                    ZStack {
                        Look.ground.ignoresSafeArea()
                        HomeIcon(name: "IconWebTrad", size: 104)
                    }
                    .transition(.opacity)
                }
            }
            .task {
                await WebTradContainer.shared.waitUntilDrawn()
                withAnimation(.easeOut(duration: 0.25)) { isDrawn = true }
            }
    }
}

private struct WebTradRepresentable: UIViewControllerRepresentable {
    func makeUIViewController(context: Context) -> CAPBridgeViewController {
        WebTradContainer.shared.makeController()
    }

    func updateUIViewController(_ controller: CAPBridgeViewController, context: Context) {}
}
