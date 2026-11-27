import AppKit
import ApplicationServices
import CoreGraphics
import Foundation

public protocol RunningAppRepresentable: AnyObject {
    var bundleIdentifier: String? { get }
    var processIdentifier: pid_t { get }
    var isHidden: Bool { get }
    var isActive: Bool { get }
    var isTerminated: Bool { get }

    @discardableResult
    func hide() -> Bool
    @discardableResult
    func unhide() -> Bool
    @discardableResult
    func activate(options: NSApplication.ActivationOptions) -> Bool
}

public protocol WorkspaceControlling {
    var frontmostApplication: RunningAppRepresentable? { get }
    func runningApplications(withBundleIdentifier bundleIdentifier: String) -> [RunningAppRepresentable]
    func applicationURL(forBundleIdentifier bundleIdentifier: String, fallbackPath: String) -> URL?
    func hasVisibleWindow(for app: RunningAppRepresentable) -> Bool
    func openApplication(at url: URL)
    func openFinderWindow(customDirectoryPath: String?)
    func hideFinderWindowsFallback(for app: RunningAppRepresentable)
}

public extension WorkspaceControlling {
    func openNewFinderWindow() {
        openFinderWindow(customDirectoryPath: nil)
    }
}

public final class SystemRunningApp: RunningAppRepresentable {
    private let app: NSRunningApplication

    public init(_ app: NSRunningApplication) {
        self.app = app
    }

    public var bundleIdentifier: String? { app.bundleIdentifier }
    public var processIdentifier: pid_t { app.processIdentifier }
    public var isHidden: Bool { app.isHidden }
    public var isActive: Bool { app.isActive }
    public var isTerminated: Bool { app.isTerminated }

    @discardableResult
    public func hide() -> Bool {
        app.hide()
    }

    @discardableResult
    public func unhide() -> Bool {
        app.unhide()
    }

    @discardableResult
    public func activate(options: NSApplication.ActivationOptions) -> Bool {
        app.activate(options: options)
    }
}

public final class SystemWorkspaceController: WorkspaceControlling {
    public static let shared = SystemWorkspaceController()

    public init() {}

    public var frontmostApplication: RunningAppRepresentable? {
        NSWorkspace.shared.frontmostApplication.map(SystemRunningApp.init)
    }

    public func runningApplications(withBundleIdentifier bundleIdentifier: String) -> [RunningAppRepresentable] {
        NSRunningApplication.runningApplications(withBundleIdentifier: bundleIdentifier)
            .filter { !$0.isTerminated }
            .map(SystemRunningApp.init)
    }

    public func applicationURL(forBundleIdentifier bundleIdentifier: String, fallbackPath: String) -> URL? {
        if !fallbackPath.isEmpty {
            let candidateURL = URL(fileURLWithPath: fallbackPath)
            if Self.isValidAppBundle(at: candidateURL, expectedBundleIdentifier: bundleIdentifier) {
                return candidateURL
            }
        }
        return NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleIdentifier)
    }

    public static func isValidAppBundle(at url: URL, expectedBundleIdentifier: String) -> Bool {
        guard url.pathExtension.lowercased() == "app" else {
            return false
        }
        var isDirectory: ObjCBool = false
        guard FileManager.default.fileExists(atPath: url.path, isDirectory: &isDirectory),
              isDirectory.boolValue else {
            return false
        }
        guard let bundle = Bundle(url: url),
              let bundleID = bundle.bundleIdentifier else {
            return false
        }
        return bundleID == expectedBundleIdentifier
    }

    public static func resolvedDirectoryURL(from customPath: String?) -> URL {
        let homeURL = FileManager.default.homeDirectoryForCurrentUser
        guard let raw = customPath?.trimmingCharacters(in: .whitespacesAndNewlines),
              !raw.isEmpty else {
            return homeURL
        }
        let expanded = NSString(string: raw).expandingTildeInPath
        var isDirectory: ObjCBool = false
        if FileManager.default.fileExists(atPath: expanded, isDirectory: &isDirectory),
           isDirectory.boolValue {
            return URL(fileURLWithPath: expanded, isDirectory: true)
        }
        return homeURL
    }

    public func hasVisibleWindow(for app: RunningAppRepresentable) -> Bool {
        let pid = app.processIdentifier
        guard pid > 0 else { return false }
        let options: CGWindowListOption = [.optionOnScreenOnly, .excludeDesktopElements]
        guard let windowList = CGWindowListCopyWindowInfo(options, kCGNullWindowID) as? [[String: Any]] else {
            return true
        }
        for info in windowList {
            guard let ownerPID = info[kCGWindowOwnerPID as String] as? pid_t, ownerPID == pid else {
                continue
            }
            let layer = (info[kCGWindowLayer as String] as? Int) ?? 0
            guard layer == 0 else { continue }

            let alpha = (info[kCGWindowAlpha as String] as? Double) ?? 1.0
            guard alpha > 0.01 else { continue }

            guard let boundsDict = info[kCGWindowBounds as String] as? NSDictionary,
                  let bounds = CGRect(dictionaryRepresentation: boundsDict),
                  bounds.width >= 80,
                  bounds.height >= 60 else {
                continue
            }
            return true
        }
        return false
    }

    public func openApplication(at url: URL) {
        let configuration = NSWorkspace.OpenConfiguration()
        configuration.activates = true
        NSWorkspace.shared.openApplication(at: url, configuration: configuration) { _, _ in }
    }

    public func openFinderWindow(customDirectoryPath: String?) {
        let trimmedCustom = customDirectoryPath?.trimmingCharacters(in: .whitespacesAndNewlines)
        let hasCustomPath = !(trimmedCustom?.isEmpty ?? true)

        if !hasCustomPath {
            let finderApp = NSRunningApplication
                .runningApplications(withBundleIdentifier: AppShortcutRule.finderBundleIdentifier)
                .first { !$0.isTerminated }

            if AXIsProcessTrusted(), let finderApp {
                let axApp = AXUIElementCreateApplication(finderApp.processIdentifier)
                var windowsRef: CFTypeRef?
                let result = AXUIElementCopyAttributeValue(axApp, kAXWindowsAttribute as CFString, &windowsRef)
                if result == .success, let axWindows = windowsRef as? [AXUIElement] {
                    var unminimizedAny = false
                    for window in axWindows {
                        var minimizedRef: CFTypeRef?
                        if AXUIElementCopyAttributeValue(window, kAXMinimizedAttribute as CFString, &minimizedRef) == .success,
                           (minimizedRef as? Bool) == true || (minimizedRef as? NSNumber)?.boolValue == true {
                            if AXUIElementSetAttributeValue(window, kAXMinimizedAttribute as CFString, kCFBooleanFalse) == .success {
                                unminimizedAny = true
                            }
                        }
                    }
                    if unminimizedAny {
                        _ = finderApp.activate(options: [.activateAllWindows])
                        return
                    }
                }
            }
        }

        let targetURL = Self.resolvedDirectoryURL(from: trimmedCustom)
        if let finderURL = applicationURL(
            forBundleIdentifier: AppShortcutRule.finderBundleIdentifier,
            fallbackPath: AppShortcutRule.finderAppPath
        ) {
            let config = NSWorkspace.OpenConfiguration()
            config.activates = true
            NSWorkspace.shared.open([targetURL], withApplicationAt: finderURL, configuration: config) { _, _ in }
        } else {
            NSWorkspace.shared.open(targetURL)
        }
    }

    public func hideFinderWindowsFallback(for app: RunningAppRepresentable) {
        guard AXIsProcessTrusted() else { return }
        let pid = app.processIdentifier
        guard pid > 0 else { return }

        let axApp = AXUIElementCreateApplication(pid)
        var windowsRef: CFTypeRef?
        guard AXUIElementCopyAttributeValue(axApp, kAXWindowsAttribute as CFString, &windowsRef) == .success,
              let axWindows = windowsRef as? [AXUIElement] else {
            return
        }

        for window in axWindows {
            var roleRef: CFTypeRef?
            if AXUIElementCopyAttributeValue(window, kAXRoleAttribute as CFString, &roleRef) == .success,
               let role = roleRef as? String,
               role != (kAXWindowRole as String) {
                continue
            }

            var subroleRef: CFTypeRef?
            if AXUIElementCopyAttributeValue(window, kAXSubroleAttribute as CFString, &subroleRef) == .success,
               let subrole = subroleRef as? String,
               subrole == "AXDesktopWindow" {
                continue
            }

            _ = AXUIElementSetAttributeValue(window, kAXMinimizedAttribute as CFString, kCFBooleanTrue)
        }
    }
}

public final class AppSwitcherCore {
    private let workspace: WorkspaceControlling

    public init(workspace: WorkspaceControlling) {
        self.workspace = workspace
    }

    public func toggleApplication(rule: AppShortcutRule) {
        let runningApps = workspace.runningApplications(withBundleIdentifier: rule.bundleIdentifier)
            .filter { !$0.isTerminated }

        guard let app = runningApps.first else {
            if let url = workspace.applicationURL(forBundleIdentifier: rule.bundleIdentifier, fallbackPath: rule.appPath) {
                workspace.openApplication(at: url)
            }
            return
        }

        let isFrontmost = workspace.frontmostApplication?.bundleIdentifier == rule.bundleIdentifier || app.isActive

        if rule.isFinder {
            let hasWindow = workspace.hasVisibleWindow(for: app)
            if isFrontmost && !app.isHidden && hasWindow {
                if !app.hide() {
                    workspace.hideFinderWindowsFallback(for: app)
                }
                return
            }

            if app.isHidden {
                _ = app.unhide()
            }
            let hasCustomPath = !(rule.customTargetPath?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ?? true)
            if hasCustomPath {
                workspace.openFinderWindow(customDirectoryPath: rule.customTargetPath)
            } else {
                _ = app.activate(options: [.activateAllWindows])
                if !workspace.hasVisibleWindow(for: app) {
                    workspace.openFinderWindow(customDirectoryPath: nil)
                }
            }
            return
        }

        if isFrontmost && !app.isHidden {
            _ = app.hide()
            return
        }

        if app.isHidden {
            _ = app.unhide()
        }

        let activated = app.activate(options: [.activateAllWindows])
        if !activated || !workspace.hasVisibleWindow(for: app) {
            if let url = workspace.applicationURL(forBundleIdentifier: rule.bundleIdentifier, fallbackPath: rule.appPath) {
                workspace.openApplication(at: url)
            }
        }
    }
}

public enum AppSwitcher {
    public static func toggleApplication(rule: AppShortcutRule) {
        let work = {
            let core = AppSwitcherCore(workspace: SystemWorkspaceController.shared)
            core.toggleApplication(rule: rule)
        }
        if Thread.isMainThread {
            work()
        } else {
            DispatchQueue.main.async(execute: work)
        }
    }
}
