import AppKit
import CoreGraphics
import Foundation
import IOKit.hidsystem
import Testing
@testable import Qord

// MARK: - Mocks for AppSwitcherCore

private final class MockRunningApp: RunningAppRepresentable {
    var bundleIdentifier: String?
    var processIdentifier: pid_t
    var isHidden: Bool
    var isActive: Bool
    var isTerminated: Bool

    var hideCallCount = 0
    var hideReturnValue = true
    var unhideCallCount = 0
    var activateCallCount = 0
    var lastActivateOptions: NSApplication.ActivationOptions?
    var activateReturnValue = true

    init(
        bundleIdentifier: String?,
        processIdentifier: pid_t = 1234,
        isHidden: Bool = false,
        isActive: Bool = false,
        isTerminated: Bool = false
    ) {
        self.bundleIdentifier = bundleIdentifier
        self.processIdentifier = processIdentifier
        self.isHidden = isHidden
        self.isActive = isActive
        self.isTerminated = isTerminated
    }

    func hide() -> Bool {
        hideCallCount += 1
        if hideReturnValue {
            isHidden = true
            isActive = false
        }
        return hideReturnValue
    }

    func unhide() -> Bool {
        unhideCallCount += 1
        isHidden = false
        return true
    }

    func activate(options: NSApplication.ActivationOptions) -> Bool {
        activateCallCount += 1
        lastActivateOptions = options
        if activateReturnValue {
            isActive = true
        }
        return activateReturnValue
    }
}

private final class MockWorkspace: WorkspaceControlling {
    var frontmostApplication: RunningAppRepresentable?
    var appsByBundleID: [String: [RunningAppRepresentable]] = [:]
    var resolvedURLs: [String: URL] = [:]
    var visibleWindowMap: [pid_t: Bool] = [:]
    var openedURLs: [(url: URL, activates: Bool)] = []
    var openedFinderCustomPaths: [String?] = []
    var openNewFinderWindowCount: Int { openedFinderCustomPaths.count }
    var hideFinderWindowsFallbackCount = 0
    var isTiledResult = false
    var arrangedWorkspaces: [(primary: String, secondary: String, layout: WorkspaceSplitLayout, ratio: Double)] = []

    func runningApplications(withBundleIdentifier bundleIdentifier: String) -> [RunningAppRepresentable] {
        appsByBundleID[bundleIdentifier] ?? []
    }

    func applicationURL(forBundleIdentifier bundleIdentifier: String, fallbackPath: String) -> URL? {
        if let mapped = resolvedURLs[bundleIdentifier] {
            return mapped
        }
        if !fallbackPath.isEmpty {
            return URL(fileURLWithPath: fallbackPath)
        }
        return nil
    }

    func hasVisibleWindow(for app: RunningAppRepresentable) -> Bool {
        visibleWindowMap[app.processIdentifier] ?? true
    }

    func openApplication(at url: URL, activates: Bool) {
        openedURLs.append((url: url, activates: activates))
    }

    func openFinderWindow(customDirectoryPath: String?) {
        openedFinderCustomPaths.append(customDirectoryPath)
    }

    func hideFinderWindowsFallback(for app: RunningAppRepresentable) {
        hideFinderWindowsFallbackCount += 1
    }

    func isWorkspaceCurrentlyTiled(
        primaryApp: RunningAppRepresentable,
        secondaryApp: RunningAppRepresentable,
        layout: WorkspaceSplitLayout,
        ratio: Double
    ) -> Bool {
        isTiledResult
    }

    func arrangeWorkspaceWindows(
        primaryBundleID: String,
        secondaryBundleID: String,
        layout: WorkspaceSplitLayout,
        ratio: Double
    ) {
        arrangedWorkspaces.append((primaryBundleID, secondaryBundleID, layout, ratio))
    }
}

// MARK: - Tests

@Suite("CoreEngineTests")
struct CoreEngineTests {
    // MARK: ShortcutModels

    @Test func keyModifiersSymbolsAndFlagsConversion() {
        let modifiers: KeyModifiers = [.command, .control, .shift, .option]
        #expect(modifiers.displaySymbols == "⌃⌥⇧⌘")

        #expect(KeyModifiers.hyper == [.control, .option, .shift, .command])
        #expect(KeyModifiers.hyper.displaySymbols == "⌃⌥⇧⌘")

        let cgFlags = KeyModifiers.hyper.cgEventFlags
        #expect(cgFlags.contains(.maskControl))
        #expect(cgFlags.contains(.maskAlternate))
        #expect(cgFlags.contains(.maskShift))
        #expect(cgFlags.contains(.maskCommand))
        #expect(KeyModifiers(cgEventFlags: cgFlags) == .hyper)

        let nsFlags = KeyModifiers([.option, .shift]).nsEventModifierFlags
        #expect(nsFlags.contains(.option))
        #expect(nsFlags.contains(.shift))
        #expect(!nsFlags.contains(.command))
        #expect(KeyModifiers(nsEventModifierFlags: nsFlags) == [.option, .shift])

        // modifierCount, isValidHyperSelection, and leftKeyDescriptions
        #expect(KeyModifiers().modifierCount == 0)
        #expect(!KeyModifiers().isValidHyperSelection)
        #expect(KeyModifiers([.control, .option]).modifierCount == 2)
        #expect(!KeyModifiers([.control, .option]).isValidHyperSelection)

        let threeMod: KeyModifiers = [.control, .option, .command]
        #expect(threeMod.modifierCount == 3)
        #expect(threeMod.isValidHyperSelection)
        #expect(threeMod.leftKeyDescriptions == "Left ⌃ + Left ⌥ + Left ⌘")

        #expect(KeyModifiers.hyper.modifierCount == 4)
        #expect(KeyModifiers.hyper.isValidHyperSelection)
        #expect(KeyModifiers.hyper.leftKeyDescriptions == "Left ⇧ + Left ⌃ + Left ⌥ + Left ⌘")
    }

    @Test func keyCodeCatalogAllLettersAndDigits() {
        let letters = "abcdefghijklmnopqrstuvwxyz"
        for ch in letters {
            let s = String(ch)
            let code = KeyCodeCatalog.keyCode(forCharacter: s)
            #expect(code != nil, "Missing keyCode for letter \(s)")
            if let code {
                #expect(KeyCodeCatalog.isLetterOrDigit(code))
                #expect(KeyCodeCatalog.character(for: code) == s)
                #expect(KeyCodeCatalog.displayName(for: code) == s.uppercased())
                #expect(KeyCodeCatalog.keyCode(forCharacter: s.uppercased()) == code)
            }
        }

        let digits = "0123456789"
        for ch in digits {
            let s = String(ch)
            let code = KeyCodeCatalog.keyCode(forCharacter: s)
            #expect(code != nil, "Missing keyCode for digit \(s)")
            if let code {
                #expect(KeyCodeCatalog.isLetterOrDigit(code))
                #expect(KeyCodeCatalog.character(for: code) == s)
                #expect(KeyCodeCatalog.displayName(for: code) == s)
            }
        }

        #expect(KeyCodeCatalog.capsLockMappedF18KeyCode == 79)
        #expect(!KeyCodeCatalog.isLetterOrDigit(79))
        #expect(!KeyCodeCatalog.isLetterOrDigit(49)) // Space
        #expect(KeyCodeCatalog.displayName(for: 79) == "F18")
    }

    @Test func keyComboValidationAndDisplayString() {
        let singleModCombo = KeyCombo(keyCode: 1, modifiers: .option)
        #expect(singleModCombo.keyDisplayName == "S")
        #expect(singleModCombo.displayString == "⌥S")
        #expect(singleModCombo.isValidForAppShortcut)

        let twoModCombo = KeyCombo(keyCode: 1, modifiers: [.control, .option])
        #expect(twoModCombo.displayString == "⌃⌥S")
        #expect(twoModCombo.isValidForAppShortcut)

        let threeModCombo = KeyCombo(keyCode: 1, modifiers: [.control, .option, .command])
        #expect(threeModCombo.displayString == "⌃⌥⌘S")
        #expect(!threeModCombo.isValidForAppShortcut)

        let hyperCombo = KeyCombo(keyCode: 1, modifiers: .hyper)
        #expect(hyperCombo.displayString == "⌃⌥⇧⌘S")
        #expect(!hyperCombo.isValidForAppShortcut)

        let noModifierCombo = KeyCombo(keyCode: 1, modifiers: [])
        #expect(!noModifierCombo.isValidForAppShortcut)

        let nonAlnumCombo = KeyCombo(keyCode: 49, modifiers: .command)
        #expect(!nonAlnumCombo.isValidForAppShortcut)
    }

    @Test func defaultSafariAndFinderConstants() {
        #expect(AppShortcutRule.finderBundleIdentifier == "com.apple.finder")
        #expect(AppShortcutRule.finderAppPath == "/System/Library/CoreServices/Finder.app")

        let safari = AppShortcutRule.defaultSafariRule()
        #expect(safari.bundleIdentifier == "com.apple.Safari")
        #expect(safari.appPath != "/System/Applications/Safari.app")
        #expect(FileManager.default.fileExists(atPath: safari.appPath))
        #expect(!safari.isFinder)
        #expect(safari.displayTargetFolder == nil)
    }

    @Test func appShortcutRuleCustomTargetPathCodableAndDisplay() throws {
        // 1. Backward-compatible decoding when customTargetPath is omitted in legacy JSON
        let legacyJSON = """
        {
          "appName": "访达",
          "appPath": "/System/Library/CoreServices/Finder.app",
          "bundleIdentifier": "com.apple.finder",
          "id": "11111111-1111-1111-1111-111111111111",
          "isEnabled": true,
          "shortcut": {
            "keyCode": 3,
            "modifiers": 15
          }
        }
        """
        let decodedLegacy = try JSONDecoder().decode(AppShortcutRule.self, from: Data(legacyJSON.utf8))
        #expect(decodedLegacy.isFinder)
        #expect(decodedLegacy.customTargetPath == nil)
        #expect(decodedLegacy.displayTargetFolder == nil)

        // 2. Encoding/decoding with customTargetPath and displayTargetFolder abbreviation
        let homeDownloads = FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Downloads")
            .path
        let finderRule = AppShortcutRule(
            appName: "访达",
            bundleIdentifier: AppShortcutRule.finderBundleIdentifier,
            appPath: AppShortcutRule.finderAppPath,
            shortcut: KeyCombo(keyCode: 3, modifiers: .hyper),
            customTargetPath: homeDownloads
        )
        #expect(finderRule.isFinder)
        #expect(finderRule.displayTargetFolder == "~/Downloads")

        let encoded = try JSONEncoder().encode(finderRule)
        let decoded = try JSONDecoder().decode(AppShortcutRule.self, from: encoded)
        #expect(decoded.customTargetPath == homeDownloads)
        #expect(decoded.displayTargetFolder == "~/Downloads")

        let tildeRule = AppShortcutRule(
            appName: "访达",
            bundleIdentifier: AppShortcutRule.finderBundleIdentifier,
            appPath: AppShortcutRule.finderAppPath,
            shortcut: KeyCombo(keyCode: 3, modifiers: .hyper),
            customTargetPath: "  ~/Downloads  "
        )
        #expect(tildeRule.displayTargetFolder == "~/Downloads")
    }

    // MARK: ConfigStore

    @Test @MainActor func configStoreDefaultsAndCRUDPersistenceAndPermissions() throws {
        let tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("QordTests-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let nestedDir = tempDir.appendingPathComponent("ConfigDir", isDirectory: true)
        let configURL = nestedDir.appendingPathComponent("config.json")
        let store = ConfigStore(configURL: configURL)

        // Default Safari rule populated and saved on first run
        #expect(store.config.hyperKeyEnabled)
        #expect(store.config.rules.count == 1)
        #expect(store.config.rules.first?.bundleIdentifier == "com.apple.Safari")
        #expect(store.config.rules.first?.shortcut == KeyCombo(keyCode: 1, modifiers: .option))
        #expect(FileManager.default.fileExists(atPath: configURL.path))

        // Verify directory (0o700) and file (0o600) POSIX permissions
        let dirAttrs = try FileManager.default.attributesOfItem(atPath: nestedDir.path)
        let dirPerms = (dirAttrs[.posixPermissions] as? NSNumber)?.intValue
        #expect(dirPerms == 0o700)

        let fileAttrs = try FileManager.default.attributesOfItem(atPath: configURL.path)
        let filePerms = (fileAttrs[.posixPermissions] as? NSNumber)?.intValue
        #expect(filePerms == 0o600)

        // Add rule
        let notesRule = AppShortcutRule(
            appName: "Notes",
            bundleIdentifier: "com.apple.Notes",
            appPath: "/System/Applications/Notes.app",
            shortcut: KeyCombo(keyCode: 45, modifiers: .hyper)
        )
        store.addRule(notesRule)
        #expect(store.config.rules.count == 2)

        // Update rule
        var updatedNotes = notesRule
        updatedNotes.isEnabled = false
        updatedNotes.shortcut = KeyCombo(keyCode: 37, modifiers: [.control, .option, .command])
        store.updateRule(updatedNotes)
        #expect(store.config.rules.last?.isEnabled == false)
        #expect(store.config.rules.last?.shortcut == KeyCombo(keyCode: 37, modifiers: [.control, .option, .command]))

        // Toggle hyperKeyEnabled
        store.setHyperKeyEnabled(false)
        #expect(!store.config.hyperKeyEnabled)

        // Update hyperModifiers (invalid <3 ignored, valid 3-mod persisted)
        store.setHyperModifiers([.control, .option])
        #expect(store.config.hyperModifiers == .hyper)
        let customThreeMod: KeyModifiers = [.control, .option, .command]
        store.setHyperModifiers(customThreeMod)
        #expect(store.config.hyperModifiers == customThreeMod)

        // Reload from disk in fresh instance
        let reloaded = ConfigStore(configURL: configURL)
        #expect(!reloaded.config.hyperKeyEnabled)
        #expect(reloaded.config.hyperModifiers == customThreeMod)
        #expect(reloaded.config.rules.count == 2)
        #expect(reloaded.config.rules.last?.id == notesRule.id)
        #expect(reloaded.config.rules.last?.isEnabled == false)

        // Delete rule
        reloaded.deleteRule(id: notesRule.id)
        #expect(reloaded.config.rules.count == 1)

        let reloadedAfterDelete = ConfigStore(configURL: configURL)
        #expect(reloadedAfterDelete.config.rules.count == 1)
    }

    @Test @MainActor func configStoreAutoHealsStaleSafariPathWhilePreservingRules() throws {
        let tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("QordHeal-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: tempDir) }
        try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)

        let safariRuleID = UUID()
        let finderRuleID = UUID()
        let staleSafariRule = AppShortcutRule(
            id: safariRuleID,
            appName: "Safari",
            bundleIdentifier: "com.apple.Safari",
            appPath: "/System/Applications/Safari.app",
            shortcut: KeyCombo(keyCode: 1, modifiers: .option),
            isEnabled: true
        )
        let finderRule = AppShortcutRule(
            id: finderRuleID,
            appName: "访达",
            bundleIdentifier: AppShortcutRule.finderBundleIdentifier,
            appPath: AppShortcutRule.finderAppPath,
            shortcut: KeyCombo(keyCode: 3, modifiers: .hyper),
            isEnabled: true
        )

        // 1. Pure healRulePaths test with deterministic resolver
        let cryptexPath = "/System/Volumes/Preboot/Cryptexes/App/System/Applications/Safari.app"
        let healed = ConfigStore.healRulePaths([staleSafariRule, finderRule]) { bundleID in
            if bundleID == "com.apple.Safari" { return cryptexPath }
            return nil
        }
        #expect(healed.didChange)
        #expect(healed.rules.count == 2)
        #expect(healed.rules[0].id == safariRuleID)
        #expect(healed.rules[0].shortcut == KeyCombo(keyCode: 1, modifiers: .option))
        #expect(healed.rules[0].appPath == cryptexPath)
        #expect(healed.rules[1].id == finderRuleID)
        #expect(healed.rules[1].appPath == AppShortcutRule.finderAppPath)

        // 2. Real ConfigStore load auto-heals and persists stale Safari path
        let configURL = tempDir.appendingPathComponent("config.json")
        let initialConfig = AppConfig(hyperKeyEnabled: false, rules: [staleSafariRule, finderRule])
        let data = try JSONEncoder().encode(initialConfig)
        try data.write(to: configURL)

        let store = ConfigStore(configURL: configURL)
        #expect(!store.config.hyperKeyEnabled)
        #expect(store.config.rules.count == 2)
        #expect(store.config.rules[0].id == safariRuleID)
        #expect(store.config.rules[0].appPath != "/System/Applications/Safari.app")
        #expect(FileManager.default.fileExists(atPath: store.config.rules[0].appPath))
        #expect(store.config.rules[1] == finderRule)
    }

    @Test @MainActor func configStoreRejectsOversizedConfigFile() throws {
        let tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("QordOversized-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: tempDir) }
        try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)

        let configURL = tempDir.appendingPathComponent("config.json")
        let oversizedData = Data(repeating: 0x20, count: ConfigStore.maxConfigFileBytes + 64)
        try oversizedData.write(to: configURL)

        let store = ConfigStore(configURL: configURL)
        #expect(store.config.hyperKeyEnabled)
        #expect(store.config.rules.count == 1)
    }

    @Test @MainActor func configStoreMigratesLegacyConfigWhenPrimaryMissing() throws {
        let tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("QordLegacyMigrate-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let legacyDir = tempDir.appendingPathComponent("HyperSwitcher", isDirectory: true)
        try FileManager.default.createDirectory(at: legacyDir, withIntermediateDirectories: true)
        let legacyURL = legacyDir.appendingPathComponent("config.json")

        let customRule = AppShortcutRule(
            appName: "Notes",
            bundleIdentifier: "com.apple.Notes",
            appPath: "/System/Applications/Notes.app",
            shortcut: KeyCombo(keyCode: 45, modifiers: .option),
            isEnabled: true
        )
        let legacyConfig = AppConfig(
            hyperKeyEnabled: false,
            hyperModifiers: [.control, .option, .command],
            rules: [customRule]
        )
        try JSONEncoder().encode(legacyConfig).write(to: legacyURL)

        let qordDir = tempDir.appendingPathComponent("Qord", isDirectory: true)
        let qordURL = qordDir.appendingPathComponent("config.json")

        // First launch migrates legacy config into Qord/config.json with 0700/0600 permissions
        let migratedStore = ConfigStore(configURL: qordURL, legacyConfigURL: legacyURL)
        #expect(!migratedStore.config.hyperKeyEnabled)
        #expect(migratedStore.config.hyperModifiers == [.control, .option, .command])
        #expect(migratedStore.config.rules.map(\.bundleIdentifier) == ["com.apple.Notes"])
        #expect(FileManager.default.fileExists(atPath: qordURL.path))

        // Subsequent updates only touch Qord/config.json and are not overwritten by legacy file
        migratedStore.setHyperKeyEnabled(true)
        let secondLaunch = ConfigStore(configURL: qordURL, legacyConfigURL: legacyURL)
        #expect(secondLaunch.config.hyperKeyEnabled)
    }

    // MARK: HidutilManager Parser & Preservation

    @Test func hidutilOutputParsing() {
        let mappedOutput = """
        RegistryID  Key                   Value
        1000008c0   UserKeyMapping   (
            {
                HIDKeyboardModifierMappingDst = 30064771181;
                HIDKeyboardModifierMappingSrc = 30064771129;
            }
        )
        """
        #expect(HidutilManager.parseIsCapsLockMappedToF18(output: mappedOutput))

        let mappedHexOutput = """
        HIDKeyboardModifierMappingSrc = 0x700000039;
        HIDKeyboardModifierMappingDst = 0x70000006D;
        """
        #expect(!HidutilManager.parseIsCapsLockMappedToF18(output: mappedHexOutput))

        let wrappedHexOutput = """
        {
            HIDKeyboardModifierMappingSrc = 0x700000039;
            HIDKeyboardModifierMappingDst = 0x70000006D;
        }
        """
        #expect(HidutilManager.parseIsCapsLockMappedToF18(output: wrappedHexOutput))

        let emptyOutput = """
        RegistryID  Key                   Value
        1000008c0   UserKeyMapping   (null)
        """
        #expect(!HidutilManager.parseIsCapsLockMappedToF18(output: emptyOutput))
    }

    @Test func hidutilPreservesExistingNonCapsLockMappingsOnMergeAndRemove() {
        let escUsage: UInt64 = 0x700000029   // 30064771113
        let graveUsage: UInt64 = 0x700000035 // 30064771125
        let f12Usage: UInt64 = 0x700000045   // 30064771141

        let rawOutput = """
        RegistryID  Key                   Value
        1000008c0   UserKeyMapping   (
            {
                HIDKeyboardModifierMappingDst = 30064771125;
                HIDKeyboardModifierMappingSrc = 30064771113;
            },
            {
                HIDKeyboardModifierMappingDst = 30064771141;
                HIDKeyboardModifierMappingSrc = 30064771129;
            }
        )
        """

        let parsed = HidutilManager.parseExistingMappings(output: rawOutput)
        #expect(parsed.count == 2)
        #expect(parsed[0][HidutilManager.srcKey] == escUsage)
        #expect(parsed[0][HidutilManager.dstKey] == graveUsage)
        #expect(parsed[1][HidutilManager.srcKey] == HidutilManager.capsLockHIDUsage)
        #expect(parsed[1][HidutilManager.dstKey] == f12Usage)

        // Merging preserves Esc <-> Grave while replacing old CapsLock mapping with F18
        let merged = HidutilManager.mergeCapsLockMapping(into: parsed)
        #expect(merged.count == 2)
        #expect(merged[0][HidutilManager.srcKey] == escUsage)
        #expect(merged[0][HidutilManager.dstKey] == graveUsage)
        #expect(merged[1][HidutilManager.srcKey] == HidutilManager.capsLockHIDUsage)
        #expect(merged[1][HidutilManager.dstKey] == HidutilManager.f18HIDUsage)

        // Removing CapsLock mapping leaves Esc <-> Grave untouched
        let removed = HidutilManager.removeCapsLockMapping(from: merged)
        #expect(removed.count == 1)
        #expect(removed[0][HidutilManager.srcKey] == escUsage)
        #expect(removed[0][HidutilManager.dstKey] == graveUsage)
    }

    // MARK: HyperKeyStateMachine

    @Test func hyperKeyStateMachineDownAutorepeatUp() {
        let sm = HyperKeyStateMachine(hyperKeyEnabled: true)
        #expect(!sm.isHyperPressed)

        // Verify Hyper CGEventFlags include all 4 standard modifiers + left-side device flags only
        let leftShiftFlag = CGEventFlags(rawValue: UInt64(NX_DEVICELSHIFTKEYMASK))
        let leftControlFlag = CGEventFlags(rawValue: UInt64(NX_DEVICELCTLKEYMASK))
        let leftOptionFlag = CGEventFlags(rawValue: UInt64(NX_DEVICELALTKEYMASK))
        let leftCommandFlag = CGEventFlags(rawValue: UInt64(NX_DEVICELCMDKEYMASK))
        let rightShiftFlag = CGEventFlags(rawValue: UInt64(NX_DEVICERSHIFTKEYMASK))
        let rightControlFlag = CGEventFlags(rawValue: UInt64(NX_DEVICERCTLKEYMASK))
        let rightOptionFlag = CGEventFlags(rawValue: UInt64(NX_DEVICERALTKEYMASK))
        let rightCommandFlag = CGEventFlags(rawValue: UInt64(NX_DEVICERCMDKEYMASK))

        #expect(HyperKeyStateMachine.hyperCGFlags.contains(.maskShift))
        #expect(HyperKeyStateMachine.hyperCGFlags.contains(.maskControl))
        #expect(HyperKeyStateMachine.hyperCGFlags.contains(.maskAlternate))
        #expect(HyperKeyStateMachine.hyperCGFlags.contains(.maskCommand))
        #expect(HyperKeyStateMachine.hyperCGFlags.contains(leftShiftFlag))
        #expect(HyperKeyStateMachine.hyperCGFlags.contains(leftControlFlag))
        #expect(HyperKeyStateMachine.hyperCGFlags.contains(leftOptionFlag))
        #expect(HyperKeyStateMachine.hyperCGFlags.contains(leftCommandFlag))
        #expect(!HyperKeyStateMachine.hyperCGFlags.contains(rightShiftFlag))
        #expect(!HyperKeyStateMachine.hyperCGFlags.contains(rightControlFlag))
        #expect(!HyperKeyStateMachine.hyperCGFlags.contains(rightOptionFlag))
        #expect(!HyperKeyStateMachine.hyperCGFlags.contains(rightCommandFlag))
        #expect(!HyperKeyStateMachine.hyperCGFlags.contains(.maskSecondaryFn))

        // 1. F18 keyDown -> consumes, injects ⌃⌥⇧⌘ + Left device flags, transitions to true
        let down = sm.processEvent(
            type: .keyDown,
            keyCode: 79,
            flags: [],
            isAutorepeat: false,
            userData: 0
        )
        #expect(down.consumeEvent)
        #expect(down.hyperStateChanged == true)
        #expect(down.syntheticFlagsEventFlags == HyperKeyStateMachine.hyperCGFlags)
        #expect(sm.isHyperPressed)

        // 2. F18 autorepeat -> consumes, no duplicate transition or synthetic flags
        let repeatDown = sm.processEvent(
            type: .keyDown,
            keyCode: 79,
            flags: HyperKeyStateMachine.hyperCGFlags,
            isAutorepeat: true,
            userData: 0
        )
        #expect(repeatDown.consumeEvent)
        #expect(repeatDown.hyperStateChanged == nil)
        #expect(repeatDown.syntheticFlagsEventFlags == nil)

        // 3. Regular key 'S' pressed while Hyper held -> injects hyper flags into event
        let keyS = sm.processEvent(
            type: .keyDown,
            keyCode: 1,
            flags: [],
            isAutorepeat: false,
            userData: 0,
            isPhysicalHyperKeyDown: true
        )
        #expect(!keyS.consumeEvent)
        #expect(keyS.modifiedFlags == HyperKeyStateMachine.hyperCGFlags)
        #expect(keyS.effectiveModifiersForShortcutMatching == .hyper)

        // 4. F18 keyUp -> consumes, releases injected flags, transitions to false
        let up = sm.processEvent(
            type: .keyUp,
            keyCode: 79,
            flags: HyperKeyStateMachine.hyperCGFlags,
            isAutorepeat: false,
            userData: 0
        )
        #expect(up.consumeEvent)
        #expect(up.hyperStateChanged == false)
        #expect(up.syntheticFlagsEventFlags == CGEventFlags())
        #expect(!sm.isHyperPressed)
    }

    @Test func hyperKeyStateMachinePreservesPhysicalModifiersAndIgnoresSyntheticUserData() {
        let sm = HyperKeyStateMachine(hyperKeyEnabled: true)
        let rightShiftFlag = CGEventFlags(rawValue: UInt64(NX_DEVICERSHIFTKEYMASK))
        let physicalRightShiftAndCmd: CGEventFlags = [.maskShift, rightShiftFlag, .maskCommand]

        // Physical Right Shift + Command already held when F18 goes down
        let down = sm.processEvent(
            type: .keyDown,
            keyCode: 79,
            flags: physicalRightShiftAndCmd,
            isAutorepeat: false,
            userData: 0
        )
        #expect(
            down.syntheticFlagsEventFlags == HyperKeyStateMachine.hyperCGFlags.union(physicalRightShiftAndCmd)
        )

        // Regular key 'S' while holding Right Shift + Hyper -> effective modifiers = [.control, .option, .shift, .command]
        let keyS = sm.processEvent(
            type: .keyDown,
            keyCode: 1,
            flags: [.maskShift, rightShiftFlag],
            isAutorepeat: false,
            userData: 0
        )
        #expect(keyS.effectiveModifiersForShortcutMatching == [.control, .option, .shift, .command])
        #expect(keyS.modifiedFlags == HyperKeyStateMachine.hyperCGFlags.union([.maskShift, rightShiftFlag]))

        // F18 keyUp while physical Right Shift + Command are STILL held -> physical Right Shift & Command preserved!
        let up = sm.processEvent(
            type: .keyUp,
            keyCode: 79,
            flags: HyperKeyStateMachine.hyperCGFlags.union(physicalRightShiftAndCmd),
            isAutorepeat: false,
            userData: 0
        )
        #expect(up.syntheticFlagsEventFlags == physicalRightShiftAndCmd)
        #expect(up.syntheticFlagsEventFlags?.contains(rightShiftFlag) == true)
        #expect(up.syntheticFlagsEventFlags?.contains(.maskShift) == true)
        #expect(!sm.isHyperPressed)

        // Synthetic event tagged with 0x4859504552 is ignored untouched
        let synthetic = sm.processEvent(
            type: .flagsChanged,
            keyCode: 0,
            flags: HyperKeyStateMachine.hyperCGFlags,
            isAutorepeat: false,
            userData: HyperKeyStateMachine.syntheticEventUserData
        )
        #expect(!synthetic.consumeEvent)
        #expect(synthetic.modifiedFlags == nil)
        #expect(synthetic.syntheticFlagsEventFlags == nil)
        #expect(synthetic.hyperStateChanged == nil)
    }

    @Test func hyperKeyStateMachineSelfHealsWhenPhysicalHyperKeyIsUp() {
        let sm = HyperKeyStateMachine(hyperKeyEnabled: true)
        _ = sm.processEvent(type: .keyDown, keyCode: 79, flags: [], isAutorepeat: false, userData: 0)
        #expect(sm.isHyperPressed)

        // Missed F18 keyUp; next non-F18 keyDown arrives with isPhysicalHyperKeyDown == false
        let healed = sm.processEvent(
            type: .keyDown,
            keyCode: 1,
            flags: HyperKeyStateMachine.hyperCGFlags,
            isAutorepeat: false,
            userData: 0,
            isPhysicalHyperKeyDown: false
        )
        #expect(!sm.isHyperPressed)
        #expect(!healed.consumeEvent)
        #expect(healed.hyperStateChanged == false)
        #expect(healed.syntheticFlagsEventFlags == CGEventFlags())
        #expect(healed.modifiedFlags == CGEventFlags())
        #expect(healed.effectiveModifiersForShortcutMatching == [])
    }

    @Test func hyperKeyStateMachineDisableWhilePressedResetsState() {
        let sm = HyperKeyStateMachine(hyperKeyEnabled: true)
        _ = sm.processEvent(type: .keyDown, keyCode: 79, flags: [], isAutorepeat: false, userData: 0)
        #expect(sm.isHyperPressed)

        let reset = sm.setHyperKeyEnabled(false)
        #expect(reset != nil)
        #expect(reset?.hyperStateChanged == false)
        #expect(reset?.syntheticFlagsEventFlags == CGEventFlags())
        #expect(!sm.isHyperPressed)

        // F18 is passed through when disabled
        let disabledDown = sm.processEvent(type: .keyDown, keyCode: 79, flags: [], isAutorepeat: false, userData: 0)
        #expect(!disabledDown.consumeEvent)
    }

    @Test func hyperKeyStateMachineStripsSecondaryFnAndNonStandardFlagsOnF18() {
        let sm = HyperKeyStateMachine(hyperKeyEnabled: true)
        let rightShiftFlag = CGEventFlags(rawValue: UInt64(NX_DEVICERSHIFTKEYMASK))

        // 1. Standalone F18 down/up carrying macOS .maskSecondaryFn and .maskNonCoalesced
        let down = sm.processEvent(
            type: .keyDown,
            keyCode: 79,
            flags: [.maskSecondaryFn, .maskNonCoalesced],
            isAutorepeat: false,
            userData: 0
        )
        #expect(down.consumeEvent)
        #expect(down.syntheticFlagsEventFlags == HyperKeyStateMachine.hyperCGFlags)
        #expect(!(down.syntheticFlagsEventFlags?.contains(.maskSecondaryFn) ?? true))
        #expect(!(down.syntheticFlagsEventFlags?.contains(.maskNonCoalesced) ?? true))

        let up = sm.processEvent(
            type: .keyUp,
            keyCode: 79,
            flags: HyperKeyStateMachine.hyperCGFlags.union([.maskSecondaryFn, .maskNonCoalesced]),
            isAutorepeat: false,
            userData: 0
        )
        #expect(up.consumeEvent)
        #expect(up.syntheticFlagsEventFlags == CGEventFlags())
        #expect(!(up.syntheticFlagsEventFlags?.contains(.maskSecondaryFn) ?? true))

        // 2. F18 down/up with physical Right Shift + .maskSecondaryFn preserves Right Shift only
        let downWithRightShift = sm.processEvent(
            type: .keyDown,
            keyCode: 79,
            flags: [.maskSecondaryFn, .maskShift, rightShiftFlag],
            isAutorepeat: false,
            userData: 0
        )
        #expect(downWithRightShift.syntheticFlagsEventFlags == HyperKeyStateMachine.hyperCGFlags.union([.maskShift, rightShiftFlag]))
        #expect(!(downWithRightShift.syntheticFlagsEventFlags?.contains(.maskSecondaryFn) ?? true))

        let upWithRightShift = sm.processEvent(
            type: .keyUp,
            keyCode: 79,
            flags: HyperKeyStateMachine.hyperCGFlags.union([.maskSecondaryFn, .maskShift, rightShiftFlag]),
            isAutorepeat: false,
            userData: 0
        )
        #expect(upWithRightShift.syntheticFlagsEventFlags == [.maskShift, rightShiftFlag])
        #expect(!(upWithRightShift.syntheticFlagsEventFlags?.contains(.maskSecondaryFn) ?? true))

        // 3. Self-healing reset path also strips .maskSecondaryFn from synthetic release flags
        _ = sm.processEvent(
            type: .keyDown,
            keyCode: 79,
            flags: [.maskSecondaryFn],
            isAutorepeat: false,
            userData: 0
        )
        let healed = sm.processEvent(
            type: .keyDown,
            keyCode: 1,
            flags: HyperKeyStateMachine.hyperCGFlags.union([.maskSecondaryFn]),
            isAutorepeat: false,
            userData: 0,
            isPhysicalHyperKeyDown: false
        )
        #expect(healed.syntheticFlagsEventFlags == CGEventFlags())
        #expect(!(healed.syntheticFlagsEventFlags?.contains(.maskSecondaryFn) ?? true))
    }

    @Test func appConfigHyperModifiersCodableAndCustomStateMachine() throws {
        // 1. Legacy AppConfig JSON without hyperModifiers defaults to .hyper
        let legacyConfigJSON = """
        {
          "hyperKeyEnabled": true,
          "rules": []
        }
        """
        let decodedLegacy = try JSONDecoder().decode(AppConfig.self, from: Data(legacyConfigJSON.utf8))
        #expect(decodedLegacy.hyperModifiers == .hyper)

        // 2. Invalid (< 3 modifiers) hyperModifiers in JSON falls back to .hyper
        let invalidModifiersJSON = """
        {
          "hyperKeyEnabled": true,
          "hyperModifiers": 3,
          "rules": []
        }
        """
        let decodedInvalid = try JSONDecoder().decode(AppConfig.self, from: Data(invalidModifiersJSON.utf8))
        #expect(decodedInvalid.hyperModifiers == .hyper)

        // 3. Valid 3-modifier AppConfig round-trip
        let threeModConfig = AppConfig(hyperKeyEnabled: true, hyperModifiers: [.control, .option, .command], rules: [])
        let encoded = try JSONEncoder().encode(threeModConfig)
        let decodedThree = try JSONDecoder().decode(AppConfig.self, from: encoded)
        #expect(decodedThree.hyperModifiers == [.control, .option, .command])

        // 4. HyperKeyStateMachine with custom 3-modifier [.control, .option, .command] (no .shift)
        let leftShiftFlag = CGEventFlags(rawValue: UInt64(NX_DEVICELSHIFTKEYMASK))
        let leftOptionFlag = CGEventFlags(rawValue: UInt64(NX_DEVICELALTKEYMASK))
        let threeModCG = HyperKeyStateMachine.cgFlags(for: [.control, .option, .command])
        #expect(!threeModCG.contains(.maskShift))
        #expect(!threeModCG.contains(leftShiftFlag))
        #expect(threeModCG.contains(.maskControl))
        #expect(threeModCG.contains(.maskAlternate))
        #expect(threeModCG.contains(.maskCommand))

        let sm = HyperKeyStateMachine(hyperKeyEnabled: true, hyperModifiers: [.control, .option, .command])
        let down = sm.processEvent(type: .keyDown, keyCode: 79, flags: [], isAutorepeat: false, userData: 0)
        #expect(down.syntheticFlagsEventFlags == threeModCG)
        #expect(!(down.syntheticFlagsEventFlags?.contains(.maskShift) ?? true))

        let keyS = sm.processEvent(type: .keyDown, keyCode: 1, flags: [], isAutorepeat: false, userData: 0)
        #expect(keyS.modifiedFlags == threeModCG)
        #expect(keyS.effectiveModifiersForShortcutMatching == [.control, .option, .command])

        // setHyperModifiers while pressed transitions cleanly to [.shift, .control, .command]
        let altThreeMod: KeyModifiers = [.shift, .control, .command]
        let altThreeModCG = HyperKeyStateMachine.cgFlags(for: altThreeMod)
        #expect(!altThreeModCG.contains(.maskAlternate))
        #expect(!altThreeModCG.contains(leftOptionFlag))

        let liveSwitch = sm.setHyperModifiers(altThreeMod)
        #expect(liveSwitch?.syntheticFlagsEventFlags == altThreeModCG)
        #expect(liveSwitch?.previousFlagsForSyntheticSequence == threeModCG)

        let up = sm.processEvent(type: .keyUp, keyCode: 79, flags: altThreeModCG, isAutorepeat: false, userData: 0)
        #expect(up.syntheticFlagsEventFlags == CGEventFlags())
        #expect(!sm.isHyperPressed)

        // Invalid (< 3) setHyperModifiers is ignored; valid update while released returns nil
        #expect(sm.setHyperModifiers([.control, .command]) == nil)
        #expect(sm.hyperModifiers == altThreeMod)
        #expect(sm.setHyperModifiers(.hyper) == nil)
        #expect(sm.hyperModifiers == .hyper)
    }

    @Test func syntheticModifierStepsPressAndReleaseOrder() {
        let pressSteps = HyperKeyStateMachine.syntheticModifierSteps(
            from: [.maskSecondaryFn, .maskNonCoalesced],
            to: HyperKeyStateMachine.hyperCGFlags
        )
        #expect(pressSteps.map(\.keyCode) == [55, 58, 56, 59])
        #expect(pressSteps.allSatisfy { !$0.flags.contains(.maskSecondaryFn) && !$0.flags.contains(.maskNonCoalesced) })
        #expect(pressSteps[0].flags == [.maskCommand, CGEventFlags(rawValue: UInt64(NX_DEVICELCMDKEYMASK))])
        #expect(pressSteps.last?.flags == HyperKeyStateMachine.hyperCGFlags)

        let releaseSteps = HyperKeyStateMachine.syntheticModifierSteps(
            from: HyperKeyStateMachine.hyperCGFlags.union([.maskSecondaryFn]),
            to: CGEventFlags()
        )
        #expect(releaseSteps.map(\.keyCode) == [59, 56, 58, 55])
        #expect(releaseSteps.allSatisfy { !$0.flags.contains(.maskSecondaryFn) })
        #expect(releaseSteps.last?.flags == CGEventFlags())
    }

    // MARK: AppSwitcherCore (3-State Switching, Finder CoreServices, & Bundle Validation)

    @Test func appSwitcherState1LaunchesWhenNotRunning() {
        let workspace = MockWorkspace()
        let switcher = AppSwitcherCore(workspace: workspace)
        let rule = AppShortcutRule.defaultSafariRule()

        switcher.toggleApplication(rule: rule)

        #expect(workspace.openedURLs.map(\.url) == [URL(fileURLWithPath: rule.appPath)])
    }

    @Test func appSwitcherState2HidesWhenFrontmostAndVisible() {
        let workspace = MockWorkspace()
        let safari = MockRunningApp(bundleIdentifier: "com.apple.Safari", isHidden: false, isActive: true)
        workspace.appsByBundleID["com.apple.Safari"] = [safari]
        workspace.frontmostApplication = safari

        let switcher = AppSwitcherCore(workspace: workspace)
        switcher.toggleApplication(rule: .defaultSafariRule())

        #expect(safari.hideCallCount == 1)
        #expect(safari.unhideCallCount == 0)
        #expect(safari.activateCallCount == 0)
        #expect(workspace.openedURLs.isEmpty)
    }

    @Test func appSwitcherState3UnhidesAndActivatesWhenInactiveOrHidden() {
        let workspace = MockWorkspace()
        let safari = MockRunningApp(bundleIdentifier: "com.apple.Safari", processIdentifier: 42, isHidden: true, isActive: false)
        let finder = MockRunningApp(bundleIdentifier: "com.apple.finder", processIdentifier: 10, isHidden: false, isActive: true)
        workspace.appsByBundleID["com.apple.Safari"] = [safari]
        workspace.frontmostApplication = finder
        workspace.visibleWindowMap[42] = true

        let switcher = AppSwitcherCore(workspace: workspace)
        switcher.toggleApplication(rule: .defaultSafariRule())

        #expect(safari.hideCallCount == 0)
        #expect(safari.unhideCallCount == 1)
        #expect(safari.activateCallCount == 1)
        #expect(safari.lastActivateOptions == [.activateAllWindows])
        #expect(workspace.openedURLs.isEmpty)
    }

    @Test func appSwitcherState3ReopensWhenNoVisibleWindow() {
        let workspace = MockWorkspace()
        let safari = MockRunningApp(bundleIdentifier: "com.apple.Safari", processIdentifier: 99, isHidden: false, isActive: false)
        let finder = MockRunningApp(bundleIdentifier: "com.apple.finder", processIdentifier: 10, isHidden: false, isActive: true)
        workspace.appsByBundleID["com.apple.Safari"] = [safari]
        workspace.frontmostApplication = finder
        workspace.visibleWindowMap[99] = false

        let switcher = AppSwitcherCore(workspace: workspace)
        let rule = AppShortcutRule.defaultSafariRule()
        switcher.toggleApplication(rule: rule)

        #expect(safari.activateCallCount == 1)
        #expect(workspace.openedURLs.map(\.url) == [URL(fileURLWithPath: rule.appPath)])
    }

    @Test func finderToggleHidesWhenFrontmostWithWindow() {
        let workspace = MockWorkspace()
        let finder = MockRunningApp(bundleIdentifier: AppShortcutRule.finderBundleIdentifier, processIdentifier: 201, isHidden: false, isActive: true)
        workspace.appsByBundleID[AppShortcutRule.finderBundleIdentifier] = [finder]
        workspace.frontmostApplication = finder
        workspace.visibleWindowMap[201] = true

        let switcher = AppSwitcherCore(workspace: workspace)
        let finderRule = AppShortcutRule(
            appName: "访达",
            bundleIdentifier: AppShortcutRule.finderBundleIdentifier,
            appPath: AppShortcutRule.finderAppPath,
            shortcut: KeyCombo(keyCode: 3, modifiers: .hyper)
        )
        switcher.toggleApplication(rule: finderRule)

        #expect(finder.hideCallCount == 1)
        #expect(workspace.hideFinderWindowsFallbackCount == 0)
        #expect(workspace.openNewFinderWindowCount == 0)
    }

    @Test func finderToggleUsesMinimizeFallbackWhenHideRefused() {
        let workspace = MockWorkspace()
        let finder = MockRunningApp(bundleIdentifier: AppShortcutRule.finderBundleIdentifier, processIdentifier: 202, isHidden: false, isActive: true)
        finder.hideReturnValue = false
        workspace.appsByBundleID[AppShortcutRule.finderBundleIdentifier] = [finder]
        workspace.frontmostApplication = finder
        workspace.visibleWindowMap[202] = true

        let switcher = AppSwitcherCore(workspace: workspace)
        let finderRule = AppShortcutRule(
            appName: "访达",
            bundleIdentifier: AppShortcutRule.finderBundleIdentifier,
            appPath: AppShortcutRule.finderAppPath,
            shortcut: KeyCombo(keyCode: 3, modifiers: .hyper)
        )
        switcher.toggleApplication(rule: finderRule)

        #expect(finder.hideCallCount == 1)
        #expect(workspace.hideFinderWindowsFallbackCount == 1)
        #expect(workspace.openNewFinderWindowCount == 0)
    }

    @Test func finderToggleOpensWindowWhenDesktopFocusedWithNoWindow() {
        let workspace = MockWorkspace()
        let finder = MockRunningApp(bundleIdentifier: AppShortcutRule.finderBundleIdentifier, processIdentifier: 203, isHidden: false, isActive: true)
        workspace.appsByBundleID[AppShortcutRule.finderBundleIdentifier] = [finder]
        workspace.frontmostApplication = finder
        workspace.visibleWindowMap[203] = false

        let switcher = AppSwitcherCore(workspace: workspace)
        let finderRule = AppShortcutRule(
            appName: "访达",
            bundleIdentifier: AppShortcutRule.finderBundleIdentifier,
            appPath: AppShortcutRule.finderAppPath,
            shortcut: KeyCombo(keyCode: 3, modifiers: .hyper)
        )
        switcher.toggleApplication(rule: finderRule)

        #expect(finder.hideCallCount == 0)
        #expect(finder.activateCallCount == 1)
        #expect(workspace.openNewFinderWindowCount == 1)
    }

    @Test func finderToggleUnhidesActivatesAndOpensWindowFromBackground() {
        let workspace = MockWorkspace()
        let finder = MockRunningApp(bundleIdentifier: AppShortcutRule.finderBundleIdentifier, processIdentifier: 204, isHidden: true, isActive: false)
        let safari = MockRunningApp(bundleIdentifier: "com.apple.Safari", processIdentifier: 100, isHidden: false, isActive: true)
        workspace.appsByBundleID[AppShortcutRule.finderBundleIdentifier] = [finder]
        workspace.frontmostApplication = safari
        workspace.visibleWindowMap[204] = false

        let switcher = AppSwitcherCore(workspace: workspace)
        let finderRule = AppShortcutRule(
            appName: "访达",
            bundleIdentifier: AppShortcutRule.finderBundleIdentifier,
            appPath: AppShortcutRule.finderAppPath,
            shortcut: KeyCombo(keyCode: 3, modifiers: .hyper)
        )
        switcher.toggleApplication(rule: finderRule)

        #expect(finder.unhideCallCount == 1)
        #expect(finder.activateCallCount == 1)
        #expect(finder.lastActivateOptions == [.activateAllWindows])
        #expect(workspace.openNewFinderWindowCount == 1)
    }

    @Test func finderToggleWithCustomTargetPathOpensWhenInactiveAndHidesWhenFrontmost() {
        let workspace = MockWorkspace()
        let finder = MockRunningApp(bundleIdentifier: AppShortcutRule.finderBundleIdentifier, processIdentifier: 205, isHidden: false, isActive: false)
        let safari = MockRunningApp(bundleIdentifier: "com.apple.Safari", processIdentifier: 100, isHidden: false, isActive: true)
        workspace.appsByBundleID[AppShortcutRule.finderBundleIdentifier] = [finder]
        workspace.frontmostApplication = safari
        // Even with another Finder window already visible, customTargetPath opens the specified folder
        workspace.visibleWindowMap[205] = true

        let switcher = AppSwitcherCore(workspace: workspace)
        let customRule = AppShortcutRule(
            appName: "访达",
            bundleIdentifier: AppShortcutRule.finderBundleIdentifier,
            appPath: AppShortcutRule.finderAppPath,
            shortcut: KeyCombo(keyCode: 3, modifiers: .hyper),
            customTargetPath: "~/Downloads"
        )
        switcher.toggleApplication(rule: customRule)

        #expect(workspace.openedFinderCustomPaths == ["~/Downloads"])
        #expect(finder.hideCallCount == 0)

        // When Finder is frontmost with visible window, still hides Finder
        workspace.frontmostApplication = finder
        finder.isActive = true
        switcher.toggleApplication(rule: customRule)

        #expect(finder.hideCallCount == 1)
        #expect(workspace.openedFinderCustomPaths.count == 1)
    }

    @Test func systemWorkspaceBundleValidationRejectsMismatchedOrNonAppPaths() throws {
        let tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("QordBundleCheck-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: tempDir) }
        try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)

        // 1. Non-.app file/directory rejected
        let nonAppURL = tempDir.appendingPathComponent("not-an-app.txt")
        try Data("hello".utf8).write(to: nonAppURL)
        #expect(!SystemWorkspaceController.isValidAppBundle(at: nonAppURL, expectedBundleIdentifier: "com.example.Fake"))

        // 2. .app directory with matching Info.plist accepted, mismatched rejected
        let appURL = tempDir.appendingPathComponent("TestApp.app", isDirectory: true)
        let contentsURL = appURL.appendingPathComponent("Contents", isDirectory: true)
        try FileManager.default.createDirectory(at: contentsURL, withIntermediateDirectories: true)
        let plist: [String: Any] = [
            "CFBundleIdentifier": "com.example.TestApp",
            "CFBundleName": "TestApp"
        ]
        let plistData = try PropertyListSerialization.data(fromPropertyList: plist, format: .xml, options: 0)
        try plistData.write(to: contentsURL.appendingPathComponent("Info.plist"))

        #expect(SystemWorkspaceController.isValidAppBundle(at: appURL, expectedBundleIdentifier: "com.example.TestApp"))
        #expect(!SystemWorkspaceController.isValidAppBundle(at: appURL, expectedBundleIdentifier: "com.apple.Safari"))

        // 3. applicationURL ignores tampered non-matching fallbackPath
        let resolved = SystemWorkspaceController.shared.applicationURL(
            forBundleIdentifier: "com.example.NonExistentApp12345",
            fallbackPath: appURL.path
        )
        #expect(resolved == nil)
    }

    // MARK: v1.2.0 EventTap HID Fix, Workspace Models, WindowTiler, & 3-State Workspace Toggle

    @Test func hidEventTapSkipsSessionKeyStateAndStripsMaskAlphaShift() {
        // 1. At .cghidEventTap, physical keyState check is nil (no false self-heal!)
        let hidResolution = EventTapService.resolvePhysicalHyperKeyState(
            isF18Event: false,
            isHyperPressed: true,
            tapLocation: .cghidEventTap,
            isSecureInputEnabled: false,
            sessionKeyStateProvider: { false }
        )
        #expect(hidResolution == nil)

        // 2. When Secure Input is enabled, returns false immediately for self-heal
        let secureInputResolution = EventTapService.resolvePhysicalHyperKeyState(
            isF18Event: false,
            isHyperPressed: true,
            tapLocation: .cghidEventTap,
            isSecureInputEnabled: true,
            sessionKeyStateProvider: { true }
        )
        #expect(secureInputResolution == false)

        // 3. At .cgSessionEventTap fallback, delegates to sessionKeyStateProvider
        let sessionResolution = EventTapService.resolvePhysicalHyperKeyState(
            isF18Event: false,
            isHyperPressed: true,
            tapLocation: .cgSessionEventTap,
            isSecureInputEnabled: false,
            sessionKeyStateProvider: { false }
        )
        #expect(sessionResolution == false)

        // 4. Full F18 down -> keyDown with .maskAlphaShift -> F18 up at .cghidEventTap (isPhysicalHyperKeyDown = nil)
        let sm = HyperKeyStateMachine(hyperKeyEnabled: true)
        let down = sm.processEvent(
            type: .keyDown,
            keyCode: 79,
            flags: [.maskAlphaShift, .maskSecondaryFn],
            isAutorepeat: false,
            userData: 0
        )
        #expect(down.consumeEvent)
        #expect(sm.isHyperPressed)
        #expect(!(down.syntheticFlagsEventFlags?.contains(.maskAlphaShift) ?? true))

        let keyS = sm.processEvent(
            type: .keyDown,
            keyCode: 1,
            flags: [.maskAlphaShift],
            isAutorepeat: false,
            userData: 0,
            isPhysicalHyperKeyDown: hidResolution
        )
        #expect(sm.isHyperPressed)
        #expect(!keyS.consumeEvent)
        #expect(keyS.hyperStateChanged == nil)
        #expect(keyS.modifiedFlags == HyperKeyStateMachine.hyperCGFlags)
        #expect(!(keyS.modifiedFlags?.contains(.maskAlphaShift) ?? true))
        #expect(keyS.effectiveModifiersForShortcutMatching == .hyper)

        let up = sm.processEvent(
            type: .keyUp,
            keyCode: 79,
            flags: HyperKeyStateMachine.hyperCGFlags.union([.maskAlphaShift, .maskSecondaryFn]),
            isAutorepeat: false,
            userData: 0
        )
        #expect(up.consumeEvent)
        #expect(!sm.isHyperPressed)
        #expect(up.syntheticFlagsEventFlags == CGEventFlags())
    }

    @Test @MainActor func workspaceModelsCodableAndConfigStoreSecondaryHealing() throws {
        // 1. WorkspaceSplitLayout metadata
        #expect(WorkspaceSplitLayout.leftRight.displayName == "左右分屏")
        #expect(WorkspaceSplitLayout.leftRight.primarySlotLabel == "左")
        #expect(WorkspaceSplitLayout.leftRight.secondarySlotLabel == "右")
        #expect(WorkspaceSplitLayout.topBottom.displayName == "上下分屏")
        #expect(WorkspaceSplitLayout.topBottom.primarySlotLabel == "上")
        #expect(WorkspaceSplitLayout.topBottom.secondarySlotLabel == "下")

        // 2. Backward-compatible decoding when workspace fields are omitted
        let legacyJSON = """
        {
          "appName": "Safari",
          "appPath": "/Applications/Safari.app",
          "bundleIdentifier": "com.apple.Safari",
          "id": "22222222-2222-2222-2222-222222222222",
          "isEnabled": true,
          "shortcut": { "keyCode": 1, "modifiers": 2 }
        }
        """
        let decodedLegacy = try JSONDecoder().decode(AppShortcutRule.self, from: Data(legacyJSON.utf8))
        #expect(!decodedLegacy.isWorkspaceRule)
        #expect(decodedLegacy.secondaryApp == nil)
        #expect(decodedLegacy.effectiveSplitLayout == .leftRight)
        #expect(decodedLegacy.effectiveSplitRatio == 0.5)
        #expect(decodedLegacy.displayTitle == "Safari")
        #expect(!decodedLegacy.involvesFinder)
        #expect(decodedLegacy.allBundleIdentifiers == ["com.apple.Safari"])

        // 3. Full workspace rule Codable round-trip & clamped ratio
        let workspaceRule = AppShortcutRule(
            appName: "访达",
            bundleIdentifier: AppShortcutRule.finderBundleIdentifier,
            appPath: AppShortcutRule.finderAppPath,
            shortcut: KeyCombo(keyCode: 2, modifiers: .hyper),
            secondaryApp: SecondaryAppTarget(
                appName: "Safari",
                bundleIdentifier: "com.apple.Safari",
                appPath: "/System/Applications/Safari.app"
            ),
            splitLayout: .topBottom,
            splitRatio: 0.9
        )
        #expect(workspaceRule.isWorkspaceRule)
        #expect(workspaceRule.effectiveSplitLayout == .topBottom)
        #expect(workspaceRule.effectiveSplitRatio == 0.75)
        #expect(workspaceRule.displayTitle == "访达 + Safari")
        #expect(workspaceRule.involvesFinder)
        #expect(workspaceRule.allBundleIdentifiers == ["com.apple.finder", "com.apple.Safari"])

        let encoded = try JSONEncoder().encode(workspaceRule)
        let decoded = try JSONDecoder().decode(AppShortcutRule.self, from: encoded)
        #expect(decoded == workspaceRule)

        // 4. ConfigStore.healRulePaths repairs stale secondaryApp.appPath
        let cryptexPath = "/System/Volumes/Preboot/Cryptexes/App/System/Applications/Safari.app"
        let healed = ConfigStore.healRulePaths([workspaceRule]) { bundleID in
            bundleID == "com.apple.Safari" ? cryptexPath : nil
        }
        #expect(healed.didChange)
        #expect(healed.rules.first?.secondaryApp?.appPath == cryptexPath)
    }

    @Test func windowTilerSplitFramesAndApproximateTolerance() {
        // Non-zero origin (left Dock 70pt) + top menu bar (25pt) on 1440x900 primary screen
        // AppKit visibleFrame: x=70, y=0, width=1370, height=875 -> maxY=875 -> quartzY=25
        let visible = CGRect(x: 70, y: 0, width: 1370, height: 875)

        let leftRight = WindowTiler.computeSplitFrames(
            visibleFrame: visible,
            primaryScreenHeight: 900,
            layout: .leftRight,
            ratio: 0.4
        )
        // 1370 * 0.4 = 548, secondary = 822 -> zero gap, zero overlap
        #expect(leftRight.primary == CGRect(x: 70, y: 25, width: 548, height: 875))
        #expect(leftRight.secondary == CGRect(x: 618, y: 25, width: 822, height: 875))
        #expect(leftRight.primary.maxX == leftRight.secondary.minX)

        let topBottom = WindowTiler.computeSplitFrames(
            visibleFrame: visible,
            primaryScreenHeight: 900,
            layout: .topBottom,
            ratio: 0.9 // clamped to 0.75 -> 875 * 0.75 = 656.25 -> rounded 656
        )
        #expect(topBottom.primary == CGRect(x: 70, y: 25, width: 1370, height: 656))
        #expect(topBottom.secondary == CGRect(x: 70, y: 681, width: 1370, height: 219))
        #expect(topBottom.primary.maxY == topBottom.secondary.minY)

        // Tolerance checks
        #expect(WindowTiler.areWindowsApproximatelyTiled(
            primaryBounds: CGRect(x: 75, y: 25, width: 530, height: 860),
            secondaryBounds: CGRect(x: 620, y: 25, width: 820, height: 870),
            expectedPrimary: leftRight.primary,
            expectedSecondary: leftRight.secondary
        ))
        #expect(!WindowTiler.areWindowsApproximatelyTiled(
            primaryBounds: CGRect(x: 300, y: 25, width: 548, height: 875),
            secondaryBounds: leftRight.secondary,
            expectedPrimary: leftRight.primary,
            expectedSecondary: leftRight.secondary
        ))
        #expect(!WindowTiler.areWindowsApproximatelyTiled(
            primaryBounds: nil,
            secondaryBounds: leftRight.secondary,
            expectedPrimary: leftRight.primary,
            expectedSecondary: leftRight.secondary
        ))
    }

    @Test func appSwitcherWorkspaceThreeStateToggle() {
        let workspaceRule = AppShortcutRule(
            appName: "Safari",
            bundleIdentifier: "com.apple.Safari",
            appPath: "/Applications/Safari.app",
            shortcut: KeyCombo(keyCode: 1, modifiers: .hyper),
            secondaryApp: SecondaryAppTarget(
                appName: "Notes",
                bundleIdentifier: "com.apple.Notes",
                appPath: "/System/Applications/Notes.app"
            ),
            splitLayout: .leftRight,
            splitRatio: 0.6
        )

        // 1. Cold launch both apps + arrangeWorkspaceWindows
        do {
            let workspace = MockWorkspace()
            let switcher = AppSwitcherCore(workspace: workspace)
            switcher.toggleApplication(rule: workspaceRule)

            #expect(workspace.openedURLs.count == 2)
            #expect(workspace.openedURLs[0].url == URL(fileURLWithPath: "/Applications/Safari.app"))
            #expect(workspace.openedURLs[0].activates == false)
            #expect(workspace.openedURLs[1].url == URL(fileURLWithPath: "/System/Applications/Notes.app"))
            #expect(workspace.openedURLs[1].activates == false)
            #expect(workspace.arrangedWorkspaces.count == 1)
            #expect(workspace.arrangedWorkspaces[0].primary == "com.apple.Safari")
            #expect(workspace.arrangedWorkspaces[0].secondary == "com.apple.Notes")
            #expect(workspace.arrangedWorkspaces[0].layout == .leftRight)
            #expect(workspace.arrangedWorkspaces[0].ratio == 0.6)
        }

        // 2. Both visible on screen but NOT tiled -> brings forward & tiles (does NOT hide)
        do {
            let workspace = MockWorkspace()
            let safari = MockRunningApp(bundleIdentifier: "com.apple.Safari", processIdentifier: 11, isHidden: false, isActive: true)
            let notes = MockRunningApp(bundleIdentifier: "com.apple.Notes", processIdentifier: 12, isHidden: false, isActive: false)
            workspace.appsByBundleID["com.apple.Safari"] = [safari]
            workspace.appsByBundleID["com.apple.Notes"] = [notes]
            workspace.frontmostApplication = safari
            workspace.visibleWindowMap[11] = true
            workspace.visibleWindowMap[12] = true
            workspace.isTiledResult = false

            let switcher = AppSwitcherCore(workspace: workspace)
            switcher.toggleApplication(rule: workspaceRule)

            #expect(safari.hideCallCount == 0)
            #expect(notes.hideCallCount == 0)
            #expect(notes.activateCallCount == 1)
            #expect(safari.activateCallCount == 1)
            #expect(workspace.arrangedWorkspaces.count == 1)
        }

        // 3. Both visible + frontmost + already tiled -> hides both
        do {
            let workspace = MockWorkspace()
            let safari = MockRunningApp(bundleIdentifier: "com.apple.Safari", processIdentifier: 11, isHidden: false, isActive: true)
            let notes = MockRunningApp(bundleIdentifier: "com.apple.Notes", processIdentifier: 12, isHidden: false, isActive: false)
            workspace.appsByBundleID["com.apple.Safari"] = [safari]
            workspace.appsByBundleID["com.apple.Notes"] = [notes]
            workspace.frontmostApplication = safari
            workspace.visibleWindowMap[11] = true
            workspace.visibleWindowMap[12] = true
            workspace.isTiledResult = true

            let switcher = AppSwitcherCore(workspace: workspace)
            switcher.toggleApplication(rule: workspaceRule)

            #expect(safari.hideCallCount == 1)
            #expect(notes.hideCallCount == 1)
            #expect(workspace.arrangedWorkspaces.isEmpty)
        }

        // 4. Hidden -> unhides both + activates + tiles
        do {
            let workspace = MockWorkspace()
            let safari = MockRunningApp(bundleIdentifier: "com.apple.Safari", processIdentifier: 11, isHidden: true, isActive: false)
            let notes = MockRunningApp(bundleIdentifier: "com.apple.Notes", processIdentifier: 12, isHidden: true, isActive: false)
            workspace.appsByBundleID["com.apple.Safari"] = [safari]
            workspace.appsByBundleID["com.apple.Notes"] = [notes]
            workspace.visibleWindowMap[11] = true
            workspace.visibleWindowMap[12] = true
            workspace.isTiledResult = true

            let switcher = AppSwitcherCore(workspace: workspace)
            switcher.toggleApplication(rule: workspaceRule)

            #expect(safari.unhideCallCount == 1)
            #expect(notes.unhideCallCount == 1)
            #expect(safari.activateCallCount == 1)
            #expect(notes.activateCallCount == 1)
            #expect(safari.hideCallCount == 0)
            #expect(notes.hideCallCount == 0)
            #expect(workspace.arrangedWorkspaces.count == 1)
        }

        // 5. Finder as slot 2 with customTargetPath: opens custom folder only when Finder has no visible window
        do {
            let workspace = MockWorkspace()
            let safari = MockRunningApp(bundleIdentifier: "com.apple.Safari", processIdentifier: 21, isHidden: false, isActive: false)
            let finder = MockRunningApp(bundleIdentifier: AppShortcutRule.finderBundleIdentifier, processIdentifier: 22, isHidden: false, isActive: false)
            workspace.appsByBundleID["com.apple.Safari"] = [safari]
            workspace.appsByBundleID[AppShortcutRule.finderBundleIdentifier] = [finder]
            workspace.visibleWindowMap[21] = true
            workspace.visibleWindowMap[22] = false

            let finderSlot2Rule = AppShortcutRule(
                appName: "Safari",
                bundleIdentifier: "com.apple.Safari",
                appPath: "/Applications/Safari.app",
                shortcut: KeyCombo(keyCode: 1, modifiers: .hyper),
                customTargetPath: "~/Downloads",
                secondaryApp: SecondaryAppTarget(
                    appName: "访达",
                    bundleIdentifier: AppShortcutRule.finderBundleIdentifier,
                    appPath: AppShortcutRule.finderAppPath
                )
            )
            let switcher = AppSwitcherCore(workspace: workspace)
            switcher.toggleApplication(rule: finderSlot2Rule)
            #expect(workspace.openedFinderCustomPaths == ["~/Downloads"])

            // When Finder already has a visible window, workspace show/tile does NOT open a duplicate Finder window
            workspace.visibleWindowMap[22] = true
            switcher.toggleApplication(rule: finderSlot2Rule)
            #expect(workspace.openedFinderCustomPaths == ["~/Downloads"])
        }
    }

    // MARK: Final Security, Privacy & Redundancy Audit Tests

    @Test func keyModifiersSymbolTokensAndAbbreviateHomePath() {
        #expect(KeyModifiers.hyper.symbolTokens == ["⌃", "⌥", "⇧", "⌘"])
        #expect(KeyModifiers([.command, .control]).symbolTokens == ["⌃", "⌘"])
        #expect(KeyModifiers().symbolTokens.isEmpty)

        let home = NSHomeDirectory()
        #expect(AppShortcutRule.abbreviateHomePath(home) == "~")
        #expect(AppShortcutRule.abbreviateHomePath("\(home)/Downloads") == "~/Downloads")
        #expect(AppShortcutRule.abbreviateHomePath("/Applications") == "/Applications")
    }

    @Test func resolvedDirectoryURLRejectsAppBundlesAndPackages() throws {
        let homeURL = FileManager.default.homeDirectoryForCurrentUser
        let tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("QordDirAudit-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: tempDir) }
        try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)

        // Regular directory is accepted
        let regularDir = tempDir.appendingPathComponent("Projects", isDirectory: true)
        try FileManager.default.createDirectory(at: regularDir, withIntermediateDirectories: true)
        #expect(SystemWorkspaceController.resolvedDirectoryURL(from: regularDir.path).path == regularDir.path)

        // .app bundle directory is rejected -> falls back to homeURL
        let fakeApp = tempDir.appendingPathComponent("Dummy.app", isDirectory: true)
        try FileManager.default.createDirectory(at: fakeApp, withIntermediateDirectories: true)
        #expect(SystemWorkspaceController.resolvedDirectoryURL(from: fakeApp.path).path == homeURL.path)

        // Real system .app bundle is rejected -> falls back to homeURL
        #expect(SystemWorkspaceController.resolvedDirectoryURL(from: AppShortcutRule.finderAppPath).path == homeURL.path)
    }

    @Test func resolvePhysicalHyperKeyStateEvaluatesSecureInputLazily() {
        var secureChecks = 0
        func checkSecureInput() -> Bool {
            secureChecks += 1
            return false
        }

        // Not evaluated on F18 event or when Hyper is not pressed
        _ = EventTapService.resolvePhysicalHyperKeyState(
            isF18Event: true,
            isHyperPressed: true,
            tapLocation: .cghidEventTap,
            isSecureInputEnabled: checkSecureInput(),
            sessionKeyStateProvider: { true }
        )
        #expect(secureChecks == 0)

        _ = EventTapService.resolvePhysicalHyperKeyState(
            isF18Event: false,
            isHyperPressed: false,
            tapLocation: .cghidEventTap,
            isSecureInputEnabled: checkSecureInput(),
            sessionKeyStateProvider: { true }
        )
        #expect(secureChecks == 0)

        // Evaluated only when !isF18Event && isHyperPressed
        let res = EventTapService.resolvePhysicalHyperKeyState(
            isF18Event: false,
            isHyperPressed: true,
            tapLocation: .cghidEventTap,
            isSecureInputEnabled: checkSecureInput(),
            sessionKeyStateProvider: { true }
        )
        #expect(secureChecks == 1)
        #expect(res == nil)
    }

    @Test @MainActor func configStoreRejectsSymlinkedConfigAndDirectory() throws {
        let tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("QordSymlinkConfig-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: tempDir) }
        try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)

        let secretTarget = tempDir.appendingPathComponent("secret.json")
        let customRule = AppShortcutRule(
            appName: "SecretApp",
            bundleIdentifier: "com.example.Secret",
            appPath: "/Applications/Secret.app",
            shortcut: KeyCombo(keyCode: 1, modifiers: .option)
        )
        let targetData = try JSONEncoder().encode(AppConfig(hyperKeyEnabled: false, rules: [customRule]))
        try targetData.write(to: secretTarget)

        // 1. Symlinked config file is not read or overwritten
        let symlinkConfigURL = tempDir.appendingPathComponent("config.json")
        try FileManager.default.createSymbolicLink(at: symlinkConfigURL, withDestinationURL: secretTarget)

        let storeFromSymlink = ConfigStore(configURL: symlinkConfigURL)
        #expect(storeFromSymlink.config.hyperKeyEnabled == true)
        #expect(storeFromSymlink.config.rules.first?.bundleIdentifier == "com.apple.Safari")
        let secretAfter = try JSONDecoder().decode(AppConfig.self, from: Data(contentsOf: secretTarget))
        #expect(secretAfter.rules.first?.bundleIdentifier == "com.example.Secret")

        // 2. Symlinked parent directory is not read or written
        let realSubdir = tempDir.appendingPathComponent("realDir", isDirectory: true)
        try FileManager.default.createDirectory(at: realSubdir, withIntermediateDirectories: true)
        let symlinkDir = tempDir.appendingPathComponent("linkDir", isDirectory: true)
        try FileManager.default.createSymbolicLink(at: symlinkDir, withDestinationURL: realSubdir)

        let nestedURL = symlinkDir.appendingPathComponent("config.json")
        let storeFromLinkDir = ConfigStore(configURL: nestedURL)
        #expect(storeFromLinkDir.config.rules.first?.bundleIdentifier == "com.apple.Safari")
        #expect(!FileManager.default.fileExists(atPath: realSubdir.appendingPathComponent("config.json").path))
    }

    @Test func hidutilPlanRestoreMappingsPreservesCustomCapsLockAndRestoresPrior() {
        let escUsage: UInt64 = 0x700000029
        let graveUsage: UInt64 = 0x700000035

        // 1. Not modified by us + user has custom CapsLock -> Escape: must return nil (no-op)
        let userCustomCapsLock: [[String: UInt64]] = [
            [HidutilManager.srcKey: HidutilManager.capsLockHIDUsage, HidutilManager.dstKey: escUsage],
            [HidutilManager.srcKey: escUsage, HidutilManager.dstKey: graveUsage]
        ]
        #expect(
            HidutilManager.planRestoreMappings(
                existing: userCustomCapsLock,
                modifiedByUs: false,
                previousCapsLockDst: nil
            ) == nil
        )

        // 2. Not modified in this session, but crashed session left CapsLock -> F18: cleans up F18 while keeping Esc -> Grave
        let leftoverF18: [[String: UInt64]] = [
            [HidutilManager.srcKey: escUsage, HidutilManager.dstKey: graveUsage],
            [HidutilManager.srcKey: HidutilManager.capsLockHIDUsage, HidutilManager.dstKey: HidutilManager.f18HIDUsage]
        ]
        let cleaned = HidutilManager.planRestoreMappings(
            existing: leftoverF18,
            modifiedByUs: false,
            previousCapsLockDst: nil
        )
        #expect(cleaned?.count == 1)
        #expect(cleaned?.first?[HidutilManager.srcKey] == escUsage)
        #expect(cleaned?.first?[HidutilManager.dstKey] == graveUsage)

        // 3. Modified by us when user previously had CapsLock -> Escape: restores CapsLock -> Escape
        let restoredPrior = HidutilManager.planRestoreMappings(
            existing: leftoverF18,
            modifiedByUs: true,
            previousCapsLockDst: escUsage
        )
        #expect(restoredPrior?.count == 2)
        #expect(restoredPrior?.contains {
            $0[HidutilManager.srcKey] == HidutilManager.capsLockHIDUsage &&
            $0[HidutilManager.dstKey] == escUsage
        } == true)
    }

    @Test func hyperKeyStateMachineResetPreservesPhysicalRightModifiers() {
        let sm = HyperKeyStateMachine(hyperKeyEnabled: true)
        let rightShiftFlag = CGEventFlags(rawValue: UInt64(NX_DEVICERSHIFTKEYMASK))
        let rightCommandFlag = CGEventFlags(rawValue: UInt64(NX_DEVICERCMDKEYMASK))

        _ = sm.processEvent(type: .keyDown, keyCode: 79, flags: [], isAutorepeat: false, userData: 0)
        #expect(sm.isHyperPressed)

        let currentHardwareFlags = HyperKeyStateMachine.hyperCGFlags.union([.maskShift, rightShiftFlag, .maskSecondaryFn])
        let resetDecision = sm.reset(currentPhysicalFlags: currentHardwareFlags)
        #expect(!sm.isHyperPressed)
        #expect(resetDecision?.hyperStateChanged == false)
        #expect(resetDecision?.syntheticFlagsEventFlags == [.maskShift, rightShiftFlag])
        #expect(resetDecision?.effectiveModifiersForShortcutMatching == [.shift])

        // Also verify setHyperKeyEnabled(false, currentPhysicalFlags:) preserves physical Right Command
        _ = sm.processEvent(type: .keyDown, keyCode: 79, flags: [], isAutorepeat: false, userData: 0)
        let disableDecision = sm.setHyperKeyEnabled(
            false,
            currentPhysicalFlags: HyperKeyStateMachine.hyperCGFlags.union([.maskCommand, rightCommandFlag])
        )
        #expect(disableDecision?.syntheticFlagsEventFlags == [.maskCommand, rightCommandFlag])
        #expect(disableDecision?.effectiveModifiersForShortcutMatching == [.command])
    }

    @Test func appPickerDeduplicatesByBundleIdentifierAndWorkspaceIgnoresSelfPairing() {
        let safariPrimary = InstalledAppInfo(
            name: "Safari",
            bundleIdentifier: "com.apple.Safari",
            path: "/Applications/Safari.app"
        )
        let safariDuplicateCopy = InstalledAppInfo(
            name: "Safari Copy",
            bundleIdentifier: "com.apple.Safari",
            path: "/Users/test/Applications/Safari.app"
        )
        let notesApp = InstalledAppInfo(
            name: "Notes",
            bundleIdentifier: "com.apple.Notes",
            path: "/System/Applications/Notes.app"
        )

        #expect(AppPickerView.indexOfSelectedApp(safariDuplicateCopy, in: [safariPrimary, notesApp]) == 0)

        let workspace = MockWorkspace()
        let runningSafari = MockRunningApp(bundleIdentifier: "com.apple.Safari", processIdentifier: 100, isHidden: false, isActive: true)
        workspace.appsByBundleID["com.apple.Safari"] = [runningSafari]
        workspace.frontmostApplication = runningSafari

        let selfPairedRule = AppShortcutRule(
            appName: "Safari",
            bundleIdentifier: "com.apple.Safari",
            appPath: "/Applications/Safari.app",
            shortcut: KeyCombo(keyCode: 1, modifiers: .option),
            secondaryApp: SecondaryAppTarget(
                appName: "Safari Copy",
                bundleIdentifier: "com.apple.Safari",
                appPath: "/Users/test/Applications/Safari.app"
            ),
            splitLayout: .leftRight,
            splitRatio: 0.5
        )

        let switcher = AppSwitcherCore(workspace: workspace)
        switcher.toggleApplication(rule: selfPairedRule)
        #expect(workspace.arrangedWorkspaces.isEmpty)
        #expect(runningSafari.hideCallCount == 1)
    }
}
