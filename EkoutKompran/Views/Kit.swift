import SwiftUI

/// The look shared by the menu and Ekout Kompran, the same as WebTrad's: the iPhone's own backgrounds,
/// plain cards, and one colour, its blue. Red is kept for recording, failures and deletion.
enum Look {
    static let corner: CGFloat = 24
    static let ground = Color(.systemGroupedBackground)
    static let surface = Color(.secondarySystemGroupedBackground)
    static let fill = Color(.tertiarySystemFill)
    /// Past this width, lines of text are hard to follow.
    static let column: CGFloat = 720
}

extension View {
    /// Puts the content on a plain card, as wide as the page.
    func card(padding: CGFloat = 16) -> some View {
        self.padding(padding)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Look.surface, in: .rect(cornerRadius: Look.corner))
    }

    /// The content of a page, in the middle of a wide screen.
    func column() -> some View {
        frame(maxWidth: Look.column).frame(maxWidth: .infinity)
    }
}

/// The icon of an app, cut like on the home screen.
struct HomeIcon: View {
    let name: String
    let size: CGFloat

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: size * 0.225, style: .continuous)
        Image(name)
            .resizable()
            .scaledToFill()
            .frame(width: size, height: size)
            .clipShape(shape)
            .overlay(shape.strokeBorder(.primary.opacity(0.1), lineWidth: 0.5))
            .accessibilityHidden(true)
    }
}

/// Whole cards that can be touched: they sink a little under the finger.
struct PressStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        Pressed(configuration: configuration)
    }

    private struct Pressed: View {
        let configuration: ButtonStyleConfiguration
        @Environment(\.isEnabled) private var isEnabled

        var body: some View {
            configuration.label
                .contentShape(.rect)
                .scaleEffect(configuration.isPressed ? 0.96 : 1)
                .opacity(isEnabled ? 1 : 0.4)
                .animation(.snappy(duration: 0.2), value: configuration.isPressed)
        }
    }
}

/// A few words in a pill.
struct ChipStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        Chip(configuration: configuration)
    }

    private struct Chip: View {
        let configuration: ButtonStyleConfiguration
        @Environment(\.isEnabled) private var isEnabled

        var body: some View {
            configuration.label
                .labelStyle(ChipLabel())
                .font(.subheadline.weight(.medium))
                .lineLimit(1)
                .padding(.horizontal, 14)
                .frame(minHeight: 38)
                .background(Look.surface, in: .capsule)
                .opacity(!isEnabled ? 0.4 : configuration.isPressed ? 0.6 : 1)
        }
    }

    /// The icon in blue, the words in the colour of the text.
    private struct ChipLabel: LabelStyle {
        func makeBody(configuration: Configuration) -> some View {
            HStack(spacing: 6) {
                configuration.icon.foregroundStyle(.tint)
                configuration.title.foregroundStyle(Color.primary)
            }
        }
    }
}

/// Who speaks: an initial on a grey disc.
struct SpeakerDisc: View {
    let name: String
    static let size: CGFloat = 30

    var body: some View {
        Text(RecordingSession.initial(of: name))
            .font(.footnote.weight(.semibold))
            .foregroundStyle(.secondary)
            .frame(width: Self.size, height: Self.size)
            .background(Look.fill, in: .circle)
            .accessibilityHidden(true)
    }
}

/// Something went wrong: the only red text of a page.
struct TroubleLabel: View {
    let text: String

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Image(systemName: "exclamationmark.triangle.fill")
                .foregroundStyle(.red)
            Text(text)
                .fixedSize(horizontal: false, vertical: true)
        }
        .font(.subheadline)
        .accessibilityElement(children: .combine)
    }
}

/// A job under way, and how far it is.
struct ProgressLine: View {
    let title: String
    let value: Double

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("\(title) \(Int(value * 100)) %")
                .font(.subheadline)
                .monospacedDigit()
                .foregroundStyle(.secondary)
            ProgressView(value: min(max(value, 0), 1))
        }
    }
}
