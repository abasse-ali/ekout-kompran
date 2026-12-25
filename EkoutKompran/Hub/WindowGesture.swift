import SwiftUI
import UIKit

/// Puts a three-finger long press on the whole window: it works over any app,
/// web pages included, without stealing their touches.
struct WindowGestureInstaller: UIViewRepresentable {
    let action: @MainActor () -> Void

    func makeCoordinator() -> Coordinator {
        Coordinator(action: action)
    }

    func makeUIView(context: Context) -> InstallerView {
        let view = InstallerView()
        view.coordinator = context.coordinator
        view.isUserInteractionEnabled = false
        return view
    }

    func updateUIView(_ uiView: InstallerView, context: Context) {
        context.coordinator.action = action
    }

    final class InstallerView: UIView {
        weak var coordinator: Coordinator?

        override func didMoveToWindow() {
            super.didMoveToWindow()
            guard let window, let coordinator else { return }
            let name = "hub.three-finger-long-press"
            if window.gestureRecognizers?.contains(where: { $0.name == name }) == true { return }
            let recognizer = UILongPressGestureRecognizer(target: coordinator, action: #selector(Coordinator.handle(_:)))
            recognizer.name = name
            recognizer.numberOfTouchesRequired = 3
            recognizer.minimumPressDuration = 0.6
            recognizer.cancelsTouchesInView = false
            recognizer.delaysTouchesBegan = false
            recognizer.delaysTouchesEnded = false
            recognizer.delegate = coordinator
            window.addGestureRecognizer(recognizer)
            coordinator.recognizer = recognizer
        }
    }

    final class Coordinator: NSObject, UIGestureRecognizerDelegate {
        var action: @MainActor () -> Void
        weak var recognizer: UIGestureRecognizer?

        init(action: @escaping @MainActor () -> Void) {
            self.action = action
        }

        @objc func handle(_ recognizer: UILongPressGestureRecognizer) {
            guard recognizer.state == .began else { return }
            let action = self.action
            Task { @MainActor in
                UIImpactFeedbackGenerator(style: .medium).impactOccurred()
                action()
            }
        }

        func gestureRecognizer(
            _ gestureRecognizer: UIGestureRecognizer,
            shouldRecognizeSimultaneouslyWith otherGestureRecognizer: UIGestureRecognizer
        ) -> Bool {
            true
        }
    }
}
