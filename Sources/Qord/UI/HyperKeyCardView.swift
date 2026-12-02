import SwiftUI

struct HyperKeyCardView: View {
    @EnvironmentObject private var appState: AppState
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var hyperEnabledBinding: Binding<Bool> {
        Binding(
            get: { appState.hyperKeyEnabled },
            set: { appState.setHyperKeyEnabled($0) }
        )
    }

    private var isHyperActiveNow: Bool {
        appState.hyperKeyEnabled && appState.isHyperPressed
    }

    private let selectableModifiers: [(modifier: KeyModifiers, symbol: String, title: String)] = [
        (.shift, "⇧", "Shift"),
        (.control, "⌃", "Ctrl"),
        (.option, "⌥", "Opt"),
        (.command, "⌘", "Cmd")
    ]

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .center, spacing: 12) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Caps Lock → Hyper 键")
                        .font(.headline)
                    Text("按住 Caps Lock 等于同时按下 \(appState.hyperModifiers.leftKeyDescriptions)")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }

                Spacer()

                Toggle("", isOn: hyperEnabledBinding)
                    .toggleStyle(.switch)
                    .labelsHidden()
                    .fixedSize()
                    .frame(width: 54, height: 24, alignment: .center)
            }

            HStack(spacing: 6) {
                SculptedKeycapView(
                    symbol: "⇪",
                    subtitle: "Caps",
                    isPressed: isHyperActiveNow,
                    isDimmed: !appState.hyperKeyEnabled,
                    isCompact: true
                )

                Image(systemName: "arrow.right")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(isHyperActiveNow ? Color.accentColor : Color.secondary)

                ForEach(selectableModifiers, id: \.symbol) { item in
                    let isModSelected = appState.hyperModifiers.contains(item.modifier)
                    Button {
                        appState.toggleHyperModifier(item.modifier)
                    } label: {
                        SculptedKeycapView(
                            symbol: item.symbol,
                            subtitle: item.title,
                            isPressed: isHyperActiveNow && isModSelected,
                            isSelected: isModSelected,
                            isDimmed: !appState.hyperKeyEnabled || !isModSelected,
                            isCompact: true
                        )
                    }
                    .buttonStyle(PressFeedbackButtonStyle(scaleAmount: 0.96))
                    .help(isModSelected ? "点击取消 \(item.title)（至少保留 3 个修饰键）" : "点击启用 \(item.title)")
                }

                Spacer(minLength: 6)

                Button {
                    appState.resetHyperModifiersToDefault()
                } label: {
                    Text("还原默认")
                        .font(.system(size: 10, weight: .medium))
                        .lineLimit(1)
                        .foregroundStyle(.secondary)
                        .frame(width: 54, height: 22)
                        .background(
                            Capsule(style: .continuous)
                                .fill(Color.primary.opacity(0.06))
                        )
                        .overlay(
                            Capsule(style: .continuous)
                                .strokeBorder(Color.primary.opacity(0.10), lineWidth: 0.5)
                        )
                }
                .buttonStyle(PressFeedbackButtonStyle())
                .help("还原为默认四个左修饰键（Left ⇧ + Left ⌃ + Left ⌥ + Left ⌘）；开关仍由右上角控制")
            }
            .animation(AppleMotion.physicalKey(reduceMotion: reduceMotion), value: isHyperActiveNow)
            .animation(AppleMotion.layout(reduceMotion: reduceMotion), value: appState.hyperModifiers)

            if let error = appState.hidutilErrorMessage {
                Label("hidutil 映射异常：\(error)", systemImage: "exclamationmark.triangle.fill")
                    .font(.caption2)
                    .foregroundStyle(.red)
                    .lineLimit(2)
            }
        }
        .padding(16)
        .background(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .fill(Color(nsColor: .controlBackgroundColor))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .strokeBorder(
                    isHyperActiveNow ? Color.accentColor.opacity(0.55) : Color.primary.opacity(0.08),
                    lineWidth: isHyperActiveNow ? 1.25 : 0.75
                )
        )
        .animation(AppleMotion.physicalKey(reduceMotion: reduceMotion), value: isHyperActiveNow)
    }
}
