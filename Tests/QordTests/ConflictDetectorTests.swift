import Foundation
import Testing
@testable import Qord

@Suite("ConflictDetectorTests")
struct ConflictDetectorTests {
    @Test("Internal rule duplicate detection and excludingRuleID")
    func internalRuleDuplicateAndExclusion() {
        let safariRule = AppShortcutRule(
            appName: "Safari",
            bundleIdentifier: "com.apple.Safari",
            appPath: "/System/Applications/Safari.app",
            shortcut: KeyCombo(keyCode: 1, modifiers: .option), // ⌥S
            isEnabled: true
        )
        let notesRule = AppShortcutRule(
            appName: "Notes",
            bundleIdentifier: "com.apple.Notes",
            appPath: "/System/Applications/Notes.app",
            shortcut: KeyCombo(keyCode: 45, modifiers: .hyper), // ⌃⌥⌘N
            isEnabled: true
        )

        let detector = ConflictDetector(
            symbolicHotKeysProvider: { [] },
            appShortcutsProvider: { _, _ in [] }
        )

        // Matching another rule produces .error / .internalRule
        let conflicts = detector.detectConflicts(
            for: KeyCombo(keyCode: 1, modifiers: .option),
            existingRules: [safariRule, notesRule],
            excludingRuleID: notesRule.id,
            includeLiveAppMenus: false
        )
        #expect(conflicts.count == 1)
        #expect(conflicts.first?.severity == .error)
        #expect(conflicts.first?.source == .internalRule)
        #expect(conflicts.first?.appName == "Safari")

        // Excluding the matching rule itself suppresses internal conflict
        let selfExcluded = detector.detectConflicts(
            for: KeyCombo(keyCode: 1, modifiers: .option),
            existingRules: [safariRule, notesRule],
            excludingRuleID: safariRule.id,
            includeLiveAppMenus: false
        )
        #expect(selfExcluded.isEmpty)
    }

    @Test("SymbolicHotKeysParser decodes real AppleSymbolicHotKeys plist structure")
    func symbolicHotKeysParserDecodesRealPlistStructure() {
        let plist: [String: Any] = [
            "AppleSymbolicHotKeys": [
                "184": [
                    "enabled": 1,
                    "value": [
                        "parameters": [115, 1, 1966080], // ⌃⌥⇧⌘S (flags = 0x1E0000)
                        "type": "standard"
                    ]
                ],
                "64": [
                    "enabled": true,
                    "value": [
                        "parameters": [32, 49, 1048576], // ⌘Space (flags = 0x100000)
                        "type": "standard"
                    ]
                ],
                "60": [
                    "enabled": 0,
                    "value": [
                        "parameters": [32, 49, 262144], // Disabled ⌃Space
                        "type": "standard"
                    ]
                ],
                "164": [
                    "enabled": 1,
                    "value": [
                        "parameters": [65535, 65535, 0], // Unassigned keycode 65535
                        "type": "standard"
                    ]
                ]
            ]
        ]

        let entries = SymbolicHotKeysParser.parse(dictionary: plist)
        #expect(entries.count == 2)

        let spotlight = entries.first(where: { $0.id == 64 })
        #expect(spotlight != nil)
        #expect(spotlight?.combo == KeyCombo(keyCode: 49, modifiers: .command))
        #expect(spotlight?.name.contains("Spotlight") == true)

        let screenshot = entries.first(where: { $0.id == 184 })
        #expect(screenshot != nil)
        #expect(
            screenshot?.combo == KeyCombo(keyCode: 1, modifiers: [.control, .option, .shift, .command])
        )

        #expect(entries.first(where: { $0.id == 60 }) == nil)
        #expect(entries.first(where: { $0.id == 164 }) == nil)
    }

    @Test("AppShortcutsScanner parses NSUserKeyEquivalents syntax")
    func appShortcutsScannerParsesNSUserKeyEquivalentsSyntax() {
        let cmdS = AppShortcutsScanner.parseUserKeyEquivalent(
            "@s",
            menuTitle: "保存副本",
            appName: "Pages"
        )
        #expect(cmdS?.combo == KeyCombo(keyCode: 1, modifiers: .command))
        #expect(cmdS?.menuTitle == "保存副本")
        #expect(cmdS?.appName == "Pages")

        let optS = AppShortcutsScanner.parseUserKeyEquivalent(
            "~s",
            menuTitle: "显示边栏",
            appName: "Safari"
        )
        #expect(optS?.combo == KeyCombo(keyCode: 1, modifiers: .option))

        let ctrlOptShiftK = AppShortcutsScanner.parseUserKeyEquivalent(
            "^~$k",
            menuTitle: "自定义动作",
            appName: "Xcode"
        )
        #expect(
            ctrlOptShiftK?.combo == KeyCombo(keyCode: 40, modifiers: [.control, .option, .shift])
        )

        let uppercaseCmdShiftS = AppShortcutsScanner.parseUserKeyEquivalent(
            "@S",
            menuTitle: "另存为",
            appName: "TextEdit"
        )
        #expect(
            uppercaseCmdShiftS?.combo == KeyCombo(keyCode: 1, modifiers: [.command, .shift])
        )

        let plistDict: [String: Any] = [
            "NSUserKeyEquivalents": [
                "边栏": "~s",
                "导出": "@S"
            ]
        ]
        let parsedList = AppShortcutsScanner.parseUserKeyEquivalents(from: plistDict, appName: "Finder")
        #expect(parsedList.count == 2)
    }

    @Test("System reserved and common convention detection")
    func systemReservedAndCommonConventionDetection() {
        let detector = ConflictDetector(
            symbolicHotKeysProvider: { [] },
            appShortcutsProvider: { _, _ in [] }
        )

        // ⌘Q -> system reserved (.warning)
        let cmdQ = detector.detectConflicts(
            for: KeyCombo(keyCode: 12, modifiers: .command),
            existingRules: [],
            includeLiveAppMenus: false
        )
        #expect(cmdQ.contains { $0.severity == .warning && $0.source == .systemReserved })

        // ⌘H -> system reserved (.warning)
        let cmdH = detector.detectConflicts(
            for: KeyCombo(keyCode: 4, modifiers: .command),
            existingRules: [],
            includeLiveAppMenus: false
        )
        #expect(cmdH.contains { $0.severity == .warning && $0.source == .systemReserved })

        // ⌘Tab -> system reserved (.warning)
        let cmdTab = detector.detectConflicts(
            for: KeyCombo(keyCode: 48, modifiers: .command),
            existingRules: [],
            includeLiveAppMenus: false
        )
        #expect(cmdTab.contains { $0.severity == .warning && $0.source == .systemReserved })

        // ⌘C -> common convention (.info)
        let cmdC = detector.detectConflicts(
            for: KeyCombo(keyCode: 8, modifiers: .command),
            existingRules: [],
            includeLiveAppMenus: false
        )
        #expect(cmdC.first?.severity == .info)
        #expect(cmdC.first?.source == .commonAppConvention)
    }

    @Test("Hyper combo unallocated has no conflicts and sorting is severity descending")
    func hyperComboUnallocatedHasNoConflictsAndSortingIsSeverityDescending() {
        let existing = AppShortcutRule(
            appName: "Terminal",
            bundleIdentifier: "com.apple.Terminal",
            appPath: "/System/Applications/Utilities/Terminal.app",
            shortcut: KeyCombo(keyCode: 1, modifiers: .command), // ⌘S
            isEnabled: true
        )

        let detector = ConflictDetector(
            symbolicHotKeysProvider: {
                [
                    SymbolicHotKeyEntry(
                        id: 64,
                        name: "Spotlight",
                        combo: KeyCombo(keyCode: 1, modifiers: .command)
                    )
                ]
            },
            appShortcutsProvider: { _, _ in
                [
                    CustomAppShortcut(
                        combo: KeyCombo(keyCode: 1, modifiers: .command),
                        menuTitle: "保存",
                        appName: "TextEdit"
                    )
                ]
            }
        )

        // Clean Hyper combo (⌃⌥⌘ + S) should yield zero conflicts
        let hyperSConflicts = detector.detectConflicts(
            for: KeyCombo(keyCode: 1, modifiers: .hyper),
            existingRules: [existing],
            includeLiveAppMenus: false
        )
        #expect(hyperSConflicts.isEmpty)

        // Multi-layer combo (⌘S) must sort .error > .warning > .info
        let cmdSConflicts = detector.detectConflicts(
            for: KeyCombo(keyCode: 1, modifiers: .command),
            existingRules: [existing],
            includeLiveAppMenus: false
        )
        #expect(cmdSConflicts.count == 4) // internalRule + symbolicHotKey + otherAppCustom + commonAppConvention
        #expect(cmdSConflicts.map(\.severity) == [.error, .warning, .info, .info])
    }

    @Test("AX menu modifier decoding")
    func axMenuModifierDecoding() {
        // Default (0) means Command only
        #expect(AppShortcutsScanner.modifiersFromAXMenuFlags(0) == .command)
        // Shift + Command = 1
        #expect(AppShortcutsScanner.modifiersFromAXMenuFlags(1) == [.command, .shift])
        // Option + Control (no Command: bit 3 = 8) = 2 + 4 + 8 = 14
        #expect(AppShortcutsScanner.modifiersFromAXMenuFlags(14) == [.option, .control])
    }

    @Test("Preference plist scanner reads NSUserKeyEquivalents from temp directory")
    func preferenceScannerReadsPlistFiles() throws {
        let tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("QordConflictTests-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let globalPlist: [String: Any] = [
            "NSUserKeyEquivalents": ["全局操作": "@~g"]
        ]
        let safariPlist: [String: Any] = [
            "NSUserKeyEquivalents": ["显示边栏": "~s"]
        ]

        let globalData = try PropertyListSerialization.data(fromPropertyList: globalPlist, format: .binary, options: 0)
        try globalData.write(to: tempDir.appendingPathComponent(".GlobalPreferences.plist"))

        let safariData = try PropertyListSerialization.data(fromPropertyList: safariPlist, format: .binary, options: 0)
        try safariData.write(to: tempDir.appendingPathComponent("com.apple.Safari.plist"))

        let scanned = AppShortcutsScanner.scanPreferenceShortcuts(preferencesDirectory: tempDir)
        #expect(scanned.contains {
            $0.combo == KeyCombo(keyCode: 5, modifiers: [.command, .option]) &&
            $0.menuTitle == "全局操作" &&
            $0.appName == "全局系统设置"
        })
        #expect(scanned.contains {
            $0.combo == KeyCombo(keyCode: 1, modifiers: .option) &&
            $0.menuTitle == "显示边栏"
        })
    }

    @Test("Scoped preference scanning reads only targetBundleIDs, custommenu apps, and GlobalPreferences")
    func scopedPreferenceScanningExcludesUnrelatedPlists() throws {
        let tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("QordScopedPrefs-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let globalPlist: [String: Any] = ["NSUserKeyEquivalents": ["全局操作": "@~g"]]
        let universalAccessPlist: [String: Any] = ["com.apple.custommenu.apps": ["com.apple.TextEdit"]]
        let safariPlist: [String: Any] = ["NSUserKeyEquivalents": ["Safari 动作": "~s"]]
        let textEditPlist: [String: Any] = ["NSUserKeyEquivalents": ["TextEdit 动作": "~t"]]
        let unrelatedPlist: [String: Any] = ["NSUserKeyEquivalents": ["隐私应用动作": "~p"]]

        try PropertyListSerialization.data(fromPropertyList: globalPlist, format: .binary, options: 0)
            .write(to: tempDir.appendingPathComponent(".GlobalPreferences.plist"))
        try PropertyListSerialization.data(fromPropertyList: universalAccessPlist, format: .binary, options: 0)
            .write(to: tempDir.appendingPathComponent("com.apple.universalaccess.plist"))
        try PropertyListSerialization.data(fromPropertyList: safariPlist, format: .binary, options: 0)
            .write(to: tempDir.appendingPathComponent("com.apple.Safari.plist"))
        try PropertyListSerialization.data(fromPropertyList: textEditPlist, format: .binary, options: 0)
            .write(to: tempDir.appendingPathComponent("com.apple.TextEdit.plist"))
        try PropertyListSerialization.data(fromPropertyList: unrelatedPlist, format: .binary, options: 0)
            .write(to: tempDir.appendingPathComponent("com.example.UnrelatedApp.plist"))

        let scanned = AppShortcutsScanner.scanPreferenceShortcuts(
            preferencesDirectory: tempDir,
            targetBundleIDs: ["com.apple.Safari"]
        )

        #expect(scanned.contains { $0.menuTitle == "全局操作" })
        #expect(scanned.contains { $0.menuTitle == "Safari 动作" })
        #expect(scanned.contains { $0.menuTitle == "TextEdit 动作" })
        #expect(!scanned.contains { $0.menuTitle == "隐私应用动作" })
    }

    @Test("Batch detectConflictsForAllRules invokes providers once and matches per-rule results")
    func batchDetectConflictsInvokesProvidersOnce() {
        let ruleA = AppShortcutRule(
            appName: "Safari",
            bundleIdentifier: "com.apple.Safari",
            appPath: "/System/Applications/Safari.app",
            shortcut: KeyCombo(keyCode: 1, modifiers: .command), // ⌘S
            isEnabled: true
        )
        let ruleB = AppShortcutRule(
            appName: "Safari Duplicate",
            bundleIdentifier: "com.apple.Safari",
            appPath: "/System/Applications/Safari.app",
            shortcut: KeyCombo(keyCode: 1, modifiers: .command), // duplicate ⌘S
            isEnabled: true
        )
        let ruleC = AppShortcutRule(
            appName: "Notes",
            bundleIdentifier: "com.apple.Notes",
            appPath: "/System/Applications/Notes.app",
            shortcut: KeyCombo(keyCode: 45, modifiers: .hyper), // ⌃⌥⌘N
            isEnabled: true
        )

        final class Counter: @unchecked Sendable {
            var symbolicCalls = 0
            var appShortcutCalls = 0
            var capturedBundleIDs: Set<String> = []
        }
        let counter = Counter()

        let detector = ConflictDetector(
            symbolicHotKeysProvider: {
                counter.symbolicCalls += 1
                return [
                    SymbolicHotKeyEntry(
                        id: 64,
                        name: "Spotlight",
                        combo: KeyCombo(keyCode: 1, modifiers: .command)
                    )
                ]
            },
            appShortcutsProvider: { _, bundleIDs in
                counter.appShortcutCalls += 1
                counter.capturedBundleIDs = bundleIDs
                return [
                    CustomAppShortcut(
                        combo: KeyCombo(keyCode: 1, modifiers: .command),
                        menuTitle: "保存",
                        appName: "TextEdit"
                    )
                ]
            }
        )

        let rules = [ruleA, ruleB, ruleC]
        let batch = detector.detectConflictsForAllRules(rules, includeLiveAppMenus: false)

        #expect(counter.symbolicCalls == 1)
        #expect(counter.appShortcutCalls == 1)
        #expect(counter.capturedBundleIDs == ["com.apple.Safari", "com.apple.Notes"])
        #expect(batch.count == 3)

        for rule in rules {
            let single = detector.detectConflicts(
                for: rule.shortcut,
                existingRules: rules,
                excludingRuleID: rule.id,
                includeLiveAppMenus: false
            )
            #expect(batch[rule.id]?.map(\.title) == single.map(\.title))
            #expect(batch[rule.id]?.map(\.severity) == single.map(\.severity))
        }
        #expect(batch[ruleC.id]?.isEmpty == true)
    }

    @Test("Workspace rule includes both bundle IDs and uses displayTitle for duplicate conflicts")
    func workspaceRuleConflictIncludesBothBundleIDsAndDisplayTitle() {
        let workspaceRule = AppShortcutRule(
            appName: "Safari",
            bundleIdentifier: "com.apple.Safari",
            appPath: "/System/Applications/Safari.app",
            shortcut: KeyCombo(keyCode: 1, modifiers: .option), // ⌥S
            isEnabled: true,
            secondaryApp: SecondaryAppTarget(
                appName: "Notes",
                bundleIdentifier: "com.apple.Notes",
                appPath: "/System/Applications/Notes.app"
            ),
            splitLayout: .leftRight,
            splitRatio: 0.5
        )
        let newRule = AppShortcutRule(
            appName: "Terminal",
            bundleIdentifier: "com.apple.Terminal",
            appPath: "/System/Applications/Utilities/Terminal.app",
            shortcut: KeyCombo(keyCode: 1, modifiers: .option), // ⌥S
            isEnabled: true
        )

        final class Capture: @unchecked Sendable {
            var singleBundleIDs: Set<String> = []
            var batchBundleIDs: Set<String> = []
        }
        let capture = Capture()

        let singleDetector = ConflictDetector(
            symbolicHotKeysProvider: { [] },
            appShortcutsProvider: { _, bundleIDs in
                capture.singleBundleIDs = bundleIDs
                return []
            }
        )
        let conflicts = singleDetector.detectConflicts(
            for: KeyCombo(keyCode: 1, modifiers: .option),
            existingRules: [workspaceRule],
            excludingRuleID: newRule.id,
            includeLiveAppMenus: false
        )

        #expect(capture.singleBundleIDs == ["com.apple.Safari", "com.apple.Notes"])
        #expect(conflicts.count == 1)
        #expect(conflicts.first?.severity == .error)
        #expect(conflicts.first?.source == .internalRule)
        #expect(conflicts.first?.title == "与已有规则「Safari + Notes」重复")
        #expect(conflicts.first?.detail.contains("Safari + Notes") == true)
        #expect(conflicts.first?.appName == "Safari + Notes")

        let batchDetector = ConflictDetector(
            symbolicHotKeysProvider: { [] },
            appShortcutsProvider: { _, bundleIDs in
                capture.batchBundleIDs = bundleIDs
                return []
            }
        )
        let batch = batchDetector.detectConflictsForAllRules([workspaceRule, newRule], includeLiveAppMenus: false)
        #expect(capture.batchBundleIDs == ["com.apple.Safari", "com.apple.Notes", "com.apple.Terminal"])
        #expect(batch[newRule.id]?.first?.title == "与已有规则「Safari + Notes」重复")
        #expect(batch[workspaceRule.id]?.first?.title == "与已有规则「Terminal」重复")
    }

    @Test("Symlinked plist files are rejected cleanly by scanner and symbolic hotkey loader")
    func symlinkedPlistFilesAreRejected() throws {
        let tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("QordSymlinkTests-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let targetPrefsPlist = tempDir.appendingPathComponent("real-target.plist")
        let prefsPayload: [String: Any] = ["NSUserKeyEquivalents": ["隐藏测试": "@~h"]]
        try PropertyListSerialization.data(fromPropertyList: prefsPayload, format: .binary, options: 0)
            .write(to: targetPrefsPlist)

        let symlinkAppPlist = tempDir.appendingPathComponent("com.apple.Safari.plist")
        try FileManager.default.createSymbolicLink(at: symlinkAppPlist, withDestinationURL: targetPrefsPlist)

        let symlinkGlobalPlist = tempDir.appendingPathComponent(".GlobalPreferences.plist")
        try FileManager.default.createSymbolicLink(at: symlinkGlobalPlist, withDestinationURL: targetPrefsPlist)

        let scanned = AppShortcutsScanner.scanPreferenceShortcuts(
            preferencesDirectory: tempDir,
            targetBundleIDs: ["com.apple.Safari"]
        )
        #expect(scanned.isEmpty)

        let targetHotKeysPlist = tempDir.appendingPathComponent("real-hotkeys.plist")
        let hotKeysPayload: [String: Any] = [
            "AppleSymbolicHotKeys": [
                "64": [
                    "enabled": true,
                    "value": ["parameters": [32, 49, 1048576], "type": "standard"]
                ]
            ]
        ]
        try PropertyListSerialization.data(fromPropertyList: hotKeysPayload, format: .binary, options: 0)
            .write(to: targetHotKeysPlist)

        let symlinkHotKeysPlist = tempDir.appendingPathComponent("com.apple.symbolichotkeys.plist")
        try FileManager.default.createSymbolicLink(at: symlinkHotKeysPlist, withDestinationURL: targetHotKeysPlist)

        #expect(SymbolicHotKeysParser.loadEnabledHotKeys(fromPlistURL: symlinkHotKeysPlist).isEmpty)
        #expect(SymbolicHotKeysParser.loadEnabledHotKeys(fromPlistURL: targetHotKeysPlist).count == 1)
    }

    @Test("TCC-protected media and privacy bundle IDs are never scanned")
    func tccProtectedBundleIDsAreSkipped() throws {
        #expect(AppShortcutsScanner.isTCCProtectedBundleID("com.apple.Music"))
        #expect(AppShortcutsScanner.isTCCProtectedBundleID("com.apple.AMPLibraryAgent"))
        #expect(AppShortcutsScanner.isTCCProtectedBundleID("com.apple.amp.mediasharingd"))
        #expect(AppShortcutsScanner.isTCCProtectedBundleID("com.apple.TV"))
        #expect(AppShortcutsScanner.isTCCProtectedBundleID("com.apple.podcasts"))
        #expect(AppShortcutsScanner.isTCCProtectedBundleID("com.apple.Photos"))
        #expect(AppShortcutsScanner.isTCCProtectedBundleID("com.apple.AddressBook"))
        #expect(AppShortcutsScanner.isTCCProtectedBundleID("com.apple.iCal"))
        #expect(AppShortcutsScanner.isTCCProtectedBundleID("com.apple.reminders"))
        #expect(!AppShortcutsScanner.isTCCProtectedBundleID("com.apple.Safari"))
        #expect(!AppShortcutsScanner.isTCCProtectedBundleID("com.apple.TextEdit"))

        let tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("QordTCCGuardTests-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let musicPlist: [String: Any] = ["NSUserKeyEquivalents": ["播放": "~m"]]
        let photosPlist: [String: Any] = ["NSUserKeyEquivalents": ["相簿": "~p"]]
        let textEditPlist: [String: Any] = ["NSUserKeyEquivalents": ["纯文本": "~t"]]
        let universalAccessPlist: [String: Any] = [
            "com.apple.custommenu.apps": ["com.apple.Music", "com.apple.Photos", "com.apple.TextEdit"]
        ]

        try PropertyListSerialization.data(fromPropertyList: musicPlist, format: .binary, options: 0)
            .write(to: tempDir.appendingPathComponent("com.apple.Music.plist"))
        try PropertyListSerialization.data(fromPropertyList: photosPlist, format: .binary, options: 0)
            .write(to: tempDir.appendingPathComponent("com.apple.Photos.plist"))
        try PropertyListSerialization.data(fromPropertyList: textEditPlist, format: .binary, options: 0)
            .write(to: tempDir.appendingPathComponent("com.apple.TextEdit.plist"))
        try PropertyListSerialization.data(fromPropertyList: universalAccessPlist, format: .binary, options: 0)
            .write(to: tempDir.appendingPathComponent("com.apple.universalaccess.plist"))

        // Scoped scan even when Music & Photos are explicitly passed in targetBundleIDs and custommenu.apps
        let scoped = AppShortcutsScanner.scanPreferenceShortcuts(
            preferencesDirectory: tempDir,
            targetBundleIDs: ["com.apple.Music", "com.apple.Photos"]
        )
        #expect(scoped.map(\.menuTitle) == ["纯文本"])

        // Full directory scan also skips TCC-protected plists
        let full = AppShortcutsScanner.scanPreferenceShortcuts(preferencesDirectory: tempDir)
        #expect(full.map(\.menuTitle) == ["纯文本"])
    }

    @Test("AppCatalogScanner skips symlinked folders and protected user directories")
    func appCatalogScannerSkipsSymlinkedDirectories() throws {
        let rootDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("QordAppScan-\(UUID().uuidString)", isDirectory: true)
        let appsDir = rootDir.appendingPathComponent("Applications", isDirectory: true)
        let externalDir = rootDir.appendingPathComponent("ExternalMusicFolder", isDirectory: true)
        try FileManager.default.createDirectory(at: appsDir, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: externalDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: rootDir) }

        func createMockApp(in folder: URL, name: String, bundleID: String) throws {
            let contentsDir = folder
                .appendingPathComponent("\(name).app", isDirectory: true)
                .appendingPathComponent("Contents", isDirectory: true)
            try FileManager.default.createDirectory(at: contentsDir, withIntermediateDirectories: true)
            let info: [String: Any] = [
                "CFBundleIdentifier": bundleID,
                "CFBundleName": name,
                "CFBundlePackageType": "APPL"
            ]
            let data = try PropertyListSerialization.data(fromPropertyList: info, format: .xml, options: 0)
            try data.write(to: contentsDir.appendingPathComponent("Info.plist"))
        }

        try createMockApp(in: appsDir, name: "SafeTool", bundleID: "com.example.SafeTool")
        try createMockApp(in: externalDir, name: "HiddenMediaApp", bundleID: "com.example.HiddenMediaApp")

        // Create a symlinked directory inside Applications pointing to ExternalMusicFolder
        try FileManager.default.createSymbolicLink(
            at: appsDir.appendingPathComponent("LinkedFolder"),
            withDestinationURL: externalDir
        )

        let discovered = AppCatalogScanner.scanApps(in: [appsDir], includePinnedFinder: false)
        #expect(discovered.map(\.bundleIdentifier) == ["com.example.SafeTool"])
    }
}
