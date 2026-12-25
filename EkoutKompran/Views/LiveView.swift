import SwiftUI

/// Full-screen live transcript while recording.
struct LiveView: View {
    @Environment(RecordingController.self) private var rec
    @Environment(AppSettings.self) private var settings
    let onFinish: (UUID?) -> Void

    @State private var confirmStop = false
    @State private var followLive = true
    @State private var isAtBottom = true
    @State private var markerFlash = false

    var body: some View {
        VStack(spacing: 0) {
            header
            Divider()
            if let error = rec.errorMessage, !rec.isRecording {
                errorView(error)
            } else {
                transcript
            }
            Divider()
            controls
        }
        .background(Color(.systemBackground))
        .task {
            if !rec.isRecording {
                await rec.start()
            }
        }
        .confirmationDialog("Arrêter l'enregistrement ?", isPresented: $confirmStop, titleVisibility: .visible) {
            Button("Arrêter et enregistrer", role: .destructive) {
                Task {
                    let id = await rec.stop()
                    onFinish(id)
                }
            }
            Button("Continuer l'enregistrement", role: .cancel) {}
        } message: {
            Text(settings.autoPrecise
                 ? "La transcription précise démarrera automatiquement."
                 : "Tu pourras lancer la transcription précise depuis l'enregistrement.")
        }
    }

    // MARK: Header

    private var header: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 12) {
                Circle()
                    .fill(rec.isPaused ? Color.orange : Color.red)
                    .frame(width: 12, height: 12)
                    .opacity(rec.isRecording ? 1 : 0.3)
                Text(Fmt.clock(rec.elapsed))
                    .font(.title2.weight(.bold).monospacedDigit())
                LevelMeter(level: rec.level)
                    .frame(width: 70, height: 14)
                Spacer()
                Menu {
                    ForEach(LiveLanguage.all) { language in
                        Button {
                            Task { await rec.switchLanguage(to: language.id) }
                        } label: {
                            if language.id == rec.localeID {
                                Label(language.label, systemImage: "checkmark")
                            } else {
                                Text(language.label)
                            }
                        }
                    }
                } label: {
                    Label(LiveLanguage.named(rec.localeID).short, systemImage: "globe")
                        .font(.headline)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 6)
                        .background(.thinMaterial, in: Capsule())
                }
                .disabled(!rec.isRecording)
            }
            if let warning = rec.warning {
                Label(warning, systemImage: "exclamationmark.triangle.fill")
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(.orange)
                    .fixedSize(horizontal: false, vertical: true)
            }
            if let status = rec.status {
                Text(status)
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(.horizontal)
        .padding(.vertical, 10)
    }

    // MARK: Transcript

    private var transcript: some View {
        ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 12) {
                    if rec.segments.isEmpty && rec.volatileText.isEmpty {
                        Text(placeholder)
                            .font(.system(size: 20 * settings.textScale))
                            .foregroundStyle(.tertiary)
                            .padding(.top, 40)
                    }
                    ForEach(rec.segments) { segment in
                        Text(segment.text)
                            .font(.system(size: 22 * settings.textScale))
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .textSelection(.enabled)
                    }
                    if !rec.volatileText.isEmpty {
                        Text(rec.volatileText)
                            .font(.system(size: 22 * settings.textScale))
                            .foregroundStyle(.secondary)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    Color.clear.frame(height: 1).id("bottom")
                }
                .padding()
            }
            .onScrollGeometryChange(for: Bool.self) { geometry in
                geometry.contentOffset.y + geometry.containerSize.height >= geometry.contentSize.height - 80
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
                    Button {
                        followLive = true
                        withAnimation { proxy.scrollTo("bottom", anchor: .bottom) }
                    } label: {
                        Label("Direct", systemImage: "arrow.down")
                            .font(.subheadline.weight(.semibold))
                    }
                    .buttonStyle(.borderedProminent)
                    .padding()
                }
            }
        }
    }

    private var placeholder: String {
        if rec.isStarting { return "Démarrage du micro…" }
        guard rec.liveUnavailable else { return "Parle, la transcription apparaît ici…" }
        return settings.autoPrecise
            ? "Le son est enregistré. Le texte arrivera à la fin."
            : "Le son est enregistré. Le texte viendra avec la transcription précise."
    }

    private func errorView(_ message: String) -> some View {
        VStack(spacing: 16) {
            Spacer()
            Image(systemName: "mic.slash")
                .font(.system(size: 44))
                .foregroundStyle(.secondary)
            Text(message)
                .multilineTextAlignment(.center)
            Button("Fermer") { onFinish(nil) }
                .buttonStyle(.borderedProminent)
            Spacer()
        }
        .padding()
        .frame(maxWidth: .infinity)
    }

    // MARK: Controls

    private var controls: some View {
        HStack(alignment: .top, spacing: 0) {
            RoundControl(
                systemImage: rec.isPaused ? "play.fill" : "pause.fill",
                label: rec.isPaused ? "Reprendre" : "Pause",
                tint: rec.isPaused ? .orange : .primary
            ) {
                rec.togglePause()
            }
            .frame(maxWidth: .infinity)

            StopControl {
                confirmStop = true
            }
            .frame(maxWidth: .infinity)

            RoundControl(
                systemImage: markerFlash ? "star.fill" : "star",
                label: markerFlash ? "Marqué" : "Repère",
                tint: markerFlash ? .yellow : .primary
            ) {
                rec.addMarker()
                markerFlash = true
                Task {
                    try? await Task.sleep(for: .seconds(1))
                    markerFlash = false
                }
            }
            .frame(maxWidth: .infinity)
            .sensoryFeedback(.success, trigger: rec.markers.count)
        }
        .disabled(!rec.isRecording || rec.isStopping)
        .opacity(rec.isRecording ? 1 : 0.5)
        .padding(.top, 16)
        .padding(.bottom, 8)
        .overlay {
            if rec.isStopping {
                ProgressView("Finalisation…")
                    .padding()
                    .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 12))
            }
        }
    }
}

/// Round button with its label underneath (pause, marker).
private struct RoundControl: View {
    let systemImage: String
    let label: String
    let tint: Color
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            VStack(spacing: 8) {
                Image(systemName: systemImage)
                    .font(.system(size: 24, weight: .semibold))
                    .foregroundStyle(tint)
                    .frame(width: 64, height: 64)
                    .background(Color(.tertiarySystemFill), in: Circle())
                Text(label)
                    .font(.footnote.weight(.medium))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .fixedSize()
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(PressScale())
        .accessibilityLabel(label)
    }
}

/// The stop button, like the system recorder: a red square in a ring.
private struct StopControl: View {
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            VStack(spacing: 8) {
                ZStack {
                    Circle()
                        .strokeBorder(Color.primary.opacity(0.85), lineWidth: 4)
                        .frame(width: 80, height: 80)
                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                        .fill(Color.red)
                        .frame(width: 32, height: 32)
                }
                Text("Arrêter")
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(.red)
                    .lineLimit(1)
                    .fixedSize()
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(PressScale())
        .accessibilityLabel("Arrêter l'enregistrement")
    }
}

private struct PressScale: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? 0.92 : 1)
            .opacity(configuration.isPressed ? 0.8 : 1)
            .animation(.easeOut(duration: 0.12), value: configuration.isPressed)
    }
}

struct LevelMeter: View {
    let level: Float

    var body: some View {
        GeometryReader { geometry in
            HStack(spacing: 2) {
                ForEach(0..<10, id: \.self) { index in
                    RoundedRectangle(cornerRadius: 1.5)
                        .fill(Float(index) / 10 < level ? color(index) : Color.secondary.opacity(0.2))
                        .frame(width: (geometry.size.width - 18) / 10)
                }
            }
        }
        .animation(.linear(duration: 0.1), value: level)
        .accessibilityHidden(true)
    }

    private func color(_ index: Int) -> Color {
        index < 6 ? .green : (index < 8 ? .yellow : .red)
    }
}
