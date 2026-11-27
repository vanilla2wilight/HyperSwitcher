import AppKit
import Combine
import Foundation

@MainActor
public final class AppState: ObservableObject {
    public let configStore: ConfigStore
    private let eventTapService: EventTapService
    private let conflictDetector: ConflictDetector

    @Published public private(set) var isAccessibilityTrusted: Bool = false
    @Published public private(set) var isTapActive: Bool = false
    @Published public private(set) var isHyperPressed: Bool = false
    @Published public private(set) var isHidutilActive: Bool = false
    @Published public private(set) var hidutilErrorMessage: String?
    @Published public private(set) var lastTriggeredMessage: String?
    @Published public private(set) var ruleConflictsCache: [UUID: [ShortcutConflict]] = [:]

    private var cancellables = Set<AnyCancellable>()
    private var hidutilTask: Task<Void, Never>?
    private var conflictRefreshTask: Task<Void, Never>?
    private var toastDismissTask: Task<Void, Never>?

    public var config: AppConfig {
        configStore.config
    }

    public var hyperKeyEnabled: Bool {
        configStore.config.hyperKeyEnabled
    }

    public var hyperModifiers: KeyModifiers {
        configStore.config.hyperModifiers
    }

    public var rules: [AppShortcutRule] {
        configStore.config.rules
    }

    public init(
        configStore: ConfigStore? = nil,
        eventTapService: EventTapService = EventTapService(),
        conflictDetector: ConflictDetector = ConflictDetector()
    ) {
        self.configStore = configStore ?? ConfigStore()
        self.eventTapService = eventTapService
        self.conflictDetector = conflictDetector

        self.configStore.objectWillChange
            .sink { [weak self] _ in
                self?.objectWillChange.send()
            }
            .store(in: &cancellables)

        wireEventTapCallbacks()
        refreshAllRuleConflicts()
    }

    private func wireEventTapCallbacks() {
        eventTapService.onHyperStateChanged = { [weak self] pressed in
            Task { @MainActor [weak self] in
                self?.isHyperPressed = pressed
            }
        }

        eventTapService.onTapStatusChanged = { [weak self] active in
            Task { @MainActor [weak self] in
                self?.isTapActive = active
            }
        }

        eventTapService.onRuleTriggered = { [weak self] rule in
            Task { @MainActor [weak self] in
                self?.showToast("已切换 \(rule.displayTitle)（\(rule.shortcut.displayString)）")
            }
        }
    }

    public func startServices() {
        if configStore.config.hyperKeyEnabled {
            applyHidutilMappingAsync()
        } else {
            refreshHidutilStatusAsync()
        }

        eventTapService.updateConfig(
            hyperKeyEnabled: configStore.config.hyperKeyEnabled,
            hyperModifiers: configStore.config.hyperModifiers,
            rules: configStore.config.rules
        )
        refreshPermissions(promptIfNeeded: false)
        refreshAllRuleConflicts()
    }

    public func stopServices() {
        hidutilTask?.cancel()
        conflictRefreshTask?.cancel()
        toastDismissTask?.cancel()
        eventTapService.stop()
        _ = HidutilManager.restoreDefaultMapping()
        isTapActive = false
        isHyperPressed = false
        isHidutilActive = false
    }

    public func handleSystemWillSleep() {
        eventTapService.resetHyperState()
        isHyperPressed = false
    }

    public func refreshPermissions(promptIfNeeded: Bool = false) {
        let trusted = EventTapService.isAccessibilityTrusted(prompt: promptIfNeeded)
        isAccessibilityTrusted = trusted

        if trusted {
            if !isTapActive {
                eventTapService.updateConfig(
                    hyperKeyEnabled: configStore.config.hyperKeyEnabled,
                    hyperModifiers: configStore.config.hyperModifiers,
                    rules: configStore.config.rules
                )
                isTapActive = eventTapService.start()
            }
        } else if isTapActive {
            eventTapService.stop()
            isTapActive = false
        }

        refreshHidutilStatusAsync()
    }

    public func openAccessibilitySettings() {
        guard let url = URL(
            string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility"
        ) else {
            return
        }
        NSWorkspace.shared.open(url)
    }

    public func setHyperKeyEnabled(_ enabled: Bool) {
        configStore.setHyperKeyEnabled(enabled)
        eventTapService.updateConfig(
            hyperKeyEnabled: enabled,
            hyperModifiers: configStore.config.hyperModifiers,
            rules: configStore.config.rules
        )

        if enabled {
            applyHidutilMappingAsync()
            showToast("已开启 Caps Lock → Hyper 键映射")
        } else {
            isHyperPressed = false
            restoreHidutilMappingAsync(toastMessage: "已关闭 Hyper 键并恢复默认 Caps Lock")
        }
    }

    public func toggleHyperModifier(_ modifier: KeyModifiers) {
        var next = configStore.config.hyperModifiers
        if next.contains(modifier) {
            next.remove(modifier)
        } else {
            next.insert(modifier)
        }

        guard next.isValidHyperSelection else {
            showToast("Hyper 键至少需保留 3 个修饰键")
            return
        }

        configStore.setHyperModifiers(next)
        eventTapService.updateConfig(
            hyperKeyEnabled: configStore.config.hyperKeyEnabled,
            hyperModifiers: next,
            rules: configStore.config.rules
        )
        showToast("Hyper 键已更新为 \(next.leftKeyDescriptions)")
    }

    public func resetHyperModifiersToDefault() {
        configStore.setHyperModifiers(.hyper)
        eventTapService.updateConfig(
            hyperKeyEnabled: configStore.config.hyperKeyEnabled,
            hyperModifiers: .hyper,
            rules: configStore.config.rules
        )
        showToast("已还原默认 Hyper 修饰键组合")
    }

    public func reapplyHidutilIfNeeded() {
        guard configStore.config.hyperKeyEnabled else {
            refreshHidutilStatusAsync()
            return
        }
        applyHidutilMappingAsync()
    }

    public func restoreHidutilMapping() {
        configStore.setHyperKeyEnabled(false)
        eventTapService.updateConfig(
            hyperKeyEnabled: false,
            hyperModifiers: configStore.config.hyperModifiers,
            rules: configStore.config.rules
        )
        isHyperPressed = false
        restoreHidutilMappingAsync(toastMessage: "已恢复 Caps Lock 默认映射")
    }

    private func refreshHidutilStatusAsync() {
        hidutilTask?.cancel()
        hidutilTask = Task { [weak self] in
            let active = await Task.detached(priority: .userInitiated) {
                HidutilManager.isCapsLockMappedToF18()
            }.value
            guard !Task.isCancelled else { return }
            self?.isHidutilActive = active
        }
    }

    private func applyHidutilMappingAsync() {
        hidutilTask?.cancel()
        hidutilTask = Task { [weak self] in
            let outcome = await Task.detached(priority: .userInitiated) {
                let result = HidutilManager.applyCapsLockToF18()
                let active = HidutilManager.isCapsLockMappedToF18()
                return (result, active)
            }.value
            guard !Task.isCancelled else { return }
            switch outcome.0 {
            case .success:
                self?.hidutilErrorMessage = nil
                self?.isHidutilActive = outcome.1
            case .failure(let error):
                self?.hidutilErrorMessage = error.localizedDescription
                self?.isHidutilActive = outcome.1
            }
        }
    }

    private func restoreHidutilMappingAsync(toastMessage: String) {
        hidutilTask?.cancel()
        hidutilTask = Task { [weak self] in
            let outcome = await Task.detached(priority: .userInitiated) {
                let result = HidutilManager.restoreDefaultMapping()
                let active = HidutilManager.isCapsLockMappedToF18()
                return (result, active)
            }.value
            guard !Task.isCancelled else { return }
            switch outcome.0 {
            case .success:
                self?.hidutilErrorMessage = nil
                self?.isHidutilActive = outcome.1
                self?.showToast(toastMessage)
            case .failure(let error):
                self?.hidutilErrorMessage = error.localizedDescription
                self?.isHidutilActive = outcome.1
            }
        }
    }

    public func setRecordingMode(_ recording: Bool) {
        eventTapService.setRecordingMode(recording)
    }

    public func addOrUpdateRule(_ rule: AppShortcutRule) {
        if configStore.config.rules.contains(where: { $0.id == rule.id }) {
            configStore.updateRule(rule)
            showToast("已更新规则：\(rule.displayTitle)（\(rule.shortcut.displayString)）")
        } else {
            configStore.addRule(rule)
            showToast("已添加规则：\(rule.displayTitle)（\(rule.shortcut.displayString)）")
        }
        syncRulesToTapAndRefreshConflicts()
    }

    public func deleteRule(_ id: UUID) {
        let removedName = configStore.config.rules.first(where: { $0.id == id })?.displayTitle
        configStore.deleteRule(id: id)
        if let removedName {
            showToast("已删除规则：\(removedName)")
        }
        syncRulesToTapAndRefreshConflicts()
    }

    public func toggleRule(_ rule: AppShortcutRule) {
        var updated = rule
        updated.isEnabled.toggle()
        configStore.updateRule(updated)
        showToast("\(updated.isEnabled ? "已启用" : "已停用")：\(updated.displayTitle)")
        syncRulesToTapAndRefreshConflicts()
    }

    public func triggerRule(_ rule: AppShortcutRule) {
        AppSwitcher.toggleApplication(rule: rule)
        showToast("已切换 \(rule.displayTitle)（\(rule.shortcut.displayString)）")
    }

    public func restoreDefaultSafariRuleIfMissing() {
        let safari = AppShortcutRule.defaultSafariRule()
        if !configStore.config.rules.contains(where: { $0.bundleIdentifier == safari.bundleIdentifier }) {
            addOrUpdateRule(safari)
        }
    }

    public func detectConflicts(
        for combo: KeyCombo,
        excludingRuleID: UUID? = nil,
        includeLiveAppMenus: Bool = true
    ) -> [ShortcutConflict] {
        conflictDetector.detectConflicts(
            for: combo,
            existingRules: configStore.config.rules,
            excludingRuleID: excludingRuleID,
            includeLiveAppMenus: includeLiveAppMenus
        )
    }

    public func conflicts(for rule: AppShortcutRule) -> [ShortcutConflict] {
        ruleConflictsCache[rule.id] ?? []
    }

    public func refreshAllRuleConflicts() {
        conflictRefreshTask?.cancel()
        let currentRules = configStore.config.rules
        let detector = conflictDetector

        conflictRefreshTask = Task { [weak self] in
            let nextCache = await Task.detached(priority: .userInitiated) {
                detector.detectConflictsForAllRules(currentRules, includeLiveAppMenus: false)
            }.value
            guard !Task.isCancelled else { return }
            self?.ruleConflictsCache = nextCache
        }
    }

    private func showToast(_ message: String) {
        lastTriggeredMessage = message
        toastDismissTask?.cancel()
        toastDismissTask = Task { @MainActor [weak self] in
            try? await Task.sleep(for: .seconds(2.4))
            guard !Task.isCancelled else { return }
            self?.lastTriggeredMessage = nil
        }
    }

    private func syncRulesToTapAndRefreshConflicts() {
        eventTapService.updateConfig(
            hyperKeyEnabled: configStore.config.hyperKeyEnabled,
            hyperModifiers: configStore.config.hyperModifiers,
            rules: configStore.config.rules
        )
        refreshAllRuleConflicts()
    }
}
