import AppKit
import ApplicationServices
import Foundation

public struct CustomAppShortcut: Hashable, Sendable {
    public let combo: KeyCombo
    public let menuTitle: String
    public let appName: String
    public let isLiveMenu: Bool

    public init(
        combo: KeyCombo,
        menuTitle: String,
        appName: String,
        isLiveMenu: Bool = false
    ) {
        self.combo = combo
        self.menuTitle = menuTitle
        self.appName = appName
        self.isLiveMenu = isLiveMenu
    }
}

public enum AppShortcutsScanner: Sendable {
    private static let maxPreferencePlistBytes = 2_097_152 // 2 MiB guard before reading plist

    private static let specialCharToKeyCode: [String: UInt16] = [
        " ": 49,
        "\t": 48,
        "\r": 36,
        "\n": 36,
        ",": 43,
        ".": 47,
        "/": 44,
        ";": 41,
        "'": 39,
        "[": 33,
        "]": 30,
        "\\": 42,
        "-": 27,
        "=": 24,
        "`": 50,
        "\u{1b}": 53,
        "\u{7f}": 51,
        "\u{08}": 51,
        "\u{f700}": 126, // Up
        "\u{f701}": 125, // Down
        "\u{f702}": 123, // Left
        "\u{f703}": 124, // Right
        "\u{f704}": 122, // F1
        "\u{f705}": 120, // F2
        "\u{f706}": 99,  // F3
        "\u{f707}": 118, // F4
        "\u{f708}": 96,  // F5
        "\u{f709}": 97,  // F6
        "\u{f70a}": 98,  // F7
        "\u{f70b}": 100, // F8
        "\u{f70c}": 101, // F9
        "\u{f70d}": 109, // F10
        "\u{f70e}": 103, // F11
        "\u{f70f}": 111  // F12
    ]

    public static func scanAll(
        includeLiveAppMenus: Bool,
        targetBundleIDs: Set<String> = []
    ) -> [CustomAppShortcut] {
        var results = scanPreferenceShortcuts(targetBundleIDs: targetBundleIDs)
        if includeLiveAppMenus {
            results.append(contentsOf: scanLiveAppMenuShortcuts())
        }
        return results
    }

    public static func parseUserKeyEquivalent(
        _ value: String,
        menuTitle: String,
        appName: String
    ) -> CustomAppShortcut? {
        guard !value.isEmpty else { return nil }

        var modifiers: KeyModifiers = []
        var index = value.startIndex

        while index < value.endIndex {
            let ch = value[index]
            switch ch {
            case "@":
                modifiers.insert(.command)
            case "~":
                modifiers.insert(.option)
            case "$":
                modifiers.insert(.shift)
            case "^":
                modifiers.insert(.control)
            default:
                break
            }

            if ch == "@" || ch == "~" || ch == "$" || ch == "^" {
                index = value.index(after: index)
            } else {
                break
            }
        }

        let keyPart = String(value[index...])
        guard !keyPart.isEmpty, !modifiers.isEmpty else { return nil }

        // If the key equivalent is an uppercase ASCII letter (e.g. "@S"), macOS implies Shift.
        if keyPart.count == 1,
           let scalar = keyPart.unicodeScalars.first,
           scalar.value >= 65 && scalar.value <= 90 {
            modifiers.insert(.shift)
        }

        guard let keyCode = keyCode(forMenuEquivalentChar: keyPart) else {
            return nil
        }

        let combo = KeyCombo(keyCode: keyCode, modifiers: modifiers)
        return CustomAppShortcut(
            combo: combo,
            menuTitle: menuTitle,
            appName: appName,
            isLiveMenu: false
        )
    }

    public static func parseUserKeyEquivalents(
        from plist: [String: Any],
        appName: String
    ) -> [CustomAppShortcut] {
        guard let equivalents = plist["NSUserKeyEquivalents"] as? [String: Any] else {
            return []
        }

        var parsed: [CustomAppShortcut] = []
        for (menuTitle, rawShortcut) in equivalents.sorted(by: { $0.key < $1.key }) {
            guard let shortcutString = rawShortcut as? String,
                  let entry = parseUserKeyEquivalent(
                      shortcutString,
                      menuTitle: menuTitle,
                      appName: appName
                  ) else {
                continue
            }
            parsed.append(entry)
        }
        return parsed
    }

    public static func scanPreferenceShortcuts(
        preferencesDirectory: URL? = nil,
        targetBundleIDs: Set<String> = []
    ) -> [CustomAppShortcut] {
        let prefsDir = preferencesDirectory ?? FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Library/Preferences", isDirectory: true)

        var results: [CustomAppShortcut] = []

        let globalURL = prefsDir.appendingPathComponent(".GlobalPreferences.plist")
        if let globalPlist = loadPropertyList(at: globalURL) {
            results.append(contentsOf: parseUserKeyEquivalents(from: globalPlist, appName: "全局系统设置"))
        }

        // Preserve full-directory scan only when an explicit test directory is supplied with no target filter.
        if preferencesDirectory != nil && targetBundleIDs.isEmpty {
            guard let fileURLs = try? FileManager.default.contentsOfDirectory(
                at: prefsDir,
                includingPropertiesForKeys: [.isRegularFileKey, .fileSizeKey],
                options: [.skipsHiddenFiles]
            ) else {
                return results
            }

            for fileURL in fileURLs where fileURL.pathExtension.lowercased() == "plist" {
                let bundleID = fileURL.deletingPathExtension().lastPathComponent
                guard isScannableBundleID(bundleID),
                      let plist = loadPropertyList(at: fileURL),
                      plist["NSUserKeyEquivalents"] != nil else {
                    continue
                }

                let appName = resolveAppName(forBundleIdentifier: bundleID)
                results.append(contentsOf: parseUserKeyEquivalents(from: plist, appName: appName))
            }
            return results
        }

        // Scoped scanning: read only .GlobalPreferences, com.apple.universalaccess custommenu apps,
        // and explicitly requested targetBundleIDs without enumerating ~/Library/Preferences.
        var scopedBundleIDs = targetBundleIDs
        scopedBundleIDs.formUnion(
            registeredCustomMenuBundleIDs(
                in: prefsDir,
                allowUserDefaults: preferencesDirectory == nil
            )
        )

        for bundleID in scopedBundleIDs.sorted() where isScannableBundleID(bundleID) {
            let plistURL = prefsDir.appendingPathComponent("\(bundleID).plist")
            guard let plist = loadPropertyList(at: plistURL),
                  plist["NSUserKeyEquivalents"] != nil else {
                continue
            }

            let appName = resolveAppName(forBundleIdentifier: bundleID)
            results.append(contentsOf: parseUserKeyEquivalents(from: plist, appName: appName))
        }

        return results
    }

    public static func scanLiveAppMenuShortcuts(
        timeoutSeconds: TimeInterval = 0.35,
        maxApps: Int = 5,
        maxDepth: Int = 4,
        maxItemsPerApp: Int = 200
    ) -> [CustomAppShortcut] {
        guard AXIsProcessTrusted() else {
            return []
        }

        let deadline = Date().addingTimeInterval(timeoutSeconds)
        let selfBundleID = Bundle.main.bundleIdentifier
        let workspace = NSWorkspace.shared
        let frontmostPID = workspace.frontmostApplication?.processIdentifier

        let candidates = workspace.runningApplications
            .filter { app in
                app.activationPolicy == .regular &&
                !app.isTerminated &&
                app.bundleIdentifier != selfBundleID
            }
            .sorted { lhs, rhs in
                if lhs.processIdentifier == frontmostPID { return true }
                if rhs.processIdentifier == frontmostPID { return false }
                return (lhs.localizedName ?? "") < (rhs.localizedName ?? "")
            }
            .prefix(maxApps)

        var results: [CustomAppShortcut] = []

        for app in candidates {
            if Date() >= deadline { break }
            let appName = app.localizedName ?? app.bundleIdentifier ?? "PID \(app.processIdentifier)"
            let appElement = AXUIElementCreateApplication(app.processIdentifier)
            AXUIElementSetMessagingTimeout(appElement, 0.12)

            guard let menuBar = copyAttribute(appElement, attribute: kAXMenuBarAttribute as CFString) else {
                continue
            }
            let menuBarElement = unsafeDowncast(menuBar, to: AXUIElement.self)

            var inspectedCount = 0
            collectMenuShortcuts(
                from: menuBarElement,
                appName: appName,
                depth: 0,
                maxDepth: maxDepth,
                inspectedCount: &inspectedCount,
                maxItems: maxItemsPerApp,
                deadline: deadline,
                into: &results
            )
        }

        return results
    }

    private static func collectMenuShortcuts(
        from element: AXUIElement,
        appName: String,
        depth: Int,
        maxDepth: Int,
        inspectedCount: inout Int,
        maxItems: Int,
        deadline: Date,
        into results: inout [CustomAppShortcut]
    ) {
        guard depth <= maxDepth,
              inspectedCount < maxItems,
              Date() < deadline else {
            return
        }

        if depth >= 2, let shortcut = extractAXMenuItemShortcut(from: element, appName: appName) {
            results.append(shortcut)
        }

        guard depth < maxDepth,
              let childrenObj = copyAttribute(element, attribute: kAXChildrenAttribute as CFString),
              let children = childrenObj as? [AXUIElement] else {
            return
        }

        for child in children {
            if inspectedCount >= maxItems || Date() >= deadline {
                break
            }
            inspectedCount += 1
            collectMenuShortcuts(
                from: child,
                appName: appName,
                depth: depth + 1,
                maxDepth: maxDepth,
                inspectedCount: &inspectedCount,
                maxItems: maxItems,
                deadline: deadline,
                into: &results
            )
        }
    }

    private static func extractAXMenuItemShortcut(
        from element: AXUIElement,
        appName: String
    ) -> CustomAppShortcut? {
        let cmdChar = copyAttribute(element, attribute: kAXMenuItemCmdCharAttribute as CFString) as? String
        let virtualKeyNum = copyAttribute(element, attribute: kAXMenuItemCmdVirtualKeyAttribute as CFString) as? NSNumber

        guard cmdChar != nil || virtualKeyNum != nil else {
            return nil
        }

        let rawModifiers = (copyAttribute(element, attribute: kAXMenuItemCmdModifiersAttribute as CFString) as? NSNumber)?.intValue ?? 0
        var modifiers = modifiersFromAXMenuFlags(rawModifiers)

        let resolvedKeyCode: UInt16?
        if let vKey = virtualKeyNum?.intValue, vKey >= 0, vKey < Int(UInt16.max) {
            resolvedKeyCode = UInt16(vKey)
        } else if let char = cmdChar, !char.isEmpty {
            if char.count == 1,
               let scalar = char.unicodeScalars.first,
               scalar.value >= 65 && scalar.value <= 90 {
                modifiers.insert(.shift)
            }
            resolvedKeyCode = keyCode(forMenuEquivalentChar: char)
        } else {
            resolvedKeyCode = nil
        }

        guard let keyCode = resolvedKeyCode, !modifiers.isEmpty else {
            return nil
        }

        let rawTitle = copyAttribute(element, attribute: kAXTitleAttribute as CFString) as? String
        let menuTitle = (rawTitle?.isEmpty == false) ? rawTitle! : "菜单命令"

        return CustomAppShortcut(
            combo: KeyCombo(keyCode: keyCode, modifiers: modifiers),
            menuTitle: menuTitle,
            appName: appName,
            isLiveMenu: true
        )
    }

    internal static func modifiersFromAXMenuFlags(_ rawFlags: Int) -> KeyModifiers {
        // In macOS HIToolbox Menus.h / AXMenuItemCmdModifiers:
        // bit 0 (1): Shift, bit 1 (2): Option, bit 2 (4): Control, bit 3 (8): kMenuNoCommandModifier
        var modifiers: KeyModifiers = []
        if (rawFlags & (1 << 3)) == 0 {
            modifiers.insert(.command)
        }
        if (rawFlags & (1 << 0)) != 0 {
            modifiers.insert(.shift)
        }
        if (rawFlags & (1 << 1)) != 0 {
            modifiers.insert(.option)
        }
        if (rawFlags & (1 << 2)) != 0 {
            modifiers.insert(.control)
        }
        return modifiers
    }

    private static func copyAttribute(_ element: AXUIElement, attribute: CFString) -> AnyObject? {
        var value: CFTypeRef?
        let status = AXUIElementCopyAttributeValue(element, attribute, &value)
        guard status == .success else { return nil }
        return value
    }

    private static func keyCode(forMenuEquivalentChar char: String) -> UInt16? {
        if let special = specialCharToKeyCode[char] {
            return special
        }
        return KeyCodeCatalog.keyCode(forCharacter: char)
    }

    private static func registeredCustomMenuBundleIDs(
        in prefsDir: URL,
        allowUserDefaults: Bool
    ) -> [String] {
        let universalAccessURL = prefsDir.appendingPathComponent("com.apple.universalaccess.plist")
        if let plist = loadPropertyList(at: universalAccessURL),
           let apps = plist["com.apple.custommenu.apps"] as? [String] {
            return apps
        }

        if allowUserDefaults,
           let defaults = UserDefaults(suiteName: "com.apple.universalaccess"),
           let apps = defaults.stringArray(forKey: "com.apple.custommenu.apps") {
            return apps
        }

        return []
    }

    private static func isScannableBundleID(_ bundleID: String) -> Bool {
        guard !bundleID.isEmpty,
              !bundleID.contains("/"),
              !bundleID.contains(".."),
              bundleID != "NSGlobalDomain",
              bundleID != ".GlobalPreferences",
              bundleID != "com.apple.symbolichotkeys",
              bundleID != "com.apple.universalaccess" else {
            return false
        }
        return true
    }

    private static func loadPropertyList(at url: URL) -> [String: Any]? {
        guard let values = try? url.resourceValues(forKeys: [.isRegularFileKey, .fileSizeKey]),
              values.isRegularFile == true,
              let fileSize = values.fileSize,
              fileSize >= 0,
              fileSize <= maxPreferencePlistBytes else {
            return nil
        }

        guard let data = try? Data(contentsOf: url),
              data.count <= maxPreferencePlistBytes,
              let plist = try? PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any] else {
            return nil
        }
        return plist
    }

    private static func resolveAppName(forBundleIdentifier bundleID: String) -> String {
        if let appURL = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID) {
            return appURL.deletingPathExtension().lastPathComponent
        }
        return bundleID
    }
}
