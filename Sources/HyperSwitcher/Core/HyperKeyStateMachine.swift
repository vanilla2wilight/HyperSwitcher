import CoreGraphics
import Foundation

public struct HyperKeyDecision: Equatable, Sendable {
    public let consumeEvent: Bool
    public let modifiedFlags: CGEventFlags?
    public let syntheticFlagsEventFlags: CGEventFlags?
    public let hyperStateChanged: Bool?
    public let effectiveModifiersForShortcutMatching: KeyModifiers

    public init(
        consumeEvent: Bool,
        modifiedFlags: CGEventFlags? = nil,
        syntheticFlagsEventFlags: CGEventFlags? = nil,
        hyperStateChanged: Bool? = nil,
        effectiveModifiersForShortcutMatching: KeyModifiers = []
    ) {
        self.consumeEvent = consumeEvent
        self.modifiedFlags = modifiedFlags
        self.syntheticFlagsEventFlags = syntheticFlagsEventFlags
        self.hyperStateChanged = hyperStateChanged
        self.effectiveModifiersForShortcutMatching = effectiveModifiersForShortcutMatching
    }
}

public final class HyperKeyStateMachine: @unchecked Sendable {
    public static let syntheticEventUserData: Int64 = 0x4859504552 // "HYPER"
    public static let hyperCGFlags: CGEventFlags = [.maskControl, .maskAlternate, .maskCommand]

    public private(set) var hyperKeyEnabled: Bool
    public private(set) var isHyperPressed: Bool = false
    private var injectedFlags: CGEventFlags = []

    public init(hyperKeyEnabled: Bool = true) {
        self.hyperKeyEnabled = hyperKeyEnabled
    }

    public func setHyperKeyEnabled(_ enabled: Bool) -> HyperKeyDecision? {
        hyperKeyEnabled = enabled
        if !enabled && isHyperPressed {
            return reset()
        }
        return nil
    }

    public func reset() -> HyperKeyDecision? {
        guard isHyperPressed else {
            injectedFlags = []
            return nil
        }
        isHyperPressed = false
        injectedFlags = []
        return HyperKeyDecision(
            consumeEvent: false,
            modifiedFlags: nil,
            syntheticFlagsEventFlags: CGEventFlags(),
            hyperStateChanged: false,
            effectiveModifiersForShortcutMatching: []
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

        let isF18KeyEvent = (type == .keyDown || type == .keyUp) &&
            keyCode == KeyCodeCatalog.capsLockMappedF18KeyCode

        if hyperKeyEnabled && isF18KeyEvent {
            if type == .keyDown {
                if isAutorepeat {
                    return HyperKeyDecision(
                        consumeEvent: true,
                        effectiveModifiersForShortcutMatching: effectiveModifiers(for: flags)
                    )
                }
                if !isHyperPressed {
                    let physicalHyperOverlap = flags.intersection(Self.hyperCGFlags)
                    injectedFlags = Self.hyperCGFlags.subtracting(physicalHyperOverlap)
                    isHyperPressed = true
                    let combinedFlags = flags.union(Self.hyperCGFlags)
                    return HyperKeyDecision(
                        consumeEvent: true,
                        modifiedFlags: nil,
                        syntheticFlagsEventFlags: combinedFlags,
                        hyperStateChanged: true,
                        effectiveModifiersForShortcutMatching: KeyModifiers(cgEventFlags: combinedFlags)
                    )
                }
                return HyperKeyDecision(
                    consumeEvent: true,
                    effectiveModifiersForShortcutMatching: effectiveModifiers(for: flags)
                )
            } else if type == .keyUp {
                if isHyperPressed {
                    let releasedFlags = flags.subtracting(injectedFlags)
                    isHyperPressed = false
                    injectedFlags = []
                    return HyperKeyDecision(
                        consumeEvent: true,
                        modifiedFlags: nil,
                        syntheticFlagsEventFlags: releasedFlags,
                        hyperStateChanged: false,
                        effectiveModifiersForShortcutMatching: KeyModifiers(cgEventFlags: releasedFlags)
                    )
                }
                return HyperKeyDecision(
                    consumeEvent: true,
                    effectiveModifiersForShortcutMatching: KeyModifiers(cgEventFlags: flags)
                )
            }
        }

        // Self-heal if F18 keyUp was missed (e.g. sleep, Secure Input, tap reset)
        if isHyperPressed && isPhysicalHyperKeyDown == false {
            let previousInjected = injectedFlags
            isHyperPressed = false
            injectedFlags = []
            let releasedFlags = flags.subtracting(previousInjected)
            let updatedFlags: CGEventFlags? = (releasedFlags == flags) ? nil : releasedFlags
            return HyperKeyDecision(
                consumeEvent: false,
                modifiedFlags: updatedFlags,
                syntheticFlagsEventFlags: releasedFlags,
                hyperStateChanged: false,
                effectiveModifiersForShortcutMatching: KeyModifiers(cgEventFlags: releasedFlags)
            )
        }

        if isHyperPressed {
            let combinedFlags = flags.union(Self.hyperCGFlags)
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

    private func effectiveModifiers(for flags: CGEventFlags) -> KeyModifiers {
        if isHyperPressed {
            return KeyModifiers(cgEventFlags: flags.union(Self.hyperCGFlags))
        }
        return KeyModifiers(cgEventFlags: flags)
    }
}
