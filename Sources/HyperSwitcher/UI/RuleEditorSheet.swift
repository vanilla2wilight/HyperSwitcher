import AppKit
import SwiftUI

struct RuleEditorSheet: View {
    @EnvironmentObject private var appState: AppState
    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    let editingRule: AppShortcutRule?

    @State private var selectedApp: InstalledAppInfo?
    @State private var keyCombo: KeyCombo?
    @State private var customTargetPath: String
    @State private var isEnabled: Bool
    @State private var validationMessage: String?
    @State private var conflicts: [ShortcutConflict] = []
    @State private var confirmWarningOverride: Bool = false
    @State private var conflictCheckTask: Task<Void, Never>?

    init(editingRule: AppShortcutRule?) {
        self.editingRule = editingRule
        if let rule = editingRule {
            _selectedApp = State(
                initialValue: InstalledAppInfo(
                    name: rule.appName,
                    bundleIdentifier: rule.bundleIdentifier,
                    path: rule.appPath
                )
            )
            _keyCombo = State(initialValue: rule.shortcut)
            _customTargetPath = State(initialValue: rule.customTargetPath ?? "")
            _isEnabled = State(initialValue: rule.isEnabled)
        } else {
            _selectedApp = State(initialValue: nil)
            _keyCombo = State(initialValue: nil)
            _customTargetPath = State(initialValue: "")
            _isEnabled = State(initialValue: true)
        }
    }

    private var isFinderSelected: Bool {
        selectedApp?.bundleIdentifier == AppShortcutRule.finderBundleIdentifier
    }

    private var hasBlockingError: Bool {
        conflicts.contains { $0.severity == .error }
    }

    private var hasWarning: Bool {
        conflicts.contains { $0.severity == .warning }
    }

    private var canSave: Bool {
        guard selectedApp != nil,
              let keyCombo,
              keyCombo.isValidForAppShortcut,
              !hasBlockingError else {
            return false
        }
        if hasWarning && !confirmWarningOverride {
            return false
        }
        return true
    }

    var body: some View {
        VStack(spacing: 0) {
            headerBar

            Divider()

            VStack(alignment: .leading, spacing: 12) {
                appSelectionSection

                if isFinderSelected {
                    finderTargetSection
                }

                shortcutSection
                conflictSection

                HStack {
                    Toggle("保存后立即启用此规则", isOn: $isEnabled)
                        .toggleStyle(.switch)
                        .controlSize(.small)
                        .font(.subheadline)
                    Spacer()
                }
            }
            .padding(16)
            .animation(AppleMotion.layout(reduceMotion: reduceMotion), value: isFinderSelected)

            Spacer(minLength: 0)

            Divider()

            footerBar
        }
        .frame(width: 520, height: isFinderSelected ? 575 : 515)
        .animation(AppleMotion.layout(reduceMotion: reduceMotion), value: isFinderSelected)
        .onAppear {
            runConflictDetection(for: keyCombo)
        }
        .onChange(of: keyCombo) { _, newValue in
            confirmWarningOverride = false
            runConflictDetection(for: newValue)
        }
        .onDisappear {
            conflictCheckTask?.cancel()
            appState.setRecordingMode(false)
        }
    }

    private var headerBar: some View {
        HStack {
            VStack(alignment: .leading, spacing: 1) {
                Text(editingRule == nil ? "新增应用切换规则" : "编辑应用切换规则")
                    .font(.headline)
                Text("绑定全局快捷键，一键启动、隐藏或置顶目标应用")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Spacer()
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
        .background(Color(nsColor: .windowBackgroundColor))
    }

    private var appSelectionSection: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text("1. 目标应用")
                    .font(.subheadline.weight(.semibold))
                Spacer()
                if let selectedApp {
                    HStack(spacing: 5) {
                        Image(nsImage: AppIconCache.shared.icon(bundleIdentifier: selectedApp.bundleIdentifier, appPath: selectedApp.path))
                            .resizable()
                            .frame(width: 15, height: 15)
                        Text(selectedApp.name)
                            .font(.caption.weight(.medium))
                            .foregroundStyle(Color.accentColor)
                    }
                    .padding(.horizontal, 8)
                    .padding(.vertical, 2.5)
                    .background(Color.accentColor.opacity(0.10), in: Capsule())
                }
            }

            AppPickerView(selectedApp: $selectedApp)
        }
    }

    private var finderTargetSection: some View {
        let trimmed = customTargetPath.trimmingCharacters(in: .whitespacesAndNewlines)
        let displayText = trimmed.isEmpty
            ? "默认：个人主目录 (~)"
            : abbreviatePath(trimmed)

        return VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 6) {
                Text("访达打开目录（可选）")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.secondary)

                Spacer()

                presetChip(title: "主目录", path: "~")
                presetChip(title: "桌面", path: "~/Desktop")
                presetChip(title: "下载", path: "~/Downloads")
                presetChip(title: "文稿", path: "~/Documents")
            }

            HStack(spacing: 8) {
                HStack(spacing: 6) {
                    Image(systemName: "folder.fill")
                        .font(.caption)
                        .foregroundStyle(trimmed.isEmpty ? Color.secondary : Color.accentColor)

                    Text(displayText)
                        .font(.caption)
                        .foregroundStyle(trimmed.isEmpty ? .secondary : .primary)
                        .lineLimit(1)
                        .truncationMode(.middle)

                    Spacer(minLength: 4)

                    if !trimmed.isEmpty {
                        Button {
                            withAnimation(AppleMotion.layout(reduceMotion: reduceMotion)) {
                                customTargetPath = ""
                            }
                        } label: {
                            Image(systemName: "xmark.circle.fill")
                                .font(.system(size: 13))
                                .foregroundStyle(.secondary)
                        }
                        .buttonStyle(.plain)
                        .help("恢复为默认主目录")
                    }
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 5)
                .frame(maxWidth: .infinity, minHeight: 30, alignment: .leading)
                .background(
                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                        .fill(Color(nsColor: .controlBackgroundColor))
                )
                .overlay(
                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                        .strokeBorder(Color.primary.opacity(0.08), lineWidth: 0.75)
                )

                Button {
                    chooseFinderDirectory()
                } label: {
                    Label("选择目录…", systemImage: "folder.badge.plus")
                        .font(.caption.weight(.medium))
                        .padding(.horizontal, 10)
                        .padding(.vertical, 5)
                        .background(
                            RoundedRectangle(cornerRadius: 8, style: .continuous)
                                .fill(Color(nsColor: .controlBackgroundColor))
                        )
                        .overlay(
                            RoundedRectangle(cornerRadius: 8, style: .continuous)
                                .strokeBorder(Color.primary.opacity(0.12), lineWidth: 0.75)
                        )
                }
                .buttonStyle(PressFeedbackButtonStyle())
            }
        }
        .transition(reduceMotion ? .opacity : .opacity.combined(with: .move(edge: .top)))
    }

    private func presetChip(title: String, path: String) -> some View {
        let isActive = customTargetPath.trimmingCharacters(in: .whitespacesAndNewlines) == path
        return Button(title) {
            withAnimation(AppleMotion.layout(reduceMotion: reduceMotion)) {
                customTargetPath = path
            }
        }
        .buttonStyle(PressFeedbackButtonStyle())
        .font(.caption2.weight(.medium))
        .foregroundStyle(isActive ? Color.accentColor : Color.secondary)
        .padding(.horizontal, 7)
        .padding(.vertical, 2.5)
        .background(
            Capsule(style: .continuous)
                .fill(isActive ? Color.accentColor.opacity(0.13) : Color.primary.opacity(0.06))
        )
        .overlay(
            Capsule(style: .continuous)
                .strokeBorder(isActive ? Color.accentColor.opacity(0.35) : Color.clear, lineWidth: 0.5)
        )
    }

    private var shortcutSection: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(alignment: .center, spacing: 12) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("2. 快捷键组合")
                        .font(.subheadline.weight(.semibold))
                    Text("支持 ⌃ ⌥ ⇧ ⌘ 或 Caps Lock + 字母/数字")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }

                Spacer(minLength: 8)

                ShortcutRecorderView(
                    keyCombo: $keyCombo,
                    validationMessage: $validationMessage
                ) { recording in
                    appState.setRecordingMode(recording)
                }
            }

            if let validationMessage {
                Label(validationMessage, systemImage: "info.circle")
                    .font(.caption2)
                    .foregroundStyle(.orange)
            }
        }
    }

    private var conflictSection: some View {
        VStack(alignment: .leading, spacing: 6) {
            ConflictListView(
                conflicts: conflicts,
                hasValidCombo: keyCombo?.isValidForAppShortcut ?? false
            )

            if hasBlockingError {
                Label("存在内部重复规则，请更换快捷键后再保存。", systemImage: "hand.raised.fill")
                    .font(.caption.weight(.medium))
                    .foregroundStyle(.red)
            } else if hasWarning {
                Toggle("我已知晓系统快捷键冲突，确认仍要使用此组合", isOn: $confirmWarningOverride)
                    .toggleStyle(.checkbox)
                    .font(.caption.weight(.medium))
                    .foregroundStyle(.orange)
            }
        }
    }

    private var footerBar: some View {
        HStack {
            Button("取消") {
                appState.setRecordingMode(false)
                dismiss()
            }
            .buttonStyle(PressFeedbackButtonStyle())
            .keyboardShortcut(.cancelAction)

            Spacer()

            Button(hasWarning && !hasBlockingError ? "仍然保存" : "保存规则") {
                saveRule()
            }
            .buttonStyle(
                PrimaryPillButtonStyle(
                    tintColor: hasWarning && !hasBlockingError ? .orange : .accentColor
                )
            )
            .disabled(!canSave)
            .keyboardShortcut(.defaultAction)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
        .background(Color(nsColor: .windowBackgroundColor))
    }

    private func abbreviatePath(_ rawPath: String) -> String {
        let home = FileManager.default.homeDirectoryForCurrentUser.path
        if rawPath == home {
            return "~"
        }
        if rawPath.hasPrefix(home + "/") {
            return "~" + String(rawPath.dropFirst(home.count))
        }
        return rawPath
    }

    private func chooseFinderDirectory() {
        let panel = NSOpenPanel()
        panel.title = "选择访达打开的目录"
        panel.prompt = "选择"
        panel.allowsMultipleSelection = false
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.canCreateDirectories = true

        let trimmed = customTargetPath.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmed.isEmpty {
            let expanded = NSString(string: trimmed).expandingTildeInPath
            var isDir: ObjCBool = false
            if FileManager.default.fileExists(atPath: expanded, isDirectory: &isDir), isDir.boolValue {
                panel.directoryURL = URL(fileURLWithPath: expanded, isDirectory: true)
            }
        } else {
            panel.directoryURL = FileManager.default.homeDirectoryForCurrentUser
        }

        if panel.runModal() == .OK, let url = panel.url {
            customTargetPath = abbreviatePath(url.path)
        }
    }

    private func runConflictDetection(for combo: KeyCombo?) {
        conflictCheckTask?.cancel()
        guard let combo, combo.isValidForAppShortcut else {
            conflicts = []
            return
        }

        let excludingID = editingRule?.id
        conflicts = appState.detectConflicts(
            for: combo,
            excludingRuleID: excludingID,
            includeLiveAppMenus: false
        )

        let existingRules = appState.rules
        conflictCheckTask = Task {
            let fullConflicts = await Task.detached(priority: .userInitiated) {
                ConflictDetector().detectConflicts(
                    for: combo,
                    existingRules: existingRules,
                    excludingRuleID: excludingID,
                    includeLiveAppMenus: true
                )
            }.value

            guard !Task.isCancelled else { return }
            await MainActor.run {
                conflicts = fullConflicts
            }
        }
    }

    private func saveRule() {
        guard let selectedApp, let keyCombo, keyCombo.isValidForAppShortcut else {
            return
        }
        let trimmedPath = customTargetPath.trimmingCharacters(in: .whitespacesAndNewlines)
        let rule = AppShortcutRule(
            id: editingRule?.id ?? UUID(),
            appName: selectedApp.name,
            bundleIdentifier: selectedApp.bundleIdentifier,
            appPath: selectedApp.path,
            shortcut: keyCombo,
            isEnabled: isEnabled,
            customTargetPath: isFinderSelected && !trimmedPath.isEmpty ? trimmedPath : nil
        )
        appState.setRecordingMode(false)
        appState.addOrUpdateRule(rule)
        dismiss()
    }
}
