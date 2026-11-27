#!/usr/bin/env swift

import AppKit
import CoreGraphics
import Foundation

// MARK: - CLI & Configuration

enum IconVariant: String {
    case pure
    case matrix
}

struct CLIOptions {
    var variant: IconVariant = .pure
    var previewOutPath: String?
    var previewSize: Int = 1024
    var generateIcns: Bool = false
}

func parseCLIOptions() throws -> CLIOptions {
    var options = CLIOptions()
    let args = Array(CommandLine.arguments.dropFirst())
    var idx = 0

    while idx < args.count {
        let arg = args[idx]
        switch arg {
        case "--variant":
            idx += 1
            guard idx < args.count, let parsed = IconVariant(rawValue: args[idx]) else {
                throw NSError(domain: "GenerateIcon", code: 10, userInfo: [
                    NSLocalizedDescriptionKey: "Invalid or missing --variant (expected 'pure' or 'matrix')"
                ])
            }
            options.variant = parsed
        case "--preview-out":
            idx += 1
            guard idx < args.count else {
                throw NSError(domain: "GenerateIcon", code: 11, userInfo: [
                    NSLocalizedDescriptionKey: "Missing path after --preview-out"
                ])
            }
            options.previewOutPath = args[idx]
        case "--preview-size":
            idx += 1
            guard idx < args.count, let size = Int(args[idx]), size > 0, size <= 4096 else {
                throw NSError(domain: "GenerateIcon", code: 12, userInfo: [
                    NSLocalizedDescriptionKey: "Invalid --preview-size (expected positive integer <= 4096)"
                ])
            }
            options.previewSize = size
        case "--icns":
            options.generateIcns = true
        default:
            throw NSError(domain: "GenerateIcon", code: 13, userInfo: [
                NSLocalizedDescriptionKey: "Unknown argument: \(arg)"
            ])
        }
        idx += 1
    }

    if options.previewOutPath == nil {
        options.generateIcns = true
    }

    return options
}

// MARK: - Paths & Iconset Specs

let scriptURL = URL(fileURLWithPath: CommandLine.arguments[0]).standardizedFileURL
let rootURL = scriptURL.deletingLastPathComponent().deletingLastPathComponent()
let resourcesURL = rootURL.appendingPathComponent("Resources", isDirectory: true)
let icnsOutputURL = resourcesURL.appendingPathComponent("AppIcon.icns")

struct IconSpec {
    let filename: String
    let pixelSize: Int
}

let iconSpecs: [IconSpec] = [
    IconSpec(filename: "icon_16x16.png", pixelSize: 16),
    IconSpec(filename: "icon_16x16@2x.png", pixelSize: 32),
    IconSpec(filename: "icon_32x32.png", pixelSize: 32),
    IconSpec(filename: "icon_32x32@2x.png", pixelSize: 64),
    IconSpec(filename: "icon_128x128.png", pixelSize: 128),
    IconSpec(filename: "icon_128x128@2x.png", pixelSize: 256),
    IconSpec(filename: "icon_256x256.png", pixelSize: 256),
    IconSpec(filename: "icon_256x256@2x.png", pixelSize: 512),
    IconSpec(filename: "icon_512x512.png", pixelSize: 512),
    IconSpec(filename: "icon_512x512@2x.png", pixelSize: 1024),
]

// MARK: - Geometry & Color Helpers

/// Generates a macOS continuous superellipse (squircle) path inside `rect`.
func makeSquirclePath(in rect: CGRect, exponent: CGFloat = 4.6, segments: Int = 360) -> CGPath {
    let path = CGMutablePath()
    let cx = rect.midX
    let cy = rect.midY
    let rx = rect.width * 0.5
    let ry = rect.height * 0.5
    let invExp = 2.0 / exponent

    for i in 0..<segments {
        let theta = (CGFloat(i) / CGFloat(segments)) * (.pi * 2.0)
        let cosT = cos(theta)
        let sinT = sin(theta)
        let x = cx + rx * (cosT >= 0 ? 1 : -1) * pow(abs(cosT), invExp)
        let y = cy + ry * (sinT >= 0 ? 1 : -1) * pow(abs(sinT), invExp)
        if i == 0 {
            path.move(to: CGPoint(x: x, y: y))
        } else {
            path.addLine(to: CGPoint(x: x, y: y))
        }
    }
    path.closeSubpath()
    return path
}

func makeRoundedRectPath(in rect: CGRect, radius: CGFloat) -> CGPath {
    let clamped = min(radius, min(rect.width, rect.height) * 0.5)
    return CGPath(roundedRect: rect, cornerWidth: clamped, cornerHeight: clamped, transform: nil)
}

func rgba(_ r: CGFloat, _ g: CGFloat, _ b: CGFloat, _ a: CGFloat = 1.0) -> CGColor {
    CGColor(
        colorSpace: CGColorSpaceCreateDeviceRGB(),
        components: [r / 255.0, g / 255.0, b / 255.0, a]
    )!
}

func drawLinearGradient(
    in ctx: CGContext,
    colors: [CGColor],
    locations: [CGFloat],
    start: CGPoint,
    end: CGPoint
) {
    guard let gradient = CGGradient(
        colorsSpace: CGColorSpaceCreateDeviceRGB(),
        colors: colors as CFArray,
        locations: locations
    ) else { return }
    ctx.drawLinearGradient(
        gradient,
        start: start,
        end: end,
        options: [.drawsBeforeStartLocation, .drawsAfterEndLocation]
    )
}

func drawRadialGlow(
    in ctx: CGContext,
    center: CGPoint,
    radius: CGFloat,
    innerColor: CGColor,
    outerColor: CGColor
) {
    guard let gradient = CGGradient(
        colorsSpace: CGColorSpaceCreateDeviceRGB(),
        colors: [innerColor, outerColor] as CFArray,
        locations: [0.0, 1.0]
    ) else { return }
    ctx.drawRadialGradient(
        gradient,
        startCenter: center,
        startRadius: 0,
        endCenter: center,
        endRadius: radius,
        options: [.drawsAfterEndLocation]
    )
}

// MARK: - Split-Horizon Command (⌘) Paths & Layer Stroke

func makeUpperCommandCrownPath(center: CGPoint, s: CGFloat, r: CGFloat, legEnd: CGFloat) -> CGPath {
    let path = CGMutablePath()
    let cx = center.x
    let cy = center.y

    path.move(to: CGPoint(x: cx - s, y: cy + legEnd))
    path.addLine(to: CGPoint(x: cx - s, y: cy + s + r))
    path.addArc(
        center: CGPoint(x: cx - s - r, y: cy + s + r),
        radius: r,
        startAngle: 0,
        endAngle: -.pi / 2,
        clockwise: false
    )
    path.addLine(to: CGPoint(x: cx + s + r, y: cy + s))
    path.addArc(
        center: CGPoint(x: cx + s + r, y: cy + s + r),
        radius: r,
        startAngle: -.pi / 2,
        endAngle: .pi,
        clockwise: false
    )
    path.addLine(to: CGPoint(x: cx + s, y: cy + legEnd))
    return path
}

func makeLowerCommandBasePath(center: CGPoint, s: CGFloat, r: CGFloat, legEnd: CGFloat) -> CGPath {
    let path = CGMutablePath()
    let cx = center.x
    let cy = center.y

    path.move(to: CGPoint(x: cx + s, y: cy - legEnd))
    path.addLine(to: CGPoint(x: cx + s, y: cy - s - r))
    path.addArc(
        center: CGPoint(x: cx + s + r, y: cy - s - r),
        radius: r,
        startAngle: .pi,
        endAngle: .pi / 2,
        clockwise: false
    )
    path.addLine(to: CGPoint(x: cx - s - r, y: cy - s))
    path.addArc(
        center: CGPoint(x: cx - s - r, y: cy - s - r),
        radius: r,
        startAngle: .pi / 2,
        endAngle: 0,
        clockwise: false
    )
    path.addLine(to: CGPoint(x: cx - s, y: cy - legEnd))
    return path
}

func drawGradientStrokeInLayer(
    in ctx: CGContext,
    path: CGPath,
    lineWidth: CGFloat,
    shadowOffset: CGSize,
    shadowBlur: CGFloat,
    shadowColor: CGColor,
    gradientColors: [CGColor],
    gradientLocations: [CGFloat],
    gradientStart: CGPoint,
    gradientEnd: CGPoint
) {
    ctx.saveGState()
    ctx.setShadow(offset: shadowOffset, blur: shadowBlur, color: shadowColor)
    ctx.beginTransparencyLayer(auxiliaryInfo: nil)
    ctx.addPath(path)
    ctx.setStrokeColor(rgba(255, 255, 255, 1.0))
    ctx.setLineWidth(lineWidth)
    ctx.setLineCap(.round)
    ctx.setLineJoin(.round)
    ctx.strokePath()
    ctx.setBlendMode(.sourceIn)
    drawLinearGradient(
        in: ctx,
        colors: gradientColors,
        locations: gradientLocations,
        start: gradientStart,
        end: gradientEnd
    )
    ctx.endTransparencyLayer()
    ctx.restoreGState()
}

func drawSplitHorizonCommand(
    in ctx: CGContext,
    center: CGPoint,
    s: CGFloat,
    r: CGFloat,
    lineWidth: CGFloat,
    legEnd: CGFloat,
    shadowOffset: CGSize,
    shadowBlur: CGFloat,
    upperShadowColor: CGColor,
    lowerShadowColor: CGColor
) {
    let upperCrownPath = makeUpperCommandCrownPath(center: center, s: s, r: r, legEnd: legEnd)
    let lowerBasePath = makeLowerCommandBasePath(center: center, s: s, r: r, legEnd: legEnd)
    let outerSpan = s + r * 2.0

    // Lower ⌘ Base: Electric Ice-Blue -> Soft Indigo (#38BDF8 -> #818CF8)
    drawGradientStrokeInLayer(
        in: ctx,
        path: lowerBasePath,
        lineWidth: lineWidth,
        shadowOffset: shadowOffset,
        shadowBlur: shadowBlur,
        shadowColor: lowerShadowColor,
        gradientColors: [
            rgba(56, 189, 248, 0.99),
            rgba(99, 132, 244, 0.97),
            rgba(129, 140, 248, 0.95)
        ],
        gradientLocations: [0.0, 0.52, 1.0],
        gradientStart: CGPoint(x: center.x - outerSpan, y: center.y - legEnd),
        gradientEnd: CGPoint(x: center.x + outerSpan, y: center.y - outerSpan)
    )

    // Upper ⌘ Crown: Luminous Pure White (#FFFFFF -> #E2E8F0)
    drawGradientStrokeInLayer(
        in: ctx,
        path: upperCrownPath,
        lineWidth: lineWidth,
        shadowOffset: shadowOffset,
        shadowBlur: shadowBlur,
        shadowColor: upperShadowColor,
        gradientColors: [
            rgba(255, 255, 255, 1.0),
            rgba(241, 245, 249, 0.99),
            rgba(226, 232, 240, 0.97)
        ],
        gradientLocations: [0.0, 0.55, 1.0],
        gradientStart: CGPoint(x: center.x, y: center.y + outerSpan),
        gradientEnd: CGPoint(x: center.x, y: center.y + legEnd)
    )
}

func drawSquircleOuterShadow(in ctx: CGContext, squirclePath: CGPath, fillColor: CGColor) {
    ctx.saveGState()
    ctx.setShadow(offset: CGSize(width: 0, height: -20), blur: 38, color: rgba(4, 7, 16, 0.46))
    ctx.addPath(squirclePath)
    ctx.setFillColor(fillColor)
    ctx.fillPath()
    ctx.restoreGState()

    ctx.saveGState()
    ctx.setShadow(offset: CGSize(width: 0, height: -5), blur: 10, color: rgba(4, 7, 16, 0.28))
    ctx.addPath(squirclePath)
    ctx.setFillColor(fillColor)
    ctx.fillPath()
    ctx.restoreGState()
}

func drawSquircleInnerRim(in ctx: CGContext, squirclePath: CGPath, isTiny: Bool) {
    ctx.saveGState()
    ctx.addPath(squirclePath)
    ctx.setStrokeColor(rgba(255, 255, 255, isTiny ? 0.18 : 0.08))
    ctx.setLineWidth(isTiny ? 16 : 4.0)
    ctx.strokePath()
    ctx.restoreGState()

    if !isTiny {
        ctx.saveGState()
        ctx.addPath(squirclePath)
        ctx.setLineWidth(4.5)
        ctx.replacePathWithStrokedPath()
        ctx.clip()

        drawLinearGradient(
            in: ctx,
            colors: [
                rgba(255, 255, 255, 0.28),
                rgba(224, 247, 255, 0.09),
                rgba(255, 255, 255, 0.0)
            ],
            locations: [0.0, 0.28, 0.62],
            start: CGPoint(x: 512, y: 924),
            end: CGPoint(x: 512, y: 100)
        )
        ctx.restoreGState()
    }
}

// MARK: - Variant A: Pure Split-Horizon Command (Solid Flat #111625 Background)

func drawPureCommandIcon(in ctx: CGContext, pixelSize: Int) {
    let isTiny = pixelSize <= 32
    let squircleRect = CGRect(x: 100, y: 100, width: 824, height: 824)
    let squirclePath = makeSquirclePath(in: squircleRect)
    let solidBg = rgba(17, 22, 37, 1.0) // #111625 flat obsidian-slate

    drawSquircleOuterShadow(in: ctx, squirclePath: squirclePath, fillColor: solidBg)

    ctx.saveGState()
    ctx.addPath(squirclePath)
    ctx.clip()

    // 100% flat solid background color (#111625), zero gradients or radial blooms
    ctx.setFillColor(solidBg)
    ctx.fill(squircleRect)

    // Hero Split-Horizon ⌘ sculpture centered at (512, 512) filling ~64% of the squircle
    drawSplitHorizonCommand(
        in: ctx,
        center: CGPoint(x: 512, y: 512),
        s: 92,
        r: 74,
        lineWidth: isTiny ? 56 : 48,
        legEnd: isTiny ? 44 : 40,
        shadowOffset: CGSize(width: 0, height: -14),
        shadowBlur: isTiny ? 18 : 28,
        upperShadowColor: rgba(2, 6, 18, 0.58),
        lowerShadowColor: rgba(2, 6, 18, 0.62)
    )

    // Whisper-thin flat uniform inner rim (zero gradient)
    ctx.saveGState()
    ctx.addPath(squirclePath)
    ctx.setStrokeColor(rgba(255, 255, 255, isTiny ? 0.14 : 0.08))
    ctx.setLineWidth(isTiny ? 16 : 3.0)
    ctx.strokePath()
    ctx.restoreGState()

    ctx.restoreGState()
}

// MARK: - Variant B: 3x3 Keyboard Keycap Matrix + Elevated Hero Pedestal

func drawPeripheralKeycap(in ctx: CGContext, rect: CGRect, isTiny: Bool) {
    let keyPath = makeRoundedRectPath(in: rect, radius: 60)

    // Recessed matte obsidian-slate base (#13192B -> #0D111E)
    ctx.saveGState()
    ctx.addPath(keyPath)
    ctx.clip()
    drawLinearGradient(
        in: ctx,
        colors: [
            rgba(19, 25, 43),
            rgba(15, 20, 35),
            rgba(13, 17, 30)
        ],
        locations: [0.0, 0.5, 1.0],
        start: CGPoint(x: rect.midX, y: rect.maxY),
        end: CGPoint(x: rect.midX, y: rect.minY)
    )
    ctx.restoreGState()

    // Subtle 6% white edge rim
    ctx.saveGState()
    ctx.addPath(keyPath)
    ctx.setStrokeColor(rgba(255, 255, 255, isTiny ? 0.10 : 0.06))
    ctx.setLineWidth(isTiny ? 6 : 2.5)
    ctx.strokePath()
    ctx.restoreGState()

    // Subtle concave inner dish (#161D31 -> #101524)
    let dishRect = CGRect(
        x: rect.minX + 24,
        y: rect.minY + 30,
        width: rect.width - 48,
        height: rect.height - 48
    )
    let dishPath = makeRoundedRectPath(in: dishRect, radius: 46)

    ctx.saveGState()
    ctx.addPath(dishPath)
    ctx.clip()
    drawLinearGradient(
        in: ctx,
        colors: [
            rgba(22, 29, 49),
            rgba(18, 23, 40),
            rgba(16, 21, 36)
        ],
        locations: [0.0, 0.55, 1.0],
        start: CGPoint(x: dishRect.midX, y: dishRect.maxY),
        end: CGPoint(x: dishRect.midX, y: dishRect.minY)
    )
    ctx.restoreGState()

    if !isTiny {
        ctx.saveGState()
        ctx.addPath(dishPath)
        ctx.setStrokeColor(rgba(255, 255, 255, 0.04))
        ctx.setLineWidth(2.0)
        ctx.strokePath()
        ctx.restoreGState()
    }
}

func drawMatrixCommandIcon(in ctx: CGContext, pixelSize: Int) {
    let isTiny = pixelSize <= 32
    let squircleRect = CGRect(x: 100, y: 100, width: 824, height: 824)
    let squirclePath = makeSquirclePath(in: squircleRect)

    drawSquircleOuterShadow(in: ctx, squirclePath: squirclePath, fillColor: rgba(7, 10, 18, 1.0))

    ctx.saveGState()
    ctx.addPath(squirclePath)
    ctx.clip()

    // Dark anodized switch-plate cavity (#070A12)
    ctx.setFillColor(rgba(7, 10, 18, 1.0))
    ctx.fill(squircleRect)

    // 3x3 symmetric keycap grid centered at (512, 512), pitch = 360, peripheral keySize = 338
    let pitch: CGFloat = 360
    let peripheralSize: CGFloat = 338
    for row in -1...1 {
        for col in -1...1 {
            if row == 0 && col == 0 { continue }
            let cx = 512 + CGFloat(col) * pitch
            let cy = 512 + CGFloat(row) * pitch
            let keyRect = CGRect(
                x: cx - peripheralSize * 0.5,
                y: cy - peripheralSize * 0.5,
                width: peripheralSize,
                height: peripheralSize
            )
            drawPeripheralKeycap(in: ctx, rect: keyRect, isTiny: isTiny)
        }
    }

    // Backlit mechanical switch underglow (#38BDF8 + #6366F1) spilling softly into surrounding channels
    drawRadialGlow(
        in: ctx,
        center: CGPoint(x: 512, y: 512),
        radius: 365,
        innerColor: rgba(56, 189, 248, isTiny ? 0.55 : 0.48),
        outerColor: rgba(56, 189, 248, 0.0)
    )
    drawRadialGlow(
        in: ctx,
        center: CGPoint(x: 512, y: 492),
        radius: 390,
        innerColor: rgba(99, 102, 241, isTiny ? 0.36 : 0.30),
        outerColor: rgba(99, 102, 241, 0.0)
    )

    // Elevated backlit center hero keycap: 428x428, cornerRadius = 88
    let heroRect = CGRect(x: 512 - 214, y: 512 - 214, width: 428, height: 428)
    let heroPath = makeRoundedRectPath(in: heroRect, radius: 88)

    // Deep cast shadow onto neighboring keys (offset: (0, -22), blur: 48, alpha: 0.82)
    ctx.saveGState()
    ctx.setShadow(offset: CGSize(width: 0, height: -22), blur: 48, color: rgba(2, 4, 12, 0.82))
    ctx.addPath(heroPath)
    ctx.setFillColor(rgba(19, 28, 54, 1.0))
    ctx.fillPath()
    ctx.restoreGState()

    // Tighter ambient shadow for crisp pedestal edge separation
    ctx.saveGState()
    ctx.setShadow(offset: CGSize(width: 0, height: -6), blur: 16, color: rgba(2, 4, 12, 0.60))
    ctx.addPath(heroPath)
    ctx.setFillColor(rgba(19, 28, 54, 1.0))
    ctx.fillPath()
    ctx.restoreGState()

    // Titanium-indigo bevel (#2B3B66 -> #131C36)
    ctx.saveGState()
    ctx.addPath(heroPath)
    ctx.clip()
    drawLinearGradient(
        in: ctx,
        colors: [
            rgba(43, 59, 102),
            rgba(28, 39, 72),
            rgba(19, 28, 54)
        ],
        locations: [0.0, 0.45, 1.0],
        start: CGPoint(x: heroRect.midX, y: heroRect.maxY),
        end: CGPoint(x: heroRect.midX, y: heroRect.minY)
    )
    ctx.restoreGState()

    // Crisp cyan-white top specular rim on hero pedestal (rgba(186, 230, 253, 0.40))
    ctx.saveGState()
    ctx.addPath(heroPath)
    ctx.setLineWidth(isTiny ? 10 : 3.5)
    ctx.replacePathWithStrokedPath()
    ctx.clip()
    drawLinearGradient(
        in: ctx,
        colors: [
            rgba(186, 230, 253, isTiny ? 0.55 : 0.40),
            rgba(147, 197, 253, 0.14),
            rgba(56, 189, 248, 0.08)
        ],
        locations: [0.0, 0.48, 1.0],
        start: CGPoint(x: heroRect.midX, y: heroRect.maxY),
        end: CGPoint(x: heroRect.midX, y: heroRect.minY)
    )
    ctx.restoreGState()

    // 374x374 concave dish shifted +12pt up
    let dishRect = CGRect(x: 512 - 187, y: 512 - 187 + 12, width: 374, height: 374)
    let dishPath = makeRoundedRectPath(in: dishRect, radius: 70)

    ctx.saveGState()
    ctx.addPath(dishPath)
    ctx.clip()

    drawLinearGradient(
        in: ctx,
        colors: [
            rgba(31, 42, 74),
            rgba(22, 30, 56),
            rgba(17, 24, 46)
        ],
        locations: [0.0, 0.52, 1.0],
        start: CGPoint(x: dishRect.midX, y: dishRect.maxY),
        end: CGPoint(x: dishRect.midX, y: dishRect.minY)
    )

    // Subtle internal key-glow beneath the ⌘ emblem
    drawRadialGlow(
        in: ctx,
        center: CGPoint(x: dishRect.midX, y: dishRect.midY - 6),
        radius: 175,
        innerColor: rgba(56, 189, 248, isTiny ? 0.22 : 0.16),
        outerColor: rgba(17, 24, 46, 0.0)
    )

    // Delicate top dish specular highlight
    if !isTiny {
        ctx.saveGState()
        ctx.addPath(dishPath)
        ctx.setLineWidth(3.0)
        ctx.replacePathWithStrokedPath()
        ctx.clip()
        drawLinearGradient(
            in: ctx,
            colors: [
                rgba(224, 247, 255, 0.24),
                rgba(255, 255, 255, 0.06),
                rgba(255, 255, 255, 0.0)
            ],
            locations: [0.0, 0.45, 0.85],
            start: CGPoint(x: dishRect.midX, y: dishRect.maxY),
            end: CGPoint(x: dishRect.midX, y: dishRect.minY)
        )
        ctx.restoreGState()
    }
    ctx.restoreGState()

    // Glowing Split-Horizon ⌘ emblem on the hero dish
    drawSplitHorizonCommand(
        in: ctx,
        center: CGPoint(x: dishRect.midX, y: dishRect.midY),
        s: 46,
        r: 37,
        lineWidth: isTiny ? 28 : 24,
        legEnd: isTiny ? 22 : 20,
        shadowOffset: .zero,
        shadowBlur: isTiny ? 14 : 22,
        upperShadowColor: rgba(186, 230, 253, 0.56),
        lowerShadowColor: rgba(56, 189, 248, 0.44)
    )

    drawSquircleInnerRim(in: ctx, squirclePath: squirclePath, isTiny: isTiny)
    ctx.restoreGState()
}

// MARK: - Dispatch & Export

func drawIcon(in ctx: CGContext, pixelSize: Int, variant: IconVariant) {
    ctx.clear(CGRect(x: 0, y: 0, width: 1024, height: 1024))
    ctx.setAllowsAntialiasing(true)
    ctx.setShouldAntialias(true)
    ctx.interpolationQuality = .high

    switch variant {
    case .pure:
        drawPureCommandIcon(in: ctx, pixelSize: pixelSize)
    case .matrix:
        drawMatrixCommandIcon(in: ctx, pixelSize: pixelSize)
    }
}

func renderPNG(pixelSize: Int, variant: IconVariant, to fileURL: URL) throws {
    guard let bitmap = NSBitmapImageRep(
        bitmapDataPlanes: nil,
        pixelsWide: pixelSize,
        pixelsHigh: pixelSize,
        bitsPerSample: 8,
        samplesPerPixel: 4,
        hasAlpha: true,
        isPlanar: false,
        colorSpaceName: .deviceRGB,
        bytesPerRow: 0,
        bitsPerPixel: 0
    ) else {
        throw NSError(domain: "GenerateIcon", code: 1, userInfo: [
            NSLocalizedDescriptionKey: "Failed to allocate NSBitmapImageRep for \(fileURL.lastPathComponent)"
        ])
    }
    bitmap.size = NSSize(width: pixelSize, height: pixelSize)

    guard let nsContext = NSGraphicsContext(bitmapImageRep: bitmap) else {
        throw NSError(domain: "GenerateIcon", code: 2, userInfo: [
            NSLocalizedDescriptionKey: "Failed to create NSGraphicsContext for \(fileURL.lastPathComponent)"
        ])
    }

    let cgContext = nsContext.cgContext
    cgContext.saveGState()
    let scale = CGFloat(pixelSize) / 1024.0
    cgContext.scaleBy(x: scale, y: scale)
    drawIcon(in: cgContext, pixelSize: pixelSize, variant: variant)
    cgContext.restoreGState()
    cgContext.flush()

    guard let pngData = bitmap.representation(using: .png, properties: [:]) else {
        throw NSError(domain: "GenerateIcon", code: 3, userInfo: [
            NSLocalizedDescriptionKey: "Failed to encode PNG for \(fileURL.lastPathComponent)"
        ])
    }

    try FileManager.default.createDirectory(
        at: fileURL.deletingLastPathComponent(),
        withIntermediateDirectories: true
    )
    try pngData.write(to: fileURL, options: .atomic)
}

func generateIconsetAndICNS(variant: IconVariant) throws {
    let fm = FileManager.default
    try fm.createDirectory(at: resourcesURL, withIntermediateDirectories: true)

    let tempBaseURL = fm.temporaryDirectory.appendingPathComponent("HyperSwitcherIcon-\(UUID().uuidString)", isDirectory: true)
    let iconsetURL = tempBaseURL.appendingPathComponent("AppIcon.iconset", isDirectory: true)
    try fm.createDirectory(at: iconsetURL, withIntermediateDirectories: true)

    defer {
        try? fm.removeItem(at: tempBaseURL)
    }

    for spec in iconSpecs {
        let fileURL = iconsetURL.appendingPathComponent(spec.filename)
        try renderPNG(pixelSize: spec.pixelSize, variant: variant, to: fileURL)
    }

    let process = Process()
    process.executableURL = URL(fileURLWithPath: "/usr/bin/iconutil")
    process.arguments = ["-c", "icns", iconsetURL.path, "-o", icnsOutputURL.path]

    let errPipe = Pipe()
    process.standardError = errPipe

    try process.run()
    let errData = errPipe.fileHandleForReading.readDataToEndOfFile()
    process.waitUntilExit()

    guard process.terminationStatus == 0 else {
        let errText = String(data: errData, encoding: .utf8) ?? "Unknown error"
        throw NSError(domain: "GenerateIcon", code: Int(process.terminationStatus), userInfo: [
            NSLocalizedDescriptionKey: "iconutil failed (\(process.terminationStatus)): \(errText)"
        ])
    }

    print("Generated \(icnsOutputURL.path) (variant: \(variant.rawValue))")
}

func run() throws {
    let options = try parseCLIOptions()

    if let previewOutPath = options.previewOutPath {
        let previewURL = URL(fileURLWithPath: previewOutPath)
        try renderPNG(pixelSize: options.previewSize, variant: options.variant, to: previewURL)
        print("Generated preview PNG: \(previewURL.path) (\(options.previewSize)x\(options.previewSize), variant: \(options.variant.rawValue))")
    }

    if options.generateIcns {
        try generateIconsetAndICNS(variant: options.variant)
    }
}

do {
    try run()
} catch {
    fputs("Error: \(error.localizedDescription)\n", stderr)
    exit(1)
}
