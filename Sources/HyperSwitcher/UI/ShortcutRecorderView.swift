import AppKit
import SwiftUI

struct ShortcutRecorderView: View {
    @Binding var keyCombo: KeyCombo?
    @Binding var validationMessage: String?
    let onRecordingChanged: (Bool) -> Void

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    @State private var isRecording: Bool = false
    @State private var isHovered: Bool = false
    @State private var liveModifiers: KeyModifiers = []
    @State private var localMonitor: Any?
    @State private var pulseActive: Bool = false

    var body: some View {
        HStack(spacing: 6) {
            Button {
                if isRecording {
                    stopRecording()
                } else {
                    startRecording()
                }
            } label: {
                HStack(spacing: 6) {
                    if isRecording {
                        Circle()
                            .fill(Color.red)
                            .frame(width: 6.5, height: 6.5)
                            .opacity(reduceMotion ? 1.0 : (pulseActive ? 0.35 : 1.0))

                        if liveModifiers.isEmpty {
                            Text("按下组合键…")
                                .font(.caption.weight(.medium))
                                .foregroundStyle(.secondary)
                        } else {
                            HStack(spacing: 3) {
                                ForEach(modifierTokens(for: liveModifiers), id: \.self) { symbol in
                                    SculptedKeycapView(symbol: symbol, isPressed: true, isCompact: true)
                                }
                                Text("+ 键")
                                    .font(.caption2)
                                    .foregroundStyle(.secondary)
                            }
                        }
                    } else if let keyCombo {
                        SculptedKeycapsRowView(combo: keyCombo)

                        if isHovered {
                            Text("重录")
                                .font(.caption2)
                                .foregroundStyle(.tertiary)
                                .transition(.opacity)
                        }
                    } else {
                        Image(systemName: "keyboard")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                        Text("点击录制快捷键")
                            .font(.caption.weight(.medium))
                            .foregroundStyle(.secondary)
                    }

                    Spacer(minLength: 0)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(PressFeedbackButtonStyle(scaleAmount: 0.98))

            if isRecording {
                Button {
                    stopRecording()
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .font(.system(size: 14))
                        .foregroundStyle(.secondary)
                }
                .buttonStyle(.plain)
                .help("取消录制 (Esc)")
            } else if keyCombo != nil {
                Button {
                    withAnimation(AppleMotion.layout(reduceMotion: reduceMotion)) {
                        keyCombo = nil
                        validationMessage = nil
                    }
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .font(.system(size: 14))
                        .foregroundStyle(.secondary.opacity(isHovered ? 0.9 : 0.65))
                }
                .buttonStyle(.plain)
                .help("清除快捷键")
            }
        }
        .padding(.horizontal, 12)
        .frame(minWidth: 168, maxWidth: 236, minHeight: 34, maxHeight: 34)
        .background(
            Capsule(style: .continuous)
                .fill(
                    isRecording
                        ? Color.accentColor.opacity(0.08)
                        : Color(nsColor: .controlBackgroundColor)
                )
        )
        .overlay(
            Capsule(style: .continuous)
                .strokeBorder(
                    isRecording
                        ? Color.accentColor.opacity(reduceMotion ? 0.9 : (pulseActive ? 0.45 : 0.95))
                        : Color.primary.opacity(isHovered ? 0.22 : 0.13),
                    lineWidth: isRecording ? 1.5 : 0.75
                )
        )
        .onHover { hovering in
            isHovered = hovering
        }
        .animation(AppleMotion.layout(reduceMotion: reduceMotion), value: isRecording)
        .animation(.easeOut(duration: 0.12), value: isHovered)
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
                    validationMessage = "应用切换最多支持 2 个修饰键（3–4 个修饰键保留给 Hyper 键）"
                    return nil
                }

                let modifiers = KeyModifiers(nsEventModifierFlags: event.modifierFlags)
                let candidate = KeyCombo(keyCode: event.keyCode, modifiers: modifiers)

                if candidate.isValidForAppShortcut {
                    keyCombo = candidate
                    validationMessage = nil
                    stopRecording()
                } else if modifiers.modifierCount == 0 {
                    validationMessage = "请按住 1–2 个修饰键（⌃ ⌥ ⇧ ⌘）并搭配字母或数字"
                } else if modifiers.modifierCount > 2 {
                    validationMessage = "应用切换最多支持 2 个修饰键组合（3–4 个修饰键保留给 Hyper 键）"
                } else {
                    validationMessage = "请搭配 A–Z 或 0–9 按键"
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
