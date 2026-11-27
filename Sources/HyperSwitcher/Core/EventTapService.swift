import ApplicationServices
import Carbon.HIToolbox
import CoreGraphics
import Foundation
import os

public final class EventTapService: @unchecked Sendable {
    private static let commandKeyCode: Int64 = 55 // kVK_Command

    private struct State {
        var stateMachine = HyperKeyStateMachine(hyperKeyEnabled: true)
        var rules: [AppShortcutRule] = []
        var isRecordingMode: Bool = false
        var eventTap: CFMachPort?
        var runLoopSource: CFRunLoopSource?
        var activeTapLocation: CGEventTapLocation = .cghidEventTap
        var secureInputWatchdog: DispatchSourceTimer?
        var isActive: Bool = false
        var onHyperStateChanged: (@Sendable (Bool) -> Void)?
        var onRuleTriggered: (@Sendable (AppShortcutRule) -> Void)?
        var onTapStatusChanged: (@Sendable (Bool) -> Void)?
    }

    private let stateLock = OSAllocatedUnfairLock(initialState: State())

    public var onHyperStateChanged: (@Sendable (Bool) -> Void)? {
        get { stateLock.withLock { $0.onHyperStateChanged } }
        set { stateLock.withLock { $0.onHyperStateChanged = newValue } }
    }

    public var onRuleTriggered: (@Sendable (AppShortcutRule) -> Void)? {
        get { stateLock.withLock { $0.onRuleTriggered } }
        set { stateLock.withLock { $0.onRuleTriggered = newValue } }
    }

    public var onTapStatusChanged: (@Sendable (Bool) -> Void)? {
        get { stateLock.withLock { $0.onTapStatusChanged } }
        set { stateLock.withLock { $0.onTapStatusChanged = newValue } }
    }

    public init() {}

    deinit {
        stop()
    }

    public static func isAccessibilityTrusted(prompt: Bool = false) -> Bool {
        if prompt {
            let key = kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String
            let options = [key: true] as CFDictionary
            return AXIsProcessTrustedWithOptions(options)
        }
        return AXIsProcessTrusted()
    }

    public static func resolvePhysicalHyperKeyState(
        isF18Event: Bool,
        isHyperPressed: Bool,
        tapLocation: CGEventTapLocation,
        isSecureInputEnabled: Bool,
        sessionKeyStateProvider: () -> Bool
    ) -> Bool? {
        guard !isF18Event && isHyperPressed else {
            return nil
        }
        if isSecureInputEnabled {
            return false
        }
        if tapLocation == .cghidEventTap {
            return nil
        }
        return sessionKeyStateProvider()
    }

    public func updateConfig(
        hyperKeyEnabled: Bool,
        hyperModifiers: KeyModifiers = .hyper,
        rules: [AppShortcutRule]
    ) {
        let result: (
            decision: HyperKeyDecision?,
            tapLocation: CGEventTapLocation,
            callback: (@Sendable (Bool) -> Void)?
        ) = stateLock.withLock { state in
            state.rules = rules
            let enableDecision = state.stateMachine.setHyperKeyEnabled(hyperKeyEnabled)
            let modifierDecision = state.stateMachine.setHyperModifiers(hyperModifiers)
            return (enableDecision ?? modifierDecision, state.activeTapLocation, state.onHyperStateChanged)
        }

        if result.decision?.hyperStateChanged == false {
            cancelSecureInputWatchdog()
        }
        if let syntheticFlags = result.decision?.syntheticFlagsEventFlags {
            postSyntheticFlagsChanged(
                previousFlags: result.decision?.previousFlagsForSyntheticSequence,
                targetFlags: syntheticFlags,
                proxy: nil,
                tapLocation: result.tapLocation
            )
        }
        if let changed = result.decision?.hyperStateChanged, let callback = result.callback {
            DispatchQueue.main.async {
                callback(changed)
            }
        }
    }

    public func setRecordingMode(_ recording: Bool) {
        stateLock.withLock { state in
            state.isRecordingMode = recording
        }
    }

    public func resetHyperState() {
        cancelSecureInputWatchdog()
        let result: (
            resetDecision: HyperKeyDecision?,
            tapLocation: CGEventTapLocation,
            callback: (@Sendable (Bool) -> Void)?
        ) = stateLock.withLock { state in
            let decision = state.stateMachine.reset()
            return (decision, state.activeTapLocation, state.onHyperStateChanged)
        }

        if let syntheticFlags = result.resetDecision?.syntheticFlagsEventFlags {
            postSyntheticFlagsChanged(
                previousFlags: result.resetDecision?.previousFlagsForSyntheticSequence,
                targetFlags: syntheticFlags,
                proxy: nil,
                tapLocation: result.tapLocation
            )
        }
        if let changed = result.resetDecision?.hyperStateChanged, let callback = result.callback {
            DispatchQueue.main.async {
                callback(changed)
            }
        }
    }

    @discardableResult
    public func start() -> Bool {
        let alreadyRunning = stateLock.withLock { $0.eventTap != nil }
        if alreadyRunning {
            return true
        }

        let mask: CGEventMask =
            (1 << CGEventType.keyDown.rawValue) |
            (1 << CGEventType.keyUp.rawValue) |
            (1 << CGEventType.flagsChanged.rawValue) |
            (1 << CGEventType.leftMouseDown.rawValue) |
            (1 << CGEventType.rightMouseDown.rawValue) |
            (1 << CGEventType.otherMouseDown.rawValue) |
            (1 << CGEventType.scrollWheel.rawValue)

        let userInfo = Unmanaged.passUnretained(self).toOpaque()
        let createdTap: CFMachPort
        let tapLocation: CGEventTapLocation

        if let hidTap = CGEvent.tapCreate(
            tap: .cghidEventTap,
            place: .headInsertEventTap,
            options: .defaultTap,
            eventsOfInterest: mask,
            callback: Self.eventTapCallback,
            userInfo: userInfo
        ) {
            createdTap = hidTap
            tapLocation = .cghidEventTap
        } else if let sessionTap = CGEvent.tapCreate(
            tap: .cgSessionEventTap,
            place: .headInsertEventTap,
            options: .defaultTap,
            eventsOfInterest: mask,
            callback: Self.eventTapCallback,
            userInfo: userInfo
        ) {
            createdTap = sessionTap
            tapLocation = .cgSessionEventTap
        } else {
            let callback = stateLock.withLock { state -> (@Sendable (Bool) -> Void)? in
                state.isActive = false
                return state.onTapStatusChanged
            }
            if let callback {
                DispatchQueue.main.async {
                    callback(false)
                }
            }
            return false
        }

        guard let source = CFMachPortCreateRunLoopSource(kCFAllocatorDefault, createdTap, 0) else {
            CFMachPortInvalidate(createdTap)
            return false
        }

        let callback = stateLock.withLock { state -> (@Sendable (Bool) -> Void)? in
            state.eventTap = createdTap
            state.runLoopSource = source
            state.activeTapLocation = tapLocation
            state.isActive = true
            return state.onTapStatusChanged
        }

        CFRunLoopAddSource(CFRunLoopGetMain(), source, .commonModes)
        CGEvent.tapEnable(tap: createdTap, enable: true)

        if let callback {
            DispatchQueue.main.async {
                callback(true)
            }
        }
        return true
    }

    public func stop() {
        cancelSecureInputWatchdog()
        let extracted = stateLock.withLock { state -> (
            tap: CFMachPort?,
            source: CFRunLoopSource?,
            tapLocation: CGEventTapLocation,
            resetDecision: HyperKeyDecision?,
            hyperCallback: (@Sendable (Bool) -> Void)?,
            tapCallback: (@Sendable (Bool) -> Void)?,
            wasActive: Bool
        ) in
            let tap = state.eventTap
            let source = state.runLoopSource
            let tapLocation = state.activeTapLocation
            let wasActive = state.isActive
            state.eventTap = nil
            state.runLoopSource = nil
            state.isActive = false
            let resetDecision = state.stateMachine.reset()
            return (tap, source, tapLocation, resetDecision, state.onHyperStateChanged, state.onTapStatusChanged, wasActive)
        }

        if let tap = extracted.tap {
            CGEvent.tapEnable(tap: tap, enable: false)
            CFMachPortInvalidate(tap)
        }
        if let source = extracted.source {
            CFRunLoopRemoveSource(CFRunLoopGetMain(), source, .commonModes)
        }
        if let syntheticFlags = extracted.resetDecision?.syntheticFlagsEventFlags {
            postSyntheticFlagsChanged(
                previousFlags: extracted.resetDecision?.previousFlagsForSyntheticSequence,
                targetFlags: syntheticFlags,
                proxy: nil,
                tapLocation: extracted.tapLocation
            )
        }
        if let changed = extracted.resetDecision?.hyperStateChanged, let hyperCallback = extracted.hyperCallback {
            DispatchQueue.main.async {
                hyperCallback(changed)
            }
        }
        if extracted.wasActive, let tapCallback = extracted.tapCallback {
            DispatchQueue.main.async {
                tapCallback(false)
            }
        }
    }

    private func startSecureInputWatchdog() {
        let timer = DispatchSource.makeTimerSource(queue: DispatchQueue.global(qos: .userInteractive))
        timer.schedule(deadline: .now() + .milliseconds(250), repeating: .milliseconds(250))
        timer.setEventHandler { [weak self] in
            if IsSecureEventInputEnabled() {
                self?.resetHyperState()
            }
        }

        let (previousTimer, shouldStart) = stateLock.withLock { state -> (DispatchSourceTimer?, Bool) in
            let previous = state.secureInputWatchdog
            guard state.stateMachine.isHyperPressed else {
                state.secureInputWatchdog = nil
                return (previous, false)
            }
            state.secureInputWatchdog = timer
            return (previous, true)
        }

        previousTimer?.cancel()
        if shouldStart {
            timer.resume()
        } else {
            timer.cancel()
        }
    }

    private func cancelSecureInputWatchdog() {
        let existing = stateLock.withLock { state -> DispatchSourceTimer? in
            let timer = state.secureInputWatchdog
            state.secureInputWatchdog = nil
            return timer
        }
        existing?.cancel()
    }

    private static let eventTapCallback: CGEventTapCallBack = { proxy, type, event, userInfo in
        guard let userInfo else {
            return Unmanaged.passUnretained(event)
        }
        let service = Unmanaged<EventTapService>.fromOpaque(userInfo).takeUnretainedValue()
        return service.handleEvent(proxy: proxy, type: type, event: event)
    }

    private func handleEvent(
        proxy: CGEventTapProxy,
        type: CGEventType,
        event: CGEvent
    ) -> Unmanaged<CGEvent>? {
        if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
            cancelSecureInputWatchdog()
            let disabledState = stateLock.withLock { state -> (
                tap: CFMachPort?,
                tapLocation: CGEventTapLocation,
                resetDecision: HyperKeyDecision?,
                callback: (@Sendable (Bool) -> Void)?
            ) in
                let resetDecision = state.stateMachine.reset()
                return (state.eventTap, state.activeTapLocation, resetDecision, state.onHyperStateChanged)
            }

            if let tapToReenable = disabledState.tap {
                CGEvent.tapEnable(tap: tapToReenable, enable: true)
            }
            if let syntheticFlags = disabledState.resetDecision?.syntheticFlagsEventFlags {
                postSyntheticFlagsChanged(
                    previousFlags: disabledState.resetDecision?.previousFlagsForSyntheticSequence,
                    targetFlags: syntheticFlags,
                    proxy: proxy,
                    tapLocation: disabledState.tapLocation
                )
            }
            if let changed = disabledState.resetDecision?.hyperStateChanged, let callback = disabledState.callback {
                DispatchQueue.main.async {
                    callback(changed)
                }
            }
            return Unmanaged.passUnretained(event)
        }

        let userData = event.getIntegerValueField(.eventSourceUserData)
        if userData == HyperKeyStateMachine.syntheticEventUserData {
            return Unmanaged.passUnretained(event)
        }

        let keyCode = UInt16(truncatingIfNeeded: event.getIntegerValueField(.keyboardEventKeycode))
        let isAutorepeat = event.getIntegerValueField(.keyboardEventAutorepeat) != 0
        let flags = event.flags

        let isF18Event = (type == .keyDown || type == .keyUp) &&
            keyCode == KeyCodeCatalog.capsLockMappedF18KeyCode
        let (wasHyperPressed, currentTapLocation) = stateLock.withLock {
            ($0.stateMachine.isHyperPressed, $0.activeTapLocation)
        }
        let isPhysicalHyperKeyDown = Self.resolvePhysicalHyperKeyState(
            isF18Event: isF18Event,
            isHyperPressed: wasHyperPressed,
            tapLocation: currentTapLocation,
            isSecureInputEnabled: IsSecureEventInputEnabled(),
            sessionKeyStateProvider: {
                CGEventSource.keyState(.hidSystemState, key: CGKeyCode(KeyCodeCatalog.capsLockMappedF18KeyCode))
            }
        )

        let outcome = stateLock.withLock { state -> (
            decision: HyperKeyDecision,
            tapLocation: CGEventTapLocation,
            matchedRule: AppShortcutRule?,
            onHyperStateChanged: (@Sendable (Bool) -> Void)?,
            onRuleTriggered: (@Sendable (AppShortcutRule) -> Void)?
        ) in
            let decision = state.stateMachine.processEvent(
                type: type,
                keyCode: keyCode,
                flags: flags,
                isAutorepeat: isAutorepeat,
                userData: userData,
                isPhysicalHyperKeyDown: isPhysicalHyperKeyDown
            )

            var matchedRule: AppShortcutRule?
            if !decision.consumeEvent &&
                !state.isRecordingMode &&
                type == .keyDown &&
                !isAutorepeat {
                let effectiveModifiers = decision.effectiveModifiersForShortcutMatching
                matchedRule = state.rules.first { rule in
                    rule.isEnabled &&
                    rule.shortcut.keyCode == keyCode &&
                    rule.shortcut.modifiers == effectiveModifiers
                }
            }

            return (decision, state.activeTapLocation, matchedRule, state.onHyperStateChanged, state.onRuleTriggered)
        }

        if let hyperChanged = outcome.decision.hyperStateChanged {
            if hyperChanged {
                startSecureInputWatchdog()
            } else {
                cancelSecureInputWatchdog()
            }
        }

        if let syntheticFlags = outcome.decision.syntheticFlagsEventFlags {
            postSyntheticFlagsChanged(
                previousFlags: outcome.decision.previousFlagsForSyntheticSequence,
                targetFlags: syntheticFlags,
                proxy: proxy,
                tapLocation: outcome.tapLocation
            )
        }

        if let hyperChanged = outcome.decision.hyperStateChanged, let callback = outcome.onHyperStateChanged {
            DispatchQueue.main.async {
                callback(hyperChanged)
            }
        }

        if outcome.decision.consumeEvent {
            return nil
        }

        if let modifiedFlags = outcome.decision.modifiedFlags {
            event.flags = modifiedFlags
        }

        if let rule = outcome.matchedRule {
            let ruleCallback = outcome.onRuleTriggered
            DispatchQueue.main.async {
                AppSwitcher.toggleApplication(rule: rule)
                ruleCallback?(rule)
            }
            return nil
        }

        return Unmanaged.passUnretained(event)
    }

    private func postSyntheticFlagsChanged(
        previousFlags: CGEventFlags?,
        targetFlags: CGEventFlags,
        proxy: CGEventTapProxy?,
        tapLocation: CGEventTapLocation
    ) {
        let steps: [(keyCode: Int64, flags: CGEventFlags)]
        if let previousFlags {
            steps = HyperKeyStateMachine.syntheticModifierSteps(from: previousFlags, to: targetFlags)
        } else {
            steps = [(Self.commandKeyCode, targetFlags.intersection(HyperKeyStateMachine.preservedModifierFlags))]
        }

        let source = CGEventSource(stateID: .hidSystemState)
        for step in steps {
            guard let synthetic = CGEvent(source: source) else { continue }
            synthetic.type = .flagsChanged
            synthetic.flags = step.flags
            synthetic.setIntegerValueField(.keyboardEventKeycode, value: step.keyCode)
            synthetic.setIntegerValueField(.eventSourceUserData, value: HyperKeyStateMachine.syntheticEventUserData)
            if let proxy {
                synthetic.tapPostEvent(proxy)
            } else {
                synthetic.post(tap: tapLocation)
            }
        }
    }
}
