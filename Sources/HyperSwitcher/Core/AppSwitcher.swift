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
    func openApplication(at url: URL, activates: Bool)
    func openFinderWindow(customDirectoryPath: String?)
    func hideFinderWindowsFallback(for app: RunningAppRepresentable)
    func isWorkspaceCurrentlyTiled(
        primaryApp: RunningAppRepresentable,
        secondaryApp: RunningAppRepresentable,
        layout: WorkspaceSplitLayout,
        ratio: Double
    ) -> Bool
    func arrangeWorkspaceWindows(
        primaryBundleID: String,
        secondaryBundleID: String,
        layout: WorkspaceSplitLayout,
        ratio: Double
    )
}

public extension WorkspaceControlling {
    func openApplication(at url: URL) {
        openApplication(at: url, activates: true)
    }

    func openNewFinderWindow() {
        openFinderWindow(customDirectoryPath: nil)
    }

    func isWorkspaceCurrentlyTiled(
        primaryApp: RunningAppRepresentable,
        secondaryApp: RunningAppRepresentable,
        layout: WorkspaceSplitLayout,
        ratio: Double
    ) -> Bool {
        false
    }

    func arrangeWorkspaceWindows(
        primaryBundleID: String,
        secondaryBundleID: String,
        layout: WorkspaceSplitLayout,
        ratio: Double
    ) {}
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

    private var pendingArrangeTask: Task<Void, Never>?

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
        WindowTiler.topWindowBounds(for: app.processIdentifier) != nil
    }

    public func openApplication(at url: URL, activates: Bool) {
        let configuration = NSWorkspace.OpenConfiguration()
        configuration.activates = activates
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

    public func isWorkspaceCurrentlyTiled(
        primaryApp: RunningAppRepresentable,
        secondaryApp: RunningAppRepresentable,
        layout: WorkspaceSplitLayout,
        ratio: Double
    ) -> Bool {
        guard let screen = WindowTiler.activeVisibleFrame() else {
            return false
        }
        let frames = WindowTiler.computeSplitFrames(
            visibleFrame: screen.visibleFrame,
            primaryScreenHeight: screen.primaryScreenHeight,
            layout: layout,
            ratio: ratio
        )
        let primaryBounds = WindowTiler.topWindowBounds(for: primaryApp.processIdentifier)
        let secondaryBounds = WindowTiler.topWindowBounds(for: secondaryApp.processIdentifier)
        return WindowTiler.areWindowsApproximatelyTiled(
            primaryBounds: primaryBounds,
            secondaryBounds: secondaryBounds,
            expectedPrimary: frames.primary,
            expectedSecondary: frames.secondary
        )
    }

    public func arrangeWorkspaceWindows(
        primaryBundleID: String,
        secondaryBundleID: String,
        layout: WorkspaceSplitLayout,
        ratio: Double
    ) {
        pendingArrangeTask?.cancel()
        pendingArrangeTask = Task { @MainActor in
            guard AXIsProcessTrusted(),
                  let screen = WindowTiler.activeVisibleFrame() else {
                return
            }

            let frames = WindowTiler.computeSplitFrames(
                visibleFrame: screen.visibleFrame,
                primaryScreenHeight: screen.primaryScreenHeight,
                layout: layout,
                ratio: ratio
            )

            var primaryTiled = false
            var secondaryTiled = false

            for _ in 0..<30 {
                if Task.isCancelled { return }

                let primaryApp = NSRunningApplication
                    .runningApplications(withBundleIdentifier: primaryBundleID)
                    .first { !$0.isTerminated }
                let secondaryApp = NSRunningApplication
                    .runningApplications(withBundleIdentifier: secondaryBundleID)
                    .first { !$0.isTerminated }

                if let secondaryApp {
                    if secondaryApp.isHidden { _ = secondaryApp.unhide() }
                    _ = secondaryApp.activate(options: [.activateAllWindows])
                    secondaryTiled = WindowTiler.tileApplicationWindow(
                        pid: secondaryApp.processIdentifier,
                        to: frames.secondary
                    )
                }

                if let primaryApp {
                    if primaryApp.isHidden { _ = primaryApp.unhide() }
                    _ = primaryApp.activate(options: [.activateAllWindows])
                    primaryTiled = WindowTiler.tileApplicationWindow(
                        pid: primaryApp.processIdentifier,
                        to: frames.primary
                    )
                }

                if primaryTiled && secondaryTiled {
                    break
                }

                try? await Task.sleep(nanoseconds: 100_000_000)
            }

            if Task.isCancelled { return }
            try? await Task.sleep(nanoseconds: 150_000_000)
            if Task.isCancelled { return }

            // Settle pass to finalize window frames and ensure primary window keeps focus.
            if let secondaryApp = NSRunningApplication
                .runningApplications(withBundleIdentifier: secondaryBundleID)
                .first(where: { !$0.isTerminated }) {
                _ = secondaryApp.activate(options: [.activateAllWindows])
                _ = WindowTiler.tileApplicationWindow(
                    pid: secondaryApp.processIdentifier,
                    to: frames.secondary
                )
            }
            if let primaryApp = NSRunningApplication
                .runningApplications(withBundleIdentifier: primaryBundleID)
                .first(where: { !$0.isTerminated }) {
                _ = primaryApp.activate(options: [.activateAllWindows])
                _ = WindowTiler.tileApplicationWindow(
                    pid: primaryApp.processIdentifier,
                    to: frames.primary
                )
            }
        }
    }
}

public final class AppSwitcherCore {
    private let workspace: WorkspaceControlling

    public init(workspace: WorkspaceControlling) {
        self.workspace = workspace
    }

    public func toggleApplication(rule: AppShortcutRule) {
        if let secondary = rule.secondaryApp {
            toggleWorkspace(rule: rule, secondary: secondary)
            return
        }

        let runningApps = workspace.runningApplications(withBundleIdentifier: rule.bundleIdentifier)
            .filter { !$0.isTerminated }

        guard let app = runningApps.first else {
            if let url = workspace.applicationURL(forBundleIdentifier: rule.bundleIdentifier, fallbackPath: rule.appPath) {
                workspace.openApplication(at: url, activates: true)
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
                workspace.openApplication(at: url, activates: true)
            }
        }
    }

    private func toggleWorkspace(rule: AppShortcutRule, secondary: SecondaryAppTarget) {
        let appA = workspace.runningApplications(withBundleIdentifier: rule.bundleIdentifier)
            .first { !$0.isTerminated }
        let appB = workspace.runningApplications(withBundleIdentifier: secondary.bundleIdentifier)
            .first { !$0.isTerminated }

        let aVisible = appA.map { !$0.isHidden && workspace.hasVisibleWindow(for: $0) } ?? false
        let bVisible = appB.map { !$0.isHidden && workspace.hasVisibleWindow(for: $0) } ?? false
        let frontmostID = workspace.frontmostApplication?.bundleIdentifier
        let eitherFrontmost = (frontmostID == rule.bundleIdentifier) ||
            (frontmostID == secondary.bundleIdentifier) ||
            (appA?.isActive == true) ||
            (appB?.isActive == true)

        let alreadyTiled: Bool
        if let appA, let appB {
            alreadyTiled = workspace.isWorkspaceCurrentlyTiled(
                primaryApp: appA,
                secondaryApp: appB,
                layout: rule.effectiveSplitLayout,
                ratio: rule.effectiveSplitRatio
            )
        } else {
            alreadyTiled = false
        }

        // Hide state: both visible, at least one frontmost, and already tiled -> hide non-frontmost first.
        if aVisible && bVisible && eitherFrontmost && alreadyTiled, let appA, let appB {
            let aIsFrontmost = (frontmostID == rule.bundleIdentifier) || appA.isActive
            let hideOrder: [RunningAppRepresentable] = aIsFrontmost ? [appB, appA] : [appA, appB]
            for targetApp in hideOrder {
                if !targetApp.hide() {
                    workspace.hideFinderWindowsFallback(for: targetApp)
                }
            }
            return
        }

        // Launch / Show & Tile state
        ensureAppReady(
            runningApp: appA,
            bundleIdentifier: rule.bundleIdentifier,
            appPath: rule.appPath,
            isFinder: rule.isFinder,
            customFinderPath: rule.isFinder ? rule.customTargetPath : nil
        )
        ensureAppReady(
            runningApp: appB,
            bundleIdentifier: secondary.bundleIdentifier,
            appPath: secondary.appPath,
            isFinder: secondary.isFinder,
            customFinderPath: (secondary.isFinder && !rule.isFinder) ? rule.customTargetPath : nil
        )

        if let appB {
            if appB.isHidden { _ = appB.unhide() }
            _ = appB.activate(options: [.activateAllWindows])
        }
        if let appA {
            if appA.isHidden { _ = appA.unhide() }
            _ = appA.activate(options: [.activateAllWindows])
        }

        workspace.arrangeWorkspaceWindows(
            primaryBundleID: rule.bundleIdentifier,
            secondaryBundleID: secondary.bundleIdentifier,
            layout: rule.effectiveSplitLayout,
            ratio: rule.effectiveSplitRatio
        )
    }

    private func ensureAppReady(
        runningApp: RunningAppRepresentable?,
        bundleIdentifier: String,
        appPath: String,
        isFinder: Bool,
        customFinderPath: String?
    ) {
        let hasCustomFinderPath = !(customFinderPath?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ?? true)

        guard let app = runningApp else {
            if isFinder && hasCustomFinderPath {
                workspace.openFinderWindow(customDirectoryPath: customFinderPath)
            } else if let url = workspace.applicationURL(forBundleIdentifier: bundleIdentifier, fallbackPath: appPath) {
                workspace.openApplication(at: url, activates: false)
            }
            return
        }

        if app.isHidden {
            _ = app.unhide()
        }

        if isFinder {
            if !workspace.hasVisibleWindow(for: app) {
                workspace.openFinderWindow(customDirectoryPath: hasCustomFinderPath ? customFinderPath : nil)
            }
        } else if !workspace.hasVisibleWindow(for: app) {
            if let url = workspace.applicationURL(forBundleIdentifier: bundleIdentifier, fallbackPath: appPath) {
                workspace.openApplication(at: url, activates: false)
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
