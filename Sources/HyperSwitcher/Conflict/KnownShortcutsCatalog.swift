import Foundation

public struct KnownShortcutEntry: Hashable, Sendable {
    public let combo: KeyCombo
    public let severity: ConflictSeverity
    public let source: ConflictSource
    public let title: String
    public let detail: String

    public init(
        combo: KeyCombo,
        severity: ConflictSeverity,
        source: ConflictSource,
        title: String,
        detail: String
    ) {
        self.combo = combo
        self.severity = severity
        self.source = source
        self.title = title
        self.detail = detail
    }
}

public enum KnownShortcutsCatalog: Sendable {
    // Virtual key codes on macOS ANSI layout for non-alphanumeric keys
    private static let keyCodeComma: UInt16 = 43
    private static let keyCodeTab: UInt16 = 48
    private static let keyCodeSpace: UInt16 = 49
    private static let keyCodeEscape: UInt16 = 53

    public static let systemReserved: [KnownShortcutEntry] = [
        reserved(keyCodeTab, .command, "系统应用切换器 (⌘Tab)", "用于在已打开的应用程序之间切换"),
        reserved(keyCodeTab, [.command, .shift], "反向系统应用切换器 (⌘⇧Tab)", "用于反向切换已打开的应用程序"),
        reserved(keyCodeSpace, .command, "聚焦搜索 Spotlight (⌘Space)", "系统级全局搜索快捷方式"),
        reserved(12, [.control, .command], "锁定屏幕 (⌃⌘Q)", "立即锁定 macOS 屏幕"),
        reserved(keyCodeEscape, [.option, .command], "强制退出应用 (⌥⌘Esc)", "打开强制退出应用程序窗口"),
        reserved(12, .command, "退出当前应用 (⌘Q)", "几乎所有 macOS 应用的标准退出快捷键"),
        reserved(4, .command, "隐藏当前应用 (⌘H)", "隐藏当前处于前台的应用程序"),
        reserved(4, [.option, .command], "隐藏其他应用 (⌥⌘H)", "隐藏除当前应用外的所有其他应用"),
        reserved(46, .command, "最小化当前窗口 (⌘M)", "将当前前台窗口最小化到程序坞"),
        reserved(13, .command, "关闭当前窗口 (⌘W)", "关闭当前窗口或标签页"),
        reserved(20, [.command, .shift], "截取整个屏幕 (⌘⇧3)", "macOS 默认全屏截图快捷键"),
        reserved(21, [.command, .shift], "截取选定区域 (⌘⇧4)", "macOS 默认选区截图快捷键"),
        reserved(23, [.command, .shift], "截屏与录屏工具 (⌘⇧5)", "macOS 默认截屏控制栏快捷键"),
        reserved(keyCodeSpace, [.control, .command], "表情与符号面板 (⌃⌘Space)", "打开系统字符检视器 / Emoji 面板"),
        reserved(keyCodeComma, .command, "打开应用设置 (⌘,)", "macOS 应用通用的偏好设置快捷键"),
        reserved(3, [.control, .command], "切换全屏模式 (⌃⌘F)", "进入或退出 macOS 窗口全屏状态")
    ]

    public static let commonConventions: [KnownShortcutEntry] = [
        convention(8, .command, "复制 (⌘C)", "绝大多数应用通用的复制快捷键"),
        convention(9, .command, "粘贴 (⌘V)", "绝大多数应用通用的粘贴快捷键"),
        convention(7, .command, "剪切 (⌘X)", "绝大多数应用通用的剪切快捷键"),
        convention(6, .command, "撤销 (⌘Z)", "绝大多数应用通用的撤销快捷键"),
        convention(6, [.command, .shift], "重做 (⌘⇧Z)", "绝大多数应用通用的重做快捷键"),
        convention(1, .command, "保存 (⌘S)", "绝大多数应用通用的保存文档快捷键"),
        convention(3, .command, "查找 (⌘F)", "绝大多数应用通用的页内/文档查找快捷键"),
        convention(0, .command, "全选 (⌘A)", "绝大多数应用通用的全选快捷键"),
        convention(45, .command, "新建 (⌘N)", "常见的新建窗口或新建文档快捷键"),
        convention(17, .command, "新建标签页 (⌘T)", "浏览器与多标签应用常见的新建标签页快捷键"),
        convention(35, .command, "打印 (⌘P)", "常见应用的打印快捷键"),
        convention(15, .command, "刷新 / 重新载入 (⌘R)", "浏览器和开发工具常见的刷新快捷键"),
        convention(31, .command, "打开文件 (⌘O)", "常见应用的打开文件对话框快捷键"),
        convention(37, .command, "聚焦地址栏 / 跳转 (⌘L)", "浏览器聚焦地址栏或编辑器跳转到行快捷键"),
        convention(40, .command, "命令面板 / 插入链接 (⌘K)", "常见效率工具与编辑器中的快捷命令面板或链接快捷键"),
        convention(11, .command, "加粗 / 切换侧边栏 (⌘B)", "编辑器中加粗文本或切换侧边栏快捷键"),
        convention(34, .command, "斜体 / 显示简介 (⌘I)", "编辑器中斜体或访达显示简介快捷键"),
        convention(32, .command, "下划线 (⌘U)", "文本编辑器常见的下划线快捷键"),
        convention(35, [.command, .shift], "命令面板 / 页面设置 (⌘⇧P)", "常见 IDE 的命令面板或通用页面设置快捷键"),
        convention(keyCodeSpace, .option, "第三方启动器默认热键 (⌥Space)", "Raycast、Alfred 等第三方启动器常用默认唤醒快捷键")
    ]

    public static func findMatches(for combo: KeyCombo) -> [KnownShortcutEntry] {
        (systemReserved + commonConventions).filter { $0.combo == combo }
    }

    private static func reserved(
        _ keyCode: UInt16,
        _ modifiers: KeyModifiers,
        _ title: String,
        _ detail: String
    ) -> KnownShortcutEntry {
        KnownShortcutEntry(
            combo: KeyCombo(keyCode: keyCode, modifiers: modifiers),
            severity: .warning,
            source: .systemReserved,
            title: title,
            detail: detail
        )
    }

    private static func convention(
        _ keyCode: UInt16,
        _ modifiers: KeyModifiers,
        _ title: String,
        _ detail: String
    ) -> KnownShortcutEntry {
        KnownShortcutEntry(
            combo: KeyCombo(keyCode: keyCode, modifiers: modifiers),
            severity: .info,
            source: .commonAppConvention,
            title: title,
            detail: detail
        )
    }
}
