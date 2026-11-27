import AppKit
import SwiftUI

struct RuleEditorSheet: View {
    @EnvironmentObject private var appState: AppState
    @Environment(\.dismiss) private var dismiss

    let editingRule: AppShortcutRule?

    @State private var selectedApp: InstalledAppInfo?
    @State private var keyCombo: KeyCombo?
    @State private var isEnabled: Bool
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
            _isEnabled = State(initialValue: rule.isEnabled)
        } else {
            _selectedApp = State(initialValue: nil)
            _keyCombo = State(initialValue: nil)
            _isEnabled = State(initialValue: true)
        }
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

            Spacer(minLength: 0)

            Divider()

            footerBar
        }
        .frame(width: 520, height: 530)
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

    private var shortcutSection: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("2. 快捷键组合")
                .font(.subheadline.weight(.semibold))

            ShortcutRecorderView(keyCombo: $keyCombo) { recording in
                appState.setRecordingMode(recording)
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
        let rule = AppShortcutRule(
            id: editingRule?.id ?? UUID(),
            appName: selectedApp.name,
            bundleIdentifier: selectedApp.bundleIdentifier,
            appPath: selectedApp.path,
            shortcut: keyCombo,
            isEnabled: isEnabled
        )
        appState.setRecordingMode(false)
        appState.addOrUpdateRule(rule)
        dismiss()
    }
}
