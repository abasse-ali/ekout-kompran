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

                SignatureCard()

                VStack(alignment: .leading, spacing: 6) {
                    Label("Revenir à ce menu", systemImage: "hand.raised.fingers.spread")
                        .font(.subheadline.weight(.semibold))
                    Text("Appui long avec **3 doigts** n'importe où sur l'écran, ou bouton ⊞ dans Ekout Kompran. Fermer puis rouvrir l'app ramène aussi ici.")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
                .padding()
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 16))

                VStack(alignment: .leading, spacing: 6) {
                    Label("Aller plus vite", systemImage: "bolt.fill")
                        .font(.subheadline.weight(.semibold))
                    Text("Dis à Siri « Enregistre avec Mes Applis », ou mets une icône **Enregistrer** ou **WebTrad** sur l'écran d'accueil avec l'app Raccourcis.")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
                .padding()
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 16))

                Text(UpdateWatch.name)
                    .font(.caption)
                    .foregroundStyle(.tertiary)
                    .frame(maxWidth: .infinity)
            }
            .padding(.horizontal, 20)
            .padding(.bottom, 30)
        }
        // Scrolled, the menu does not go under the clock.
        .safeAreaInset(edge: .top, spacing: 0) {
            Color.clear.frame(height: 0).background(Color(.systemGroupedBackground))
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

/// Until when the app opens, and what to do before that; a newer version, when there is one.
private struct SignatureCard: View {
    @Environment(UpdateWatch.self) private var updates
    @State private var canAsk = false

    private var urgency: Signature.Urgency { Signature.end.map { Signature.urgency($0) } ?? .calm }

    var body: some View {
        if Signature.end != nil || updates.available != nil {
            VStack(alignment: .leading, spacing: 10) {
                if let end = Signature.end {
                    Label {
                        Text(urgency == .calm ? "Installée jusqu'au \(Signature.day(end))" : "À renouveler avant \(Signature.day(end))")
                            .font(.subheadline.weight(.semibold))
                    } icon: {
                        Image(systemName: urgency == .calm ? "checkmark.seal.fill" : "exclamationmark.triangle.fill")
                            .foregroundStyle(urgency == .calm ? .green : urgency == .soon ? .orange : .red)
                    }
                    Text(urgency == .calm
                         ? "\(Signature.left(end).capitalizedFirst). Le PC la renouvelle tout seul quand il est allumé, Sideloadly lancé, avec l'iPhone branché ou sur le même Wi-Fi."
                         : "\(Signature.left(end).capitalizedFirst). Branche l'iPhone au PC allumé, Sideloadly lancé : elle se renouvelle toute seule. Tes enregistrements et tes chapitres sont gardés, même après cette date : ne supprime pas l'app.")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                    if canAsk {
                        Button {
                            Task {
                                if await Notifier.ask() { Signature.planReminders() }
                                canAsk = false
                            }
                        } label: {
                            Label("Me prévenir avant la fin", systemImage: "bell")
                                .font(.subheadline)
                        }
                        .buttonStyle(.bordered)
                    }
                }
                if let release = updates.available {
                    if Signature.end != nil { Divider() }
                    Label("Nouvelle version prête (\(release.number))", systemImage: "arrow.down.app.fill")
                        .font(.subheadline.weight(.semibold))
                    if !release.news.isEmpty {
                        Text(release.news)
                            .font(.footnote)
                    }
                    Text("À installer depuis le PC : télécharge MesApplis.ipa, glisse-la dans Sideloadly, puis Start avec le même identifiant Apple. Tout ce qui est dans l'app est gardé.")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                    ShareLink(item: UpdateWatch.page) {
                        Label("M'envoyer le lien", systemImage: "square.and.arrow.up")
                            .font(.subheadline)
                    }
                    .buttonStyle(.bordered)
                }
            }
            .padding()
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 16))
            .overlay {
                if urgency != .calm {
                    RoundedRectangle(cornerRadius: 16).strokeBorder(urgency == .soon ? Color.orange : .red, lineWidth: 1.5)
                }
            }
            .task { canAsk = await Notifier.canAsk() }
        }
    }
}

private extension String {
    var capitalizedFirst: String { prefix(1).uppercased() + dropFirst() }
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
