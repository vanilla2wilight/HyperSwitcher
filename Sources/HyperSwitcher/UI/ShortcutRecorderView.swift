import AppKit
import SwiftUI

struct ShortcutRecorderView: View {
    @Binding var keyCombo: KeyCombo?
    let onRecordingChanged: (Bool) -> Void

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    @State private var isRecording: Bool = false
    @State private var liveModifiers: KeyModifiers = []
    @State private var validationMessage: String?
    @State private var localMonitor: Any?
    @State private var pulseActive: Bool = false

    var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            HStack(spacing: 8) {
                Button {
                    if isRecording {
                        stopRecording()
                    } else {
                        startRecording()
                    }
                } label: {
                    HStack(spacing: 8) {
                        if isRecording {
                            Circle()
                                .fill(Color.red)
                                .frame(width: 7.5, height: 7.5)
                                .opacity(reduceMotion ? 1.0 : (pulseActive ? 0.4 : 1.0))

                            if liveModifiers.isEmpty {
                                Text("按下修饰键 + 字母或数字（Esc 取消）")
                                    .font(.subheadline)
                                    .foregroundStyle(.secondary)
                            } else {
                                HStack(spacing: 4) {
                                    ForEach(modifierTokens(for: liveModifiers), id: \.self) { symbol in
                                        SculptedKeycapView(symbol: symbol, isPressed: true, isCompact: true)
                                    }
                                    Text("+ 字母或数字")
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                }
                            }
                        } else if let keyCombo {
                            SculptedKeycapsRowView(combo: keyCombo)
                            Spacer(minLength: 4)
                            Text("点击重新录制")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        } else {
                            Image(systemName: "keyboard")
                                .foregroundStyle(.secondary)
                            Text("点击录制快捷键（支持 Caps Lock Hyper 键）")
                                .font(.subheadline)
                                .foregroundStyle(.secondary)
                        }

                        Spacer(minLength: 0)
                    }
                    .padding(.horizontal, 12)
                    .padding(.vertical, 8)
                    .frame(maxWidth: .infinity, minHeight: 40, alignment: .leading)
                    .background(
                        RoundedRectangle(cornerRadius: 10, style: .continuous)
                            .fill(
                                isRecording
                                    ? Color.accentColor.opacity(0.07)
                                    : Color(nsColor: .controlBackgroundColor)
                            )
                    )
                    .overlay(
                        RoundedRectangle(cornerRadius: 10, style: .continuous)
                            .strokeBorder(
                                isRecording
                                    ? Color.accentColor.opacity(reduceMotion ? 0.9 : (pulseActive ? 0.45 : 0.95))
                                    : Color.primary.opacity(0.12),
                                lineWidth: isRecording ? 1.5 : 0.75
                            )
                    )
                }
                .buttonStyle(PressFeedbackButtonStyle(scaleAmount: 0.99))

                if isRecording {
                    Button("取消") {
                        stopRecording()
                    }
                    .buttonStyle(PressFeedbackButtonStyle())
                    .controlSize(.small)
                } else if keyCombo != nil {
                    Button("清除") {
                        withAnimation(AppleMotion.layout(reduceMotion: reduceMotion)) {
                            keyCombo = nil
                            validationMessage = nil
                        }
                    }
                    .buttonStyle(PressFeedbackButtonStyle())
                    .controlSize(.small)
                }
            }
            .animation(AppleMotion.layout(reduceMotion: reduceMotion), value: isRecording)

            if let validationMessage {
                Label(validationMessage, systemImage: "info.circle")
                    .font(.caption)
                    .foregroundStyle(.orange)
            } else {
                Text("需包含至少一个修饰键（⌃ ⌥ ⇧ ⌘ 或 Caps Lock）以及 A–Z / 0–9。")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }
        }
        .onDisappear {
            stopRecording()
        }
    }

    private func modifierTokens(for modifiers: KeyModifiers) -> [String] {
        var result: [String] = []
        if modifiers.contains(.control) { result.append("⌃") }
        if modifiers.contains(.option) { result.append("⌥") }
        if modifiers.contains(.shift) { result.append("⇧") }
        if modifiers.contains(.command) { result.append("⌘") }
        return result
    }

    private func startRecording() {
        guard !isRecording else { return }
        isRecording = true
        liveModifiers = KeyModifiers(nsEventModifierFlags: NSEvent.modifierFlags)
        validationMessage = nil
        onRecordingChanged(true)

        if !reduceMotion {
            pulseActive = false
            withAnimation(.easeInOut(duration: 0.85).repeatForever(autoreverses: true)) {
                pulseActive = true
            }
        }

        localMonitor = NSEvent.addLocalMonitorForEvents(matching: [.keyDown, .flagsChanged]) { event in
            if event.type == .flagsChanged {
                liveModifiers = KeyModifiers(nsEventModifierFlags: event.modifierFlags)
                return event
            }

            if event.type == .keyDown {
                if event.keyCode == 53 {
                    stopRecording()
                    return nil
                }

                if event.keyCode == KeyCodeCatalog.capsLockMappedF18KeyCode {
                    return nil
                }

                let modifiers = KeyModifiers(nsEventModifierFlags: event.modifierFlags)
                let candidate = KeyCombo(keyCode: event.keyCode, modifiers: modifiers)

                if candidate.isValidForAppShortcut {
                    keyCombo = candidate
                    validationMessage = nil
                    stopRecording()
                } else {
                    validationMessage = "快捷键无效：请按住至少一个修饰键（⌃ ⌥ ⇧ ⌘）并搭配 A–Z 或 0–9"
                }
                return nil
            }

            return event
        }
    }

    private func stopRecording() {
        if let localMonitor {
            NSEvent.removeMonitor(localMonitor)
            self.localMonitor = nil
        }
        if isRecording {
            isRecording = false
            pulseActive = false
            liveModifiers = []
            onRecordingChanged(false)
        }
    }
}
