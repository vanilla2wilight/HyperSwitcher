import AppKit
import CoreGraphics
import Foundation

@MainActor
public enum MenuBarIconRenderer {
    public static func statusBarImage(hyperEnabled: Bool, hyperPressed: Bool) -> NSImage {
        let size = NSSize(width: 18, height: 18)
        let image = NSImage(size: size, flipped: false) { _ in
            guard let ctx = NSGraphicsContext.current?.cgContext else {
                return false
            }
            drawStatusBarIcon(in: ctx, size: size, hyperEnabled: hyperEnabled, hyperPressed: hyperPressed)
            return true
        }
        image.isTemplate = true
        return image
    }

    private static func drawStatusBarIcon(
        in ctx: CGContext,
        size: NSSize,
        hyperEnabled: Bool,
        hyperPressed: Bool
    ) {
        let cx = size.width / 2
        let cy = size.height / 2

        if hyperEnabled && hyperPressed {
            let capSize: CGFloat = 16.5
            let capRect = CGRect(
                x: cx - capSize / 2,
                y: cy - capSize / 2,
                width: capSize,
                height: capSize
            )
            let capPath = CGPath(
                roundedRect: capRect,
                cornerWidth: 4.0,
                cornerHeight: 4.0,
                transform: nil
            )

            ctx.saveGState()
            ctx.beginTransparencyLayer(auxiliaryInfo: nil)

            ctx.addPath(capPath)
            ctx.setFillColor(CGColor(gray: 0, alpha: 1.0))
            ctx.fillPath()

            let upperPath = upperCrownPath(cx: cx, cy: cy, s: 2.2, radius: 1.7, legEnd: 1.05)
            let lowerPath = lowerBasePath(cx: cx, cy: cy, s: 2.2, radius: 1.7, legEnd: 1.05)

            ctx.setBlendMode(.clear)
            ctx.setLineWidth(1.4)
            ctx.setLineCap(.round)
            ctx.setLineJoin(.round)

            ctx.addPath(upperPath)
            ctx.strokePath()

            ctx.addPath(lowerPath)
            ctx.strokePath()

            ctx.endTransparencyLayer()
            ctx.restoreGState()
            return
        }

        let upperPath = upperCrownPath(cx: cx, cy: cy, s: 2.55, radius: 2.0, legEnd: 1.25)
        let lowerPath = lowerBasePath(cx: cx, cy: cy, s: 2.55, radius: 2.0, legEnd: 1.25)

        let upperAlpha: CGFloat = hyperEnabled ? 1.0 : 0.42
        let lowerAlpha: CGFloat = hyperEnabled ? 0.65 : 0.42

        ctx.saveGState()
        ctx.setLineWidth(1.55)
        ctx.setLineCap(.round)
        ctx.setLineJoin(.round)

        ctx.setStrokeColor(CGColor(gray: 0, alpha: upperAlpha))
        ctx.addPath(upperPath)
        ctx.strokePath()

        ctx.setStrokeColor(CGColor(gray: 0, alpha: lowerAlpha))
        ctx.addPath(lowerPath)
        ctx.strokePath()

        ctx.restoreGState()
    }

    private static func upperCrownPath(
        cx: CGFloat,
        cy: CGFloat,
        s: CGFloat,
        radius: CGFloat,
        legEnd: CGFloat
    ) -> CGPath {
        let path = CGMutablePath()
        path.move(to: CGPoint(x: cx - s, y: cy + legEnd))
        path.addLine(to: CGPoint(x: cx - s, y: cy + s + radius))
        path.addArc(
            center: CGPoint(x: cx - s - radius, y: cy + s + radius),
            radius: radius,
            startAngle: 0,
            endAngle: -.pi / 2,
            clockwise: false
        )
        path.addLine(to: CGPoint(x: cx + s + radius, y: cy + s))
        path.addArc(
            center: CGPoint(x: cx + s + radius, y: cy + s + radius),
            radius: radius,
            startAngle: -.pi / 2,
            endAngle: .pi,
            clockwise: false
        )
        path.addLine(to: CGPoint(x: cx + s, y: cy + legEnd))
        return path
    }

    private static func lowerBasePath(
        cx: CGFloat,
        cy: CGFloat,
        s: CGFloat,
        radius: CGFloat,
        legEnd: CGFloat
    ) -> CGPath {
        let path = CGMutablePath()
        path.move(to: CGPoint(x: cx + s, y: cy - legEnd))
        path.addLine(to: CGPoint(x: cx + s, y: cy - s - radius))
        path.addArc(
            center: CGPoint(x: cx + s + radius, y: cy - s - radius),
            radius: radius,
            startAngle: .pi,
            endAngle: .pi / 2,
            clockwise: false
        )
        path.addLine(to: CGPoint(x: cx - s - radius, y: cy - s))
        path.addArc(
            center: CGPoint(x: cx - s - radius, y: cy - s - radius),
            radius: radius,
            startAngle: .pi / 2,
            endAngle: 0,
            clockwise: false
        )
        path.addLine(to: CGPoint(x: cx - s, y: cy - legEnd))
        return path
    }
}
