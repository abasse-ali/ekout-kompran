import SwiftUI
import UIKit

/// The menu shown at each launch: which app to start.
struct LauncherView: View {
    @Environment(Hub.self) private var hub
    @Environment(RecordingController.self) private var recorder
    @Environment(PreciseEngine.self) private var precise

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                Text("Mes applis")
                    .font(.largeTitle.bold())
                    .padding(.top, 24)

                AppCard(
                    image: "IconEkout",
                    title: "Ekout Kompran",
                    subtitle: "Transcription en direct, résumé et rédaction IA",
                    status: ekoutStatus,
                    statusColor: recorder.isRecording ? .red : .blue
                ) {
                    hub.open(.ekout)
                }

                AppCard(
                    image: "IconWebTrad",
                    title: "WebTrad",
                    subtitle: "Traduction de webtoons, manhwa et mangas",
                    status: recorder.isRecording ? "Indisponible pendant un enregistrement" : nil,
                    statusColor: .secondary
                ) {
                    hub.open(.webtrad)
                }
                .opacity(recorder.isRecording ? 0.55 : 1)

                VStack(alignment: .leading, spacing: 6) {
                    Label("Revenir à ce menu", systemImage: "hand.raised.fingers.spread")
                        .font(.subheadline.weight(.semibold))
                    Text("Appui long avec **3 doigts** n'importe où sur l'écran, ou bouton ⊞ dans Ekout Kompran. Fermer puis rouvrir l'app ramène aussi ici.")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
                .padding()
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(Color(.secondarySystemBackground), in: RoundedRectangle(cornerRadius: 16))
            }
            .padding(.horizontal, 20)
            .padding(.bottom, 30)
        }
        .background(Color(.systemGroupedBackground).ignoresSafeArea())
    }

    private var ekoutStatus: String? {
        if recorder.isRecording {
            return "● Enregistrement en cours — \(Fmt.clock(recorder.elapsed))"
        }
        if let job = precise.current {
            return "Transcription précise… \(Int(job.progress * 100)) %"
        }
        return nil
    }
}

private struct AppCard: View {
    let image: String
    let title: String
    let subtitle: String
    let status: String?
    let statusColor: Color
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 16) {
                Image(image)
                    .resizable()
                    .scaledToFill()
                    .frame(width: 76, height: 76)
                    .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
                    .shadow(color: .black.opacity(0.2), radius: 4, y: 2)
                VStack(alignment: .leading, spacing: 4) {
                    Text(title)
                        .font(.title3.weight(.semibold))
                        .foregroundStyle(.primary)
                    Text(subtitle)
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.leading)
                    if let status {
                        Text(status)
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(statusColor)
                    }
                }
                Spacer(minLength: 0)
                Image(systemName: "chevron.right")
                    .foregroundStyle(.tertiary)
            }
            .padding(16)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 20, style: .continuous))
            .contentShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
        }
        .buttonStyle(.plain)
    }
}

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
