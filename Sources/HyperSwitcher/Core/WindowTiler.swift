import AppKit
import ApplicationServices
import CoreGraphics
import Foundation

public enum WindowTiler {
    public static func computeSplitFrames(
        visibleFrame: CGRect,
        primaryScreenHeight: CGFloat,
        layout: WorkspaceSplitLayout,
        ratio: Double
    ) -> (primary: CGRect, secondary: CGRect) {
        let clampedRatio = min(max(ratio, 0.25), 0.75)
        let quartzX = visibleFrame.minX.rounded()
        let quartzY = (primaryScreenHeight - visibleFrame.maxY).rounded()
        let totalW = max(0, visibleFrame.width.rounded())
        let totalH = max(0, visibleFrame.height.rounded())

        switch layout {
        case .leftRight:
            let primaryW = (totalW * clampedRatio).rounded()
            let secondaryW = max(0, totalW - primaryW)
            let primary = CGRect(x: quartzX, y: quartzY, width: primaryW, height: totalH)
            let secondary = CGRect(x: quartzX + primaryW, y: quartzY, width: secondaryW, height: totalH)
            return (primary, secondary)

        case .topBottom:
            let primaryH = (totalH * clampedRatio).rounded()
            let secondaryH = max(0, totalH - primaryH)
            let primary = CGRect(x: quartzX, y: quartzY, width: totalW, height: primaryH)
            let secondary = CGRect(x: quartzX, y: quartzY + primaryH, width: totalW, height: secondaryH)
            return (primary, secondary)
        }
    }

    public static func areWindowsApproximatelyTiled(
        primaryBounds: CGRect?,
        secondaryBounds: CGRect?,
        expectedPrimary: CGRect,
        expectedSecondary: CGRect,
        tolerance: CGFloat = 80
    ) -> Bool {
        guard let primary = primaryBounds, let secondary = secondaryBounds else {
            return false
        }
        return matches(primary, expectedPrimary, tolerance: tolerance) &&
            matches(secondary, expectedSecondary, tolerance: tolerance)
    }

    private static func matches(_ actual: CGRect, _ expected: CGRect, tolerance: CGFloat) -> Bool {
        abs(actual.minX - expected.minX) <= tolerance &&
        abs(actual.minY - expected.minY) <= tolerance &&
        abs(actual.width - expected.width) <= tolerance &&
        abs(actual.height - expected.height) <= tolerance
    }

    public static func activeVisibleFrame() -> (visibleFrame: CGRect, primaryScreenHeight: CGFloat)? {
        let screens = NSScreen.screens
        guard let primaryScreenHeight = screens.first?.frame.height else {
            return nil
        }
        let mouseLocation = NSEvent.mouseLocation
        let targetScreen = screens.first { NSMouseInRect(mouseLocation, $0.frame, false) }
            ?? NSScreen.main
            ?? screens.first
        guard let targetScreen else {
            return nil
        }
        return (targetScreen.visibleFrame, primaryScreenHeight)
    }

    public static func topWindowBounds(for pid: pid_t) -> CGRect? {
        guard pid > 0 else { return nil }
        let options: CGWindowListOption = [.optionOnScreenOnly, .excludeDesktopElements]
        guard let windowList = CGWindowListCopyWindowInfo(options, kCGNullWindowID) as? [[String: Any]] else {
            return nil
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
            return bounds
        }
        return nil
    }

    @discardableResult
    public static func tileApplicationWindow(pid: pid_t, to frame: CGRect) -> Bool {
        guard AXIsProcessTrusted(), pid > 0 else {
            return false
        }

        let axApp = AXUIElementCreateApplication(pid)
        guard let targetWindow = pickStandardWindow(for: axApp) else {
            return false
        }

        // Restore from minimized or native full-screen before tiling.
        var minimizedRef: CFTypeRef?
        if AXUIElementCopyAttributeValue(targetWindow, kAXMinimizedAttribute as CFString, &minimizedRef) == .success,
           (minimizedRef as? Bool) == true || (minimizedRef as? NSNumber)?.boolValue == true {
            _ = AXUIElementSetAttributeValue(targetWindow, kAXMinimizedAttribute as CFString, kCFBooleanFalse)
        }

        var fullScreenRef: CFTypeRef?
        if AXUIElementCopyAttributeValue(targetWindow, "AXFullScreen" as CFString, &fullScreenRef) == .success,
           (fullScreenRef as? Bool) == true || (fullScreenRef as? NSNumber)?.boolValue == true {
            _ = AXUIElementSetAttributeValue(targetWindow, "AXFullScreen" as CFString, kCFBooleanFalse)
        }

        _ = AXUIElementPerformAction(targetWindow, kAXRaiseAction as CFString)

        var targetSize = CGSize(width: frame.width, height: frame.height)
        var targetOrigin = CGPoint(x: frame.origin.x, y: frame.origin.y)

        guard let sizeValue1 = AXValueCreate(.cgSize, &targetSize),
              let posValue = AXValueCreate(.cgPoint, &targetOrigin),
              let sizeValue2 = AXValueCreate(.cgSize, &targetSize) else {
            return false
        }

        _ = AXUIElementSetAttributeValue(targetWindow, kAXSizeAttribute as CFString, sizeValue1)
        let posResult = AXUIElementSetAttributeValue(targetWindow, kAXPositionAttribute as CFString, posValue)
        let sizeResult = AXUIElementSetAttributeValue(targetWindow, kAXSizeAttribute as CFString, sizeValue2)
        return posResult == .success || sizeResult == .success
    }

    private static func pickStandardWindow(for axApp: AXUIElement) -> AXUIElement? {
        for attr in [kAXMainWindowAttribute, kAXFocusedWindowAttribute] {
            var windowRef: CFTypeRef?
            if AXUIElementCopyAttributeValue(axApp, attr as CFString, &windowRef) == .success,
               let element = windowRef,
               CFGetTypeID(element) == AXUIElementGetTypeID() {
                let window = unsafeBitCast(element, to: AXUIElement.self)
                if isStandardWindow(window) {
                    return window
                }
            }
        }

        var windowsRef: CFTypeRef?
        if AXUIElementCopyAttributeValue(axApp, kAXWindowsAttribute as CFString, &windowsRef) == .success,
           let windows = windowsRef as? [AXUIElement] {
            if let standard = windows.first(where: isStandardWindow) {
                return standard
            }
        }
        return nil
    }

    private static func isStandardWindow(_ element: AXUIElement) -> Bool {
        var roleRef: CFTypeRef?
        if AXUIElementCopyAttributeValue(element, kAXRoleAttribute as CFString, &roleRef) == .success,
           let role = roleRef as? String,
           role != (kAXWindowRole as String) {
            return false
        }

        var subroleRef: CFTypeRef?
        if AXUIElementCopyAttributeValue(element, kAXSubroleAttribute as CFString, &subroleRef) == .success,
           let subrole = subroleRef as? String,
           subrole == "AXDesktopWindow" {
            return false
        }
        return true
    }
}
