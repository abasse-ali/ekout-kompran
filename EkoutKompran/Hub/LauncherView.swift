import SwiftUI

/// The menu shown at each launch: the two apps, a way straight to a recording, and what to know about
/// the installation.
struct LauncherView: View {
    @Environment(Hub.self) private var hub
    @Environment(RecordingController.self) private var recorder
    @Environment(SessionStore.self) private var store
    @Environment(AudioImporter.self) private var importer
    @Environment(UpdateWatch.self) private var updates
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.dynamicTypeSize) private var typeSize

    /// Asked again each time the app comes back on screen: both change outside of it.
    @State private var hasAltStore = false
    @State private var canAsk = false

    private enum Page: Hashable { case renewal, help }

    var body: some View {
        let renewal = Renewal.current
        NavigationStack {
            List {
                apps
                if let release = updates.available {
                    NewVersion(release: release, hasAltStore: hasAltStore)
                }
                if let renewal, renewal.urgency != .calm {
                    renewalSoon(renewal)
                }
                shortcuts
                Section {
                    if let renewal, renewal.urgency == .calm {
                        NavigationLink(value: Page.renewal) {
                            MenuRow(icon: "checkmark.seal", title: renewal.title, detail: renewal.left)
                        }
                    }
                    NavigationLink(value: Page.help) {
                        MenuRow(icon: "questionmark.circle", title: "Aide")
                    }
                } footer: {
                    Text(UpdateWatch.name)
                        .frame(maxWidth: .infinity)
                        .padding(.top, 8)
                }
            }
            .listSectionSpacing(20)
            .navigationTitle("Mes Applis")
            .navigationDestination(for: Page.self) { page in
                switch page {
                case .renewal: RenewalPage()
                case .help: HelpPage()
                }
            }
        }
        .task(id: scenePhase) {
            guard scenePhase == .active else { return }
            hasAltStore = AltStore.isInstalled
            canAsk = await Notifier.canAsk()
        }
    }

    // MARK: The two apps

    private var apps: some View {
        let layout = typeSize.isAccessibilitySize ? AnyLayout(VStackLayout(spacing: 12)) : AnyLayout(HStackLayout(spacing: 12))
        return Section {
            layout {
                AppTile(icon: "IconEkout", name: "Ekout Kompran") {
                    hub.open(.ekout)
                } detail: {
                    EkoutStatus()
                }
                AppTile(icon: "IconWebTrad", name: "WebTrad") {
                    hub.open(.webtrad)
                } detail: {
                    Text(recorder.isRecording ? "Après l'enregistrement" : "Manhwa et mangas en français")
                }
                // Both would fight for the sound of the iPhone.
                .opacity(recorder.isRecording ? 0.5 : 1)
            }
            .listRowInsets(EdgeInsets())
            .listRowBackground(Color.clear)
        }
    }

    // MARK: Straight to a recording

    private var recent: [RecordingSession] {
        let importing = Set(importer.jobs.map(\.sessionID))
        return Array(store.sessions.filter { $0.state != .recording && !importing.contains($0.id) }.prefix(3))
    }

    private var shortcuts: some View {
        Section("Accès rapide") {
            Button {
                hub.record()
            } label: {
                Label(recorder.isRecording ? "Revenir à l'enregistrement" : "Nouvel enregistrement", systemImage: "mic")
            }
            ForEach(recent) { session in
                Button {
                    hub.open(session: session.id)
                } label: {
                    MenuRow(
                        icon: "waveform", title: session.title,
                        detail: "\(Fmt.moment.string(from: session.createdAt)) · \(Fmt.duration(session.duration))")
                }
            }
        }
    }

    // MARK: Installation

    private func renewalSoon(_ renewal: Renewal) -> some View {
        Section {
            VStack(alignment: .leading, spacing: 6) {
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    Image(systemName: "exclamationmark.triangle.fill")
                        .foregroundStyle(renewal.urgency == .now ? AnyShapeStyle(.red) : AnyShapeStyle(.tint))
                    Text(renewal.title)
                }
                .font(.headline)
                Text(renewal.advice)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }
            .padding(.vertical, 4)
            RenewalActions(hasAltStore: hasAltStore, canAsk: $canAsk)
        }
    }
}

/// An app of the menu.
private struct AppTile<Detail: View>: View {
    let icon: String
    let name: String
    let action: () -> Void
    @ViewBuilder let detail: Detail

    var body: some View {
        Button(action: action) {
            VStack(alignment: .leading, spacing: 4) {
                HomeIcon(name: icon, size: 64)
                    .padding(.bottom, 14)
                Text(name)
                    .font(.headline)
                    .foregroundStyle(Color.primary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
                detail
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.leading)
                    .lineLimit(2, reservesSpace: true)
            }
            .card()
        }
        .buttonStyle(PressStyle())
    }
}

/// What Ekout Kompran is doing meanwhile. On its own: the clock of a recording moves ten times a second.
private struct EkoutStatus: View {
    @Environment(RecordingController.self) private var recorder
    @Environment(PreciseEngine.self) private var precise

    var body: some View {
        if recorder.isRecording {
            Text("\(Image(systemName: "circle.fill")) \(Fmt.clock(recorder.elapsed))\n\(recorder.isPaused ? "En pause" : "Enregistrement")")
                .monospacedDigit()
                .foregroundStyle(.red)
        } else if let job = precise.current {
            Text("Transcription\n\(Int(job.progress * 100)) %")
                .monospacedDigit()
        } else {
            Text("Enregistrer, transcrire, résumer")
        }
    }
}

/// A line of the menu: a blue icon, a title, a detail under it.
struct MenuRow: View {
    let icon: String
    let title: String
    var detail: String?

    var body: some View {
        Label {
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .foregroundStyle(Color.primary)
                    .lineLimit(2)
                if let detail {
                    Text(detail)
                        .font(.footnote)
                        .foregroundStyle(Color.secondary)
                }
            }
        } icon: {
            Image(systemName: icon)
                .foregroundStyle(.tint)
        }
    }
}

/// A newer version of the app, and how to get it.
private struct NewVersion: View {
    let release: UpdateWatch.Release
    let hasAltStore: Bool

    var body: some View {
        Section {
            VStack(alignment: .leading, spacing: 4) {
                Text("Nouvelle version prête")
                    .font(.headline)
                if !release.news.isEmpty {
                    Text(release.news)
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }
            }
            .padding(.vertical, 4)
            if hasAltStore {
                Link(destination: AltStore.page) {
                    Label("Installer avec AltStore", systemImage: "arrow.down.circle")
                }
            } else {
                ShareLink(item: UpdateWatch.page) {
                    Label("M'envoyer le lien", systemImage: "square.and.arrow.up")
                }
            }
        } footer: {
            Text(hasAltStore
                 ? "Sans PC : touche UPDATE dans AltStore, avec le Wi-Fi et LocalDevVPN. Tout ce qui est dans l'app est gardé."
                 : "Depuis le PC : télécharge MesApplis.ipa, glisse-la dans Sideloadly, puis Start avec le même identifiant Apple. Tout ce qui est dans l'app est gardé.")
        }
    }
}

/// What can be done about the end of the installation.
private struct RenewalActions: View {
    let hasAltStore: Bool
    @Binding var canAsk: Bool

    var body: some View {
        if hasAltStore {
            Link(destination: AltStore.page) {
                Label("Ouvrir AltStore", systemImage: "arrow.up.forward.app")
            }
        } else if !Signature.byAltStore {
            Link(destination: AltStore.guide) {
                Label("Se passer du PC avec AltStore", systemImage: "wifi")
            }
        }
        if canAsk {
            Button {
                Task {
                    if await Notifier.ask() { Signature.planReminders() }
                    canAsk = false
                }
            } label: {
                Label("Me prévenir avant la fin", systemImage: "bell")
            }
        }
    }
}

private struct RenewalPage: View {
    @Environment(\.scenePhase) private var scenePhase
    // Its own, not the menu's: a page opened from the menu kept the menu's first values, and offered
    // to do without the PC to those who already have AltStore.
    @State private var hasAltStore = AltStore.isInstalled
    @State private var canAsk = false

    var body: some View {
        List {
            if let renewal = Renewal.current {
                Section {
                    if let exactly = renewal.exactly, let left = renewal.left {
                        LabeledContent(Signature.byAltStore ? "Au moins jusqu'au" : "Jusqu'au", value: exactly)
                        LabeledContent("Il reste", value: left.replacingOccurrences(of: "Encore ", with: ""))
                    } else {
                        Text(renewal.title)
                    }
                } footer: {
                    Text(renewal.advice)
                }
            }
            Section {
                RenewalActions(hasAltStore: hasAltStore, canAsk: $canAsk)
            } footer: {
                Text("Avec un identifiant Apple gratuit, l'iPhone n'ouvre une app que 7 jours. La renouveler garde tout ce qu'elle contient.")
            }
        }
        .navigationTitle("Installation")
        .navigationBarTitleDisplayMode(.inline)
        .task(id: scenePhase) {
            guard scenePhase == .active else { return }
            hasAltStore = AltStore.isInstalled
            canAsk = await Notifier.canAsk()
        }
    }
}

private struct HelpPage: View {
    var body: some View {
        List {
            Section("Revenir au menu") {
                MenuRow(
                    icon: "hand.raised.fingers.spread", title: "Appui long avec 3 doigts",
                    detail: "N'importe où sur l'écran, même dans WebTrad.")
                MenuRow(
                    icon: "square.grid.2x2", title: "Bouton en haut à gauche",
                    detail: "Dans Ekout Kompran.")
            }
            Section("Aller plus vite") {
                MenuRow(
                    icon: "mic", title: "« Enregistre avec Mes Applis »",
                    detail: "À dire à Siri : l'enregistrement démarre tout de suite.")
                MenuRow(
                    icon: "plus.app", title: "Icônes sur l'écran d'accueil",
                    detail: "Dans l'app Raccourcis, cherche Mes Applis : Enregistrer, WebTrad et Ekout Kompran peuvent chacun avoir leur icône.")
                Link(destination: URL(string: "shortcuts://")!) {
                    Label("Ouvrir Raccourcis", systemImage: "arrow.up.forward.app")
                }
            }
            Section("Mises à jour") {
                MenuRow(
                    icon: "arrow.triangle.2.circlepath", title: "WebTrad se met à jour tout seul",
                    detail: "Rien à installer.")
                MenuRow(
                    icon: "arrow.down.circle", title: "Ekout Kompran et ce menu",
                    detail: "Le menu te le dit quand une nouvelle version est prête.")
                Link(destination: AltStore.guide) {
                    Label("Guide d'installation sans PC", systemImage: "book")
                }
            }
        }
        .navigationTitle("Aide")
        .navigationBarTitleDisplayMode(.inline)
    }
}
