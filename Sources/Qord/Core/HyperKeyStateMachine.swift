import CoreGraphics
import Foundation
import IOKit.hidsystem

public struct HyperKeyDecision: Equatable, Sendable {
    public let consumeEvent: Bool
    public let modifiedFlags: CGEventFlags?
    public let previousFlagsForSyntheticSequence: CGEventFlags?
    public let syntheticFlagsEventFlags: CGEventFlags?
    public let hyperStateChanged: Bool?
    public let effectiveModifiersForShortcutMatching: KeyModifiers

    public init(
        consumeEvent: Bool,
        modifiedFlags: CGEventFlags? = nil,
        previousFlagsForSyntheticSequence: CGEventFlags? = nil,
        syntheticFlagsEventFlags: CGEventFlags? = nil,
        hyperStateChanged: Bool? = nil,
        effectiveModifiersForShortcutMatching: KeyModifiers = []
    ) {
        self.consumeEvent = consumeEvent
        self.modifiedFlags = modifiedFlags
        self.previousFlagsForSyntheticSequence = previousFlagsForSyntheticSequence
        self.syntheticFlagsEventFlags = syntheticFlagsEventFlags
        self.hyperStateChanged = hyperStateChanged
        self.effectiveModifiersForShortcutMatching = effectiveModifiersForShortcutMatching
    }
}

public final class HyperKeyStateMachine: @unchecked Sendable {
    public static let syntheticEventUserData: Int64 = 0x4859504552 // "HYPER"
    public static let standardModifierFlags: CGEventFlags = [.maskShift, .maskControl, .maskAlternate, .maskCommand]
    public static let hyperLeftDeviceFlags = CGEventFlags(
        rawValue: UInt64(
            NX_DEVICELSHIFTKEYMASK |
            NX_DEVICELCTLKEYMASK |
            NX_DEVICELALTKEYMASK |
            NX_DEVICELCMDKEYMASK
        )
    )
    public static let allDeviceModifierFlags = CGEventFlags(
        rawValue: UInt64(
            NX_DEVICELSHIFTKEYMASK |
            NX_DEVICERSHIFTKEYMASK |
            NX_DEVICELCTLKEYMASK |
            NX_DEVICERCTLKEYMASK |
            NX_DEVICELALTKEYMASK |
            NX_DEVICERALTKEYMASK |
            NX_DEVICELCMDKEYMASK |
            NX_DEVICERCMDKEYMASK
        )
    )
    public static let hyperCGFlags: CGEventFlags = standardModifierFlags.union(hyperLeftDeviceFlags)
    public static let preservedModifierFlags: CGEventFlags = standardModifierFlags.union(allDeviceModifierFlags)

    private static let leftModifierSequence: [(keyCode: Int64, flag: CGEventFlags, deviceMask: CGEventFlags)] = [
        (55, .maskCommand, CGEventFlags(rawValue: UInt64(NX_DEVICELCMDKEYMASK))),
        (58, .maskAlternate, CGEventFlags(rawValue: UInt64(NX_DEVICELALTKEYMASK))),
        (56, .maskShift, CGEventFlags(rawValue: UInt64(NX_DEVICELSHIFTKEYMASK))),
        (59, .maskControl, CGEventFlags(rawValue: UInt64(NX_DEVICELCTLKEYMASK)))
    ]

    public private(set) var hyperKeyEnabled: Bool
    public private(set) var hyperModifiers: KeyModifiers
    public private(set) var isHyperPressed: Bool = false
    private var injectedFlags: CGEventFlags = []

    public init(hyperKeyEnabled: Bool = true, hyperModifiers: KeyModifiers = .hyper) {
        self.hyperKeyEnabled = hyperKeyEnabled
        self.hyperModifiers = hyperModifiers.isValidHyperSelection ? hyperModifiers : .hyper
    }

    public static func cgFlags(for modifiers: KeyModifiers) -> CGEventFlags {
        var flags = CGEventFlags()
        if modifiers.contains(.shift) {
            flags.insert(.maskShift)
            flags.insert(CGEventFlags(rawValue: UInt64(NX_DEVICELSHIFTKEYMASK)))
        }
        if modifiers.contains(.control) {
            flags.insert(.maskControl)
            flags.insert(CGEventFlags(rawValue: UInt64(NX_DEVICELCTLKEYMASK)))
        }
        if modifiers.contains(.option) {
            flags.insert(.maskAlternate)
            flags.insert(CGEventFlags(rawValue: UInt64(NX_DEVICELALTKEYMASK)))
        }
        if modifiers.contains(.command) {
            flags.insert(.maskCommand)
            flags.insert(CGEventFlags(rawValue: UInt64(NX_DEVICELCMDKEYMASK)))
        }
        return flags
    }

    public static func syntheticModifierSteps(
        from previousFlags: CGEventFlags,
        to targetFlags: CGEventFlags
    ) -> [(keyCode: Int64, flags: CGEventFlags)] {
        let start = previousFlags.intersection(Self.preservedModifierFlags)
        let end = targetFlags.intersection(Self.preservedModifierFlags)
        var current = start
        var steps: [(keyCode: Int64, flags: CGEventFlags)] = []

        // 1. Press additions in order: Command (55) -> Option (58) -> Shift (56) -> Control (59)
        for item in leftModifierSequence {
            let needsFlag = end.contains(item.flag) && !current.contains(item.flag)
            let needsDevice = end.contains(item.deviceMask) && !current.contains(item.deviceMask)
            if needsFlag || needsDevice {
                if end.contains(item.flag) {
                    current.insert(item.flag)
                }
                if end.contains(item.deviceMask) {
                    current.insert(item.deviceMask)
                }
                steps.append((keyCode: item.keyCode, flags: current))
            }
        }

        // 2. Release removals in reverse order: Control (59) -> Shift (56) -> Option (58) -> Command (55)
        for item in leftModifierSequence.reversed() {
            let dropsFlag = current.contains(item.flag) && !end.contains(item.flag)
            let dropsDevice = current.contains(item.deviceMask) && !end.contains(item.deviceMask)
            if dropsFlag || dropsDevice {
                if !end.contains(item.flag) {
                    current.remove(item.flag)
                }
                if !end.contains(item.deviceMask) {
                    current.remove(item.deviceMask)
                }
                steps.append((keyCode: item.keyCode, flags: current))
            }
        }

        if steps.isEmpty || steps.last?.flags != end {
            steps.append((keyCode: 55, flags: end))
        }

        return steps
    }

    public func setHyperKeyEnabled(_ enabled: Bool, currentPhysicalFlags: CGEventFlags = []) -> HyperKeyDecision? {
        hyperKeyEnabled = enabled
        if !enabled && isHyperPressed {
            return reset(currentPhysicalFlags: currentPhysicalFlags)
        }
        return nil
    }

    public func setHyperModifiers(_ modifiers: KeyModifiers) -> HyperKeyDecision? {
        guard modifiers.isValidHyperSelection, modifiers != hyperModifiers else {
            return nil
        }
        self.hyperModifiers = modifiers
        guard isHyperPressed else {
            return nil
        }
        let previousInjected = injectedFlags
        let targetCG = Self.cgFlags(for: modifiers)
        injectedFlags = targetCG
        return HyperKeyDecision(
            consumeEvent: false,
            modifiedFlags: nil,
            previousFlagsForSyntheticSequence: previousInjected,
            syntheticFlagsEventFlags: targetCG,
            hyperStateChanged: nil,
            effectiveModifiersForShortcutMatching: modifiers
        )
    }

    public func reset(currentPhysicalFlags: CGEventFlags = []) -> HyperKeyDecision? {
        guard isHyperPressed else {
            injectedFlags = []
            return nil
        }
        let previousInjected = injectedFlags
        isHyperPressed = false
        injectedFlags = []
        let sanitizedPhysical = currentPhysicalFlags.intersection(Self.preservedModifierFlags)
        let releasedFlags = Self.reconcileReleasedFlags(
            sanitizedPhysical.subtracting(previousInjected)
        )
        let previousSequenceStart = sanitizedPhysical.union(previousInjected)
        return HyperKeyDecision(
            consumeEvent: false,
            modifiedFlags: nil,
            previousFlagsForSyntheticSequence: previousSequenceStart,
            syntheticFlagsEventFlags: releasedFlags,
            hyperStateChanged: false,
            effectiveModifiersForShortcutMatching: KeyModifiers(cgEventFlags: releasedFlags)
        )
    }

    public func processEvent(
        type: CGEventType,
        keyCode: UInt16,
        flags: CGEventFlags,
        isAutorepeat: Bool,
        userData: Int64,
        isPhysicalHyperKeyDown: Bool? = nil
    ) -> HyperKeyDecision {
        // Ignore our own synthetic flagsChanged events to prevent feedback loops.
        if userData == Self.syntheticEventUserData {
            return HyperKeyDecision(
                consumeEvent: false,
                effectiveModifiersForShortcutMatching: KeyModifiers(cgEventFlags: flags)
            )
        }

        let activeHyperFlags = Self.cgFlags(for: hyperModifiers)
        let isF18KeyEvent = (type == .keyDown || type == .keyUp) &&
            keyCode == KeyCodeCatalog.capsLockMappedF18KeyCode

        if hyperKeyEnabled && isF18KeyEvent {
            // Preserve real left/right modifier flags while stripping macOS F18 hardware flags
            // (e.g. .maskSecondaryFn / .maskNonCoalesced) so Fn-based voice hotkeys never trigger.
            let baseModifierFlags = flags.intersection(Self.preservedModifierFlags)

            if type == .keyDown {
                if isAutorepeat {
                    return HyperKeyDecision(
                        consumeEvent: true,
                        effectiveModifiersForShortcutMatching: effectiveModifiers(for: baseModifierFlags)
                    )
                }
                if !isHyperPressed {
                    let physicalHyperOverlap = baseModifierFlags.intersection(activeHyperFlags)
                    injectedFlags = activeHyperFlags.subtracting(physicalHyperOverlap)
                    isHyperPressed = true
                    let combinedFlags = baseModifierFlags.union(activeHyperFlags)
                    return HyperKeyDecision(
                        consumeEvent: true,
                        modifiedFlags: nil,
                        previousFlagsForSyntheticSequence: baseModifierFlags,
                        syntheticFlagsEventFlags: combinedFlags,
                        hyperStateChanged: true,
                        effectiveModifiersForShortcutMatching: KeyModifiers(cgEventFlags: combinedFlags)
                    )
                }
                return HyperKeyDecision(
                    consumeEvent: true,
                    effectiveModifiersForShortcutMatching: effectiveModifiers(for: baseModifierFlags)
                )
            } else if type == .keyUp {
                if isHyperPressed {
                    let releasedFlags = Self.reconcileReleasedFlags(
                        baseModifierFlags.subtracting(injectedFlags)
                    )
                    isHyperPressed = false
                    injectedFlags = []
                    return HyperKeyDecision(
                        consumeEvent: true,
                        modifiedFlags: nil,
                        previousFlagsForSyntheticSequence: baseModifierFlags,
                        syntheticFlagsEventFlags: releasedFlags,
                        hyperStateChanged: false,
                        effectiveModifiersForShortcutMatching: KeyModifiers(cgEventFlags: releasedFlags)
                    )
                }
                return HyperKeyDecision(
                    consumeEvent: true,
                    effectiveModifiersForShortcutMatching: KeyModifiers(cgEventFlags: baseModifierFlags)
                )
            }
        }

        // Self-heal if F18 keyUp was missed (e.g. sleep, Secure Input, tap reset)
        if isHyperPressed && isPhysicalHyperKeyDown == false {
            let previousInjected = injectedFlags
            isHyperPressed = false
            injectedFlags = []
            let sanitizedFlags = flags.intersection(Self.preservedModifierFlags)
            let syntheticReleaseFlags = Self.reconcileReleasedFlags(
                sanitizedFlags.subtracting(previousInjected)
            )
            let cleanedEventFlags = Self.reconcileReleasedFlags(flags.subtracting(previousInjected))
            let updatedFlags: CGEventFlags? = (cleanedEventFlags == flags) ? nil : cleanedEventFlags
            return HyperKeyDecision(
                consumeEvent: false,
                modifiedFlags: updatedFlags,
                previousFlagsForSyntheticSequence: sanitizedFlags,
                syntheticFlagsEventFlags: syntheticReleaseFlags,
                hyperStateChanged: false,
                effectiveModifiersForShortcutMatching: KeyModifiers(cgEventFlags: syntheticReleaseFlags)
            )
        }

        if isHyperPressed {
            let combinedFlags = flags.subtracting(.maskAlphaShift).union(activeHyperFlags)
            let updatedFlags: CGEventFlags? = (combinedFlags == flags) ? nil : combinedFlags
            return HyperKeyDecision(
                consumeEvent: false,
                modifiedFlags: updatedFlags,
                syntheticFlagsEventFlags: nil,
                hyperStateChanged: nil,
                effectiveModifiersForShortcutMatching: KeyModifiers(cgEventFlags: combinedFlags)
            )
        }

        return HyperKeyDecision(
            consumeEvent: false,
            modifiedFlags: nil,
            syntheticFlagsEventFlags: nil,
            hyperStateChanged: nil,
            effectiveModifiersForShortcutMatching: KeyModifiers(cgEventFlags: flags)
        )
    }

    private static func reconcileReleasedFlags(_ flags: CGEventFlags) -> CGEventFlags {
        var reconciled = flags
        if reconciled.contains(CGEventFlags(rawValue: UInt64(NX_DEVICERSHIFTKEYMASK))) {
            reconciled.insert(.maskShift)
        }
        if reconciled.contains(CGEventFlags(rawValue: UInt64(NX_DEVICERCTLKEYMASK))) {
            reconciled.insert(.maskControl)
        }
        if reconciled.contains(CGEventFlags(rawValue: UInt64(NX_DEVICERALTKEYMASK))) {
            reconciled.insert(.maskAlternate)
        }
        if reconciled.contains(CGEventFlags(rawValue: UInt64(NX_DEVICERCMDKEYMASK))) {
            reconciled.insert(.maskCommand)
        }
        return reconciled
    }

    private func effectiveModifiers(for flags: CGEventFlags) -> KeyModifiers {
        if isHyperPressed {
            return KeyModifiers(cgEventFlags: flags.union(Self.cgFlags(for: hyperModifiers)))
        }
        return KeyModifiers(cgEventFlags: flags)
    }
}
