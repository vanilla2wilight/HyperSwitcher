import AppKit
import Combine
import Foundation

@MainActor
public final class ConfigStore: ObservableObject {
    public static let maxConfigFileBytes = 1_048_576

    @Published public var config: AppConfig

    public let configURL: URL

    public init(configURL: URL? = nil, legacyConfigURL: URL? = nil) {
        let effectiveLegacyURL: URL?
        if let configURL {
            self.configURL = configURL
            effectiveLegacyURL = legacyConfigURL
        } else {
            let appSupport = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
                ?? URL(fileURLWithPath: NSHomeDirectory()).appendingPathComponent("Library/Application Support", isDirectory: true)
            self.configURL = appSupport
                .appendingPathComponent("Qord", isDirectory: true)
                .appendingPathComponent("config.json")
            effectiveLegacyURL = legacyConfigURL ?? appSupport
                .appendingPathComponent("HyperSwitcher", isDirectory: true)
                .appendingPathComponent("config.json")
        }

        if let loaded = Self.loadConfig(from: self.configURL) {
            let healed = Self.healRulePaths(loaded.rules)
            self.config = AppConfig(
                hyperKeyEnabled: loaded.hyperKeyEnabled,
                hyperModifiers: loaded.hyperModifiers,
                rules: healed.rules
            )
            if healed.didChange {
                self.save()
            }
        } else if !FileManager.default.fileExists(atPath: self.configURL.path),
                  !Self.isSymbolicLink(self.configURL),
                  let legacyURL = effectiveLegacyURL,
                  let migrated = Self.loadConfig(from: legacyURL) {
            let healed = Self.healRulePaths(migrated.rules)
            self.config = AppConfig(
                hyperKeyEnabled: migrated.hyperKeyEnabled,
                hyperModifiers: migrated.hyperModifiers,
                rules: healed.rules
            )
            self.save()
        } else {
            self.config = AppConfig()
            self.save()
        }
    }

    nonisolated public static func defaultAppPathResolver(forBundleIdentifier bundleIdentifier: String) -> String? {
        NSWorkspace.shared
            .urlForApplication(withBundleIdentifier: bundleIdentifier)?
            .resolvingSymlinksInPath()
            .path
    }

    nonisolated public static func healRulePaths(
        _ rules: [AppShortcutRule],
        resolver: (String) -> String? = defaultAppPathResolver(forBundleIdentifier:)
    ) -> (rules: [AppShortcutRule], didChange: Bool) {
        var didChange = false
        let updatedRules = rules.map { rule -> AppShortcutRule in
            var repaired = rule

            if let resolvedPrimary = healedPathIfNeeded(
                currentPath: rule.appPath,
                bundleIdentifier: rule.bundleIdentifier,
                resolver: resolver
            ) {
                repaired.appPath = resolvedPrimary
                didChange = true
            }

            if var secondary = rule.secondaryApp,
               let resolvedSecondary = healedPathIfNeeded(
                   currentPath: secondary.appPath,
                   bundleIdentifier: secondary.bundleIdentifier,
                   resolver: resolver
               ) {
                secondary.appPath = resolvedSecondary
                repaired.secondaryApp = secondary
                didChange = true
            }

            return repaired
        }
        return (updatedRules, didChange)
    }

    nonisolated private static func healedPathIfNeeded(
        currentPath: String,
        bundleIdentifier: String,
        resolver: (String) -> String?
    ) -> String? {
        let exists = !currentPath.isEmpty && FileManager.default.fileExists(atPath: currentPath)
        let resolvedCurrent = exists ? URL(fileURLWithPath: currentPath).resolvingSymlinksInPath().path : currentPath
        let isStaleOrSymlink = !exists || resolvedCurrent != currentPath

        guard isStaleOrSymlink else {
            return nil
        }

        if let resolvedTarget = resolver(bundleIdentifier),
           !resolvedTarget.isEmpty,
           resolvedTarget != currentPath {
            return resolvedTarget
        }

        return nil
    }

    private static func isSymbolicLink(_ url: URL) -> Bool {
        guard let values = try? url.resourceValues(forKeys: [.isSymbolicLinkKey]) else {
            return false
        }
        return values.isSymbolicLink == true
    }

    private static func loadConfig(from url: URL) -> AppConfig? {
        let directory = url.deletingLastPathComponent()
        guard !isSymbolicLink(directory),
              FileManager.default.fileExists(atPath: url.path),
              !isSymbolicLink(url) else {
            return nil
        }
        do {
            let attributes = try FileManager.default.attributesOfItem(atPath: url.path)
            if let fileSize = attributes[.size] as? NSNumber,
               fileSize.intValue > maxConfigFileBytes {
                return nil
            }
            let data = try Data(contentsOf: url)
            guard data.count <= maxConfigFileBytes else {
                return nil
            }
            return try JSONDecoder().decode(AppConfig.self, from: data)
        } catch {
            return nil
        }
    }

    public func save() {
        do {
            let directory = configURL.deletingLastPathComponent()
            if Self.isSymbolicLink(directory) {
                return
            }
            try FileManager.default.createDirectory(
                at: directory,
                withIntermediateDirectories: true,
                attributes: [.posixPermissions: 0o700]
            )
            if Self.isSymbolicLink(directory) ||
                (FileManager.default.fileExists(atPath: configURL.path) && Self.isSymbolicLink(configURL)) {
                return
            }
            try? FileManager.default.setAttributes(
                [.posixPermissions: 0o700],
                ofItemAtPath: directory.path
            )
            let encoder = JSONEncoder()
            encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
            let data = try encoder.encode(config)
            try data.write(to: configURL, options: .atomic)
            try? FileManager.default.setAttributes(
                [.posixPermissions: 0o600],
                ofItemAtPath: configURL.path
            )
        } catch {
            // Best-effort persistence; avoid crashing UI on disk write errors.
        }
    }

    public func addRule(_ rule: AppShortcutRule) {
        config.rules.append(rule)
        save()
    }

    public func updateRule(_ rule: AppShortcutRule) {
        if let index = config.rules.firstIndex(where: { $0.id == rule.id }) {
            config.rules[index] = rule
        } else {
            config.rules.append(rule)
        }
        save()
    }

    public func deleteRule(id: UUID) {
        config.rules.removeAll { $0.id == id }
        save()
    }

    public func setHyperKeyEnabled(_ enabled: Bool) {
        config.hyperKeyEnabled = enabled
        save()
    }

    public func setHyperModifiers(_ modifiers: KeyModifiers) {
        guard modifiers.isValidHyperSelection else { return }
        config.hyperModifiers = modifiers
        save()
    }
}
