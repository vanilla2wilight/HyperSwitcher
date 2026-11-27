import SwiftUI

enum AppleMotion {
    static func layout(reduceMotion: Bool) -> Animation {
        reduceMotion
            ? .easeInOut(duration: 0.16)
            : .spring(response: 0.32, dampingFraction: 1.0)
    }

    static func physicalKey(reduceMotion: Bool) -> Animation {
        reduceMotion
            ? .easeInOut(duration: 0.12)
            : .spring(response: 0.22, dampingFraction: 0.88)
    }

    static func pointerPress(reduceMotion: Bool) -> Animation {
        reduceMotion
            ? .easeOut(duration: 0.08)
            : .easeOut(duration: 0.09)
    }
}

struct PressFeedbackButtonStyle: ButtonStyle {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    var scaleAmount: CGFloat = 0.97

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed && !reduceMotion ? scaleAmount : 1.0)
            .opacity(configuration.isPressed ? 0.84 : 1.0)
            .animation(AppleMotion.pointerPress(reduceMotion: reduceMotion), value: configuration.isPressed)
    }
}

struct PrimaryPillButtonStyle: ButtonStyle {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.isEnabled) private var isEnabled

    var tintColor: Color = .accentColor

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.subheadline.weight(.medium))
            .foregroundStyle(.white)
            .padding(.horizontal, 12)
            .padding(.vertical, 6)
            .background(
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .fill(
                        isEnabled
                            ? (configuration.isPressed ? tintColor.opacity(0.85) : tintColor)
                            : Color.secondary.opacity(0.35)
                    )
            )
            .overlay(
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .strokeBorder(Color.white.opacity(isEnabled ? 0.22 : 0.08), lineWidth: 0.75)
            )
            .scaleEffect(configuration.isPressed && !reduceMotion && isEnabled ? 0.97 : 1.0)
            .animation(AppleMotion.pointerPress(reduceMotion: reduceMotion), value: configuration.isPressed)
    }
}

struct SculptedKeycapView: View {
    let symbol: String
    var subtitle: String? = nil
    var isPressed: Bool = false
    var isSelected: Bool = false
    var isDimmed: Bool = false
    var isCompact: Bool = false

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        HStack(spacing: isCompact ? 3 : 5) {
            Text(symbol)
                .font(.system(size: isCompact ? 11.5 : 13, weight: .semibold, design: .rounded))
            if let subtitle {
                Text(subtitle)
                    .font(.system(size: isCompact ? 10.5 : 11.5, weight: .medium))
            }
        }
        .foregroundStyle(foregroundColor)
        .frame(minWidth: isCompact ? 23 : 28, minHeight: isCompact ? 22 : 28)
        .padding(.horizontal, subtitle == nil ? (isCompact ? 5 : 7) : (isCompact ? 7 : 10))
        .background(backgroundLayer)
        .overlay(topSpecularEdge)
        .overlay(bottomLipBorder)
        .shadow(
            color: isPressed
                ? Color.accentColor.opacity(0.28)
                : Color.black.opacity(colorScheme == .dark ? 0.35 : 0.10),
            radius: isPressed ? 4 : 1,
            y: isPressed ? 0.5 : 1.5
        )
        .scaleEffect(isPressed && !reduceMotion ? 0.95 : 1.0)
        .offset(y: isPressed && !reduceMotion ? 1.0 : 0)
        .animation(AppleMotion.physicalKey(reduceMotion: reduceMotion), value: isPressed)
    }

    private var foregroundColor: Color {
        if isPressed {
            return .white
        }
        if isSelected {
            return isDimmed ? .secondary : Color.accentColor
        }
        return isDimmed ? .secondary : .primary
    }

    @ViewBuilder
    private var backgroundLayer: some View {
        let shape = RoundedRectangle(cornerRadius: isCompact ? 6 : 7.5, style: .continuous)
        if isPressed {
            shape.fill(
                LinearGradient(
                    colors: [Color.accentColor.opacity(0.92), Color.accentColor],
                    startPoint: .top,
                    endPoint: .bottom
                )
            )
        } else if isSelected {
            shape.fill(
                LinearGradient(
                    colors: [
                        Color.accentColor.opacity(isDimmed ? 0.08 : 0.16),
                        Color.accentColor.opacity(isDimmed ? 0.05 : 0.11)
                    ],
                    startPoint: .top,
                    endPoint: .bottom
                )
            )
        } else {
            shape.fill(
                LinearGradient(
                    colors: colorScheme == .dark
                        ? [Color.white.opacity(0.13), Color.white.opacity(0.06)]
                        : [Color.white, Color(nsColor: .windowBackgroundColor)],
                    startPoint: .top,
                    endPoint: .bottom
                )
            )
        }
    }

    private var topSpecularEdge: some View {
        RoundedRectangle(cornerRadius: isCompact ? 6 : 7.5, style: .continuous)
            .strokeBorder(
                LinearGradient(
                    colors: [
                        Color.white.opacity(isPressed ? 0.25 : (colorScheme == .dark ? 0.22 : 0.85)),
                        Color.clear
                    ],
                    startPoint: .top,
                    endPoint: .center
                ),
                lineWidth: 0.75
            )
    }

    private var bottomLipBorder: some View {
        RoundedRectangle(cornerRadius: isCompact ? 6 : 7.5, style: .continuous)
            .strokeBorder(
                isPressed
                    ? Color.accentColor.opacity(0.9)
                    : (isSelected
                        ? Color.accentColor.opacity(isDimmed ? 0.25 : 0.55)
                        : Color.primary.opacity(colorScheme == .dark ? 0.28 : 0.16)),
                lineWidth: (isPressed || isSelected) ? 1 : 0.85
            )
    }
}

struct SculptedKeycapsRowView: View {
    let combo: KeyCombo
    var isDimmed: Bool = false
    var isPressed: Bool = false

    private var tokens: [String] {
        var result: [String] = []
        if combo.modifiers.contains(.control) { result.append("⌃") }
        if combo.modifiers.contains(.option) { result.append("⌥") }
        if combo.modifiers.contains(.shift) { result.append("⇧") }
        if combo.modifiers.contains(.command) { result.append("⌘") }
        result.append(combo.keyDisplayName)
        return result
    }

    var body: some View {
        HStack(spacing: 4) {
            ForEach(Array(tokens.enumerated()), id: \.offset) { _, token in
                SculptedKeycapView(
                    symbol: token,
                    isPressed: isPressed,
                    isDimmed: isDimmed,
                    isCompact: true
                )
            }
        }
    }
}
