import AppKit
import Foundation
import UniformTypeIdentifiers

@MainActor
public final class AppIconCache {
    public static let shared = AppIconCache()

    private var cache: [String: NSImage] = [:]

    private init() {}

    public func icon(bundleIdentifier: String, appPath: String) -> NSImage {
        let key = bundleIdentifier.isEmpty ? appPath : bundleIdentifier
        if let cached = cache[key] {
            return cached
        }

        let resolvedURL = resolveAppURL(bundleIdentifier: bundleIdentifier, appPath: appPath)
        let sourceImage: NSImage

        if let resolvedURL {
            sourceImage = NSWorkspace.shared.icon(forFile: resolvedURL.path)
        } else if !bundleIdentifier.isEmpty,
                  let runningIcon = NSRunningApplication.runningApplications(
                      withBundleIdentifier: bundleIdentifier
                  ).first?.icon {
            sourceImage = runningIcon
        } else {
            sourceImage = NSWorkspace.shared.icon(for: .applicationBundle)
        }

        let materialized = materializeIcon(sourceImage, pointSize: NSSize(width: 64, height: 64))
        cache[key] = materialized
        return materialized
    }

    public func menuIcon(bundleIdentifier: String, appPath: String) -> NSImage {
        let base = icon(bundleIdentifier: bundleIdentifier, appPath: appPath)
        let copy = (base.copy() as? NSImage) ?? NSImage(size: NSSize(width: 16, height: 16))
        copy.size = NSSize(width: 16, height: 16)
        return copy
    }

    public func clearCache() {
        cache.removeAll()
    }

    private func resolveAppURL(bundleIdentifier: String, appPath: String) -> URL? {
        let fileManager = FileManager.default

        if !bundleIdentifier.isEmpty,
           let workspaceURL = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleIdentifier) {
            let resolved = workspaceURL.resolvingSymlinksInPath()
            if fileManager.fileExists(atPath: resolved.path) {
                return resolved
            }
        }

        if !appPath.isEmpty {
            let resolved = URL(fileURLWithPath: appPath).resolvingSymlinksInPath()
            if fileManager.fileExists(atPath: resolved.path) {
                return resolved
            }
        }

        return nil
    }

    private func materializeIcon(_ source: NSImage, pointSize: NSSize) -> NSImage {
        let pixelWidth = max(1, Int(pointSize.width * 2))
        let pixelHeight = max(1, Int(pointSize.height * 2))

        guard let rep = NSBitmapImageRep(
            bitmapDataPlanes: nil,
            pixelsWide: pixelWidth,
            pixelsHigh: pixelHeight,
            bitsPerSample: 8,
            samplesPerPixel: 4,
            hasAlpha: true,
            isPlanar: false,
            colorSpaceName: .deviceRGB,
            bytesPerRow: 0,
            bitsPerPixel: 0
        ) else {
            let copy = (source.copy() as? NSImage) ?? source
            copy.size = pointSize
            return copy
        }
        rep.size = pointSize

        NSGraphicsContext.saveGraphicsState()
        if let context = NSGraphicsContext(bitmapImageRep: rep) {
            NSGraphicsContext.current = context
            context.imageInterpolation = .high
            source.draw(
                in: NSRect(origin: .zero, size: pointSize),
                from: .zero,
                operation: .copy,
                fraction: 1.0
            )
            context.flushGraphics()
        }
        NSGraphicsContext.restoreGraphicsState()

        let materialized = NSImage(size: pointSize)
        materialized.addRepresentation(rep)
        return materialized
    }
}
