import Foundation

public final class ConflictDetector: Sendable {
    private let symbolicHotKeysProvider: @Sendable () -> [SymbolicHotKeyEntry]
    private let appShortcutsProvider: @Sendable (_ includeLiveAppMenus: Bool, _ targetBundleIDs: Set<String>) -> [CustomAppShortcut]

    public convenience init() {
        self.init(
            symbolicHotKeysProvider: { SymbolicHotKeysParser.loadEnabledHotKeys() },
            appShortcutsProvider: { includeLiveAppMenus, targetBundleIDs in
                AppShortcutsScanner.scanAll(
                    includeLiveAppMenus: includeLiveAppMenus,
                    targetBundleIDs: targetBundleIDs
                )
            }
        )
    }

    internal init(
        symbolicHotKeysProvider: @escaping @Sendable () -> [SymbolicHotKeyEntry],
        appShortcutsProvider: @escaping @Sendable (_ includeLiveAppMenus: Bool, _ targetBundleIDs: Set<String>) -> [CustomAppShortcut]
    ) {
        self.symbolicHotKeysProvider = symbolicHotKeysProvider
        self.appShortcutsProvider = appShortcutsProvider
    }

    public func detectConflicts(
        for combo: KeyCombo,
        existingRules: [AppShortcutRule],
        excludingRuleID: UUID? = nil,
        includeLiveAppMenus: Bool = true
    ) -> [ShortcutConflict] {
        let targetBundleIDs = Set(existingRules.flatMap(\.allBundleIdentifiers).filter { !$0.isEmpty })
        let symbolicHotKeys = symbolicHotKeysProvider()
        let appShortcuts = appShortcutsProvider(includeLiveAppMenus, targetBundleIDs)

        return evaluateConflicts(
            for: combo,
            existingRules: existingRules,
            excludingRuleID: excludingRuleID,
            symbolicHotKeys: symbolicHotKeys,
            appShortcuts: appShortcuts
        )
    }

    public func detectConflictsForAllRules(
        _ rules: [AppShortcutRule],
        includeLiveAppMenus: Bool = false
    ) -> [UUID: [ShortcutConflict]] {
        guard !rules.isEmpty else { return [:] }

        let targetBundleIDs = Set(rules.flatMap(\.allBundleIdentifiers).filter { !$0.isEmpty })
        let symbolicHotKeys = symbolicHotKeysProvider()
        let appShortcuts = appShortcutsProvider(includeLiveAppMenus, targetBundleIDs)

        var result: [UUID: [ShortcutConflict]] = [:]
        result.reserveCapacity(rules.count)
        for rule in rules {
            result[rule.id] = evaluateConflicts(
                for: rule.shortcut,
                existingRules: rules,
                excludingRuleID: rule.id,
                symbolicHotKeys: symbolicHotKeys,
                appShortcuts: appShortcuts
            )
        }
        return result
    }

    private func evaluateConflicts(
        for combo: KeyCombo,
        existingRules: [AppShortcutRule],
        excludingRuleID: UUID?,
        symbolicHotKeys: [SymbolicHotKeyEntry],
        appShortcuts: [CustomAppShortcut]
    ) -> [ShortcutConflict] {
        var conflicts: [ShortcutConflict] = []

        // Layer 1: Internal duplicate rules (error)
        for rule in existingRules where rule.id != excludingRuleID && rule.shortcut == combo {
            let statusSuffix = rule.isEnabled ? "" : "（该规则当前未启用）"
            conflicts.append(
                ShortcutConflict(
                    severity: .error,
                    source: .internalRule,
                    title: "与已有规则「\(rule.displayTitle)」重复",
                    detail: "快捷键 \(combo.displayString) 已分配给 \(rule.displayTitle)\(statusSuffix)，同一快捷键不能绑定多个应用。",
                    appName: rule.displayTitle
                )
            )
        }

        // Layer 2: macOS active symbolic hotkeys from com.apple.symbolichotkeys (warning)
        for hotKey in symbolicHotKeys where hotKey.combo == combo {
            conflicts.append(
                ShortcutConflict(
                    severity: .warning,
                    source: .systemSymbolicHotKey,
                    title: "系统热键：\(hotKey.name)",
                    detail: "macOS 系统设置中已启用此快捷键（热键 ID: \(hotKey.id)），继续使用可能被系统优先拦截或覆盖。",
                    appName: "macOS 系统"
                )
            )
        }

        // Layer 3: Critical macOS system reserved shortcuts (warning)
        for reserved in KnownShortcutsCatalog.systemReserved where reserved.combo == combo {
            conflicts.append(
                ShortcutConflict(
                    severity: reserved.severity,
                    source: reserved.source,
                    title: reserved.title,
                    detail: reserved.detail,
                    appName: "macOS 系统"
                )
            )
        }

        // Layer 4a: Other apps' NSUserKeyEquivalents and live AXMenuBar shortcuts (info)
        for appShortcut in appShortcuts where appShortcut.combo == combo {
            let originLabel = appShortcut.isLiveMenu ? "运行中菜单栏" : "系统自定义应用快捷键"
            conflicts.append(
                ShortcutConflict(
                    severity: .info,
                    source: .otherAppCustom,
                    title: "\(appShortcut.appName)：\(appShortcut.menuTitle)",
                    detail: "检测到来自「\(appShortcut.appName)」的\(originLabel)使用了 \(combo.displayString)，全局接管后可能屏蔽该菜单快捷键。",
                    appName: appShortcut.appName
                )
            )
        }

        // Layer 4b: Common cross-app conventions (info)
        for convention in KnownShortcutsCatalog.commonConventions where convention.combo == combo {
            conflicts.append(
                ShortcutConflict(
                    severity: convention.severity,
                    source: convention.source,
                    title: convention.title,
                    detail: convention.detail
                )
            )
        }

        // Deduplicate while preserving order, then sort highest severity first.
        var seenKeys = Set<DeduplicationKey>()
        let deduplicated = conflicts.filter { conflict in
            let key = DeduplicationKey(
                source: conflict.source,
                title: conflict.title,
                appName: conflict.appName
            )
            return seenKeys.insert(key).inserted
        }

        return deduplicated.sorted { lhs, rhs in
            if lhs.severity != rhs.severity {
                return lhs.severity > rhs.severity
            }
            return false
        }
    }

    private struct DeduplicationKey: Hashable {
        let source: ConflictSource
        let title: String
        let appName: String?
    }
}
