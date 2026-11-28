import AppKit
import Combine
import Darwin
import SwiftUI

@MainActor
public final class AppDelegate: NSObject, NSApplicationDelegate, NSMenuDelegate, NSWindowDelegate {
    public let appState = AppState()

    private var statusItem: NSStatusItem?
    private var mainWindow: NSWindow?
    private var cancellables = Set<AnyCancellable>()
    private var sigintSource: DispatchSourceSignal?
    private var sigtermSource: DispatchSourceSignal?
    private var willSleepObserver: NSObjectProtocol?
    private var wakeObserver: NSObjectProtocol?
    private var activeObserver: NSObjectProtocol?
    private var hasCleanedUp = false

    public func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.regular)

        setupMainMenu()
        setupStatusItem()
        setupObservers()
        setupSignalHandlers()

        appState.startServices()
        openMainWindow()
    }

    public func applicationWillTerminate(_ notification: Notification) {
        cleanupBeforeExit()
    }

    public func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        false
    }

    public func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        if !flag {
            openMainWindow()
        } else {
            mainWindow?.makeKeyAndOrderFront(nil)
            NSApp.activate(ignoringOtherApps: true)
        }
        return true
    }

    public func windowShouldClose(_ sender: NSWindow) -> Bool {
        sender.orderOut(nil)
        NSApp.setActivationPolicy(.accessory)
        return false
    }

    // MARK: - Window Management

    @objc public func openMainWindow() {
        NSApp.setActivationPolicy(.regular)

        if mainWindow == nil {
            let rootView = MainWindowView()
                .environmentObject(appState)

            let hostingController = NSHostingController(rootView: rootView)
            let window = NSWindow(
                contentRect: NSRect(x: 0, y: 0, width: 640, height: 580),
                styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView],
                backing: .buffered,
                defer: false
            )
            window.title = "HyperSwitcher"
            window.titlebarAppearsTransparent = true
            window.titleVisibility = .hidden
            window.toolbarStyle = .unified
            window.isMovableByWindowBackground = true
            window.minSize = NSSize(width: 560, height: 480)
            window.setContentSize(NSSize(width: 640, height: 580))
            window.contentViewController = hostingController
            window.isReleasedWhenClosed = false
            window.delegate = self
            window.center()
            mainWindow = window
        }

        mainWindow?.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
    }

    // MARK: - Main App Menu

    private func setupMainMenu() {
        let mainMenu = NSMenu()

        let appMenuItem = NSMenuItem()
        mainMenu.addItem(appMenuItem)
        let appMenu = NSMenu()
        appMenuItem.submenu = appMenu

        let openItem = NSMenuItem(
            title: "打开主窗口…",
            action: #selector(openMainWindow),
            keyEquivalent: ","
        )
        openItem.target = self
        appMenu.addItem(openItem)

        appMenu.addItem(.separator())

        let quitItem = NSMenuItem(
            title: "退出 HyperSwitcher",
            action: #selector(quitApplication),
            keyEquivalent: "q"
        )
        quitItem.target = self
        appMenu.addItem(quitItem)

        let editMenuItem = NSMenuItem()
        mainMenu.addItem(editMenuItem)
        let editMenu = NSMenu(title: "编辑")
        editMenuItem.submenu = editMenu

        editMenu.addItem(withTitle: "撤销", action: Selector(("undo:")), keyEquivalent: "z")
        editMenu.addItem(withTitle: "重做", action: Selector(("redo:")), keyEquivalent: "Z")
        editMenu.addItem(.separator())
        editMenu.addItem(withTitle: "剪切", action: #selector(NSText.cut(_:)), keyEquivalent: "x")
        editMenu.addItem(withTitle: "拷贝", action: #selector(NSText.copy(_:)), keyEquivalent: "c")
        editMenu.addItem(withTitle: "粘贴", action: #selector(NSText.paste(_:)), keyEquivalent: "v")
        editMenu.addItem(withTitle: "全选", action: #selector(NSText.selectAll(_:)), keyEquivalent: "a")

        let windowMenuItem = NSMenuItem()
        mainMenu.addItem(windowMenuItem)
        let windowMenu = NSMenu(title: "窗口")
        windowMenuItem.submenu = windowMenu
        windowMenu.addItem(withTitle: "关闭窗口", action: #selector(NSWindow.performClose(_:)), keyEquivalent: "w")
        windowMenu.addItem(withTitle: "最小化", action: #selector(NSWindow.performMiniaturize(_:)), keyEquivalent: "m")

        NSApp.mainMenu = mainMenu
    }

    // MARK: - Status Bar Item

    private func setupStatusItem() {
        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        if let button = item.button {
            button.image = MenuBarIconRenderer.statusBarImage(
                hyperEnabled: appState.hyperKeyEnabled,
                hyperPressed: appState.isHyperPressed
            )
            button.toolTip = "HyperSwitcher — 点击管理 Hyper 键与快捷键"
        }

        let menu = NSMenu()
        menu.delegate = self
        item.menu = menu
        statusItem = item
    }

    private func updateStatusItemIcon(hyperEnabled: Bool, hyperPressed: Bool) {
        statusItem?.button?.image = MenuBarIconRenderer.statusBarImage(
            hyperEnabled: hyperEnabled,
            hyperPressed: hyperPressed
        )
    }

    public func menuNeedsUpdate(_ menu: NSMenu) {
        menu.removeAllItems()

        let hyperStatusTitle = appState.hyperKeyEnabled
            ? "Hyper 键：已开启（\(appState.hyperModifiers.displaySymbols)）"
            : "Hyper 键：已关闭"
        let statusHeader = NSMenuItem(title: hyperStatusTitle, action: nil, keyEquivalent: "")
        statusHeader.isEnabled = false
        menu.addItem(statusHeader)

        let permissionTitle = (appState.isAccessibilityTrusted && appState.isTapActive)
            ? "\(AppState.systemPermissionDisplayName)：已就绪"
            : "\(AppState.systemPermissionDisplayName)：未授权或未启动"
        let permissionItem = NSMenuItem(title: permissionTitle, action: nil, keyEquivalent: "")
        permissionItem.isEnabled = false
        menu.addItem(permissionItem)

        let toggleHyperItem = NSMenuItem(
            title: "启用 Caps Lock → Hyper 键",
            action: #selector(toggleHyperKeyFromMenu),
            keyEquivalent: ""
        )
        toggleHyperItem.target = self
        toggleHyperItem.state = appState.hyperKeyEnabled ? .on : .off
        menu.addItem(toggleHyperItem)

        menu.addItem(.separator())

        let enabledRules = appState.rules.filter(\.isEnabled)
        let rulesHeader = NSMenuItem(title: "已启用应用快捷键", action: nil, keyEquivalent: "")
        rulesHeader.isEnabled = false
        menu.addItem(rulesHeader)

        if enabledRules.isEmpty {
            let emptyItem = NSMenuItem(title: "（暂无已启用的规则）", action: nil, keyEquivalent: "")
            emptyItem.isEnabled = false
            menu.addItem(emptyItem)
        } else {
            for rule in enabledRules {
                let title = rule.isWorkspaceRule
                    ? "\(rule.displayTitle) [\(rule.effectiveSplitLayout.displayName)]  (\(rule.shortcut.displayString))"
                    : "\(rule.displayTitle)  (\(rule.shortcut.displayString))"
                let ruleItem = NSMenuItem(
                    title: title,
                    action: #selector(triggerRuleFromMenu(_:)),
                    keyEquivalent: ""
                )
                ruleItem.target = self
                ruleItem.representedObject = rule.id
                ruleItem.image = AppIconCache.shared.menuIcon(bundleIdentifier: rule.bundleIdentifier, appPath: rule.appPath)
                menu.addItem(ruleItem)
            }
        }

        menu.addItem(.separator())

        let openItem = NSMenuItem(
            title: "打开主窗口...",
            action: #selector(openMainWindow),
            keyEquivalent: ","
        )
        openItem.target = self
        menu.addItem(openItem)

        let resetItem = NSMenuItem(
            title: "还原默认 Hyper 修饰键",
            action: #selector(resetHyperModifiersFromMenu),
            keyEquivalent: ""
        )
        resetItem.target = self
        menu.addItem(resetItem)

        menu.addItem(.separator())

        let quitItem = NSMenuItem(
            title: "退出 HyperSwitcher",
            action: #selector(quitApplication),
            keyEquivalent: "q"
        )
        quitItem.target = self
        menu.addItem(quitItem)
    }

    @objc private func toggleHyperKeyFromMenu() {
        appState.setHyperKeyEnabled(!appState.hyperKeyEnabled)
    }

    @objc private func triggerRuleFromMenu(_ sender: NSMenuItem) {
        guard let ruleID = sender.representedObject as? UUID,
              let rule = appState.rules.first(where: { $0.id == ruleID }) else {
            return
        }
        appState.triggerRule(rule)
    }

    @objc private func resetHyperModifiersFromMenu() {
        appState.resetHyperModifiersToDefault()
    }

    @objc private func quitApplication() {
        cleanupBeforeExit()
        NSApp.terminate(nil)
    }

    // MARK: - Observers & Signal Cleanup

    private func setupObservers() {
        willSleepObserver = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.willSleepNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.appState.handleSystemWillSleep()
            }
        }

        wakeObserver = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didWakeNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.appState.reapplyHidutilIfNeeded()
            }
        }

        activeObserver = NotificationCenter.default.addObserver(
            forName: NSApplication.didBecomeActiveNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.appState.refreshPermissions(promptIfNeeded: false)
            }
        }

        appState.$isHyperPressed
            .removeDuplicates()
            .sink { [weak self] pressed in
                guard let self else { return }
                self.updateStatusItemIcon(
                    hyperEnabled: self.appState.hyperKeyEnabled,
                    hyperPressed: pressed
                )
            }
            .store(in: &cancellables)

        appState.configStore.$config
            .map(\.hyperKeyEnabled)
            .removeDuplicates()
            .sink { [weak self] enabled in
                guard let self else { return }
                self.updateStatusItemIcon(
                    hyperEnabled: enabled,
                    hyperPressed: self.appState.isHyperPressed
                )
            }
            .store(in: &cancellables)
    }

    private func setupSignalHandlers() {
        signal(SIGINT, SIG_IGN)
        signal(SIGTERM, SIG_IGN)

        let intSource = DispatchSource.makeSignalSource(signal: SIGINT, queue: .main)
        intSource.setEventHandler { [weak self] in
            self?.cleanupBeforeExit()
            NSApp.terminate(nil)
        }
        intSource.resume()
        sigintSource = intSource

        let termSource = DispatchSource.makeSignalSource(signal: SIGTERM, queue: .main)
        termSource.setEventHandler { [weak self] in
            self?.cleanupBeforeExit()
            NSApp.terminate(nil)
        }
        termSource.resume()
        sigtermSource = termSource
    }

    private func cleanupBeforeExit() {
        guard !hasCleanedUp else { return }
        hasCleanedUp = true

        appState.stopServices()
        cancellables.removeAll()

        if let willSleepObserver {
            NSWorkspace.shared.notificationCenter.removeObserver(willSleepObserver)
            self.willSleepObserver = nil
        }
        if let wakeObserver {
            NSWorkspace.shared.notificationCenter.removeObserver(wakeObserver)
            self.wakeObserver = nil
        }
        if let activeObserver {
            NotificationCenter.default.removeObserver(activeObserver)
            self.activeObserver = nil
        }
        sigintSource?.cancel()
        sigintSource = nil
        sigtermSource?.cancel()
        sigtermSource = nil
    }
}
