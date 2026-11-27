import CoreGraphics
import Foundation

public struct SymbolicHotKeyEntry: Hashable, Sendable {
    public let id: Int
    public let name: String
    public let combo: KeyCombo

    public init(id: Int, name: String, combo: KeyCombo) {
        self.id = id
        self.name = name
        self.combo = combo
    }
}

public enum SymbolicHotKeysParser: Sendable {
    private static let shiftMask: UInt64 = UInt64(CGEventFlags.maskShift.rawValue)       // 0x20000
    private static let controlMask: UInt64 = UInt64(CGEventFlags.maskControl.rawValue)   // 0x40000
    private static let optionMask: UInt64 = UInt64(CGEventFlags.maskAlternate.rawValue)  // 0x80000
    private static let commandMask: UInt64 = UInt64(CGEventFlags.maskCommand.rawValue)   // 0x100000

    public static func loadEnabledHotKeys() -> [SymbolicHotKeyEntry] {
        if let defaults = UserDefaults(suiteName: "com.apple.symbolichotkeys"),
           let dict = defaults.dictionaryRepresentation()["AppleSymbolicHotKeys"] as? [String: Any],
           !dict.isEmpty {
            return parse(dictionary: dict)
        }

        let plistURL = FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Library/Preferences/com.apple.symbolichotkeys.plist")
        return loadEnabledHotKeys(fromPlistURL: plistURL)
    }

    internal static func loadEnabledHotKeys(fromPlistURL plistURL: URL) -> [SymbolicHotKeyEntry] {
        guard let plist = SafePlistLoader.loadDictionary(at: plistURL) else {
            return []
        }
        return parse(dictionary: plist)
    }

    public static func parse(dictionary: [String: Any]) -> [SymbolicHotKeyEntry] {
        let hotKeysDict: [String: Any]
        if let nested = dictionary["AppleSymbolicHotKeys"] as? [String: Any] {
            hotKeysDict = nested
        } else {
            hotKeysDict = dictionary
        }

        var entries: [SymbolicHotKeyEntry] = []
        let sortedKeys = hotKeysDict.keys.sorted { lhs, rhs in
            switch (Int(lhs), Int(rhs)) {
            case let (l?, r?): return l < r
            default: return lhs < rhs
            }
        }

        for key in sortedKeys {
            guard let hotKeyID = Int(key),
                  let entryDict = hotKeysDict[key] as? [String: Any],
                  isEnabled(entryDict["enabled"]),
                  let valueDict = entryDict["value"] as? [String: Any],
                  (valueDict["type"] as? String) == "standard",
                  let parameters = valueDict["parameters"] as? [Any],
                  parameters.count >= 3,
                  let virtualKeyCode = integerValue(parameters[1]),
                  virtualKeyCode >= 0,
                  virtualKeyCode < Int(UInt16.max),
                  let rawFlags = unsignedIntegerValue(parameters[2]) else {
                continue
            }

            let modifiers = modifiers(fromFlags: rawFlags)
            let combo = KeyCombo(keyCode: UInt16(virtualKeyCode), modifiers: modifiers)
            let name = description(forHotKeyID: hotKeyID)
            entries.append(SymbolicHotKeyEntry(id: hotKeyID, name: name, combo: combo))
        }

        return entries
    }

    public static func modifiers(fromFlags flags: UInt64) -> KeyModifiers {
        var result: KeyModifiers = []
        if (flags & controlMask) != 0 { result.insert(.control) }
        if (flags & optionMask) != 0 { result.insert(.option) }
        if (flags & shiftMask) != 0 { result.insert(.shift) }
        if (flags & commandMask) != 0 { result.insert(.command) }
        return result
    }

    public static func description(forHotKeyID id: Int) -> String {
        switch id {
        case 7: return "切换全键盘控制模式"
        case 8: return "将焦点移至菜单栏"
        case 9: return "将焦点移至程序坞 (Dock)"
        case 10: return "将焦点移至活跃或下一个窗口"
        case 11: return "将焦点移至窗口工具栏"
        case 12: return "将焦点移至浮动窗口"
        case 13: return "更改功能键控制目标"
        case 15, 16, 17, 18, 19, 20, 21, 22, 23, 24, 25, 26:
            return "键盘辅助与缩放控制"
        case 27: return "切换当前应用的下一个窗口"
        case 28: return "截取整个屏幕并保存为文件"
        case 29: return "截取整个屏幕到剪贴板"
        case 30: return "截取选定区域并保存为文件"
        case 31: return "截取选定区域到剪贴板"
        case 32: return "打开调度中心 (Mission Control)"
        case 33: return "显示当前应用程序窗口 (App Exposé)"
        case 34, 35: return "调度中心 / 应用程序窗口（慢速动画）"
        case 36, 37: return "显示桌面 (Show Desktop)"
        case 52: return "自动隐藏和显示程序坞 (Dock)"
        case 57: return "在词典中查询选中字词"
        case 59: return "将焦点移至状态菜单"
        case 60: return "选择上一个输入源（输入法）"
        case 61: return "选择输入法菜单中的下一个输入源"
        case 64: return "显示聚焦搜索 (Spotlight)"
        case 65: return "显示访达搜索窗口"
        case 70: return "切换屏幕缩放"
        case 73: return "开启或关闭旁白 (VoiceOver)"
        case 79: return "向左移动一个桌面空间"
        case 80: return "向左移动一个桌面空间（含窗口）"
        case 81: return "向右移动一个桌面空间"
        case 82: return "向右移动一个桌面空间（含窗口）"
        case 98: return "打开或聚焦帮助菜单"
        case 118...127:
            return "切换到桌面空间 \(id - 117)"
        case 160: return "开始听写"
        case 162: return "切换专注模式 / 勿扰模式"
        case 163: return "显示通知中心"
        case 164: return "唤醒 Siri"
        case 175: return "打开启动台 (Launchpad)"
        case 179: return "切换下一个输入法"
        case 184: return "截屏与录屏选项面板"
        case 190: return "打开快速备忘录 (Quick Note)"
        case 220...245:
            return "macOS 窗口平铺与排列快捷键"
        default:
            return "macOS 系统符号热键 (#\(id))"
        }
    }

    private static func isEnabled(_ raw: Any?) -> Bool {
        if let boolVal = raw as? Bool {
            return boolVal
        }
        if let numVal = raw as? NSNumber {
            return numVal.boolValue
        }
        if let intVal = raw as? Int {
            return intVal != 0
        }
        return false
    }

    private static func integerValue(_ raw: Any) -> Int? {
        if let intVal = raw as? Int {
            return intVal
        }
        if let numVal = raw as? NSNumber {
            return numVal.intValue
        }
        return nil
    }

    private static func unsignedIntegerValue(_ raw: Any) -> UInt64? {
        if let uintVal = raw as? UInt64 {
            return uintVal
        }
        if let intVal = raw as? Int, intVal >= 0 {
            return UInt64(intVal)
        }
        if let numVal = raw as? NSNumber {
            return numVal.uint64Value
        }
        return nil
    }
}
