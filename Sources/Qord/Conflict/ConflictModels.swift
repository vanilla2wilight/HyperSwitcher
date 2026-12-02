import Foundation

public enum ConflictSeverity: Int, Codable, Comparable, Sendable {
    case info = 1
    case warning = 2
    case error = 3

    public static func < (lhs: ConflictSeverity, rhs: ConflictSeverity) -> Bool {
        lhs.rawValue < rhs.rawValue
    }
}

public enum ConflictSource: String, Codable, Sendable {
    case internalRule
    case systemSymbolicHotKey
    case systemReserved
    case otherAppCustom
    case commonAppConvention

    public var label: String {
        switch self {
        case .internalRule:
            return "内部规则重复"
        case .systemSymbolicHotKey:
            return "系统符号热键"
        case .systemReserved:
            return "系统保留快捷键"
        case .otherAppCustom:
            return "其他应用快捷键"
        case .commonAppConvention:
            return "常见应用约定"
        }
    }
}

public struct ShortcutConflict: Identifiable, Hashable, Sendable {
    public let id: UUID
    public let severity: ConflictSeverity
    public let source: ConflictSource
    public let title: String
    public let detail: String
    public let appName: String?

    public init(
        id: UUID = UUID(),
        severity: ConflictSeverity,
        source: ConflictSource,
        title: String,
        detail: String,
        appName: String? = nil
    ) {
        self.id = id
        self.severity = severity
        self.source = source
        self.title = title
        self.detail = detail
        self.appName = appName
    }
}

internal enum SafePlistLoader: Sendable {
    static let maxPlistBytes = 2_097_152 // 2 MiB

    static func loadDictionary(at url: URL, maxBytes: Int = maxPlistBytes) -> [String: Any]? {
        guard let values = try? url.resourceValues(forKeys: [.isRegularFileKey, .isSymbolicLinkKey, .fileSizeKey]),
              values.isRegularFile == true,
              values.isSymbolicLink != true,
              let fileSize = values.fileSize,
              fileSize >= 0,
              fileSize <= maxBytes else {
            return nil
        }

        guard let data = try? Data(contentsOf: url),
              data.count <= maxBytes,
              let plist = try? PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any] else {
            return nil
        }
        return plist
    }
}
