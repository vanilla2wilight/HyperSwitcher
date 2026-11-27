import AppKit
import CoreGraphics
import Foundation
import IOKit.hidsystem
import Testing
@testable import HyperSwitcher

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
    var openedURLs: [URL] = []
    var openedFinderCustomPaths: [String?] = []
    var openNewFinderWindowCount: Int { openedFinderCustomPaths.count }
    var hideFinderWindowsFallbackCount = 0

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

    func openApplication(at url: URL) {
        openedURLs.append(url)
    }

    func openFinderWindow(customDirectoryPath: String?) {
        openedFinderCustomPaths.append(customDirectoryPath)
    }

    func hideFinderWindowsFallback(for app: RunningAppRepresentable) {
        hideFinderWindowsFallbackCount += 1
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
        let validCombo = KeyCombo(keyCode: 1, modifiers: .option)
        #expect(validCombo.keyDisplayName == "S")
        #expect(validCombo.displayString == "⌥S")
        #expect(validCombo.isValidForAppShortcut)

        let hyperCombo = KeyCombo(keyCode: 1, modifiers: .hyper)
        #expect(hyperCombo.displayString == "⌃⌥⇧⌘S")
        #expect(hyperCombo.isValidForAppShortcut)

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
            .appendingPathComponent("HyperSwitcherTests-\(UUID().uuidString)", isDirectory: true)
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

        // Reload from disk in fresh instance
        let reloaded = ConfigStore(configURL: configURL)
        #expect(!reloaded.config.hyperKeyEnabled)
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
            .appendingPathComponent("HyperSwitcherHeal-\(UUID().uuidString)", isDirectory: true)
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
            .appendingPathComponent("HyperSwitcherOversized-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: tempDir) }
        try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)

        let configURL = tempDir.appendingPathComponent("config.json")
        let oversizedData = Data(repeating: 0x20, count: ConfigStore.maxConfigFileBytes + 64)
        try oversizedData.write(to: configURL)

        let store = ConfigStore(configURL: configURL)
        #expect(store.config.hyperKeyEnabled)
        #expect(store.config.rules.count == 1)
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

        #expect(workspace.openedURLs == [URL(fileURLWithPath: rule.appPath)])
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
        #expect(workspace.openedURLs == [URL(fileURLWithPath: rule.appPath)])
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
            .appendingPathComponent("HyperSwitcherBundleCheck-\(UUID().uuidString)", isDirectory: true)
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
}
