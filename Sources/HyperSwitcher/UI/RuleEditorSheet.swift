import AppKit
import SwiftUI

struct RuleEditorSheet: View {
    @EnvironmentObject private var appState: AppState
    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    let editingRule: AppShortcutRule?

    @State private var selectedApps: [InstalledAppInfo]
    @State private var splitLayout: WorkspaceSplitLayout
    @State private var splitRatio: Double
    @State private var keyCombo: KeyCombo?
    @State private var customTargetPath: String
    @State private var isEnabled: Bool
    @State private var validationMessage: String?
    @State private var selectionLimitHint: String?
    @State private var conflicts: [ShortcutConflict] = []
    @State private var confirmWarningOverride: Bool = false
    @State private var conflictCheckTask: Task<Void, Never>?
    @State private var limitHintTask: Task<Void, Never>?

    init(editingRule: AppShortcutRule?) {
        self.editingRule = editingRule
        if let rule = editingRule {
            var initialApps = [
                InstalledAppInfo(
                    name: rule.appName,
                    bundleIdentifier: rule.bundleIdentifier,
                    path: rule.appPath
                )
            ]
            if let secondary = rule.secondaryApp {
                initialApps.append(
                    InstalledAppInfo(
                        name: secondary.appName,
                        bundleIdentifier: secondary.bundleIdentifier,
                        path: secondary.appPath
                    )
                )
            }
            _selectedApps = State(initialValue: initialApps)
            _splitLayout = State(initialValue: rule.effectiveSplitLayout)
            _splitRatio = State(initialValue: rule.effectiveSplitRatio)
            _keyCombo = State(initialValue: rule.shortcut)
            _customTargetPath = State(initialValue: rule.customTargetPath ?? "")
            _isEnabled = State(initialValue: rule.isEnabled)
        } else {
            _selectedApps = State(initialValue: [])
            _splitLayout = State(initialValue: .leftRight)
            _splitRatio = State(initialValue: 0.5)
            _keyCombo = State(initialValue: nil)
            _customTargetPath = State(initialValue: "")
            _isEnabled = State(initialValue: true)
        }
    }

    private var isWorkspaceMode: Bool {
        selectedApps.count >= 2
    }

    private var isFinderSelected: Bool {
        selectedApps.contains { $0.bundleIdentifier == AppShortcutRule.finderBundleIdentifier }
    }

    private var targetSheetHeight: CGFloat {
        let base: CGFloat = 520
        let workspaceExtra: CGFloat = isWorkspaceMode ? 42 : 0
        let finderExtra: CGFloat = isFinderSelected ? 62 : 0
        return min(630, base + workspaceExtra + finderExtra)
    }

    private var hasBlockingError: Bool {
        conflicts.contains { $0.severity == .error }
    }

    private var hasWarning: Bool {
        conflicts.contains { $0.severity == .warning }
    }

    private var canSave: Bool {
        guard !selectedApps.isEmpty,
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

            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    appSelectionSection

                    if isWorkspaceMode {
                        workspaceLayoutSection
                    }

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
                .animation(AppleMotion.layout(reduceMotion: reduceMotion), value: isWorkspaceMode)
                .animation(AppleMotion.layout(reduceMotion: reduceMotion), value: isFinderSelected)
            }

            Divider()

            footerBar
        }
        .frame(width: 520, height: targetSheetHeight)
        .animation(AppleMotion.layout(reduceMotion: reduceMotion), value: targetSheetHeight)
        .onAppear {
            runConflictDetection(for: keyCombo)
        }
        .onChange(of: keyCombo) { _, newValue in
            confirmWarningOverride = false
            runConflictDetection(for: newValue)
        }
        .onDisappear {
            conflictCheckTask?.cancel()
            limitHintTask?.cancel()
            appState.setRecordingMode(false)
        }
    }

    private var headerBar: some View {
        HStack {
            VStack(alignment: .leading, spacing: 1) {
                Text(editingRule == nil ? "新增应用切换规则" : "编辑应用切换规则")
                    .font(.headline)
                Text("支持单应用秒切，或绑定双应用工作区一键同屏排布与隐藏")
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
            HStack(alignment: .center, spacing: 8) {
                VStack(alignment: .leading, spacing: 1) {
                    Text("1. 目标应用")
                        .font(.subheadline.weight(.semibold))
                    if let selectionLimitHint {
                        Text(selectionLimitHint)
                            .font(.caption2)
                            .foregroundStyle(.orange)
                    } else {
                        Text("可选 1 个单切，或 2 个组成工作区分屏")
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                    }
                }

                Spacer(minLength: 4)

                selectedAppsPills
            }

            AppPickerView(
                selectedApps: $selectedApps,
                maxSelectionCount: 2,
                onSelectionLimitReached: {
                    showSelectionLimitHint()
                }
            )
        }
    }

    @ViewBuilder
    private var selectedAppsPills: some View {
        if selectedApps.count == 1, let app = selectedApps.first {
            selectedAppPill(app: app, slotLabel: nil) {
                selectedApps.removeAll { $0.id == app.id }
            }
        } else if selectedApps.count >= 2 {
            HStack(spacing: 4) {
                selectedAppPill(app: selectedApps[0], slotLabel: splitLayout.primarySlotLabel) {
                    selectedApps.remove(at: 0)
                }

                Button {
                    withAnimation(AppleMotion.layout(reduceMotion: reduceMotion)) {
                        selectedApps.swapAt(0, 1)
                    }
                } label: {
                    Image(systemName: splitLayout == .leftRight ? "arrow.left.arrow.right" : "arrow.up.arrow.down")
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundStyle(.secondary)
                        .frame(width: 20, height: 20)
                        .background(Color.primary.opacity(0.06), in: Circle())
                }
                .buttonStyle(PressFeedbackButtonStyle())
                .help("互换主副应用位置")

                selectedAppPill(app: selectedApps[1], slotLabel: splitLayout.secondarySlotLabel) {
                    selectedApps.remove(at: 1)
                }
            }
        }
    }

    private func selectedAppPill(
        app: InstalledAppInfo,
        slotLabel: String?,
        onRemove: @escaping () -> Void
    ) -> some View {
        HStack(spacing: 4) {
            Image(nsImage: AppIconCache.shared.icon(bundleIdentifier: app.bundleIdentifier, appPath: app.path))
                .resizable()
                .frame(width: 15, height: 15)

            if let slotLabel {
                Text(slotLabel)
                    .font(.system(size: 9.5, weight: .bold))
                    .foregroundStyle(.white)
                    .padding(.horizontal, 4)
                    .padding(.vertical, 1)
                    .background(Color.accentColor, in: Capsule())
            }

            Text(app.name)
                .font(.caption.weight(.medium))
                .foregroundStyle(Color.accentColor)
                .lineLimit(1)
                .truncationMode(.tail)

            Button {
                withAnimation(AppleMotion.layout(reduceMotion: reduceMotion)) {
                    onRemove()
                }
            } label: {
                Image(systemName: "xmark.circle.fill")
                    .font(.system(size: 11))
                    .foregroundStyle(Color.accentColor.opacity(0.72))
            }
            .buttonStyle(.plain)
            .help("移除 \(app.name)")
        }
        .padding(.horizontal, 7)
        .padding(.vertical, 3)
        .background(Color.accentColor.opacity(0.10), in: Capsule())
    }

    private var workspaceLayoutSection: some View {
        HStack(spacing: 6) {
            Text("工作区分屏布局")
                .font(.caption.weight(.semibold))
                .foregroundStyle(.secondary)
                .lineLimit(1)
                .fixedSize(horizontal: true, vertical: false)

            Spacer(minLength: 6)

            layoutChip(layout: .leftRight, icon: "rectangle.split.2x1")
            layoutChip(layout: .topBottom, icon: "rectangle.split.1x2")

            Divider()
                .frame(height: 12)

            ratioChip(label: "50 : 50", value: 0.5)
            ratioChip(label: "60 : 40", value: 0.6)
            ratioChip(label: "40 : 60", value: 0.4)
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 8)
        .background(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .fill(Color(nsColor: .controlBackgroundColor))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .strokeBorder(Color.primary.opacity(0.08), lineWidth: 0.75)
        )
        .transition(reduceMotion ? .opacity : .opacity.combined(with: .move(edge: .top)))
    }

    private func layoutChip(layout: WorkspaceSplitLayout, icon: String) -> some View {
        let isActive = splitLayout == layout
        return Button {
            withAnimation(AppleMotion.layout(reduceMotion: reduceMotion)) {
                splitLayout = layout
            }
        } label: {
            Label(layout.displayName, systemImage: icon)
                .font(.caption2.weight(.medium))
                .lineLimit(1)
                .fixedSize(horizontal: true, vertical: false)
                .foregroundStyle(isActive ? Color.accentColor : Color.secondary)
                .padding(.horizontal, 7)
                .padding(.vertical, 3)
                .background(
                    Capsule(style: .continuous)
                        .fill(isActive ? Color.accentColor.opacity(0.13) : Color.primary.opacity(0.06))
                )
                .overlay(
                    Capsule(style: .continuous)
                        .strokeBorder(isActive ? Color.accentColor.opacity(0.35) : Color.clear, lineWidth: 0.5)
                )
        }
        .buttonStyle(PressFeedbackButtonStyle())
    }

    private func ratioChip(label: String, value: Double) -> some View {
        let isActive = abs(splitRatio - value) < 0.01
        return Button(label) {
            withAnimation(AppleMotion.layout(reduceMotion: reduceMotion)) {
                splitRatio = value
            }
        }
        .buttonStyle(PressFeedbackButtonStyle())
        .font(.caption2.weight(.medium))
        .lineLimit(1)
        .fixedSize(horizontal: true, vertical: false)
        .foregroundStyle(isActive ? Color.accentColor : Color.secondary)
        .padding(.horizontal, 6.5)
        .padding(.vertical, 3)
        .background(
            Capsule(style: .continuous)
                .fill(isActive ? Color.accentColor.opacity(0.13) : Color.primary.opacity(0.06))
        )
        .overlay(
            Capsule(style: .continuous)
                .strokeBorder(isActive ? Color.accentColor.opacity(0.35) : Color.clear, lineWidth: 0.5)
        )
    }

    private var finderTargetSection: some View {
        let trimmed = customTargetPath.trimmingCharacters(in: .whitespacesAndNewlines)
        let displayText = trimmed.isEmpty
            ? "默认：个人主目录 (~)"
            : AppShortcutRule.abbreviateHomePath(trimmed)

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
                    Text("支持 1–2 个修饰键（⌃ ⌥ ⇧ ⌘）+ 字母/数字（3 键及以上保留给 Hyper 键）")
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

    private func showSelectionLimitHint() {
        selectionLimitHint = "工作区最多支持 2 个应用，请先移除一个再添加"
        limitHintTask?.cancel()
        limitHintTask = Task { @MainActor in
            try? await Task.sleep(for: .seconds(2.0))
            guard !Task.isCancelled else { return }
            selectionLimitHint = nil
        }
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
            customTargetPath = AppShortcutRule.abbreviateHomePath(url.path)
        }
    }

    private func runConflictDetection(for combo: KeyCombo?) {
        conflictCheckTask?.cancel()
        guard let combo, combo.isValidForAppShortcut else {
            conflicts = []
            return
        }

        if let editingRule, editingRule.shortcut == combo {
            conflicts = appState.conflicts(for: editingRule)
        } else {
            conflicts = []
        }

        let excludingID = editingRule?.id
        let existingRules = appState.rules
        conflictCheckTask = Task {
            let fastConflicts = await Task.detached(priority: .userInitiated) {
                ConflictDetector().detectConflicts(
                    for: combo,
                    existingRules: existingRules,
                    excludingRuleID: excludingID,
                    includeLiveAppMenus: false
                )
            }.value

            guard !Task.isCancelled else { return }
            conflicts = fastConflicts

            let fullConflicts = await Task.detached(priority: .userInitiated) {
                ConflictDetector().detectConflicts(
                    for: combo,
                    existingRules: existingRules,
                    excludingRuleID: excludingID,
                    includeLiveAppMenus: true
                )
            }.value

            guard !Task.isCancelled else { return }
            conflicts = fullConflicts
        }
    }

    private func saveRule() {
        guard let primary = selectedApps.first,
              let keyCombo,
              keyCombo.isValidForAppShortcut else {
            return
        }
        let secondaryTarget: SecondaryAppTarget? = selectedApps.count >= 2
            ? SecondaryAppTarget(
                appName: selectedApps[1].name,
                bundleIdentifier: selectedApps[1].bundleIdentifier,
                appPath: selectedApps[1].path
            )
            : nil

        let trimmedPath = customTargetPath.trimmingCharacters(in: .whitespacesAndNewlines)
        let rule = AppShortcutRule(
            id: editingRule?.id ?? UUID(),
            appName: primary.name,
            bundleIdentifier: primary.bundleIdentifier,
            appPath: primary.path,
            shortcut: keyCombo,
            isEnabled: isEnabled,
            customTargetPath: isFinderSelected && !trimmedPath.isEmpty ? trimmedPath : nil,
            secondaryApp: secondaryTarget,
            splitLayout: secondaryTarget != nil ? splitLayout : nil,
            splitRatio: secondaryTarget != nil ? splitRatio : nil
        )
        appState.setRecordingMode(false)
        appState.addOrUpdateRule(rule)
        dismiss()
    }
}
