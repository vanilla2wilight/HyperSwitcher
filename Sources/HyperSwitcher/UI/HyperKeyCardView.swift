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

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .center, spacing: 12) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Caps Lock → Hyper 键")
                        .font(.headline)
                    Text("按住 Caps Lock 等同同时按下 Left ⌃ + Left ⌥ + Left ⇧ + Left ⌘")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }

                Spacer()

                Toggle("", isOn: hyperEnabledBinding)
                    .toggleStyle(.switch)
                    .labelsHidden()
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

                SculptedKeycapView(
                    symbol: "⌃",
                    subtitle: "Ctrl",
                    isPressed: isHyperActiveNow,
                    isDimmed: !appState.hyperKeyEnabled,
                    isCompact: true
                )
                SculptedKeycapView(
                    symbol: "⌥",
                    subtitle: "Opt",
                    isPressed: isHyperActiveNow,
                    isDimmed: !appState.hyperKeyEnabled,
                    isCompact: true
                )
                SculptedKeycapView(
                    symbol: "⇧",
                    subtitle: "Shift",
                    isPressed: isHyperActiveNow,
                    isDimmed: !appState.hyperKeyEnabled,
                    isCompact: true
                )
                SculptedKeycapView(
                    symbol: "⌘",
                    subtitle: "Cmd",
                    isPressed: isHyperActiveNow,
                    isDimmed: !appState.hyperKeyEnabled,
                    isCompact: true
                )

                Spacer()

                if isHyperActiveNow {
                    Text("触发中")
                        .font(.caption2.weight(.semibold))
                        .foregroundStyle(Color.accentColor)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 3)
                        .background(Color.accentColor.opacity(0.14), in: Capsule())
                        .transition(.opacity)
                }
            }
            .animation(AppleMotion.physicalKey(reduceMotion: reduceMotion), value: isHyperActiveNow)

            HStack(spacing: 8) {
                Circle()
                    .fill(hidutilStatusColor)
                    .frame(width: 7, height: 7)

                Text(hidutilStatusText)
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)

                Spacer()

                Button("还原默认") {
                    appState.restoreHidutilMapping()
                }
                .buttonStyle(PressFeedbackButtonStyle())
                .font(.caption2.weight(.medium))
                .foregroundStyle(.secondary)
                .help("立即清除 Caps Lock → F18 映射，同时保留您系统的其他键位映射")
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

    private var hidutilStatusColor: Color {
        if appState.hidutilErrorMessage != nil {
            return .red
        }
        return appState.isHidutilActive ? .green : .secondary.opacity(0.45)
    }

    private var hidutilStatusText: String {
        if let error = appState.hidutilErrorMessage {
            return "hidutil 映射异常：\(error)"
        }
        return appState.isHidutilActive ? "hidutil 映射已生效" : "未激活"
    }
}
