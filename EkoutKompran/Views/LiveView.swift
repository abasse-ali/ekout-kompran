import SwiftUI
import UIKit

/// The recording under way: the sound, the words as they come, and three buttons.
struct LiveView: View {
    @Environment(RecordingController.self) private var rec
    let onFinish: (UUID?) -> Void

    var body: some View {
        Group {
            if let error = rec.errorMessage, !rec.isRecording {
                trouble(error)
            } else {
                LiveTranscript()
                    .safeAreaBar(edge: .top) { LiveHeader() }
                    .safeAreaBar(edge: .bottom) { LiveControls(onFinish: onFinish) }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color(.systemBackground).ignoresSafeArea())
        .overlay {
            if rec.isStopping {
                ProgressView("Finalisation…")
                    .padding(20)
                    .glassEffect(.regular, in: .rect(cornerRadius: Look.corner))
            }
        }
        .task {
            if !rec.isRecording {
                await rec.start()
            }
        }
    }

    private func trouble(_ message: String) -> some View {
        ContentUnavailableView {
            Label("Enregistrement impossible", systemImage: "mic.slash")
        } description: {
            Text(message)
        } actions: {
            Button("Fermer") { onFinish(nil) }
                .buttonStyle(.glassProminent)
                .controlSize(.large)
            Link("Ouvrir les Réglages de l'iPhone", destination: URL(string: UIApplication.openSettingsURLString)!)
                .padding(.top, 8)
        }
    }
}

// MARK: - Header

private struct LiveHeader: View {
    @Environment(RecordingController.self) private var rec

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 10) {
                Circle()
                    .fill(rec.isRecording && !rec.isPaused ? Color.red : Color.secondary.opacity(0.4))
                    .frame(width: 12, height: 12)
                Clock()
                Spacer(minLength: 12)
                LanguageMenu()
            }
            Waveform()
                .frame(height: 48)
            if let warning = rec.warning {
                TroubleLabel(text: warning)
            }
            if let status = rec.status {
                Text(status)
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(.horizontal, 20)
        .padding(.top, 8)
        .padding(.bottom, 12)
        .column()
        .animation(.default, value: rec.warning)
    }

    /// On its own: it moves ten times a second.
    private struct Clock: View {
        @Environment(RecordingController.self) private var rec

        var body: some View {
            Text(Fmt.clock(rec.elapsed))
                .font(.largeTitle.weight(.semibold))
                .monospacedDigit()
        }
    }
}

private struct LanguageMenu: View {
    @Environment(RecordingController.self) private var rec

    var body: some View {
        Menu {
            Picker("Langue", selection: Binding(get: { rec.localeID }, set: { id in Task { await rec.switchLanguage(to: id) } })) {
                ForEach(LiveLanguage.all) { language in
                    Text(language.label).tag(language.id)
                }
            }
        } label: {
            Label(LiveLanguage.named(rec.localeID).label, systemImage: "globe")
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(Color.primary)
                .lineLimit(1)
                .padding(.horizontal, 14)
                .frame(minHeight: 40)
                .glassEffect(.regular.interactive(), in: .capsule)
        }
        .disabled(!rec.isRecording)
        .accessibilityLabel("Langue parlée : \(LiveLanguage.named(rec.localeID).label)")
    }
}

/// The sound of the last seconds, the newest on the right: one look says that the microphone hears.
private struct Waveform: View {
    @Environment(RecordingController.self) private var rec
    @State private var levels: [Float] = []
    private static let bar: CGFloat = 3
    private static let step: CGFloat = 6

    var body: some View {
        Canvas { context, size in
            let count = Int(size.width / Self.step)
            for back in 0..<count {
                let level = back < levels.count ? CGFloat(levels[levels.count - 1 - back]) : 0
                let height = max(Self.bar, min(level, 1) * size.height)
                let x = size.width - CGFloat(back) * Self.step - Self.bar
                let bar = CGRect(x: x, y: (size.height - height) / 2, width: Self.bar, height: height)
                let strength = back < levels.count ? 1 - 0.75 * Double(back) / Double(count) : 0.15
                context.fill(Path(roundedRect: bar, cornerRadius: Self.bar / 2), with: .color(.primary.opacity(strength)))
            }
        }
        .onChange(of: rec.elapsed) {
            levels.append(rec.level)
            if levels.count > 240 { levels.removeFirst(levels.count - 240) }
        }
        .opacity(rec.isPaused ? 0.4 : 1)
        .accessibilityHidden(true)
    }
}

// MARK: - Transcript

private struct LiveTranscript: View {
    @Environment(RecordingController.self) private var rec
    @Environment(AppSettings.self) private var settings
    @State private var followLive = true
    @State private var isAtBottom = true

    var body: some View {
        ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 14) {
                    if rec.segments.isEmpty && rec.volatileText.isEmpty {
                        Text(placeholder)
                            .foregroundStyle(.tertiary)
                    }
                    ForEach(rec.segments) { segment in
                        Text(segment.text)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .textSelection(.enabled)
                    }
                    if !rec.volatileText.isEmpty {
                        Text(rec.volatileText)
                            .foregroundStyle(.secondary)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    Color.clear.frame(height: 1).id("bottom")
                }
                .font(.system(size: 22 * settings.textScale))
                .lineSpacing(3)
                .padding(20)
                .column()
            }
            .onScrollGeometryChange(for: Bool.self) { geometry in
                let end = geometry.contentSize.height + geometry.contentInsets.bottom
                return geometry.contentOffset.y + geometry.containerSize.height >= end - 80
            } action: { _, atBottom in
                isAtBottom = atBottom
                if atBottom { followLive = true }
            }
            .onScrollPhaseChange { _, phase in
                if phase == .interacting {
                    followLive = false
                } else if phase == .idle && isAtBottom {
                    followLive = true
                }
            }
            .onChange(of: rec.segments.count) {
                if followLive {
                    withAnimation(.easeOut(duration: 0.2)) { proxy.scrollTo("bottom", anchor: .bottom) }
                }
            }
            .onChange(of: rec.volatileText) {
                if followLive { proxy.scrollTo("bottom", anchor: .bottom) }
            }
            .overlay(alignment: .bottomTrailing) {
                if !followLive {
                    Button("Direct", systemImage: "arrow.down") {
                        followLive = true
                        withAnimation { proxy.scrollTo("bottom", anchor: .bottom) }
                    }
                    .font(.subheadline.weight(.semibold))
                    .buttonStyle(.glassProminent)
                    .padding(20)
                }
            }
        }
    }

    private var placeholder: String {
        if rec.isStarting { return "Démarrage du micro…" }
        guard rec.liveUnavailable else { return "Parle, le texte apparaît ici…" }
        return settings.autoPrecise
            ? "Le son est enregistré. Le texte arrivera à la fin."
            : "Le son est enregistré. Le texte viendra avec la transcription précise."
    }
}

// MARK: - Controls

private struct LiveControls: View {
    @Environment(RecordingController.self) private var rec
    @Environment(AppSettings.self) private var settings
    let onFinish: (UUID?) -> Void

    @State private var confirmStop = false
    @State private var marked = false

    var body: some View {
        HStack(spacing: 0) {
            control(rec.isPaused ? "Reprendre" : "Pause", icon: rec.isPaused ? "play.fill" : "pause.fill") {
                rec.togglePause()
            }
            control("Arrêter", icon: "stop.fill") {
                confirmStop = true
            }
            .foregroundStyle(.red)
            .accessibilityLabel("Arrêter l'enregistrement")
            // On the button itself: the question comes out of it.
            .confirmationDialog("Arrêter l'enregistrement ?", isPresented: $confirmStop, titleVisibility: .visible) {
                Button("Arrêter et enregistrer", role: .destructive) {
                    Task { onFinish(await rec.stop()) }
                }
                Button("Continuer", role: .cancel) {}
            } message: {
                Text(settings.autoPrecise
                     ? "La transcription précise démarrera toute seule."
                     : "Tu pourras lancer la transcription précise depuis l'enregistrement.")
            }
            control(marked ? "Marqué" : "Repère", icon: marked ? "flag.fill" : "flag") {
                rec.addMarker()
                marked = true
                Task {
                    try? await Task.sleep(for: .seconds(1))
                    marked = false
                }
            }
            .foregroundStyle(marked ? AnyShapeStyle(.tint) : AnyShapeStyle(.primary))
            .sensoryFeedback(.success, trigger: rec.markers.count)
        }
        .padding(8)
        .glassEffect(.regular, in: .capsule)
        .frame(maxWidth: 440)
        .padding(.horizontal, 20)
        .padding(.bottom, 8)
        .disabled(!rec.isRecording || rec.isStopping)
    }

    private func control(_ title: LocalizedStringKey, icon: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            VStack(spacing: 5) {
                Image(systemName: icon)
                    .font(.title2.weight(.semibold))
                    .frame(height: 30)
                Text(title)
                    .font(.caption.weight(.semibold))
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
            }
            .frame(maxWidth: .infinity, minHeight: 58)
        }
        .buttonStyle(PressStyle())
    }
}
