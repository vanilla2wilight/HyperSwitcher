import AppKit
import CoreGraphics
import Foundation

public struct KeyModifiers: OptionSet, Codable, Hashable, Sendable {
    public let rawValue: UInt

    public init(rawValue: UInt) {
        self.rawValue = rawValue
    }

    public static let control = KeyModifiers(rawValue: 1 << 0)
    public static let option = KeyModifiers(rawValue: 1 << 1)
    public static let shift = KeyModifiers(rawValue: 1 << 2)
    public static let command = KeyModifiers(rawValue: 1 << 3)

    public static let hyper: KeyModifiers = [.control, .option, .shift, .command]

    public init(cgEventFlags: CGEventFlags) {
        var result: KeyModifiers = []
        if cgEventFlags.contains(.maskControl) { result.insert(.control) }
        if cgEventFlags.contains(.maskAlternate) { result.insert(.option) }
        if cgEventFlags.contains(.maskShift) { result.insert(.shift) }
        if cgEventFlags.contains(.maskCommand) { result.insert(.command) }
        self = result
    }

    public init(nsEventModifierFlags: NSEvent.ModifierFlags) {
        var result: KeyModifiers = []
        if nsEventModifierFlags.contains(.control) { result.insert(.control) }
        if nsEventModifierFlags.contains(.option) { result.insert(.option) }
        if nsEventModifierFlags.contains(.shift) { result.insert(.shift) }
        if nsEventModifierFlags.contains(.command) { result.insert(.command) }
        self = result
    }

    public var cgEventFlags: CGEventFlags {
        var flags: CGEventFlags = []
        if contains(.control) { flags.insert(.maskControl) }
        if contains(.option) { flags.insert(.maskAlternate) }
        if contains(.shift) { flags.insert(.maskShift) }
        if contains(.command) { flags.insert(.maskCommand) }
        return flags
    }

    public var nsEventModifierFlags: NSEvent.ModifierFlags {
        var flags: NSEvent.ModifierFlags = []
        if contains(.control) { flags.insert(.control) }
        if contains(.option) { flags.insert(.option) }
        if contains(.shift) { flags.insert(.shift) }
        if contains(.command) { flags.insert(.command) }
        return flags
    }

    public var displaySymbols: String {
        var result = ""
        if contains(.control) { result += "⌃" }
        if contains(.option) { result += "⌥" }
        if contains(.shift) { result += "⇧" }
        if contains(.command) { result += "⌘" }
        return result
    }
}

public struct KeyCombo: Codable, Hashable, Sendable {
    public var keyCode: UInt16
    public var modifiers: KeyModifiers

    public init(keyCode: UInt16, modifiers: KeyModifiers) {
        self.keyCode = keyCode
        self.modifiers = modifiers
    }

    public var keyDisplayName: String {
        KeyCodeCatalog.displayName(for: keyCode) ?? "Key(\(keyCode))"
    }

    public var displayString: String {
        "\(modifiers.displaySymbols)\(keyDisplayName)"
    }

    public var isValidForAppShortcut: Bool {
        !modifiers.isEmpty && KeyCodeCatalog.isLetterOrDigit(keyCode)
    }
}

public enum KeyCodeCatalog: Sendable {
    public static let capsLockMappedF18KeyCode: UInt16 = 79

    private static let letterKeyCodes: [UInt16: String] = [
        0: "A",
        1: "S",
        2: "D",
        3: "F",
        4: "H",
        5: "G",
        6: "Z",
        7: "X",
        8: "C",
        9: "V",
        11: "B",
        12: "Q",
        13: "W",
        14: "E",
        15: "R",
        16: "Y",
        17: "T",
        31: "O",
        32: "U",
        34: "I",
        35: "P",
        37: "L",
        38: "J",
        40: "K",
        45: "N",
        46: "M"
    ]

    private static let digitKeyCodes: [UInt16: String] = [
        18: "1",
        19: "2",
        20: "3",
        21: "4",
        22: "6",
        23: "5",
        25: "9",
        26: "7",
        28: "8",
        29: "0"
    ]

    private static let specialDisplayNames: [UInt16: String] = [
        36: "↩",
        48: "⇥",
        49: "Space",
        51: "⌫",
        53: "⎋",
        79: "F18",
        96: "F5",
        97: "F6",
        98: "F7",
        99: "F3",
        100: "F8",
        101: "F9",
        103: "F11",
        109: "F10",
        111: "F12",
        118: "F4",
        120: "F2",
        122: "F1",
        123: "←",
        124: "→",
        125: "↓",
        126: "↑"
    ]

    private static let characterToKeyCode: [String: UInt16] = {
        var map: [String: UInt16] = [:]
        for (code, label) in letterKeyCodes {
            map[label.lowercased()] = code
        }
        for (code, label) in digitKeyCodes {
            map[label] = code
        }
        return map
    }()

    public static func isLetterOrDigit(_ keyCode: UInt16) -> Bool {
        letterKeyCodes[keyCode] != nil || digitKeyCodes[keyCode] != nil
    }

    public static func displayName(for keyCode: UInt16) -> String? {
        letterKeyCodes[keyCode] ?? digitKeyCodes[keyCode] ?? specialDisplayNames[keyCode]
    }

    public static func character(for keyCode: UInt16) -> String? {
        if let letter = letterKeyCodes[keyCode] {
            return letter.lowercased()
        }
        return digitKeyCodes[keyCode]
    }

    public static func keyCode(forCharacter char: String) -> UInt16? {
        let trimmed = char.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard trimmed.count == 1 else { return nil }
        return characterToKeyCode[trimmed]
    }
}

public struct AppShortcutRule: Codable, Identifiable, Hashable, Sendable {
    public static let finderBundleIdentifier = "com.apple.finder"
    public static let finderAppPath = "/System/Library/CoreServices/Finder.app"

    public var id: UUID
    public var appName: String
    public var bundleIdentifier: String
    public var appPath: String
    public var shortcut: KeyCombo
    public var isEnabled: Bool
    public var customTargetPath: String?

    public init(
        id: UUID = UUID(),
        appName: String,
        bundleIdentifier: String,
        appPath: String,
        shortcut: KeyCombo,
        isEnabled: Bool = true,
        customTargetPath: String? = nil
    ) {
        self.id = id
        self.appName = appName
        self.bundleIdentifier = bundleIdentifier
        self.appPath = appPath
        self.shortcut = shortcut
        self.isEnabled = isEnabled
        self.customTargetPath = customTargetPath
    }

    public var isFinder: Bool {
        bundleIdentifier == Self.finderBundleIdentifier
    }

    public var displayTargetFolder: String? {
        guard let raw = customTargetPath?.trimmingCharacters(in: .whitespacesAndNewlines),
              !raw.isEmpty else {
            return nil
        }
        let homePath = FileManager.default.homeDirectoryForCurrentUser.path
        if raw == homePath {
            return "~"
        }
        let homePrefix = homePath.hasSuffix("/") ? homePath : homePath + "/"
        if raw.hasPrefix(homePrefix) {
            return "~/" + String(raw.dropFirst(homePrefix.count))
        }
        return raw
    }

    public static func defaultSafariRule() -> AppShortcutRule {
        let resolvedSafariPath = NSWorkspace.shared
            .urlForApplication(withBundleIdentifier: "com.apple.Safari")?
            .resolvingSymlinksInPath().path ?? "/Applications/Safari.app"
        return AppShortcutRule(
            appName: "Safari",
            bundleIdentifier: "com.apple.Safari",
            appPath: resolvedSafariPath,
            shortcut: KeyCombo(keyCode: 1, modifiers: .option),
            isEnabled: true
        )
    }
}

public struct AppConfig: Codable, Equatable, Sendable {
    public var hyperKeyEnabled: Bool
    public var rules: [AppShortcutRule]

    public init(
        hyperKeyEnabled: Bool = true,
        rules: [AppShortcutRule] = [AppShortcutRule.defaultSafariRule()]
    ) {
        self.hyperKeyEnabled = hyperKeyEnabled
        self.rules = rules
    }
}
