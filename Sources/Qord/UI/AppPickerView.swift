import AppKit
import SwiftUI
import UniformTypeIdentifiers

public struct InstalledAppInfo: Identifiable, Hashable, Sendable {
    public var id: String { "\(bundleIdentifier)|\(path)" }
    public let name: String
    public let bundleIdentifier: String
    public let path: String
    public let searchKeywords: String

    public init(
        name: String,
        bundleIdentifier: String,
        path: String,
        searchKeywords: String? = nil
    ) {
        self.name = name
        self.bundleIdentifier = bundleIdentifier
        self.path = path
        self.searchKeywords = searchKeywords ?? "\(name) \(bundleIdentifier)"
    }
}

public actor AppCatalogScanner {
    public static let shared = AppCatalogScanner()

    private var cachedApps: [InstalledAppInfo]?

    public func installedApps(forceRefresh: Bool = false) async -> [InstalledAppInfo] {
        if !forceRefresh, let cachedApps {
            return cachedApps
        }
        let scanned = Self.scanSystemApps()
        cachedApps = scanned
        return scanned
    }

    public static func appInfo(at url: URL) -> InstalledAppInfo? {
        let resolvedURL = url.resolvingSymlinksInPath()
        guard resolvedURL.pathExtension.lowercased() == "app" else { return nil }
        guard let bundle = Bundle(url: resolvedURL),
              let bundleIdentifier = bundle.bundleIdentifier,
              !bundleIdentifier.isEmpty else {
            return nil
        }

        let localizedName = resolveDisplayName(
            bundleIdentifier: bundleIdentifier,
            originalURL: url,
            resolvedURL: resolvedURL,
            bundle: bundle
        )

        var keywordParts: [String] = [localizedName, bundleIdentifier]
        for candidate in [
            bundle.object(forInfoDictionaryKey: "CFBundleDisplayName") as? String,
            bundle.object(forInfoDictionaryKey: "CFBundleName") as? String,
            url.deletingPathExtension().lastPathComponent,
            resolvedURL.deletingPathExtension().lastPathComponent
        ] {
            if let candidate, !candidate.isEmpty, !keywordParts.contains(candidate) {
                keywordParts.append(candidate)
            }
        }
        if bundleIdentifier == AppShortcutRule.finderBundleIdentifier {
            if !keywordParts.contains("访达") { keywordParts.append("访达") }
            if !keywordParts.contains("Finder") { keywordParts.append("Finder") }
        }

        return InstalledAppInfo(
            name: localizedName,
            bundleIdentifier: bundleIdentifier,
            path: resolvedURL.path,
            searchKeywords: keywordParts.joined(separator: " ")
        )
    }

    private static func resolveDisplayName(
        bundleIdentifier: String,
        originalURL: URL,
        resolvedURL: URL,
        bundle: Bundle
    ) -> String {
        if bundleIdentifier == AppShortcutRule.finderBundleIdentifier {
            if let runningName = NSRunningApplication.runningApplications(
                withBundleIdentifier: bundleIdentifier
            ).first?.localizedName, !runningName.isEmpty {
                return stripAppSuffix(runningName)
            }
            return "访达"
        }

        if let urlLocalized = try? resolvedURL.resourceValues(forKeys: [.localizedNameKey]).localizedName,
           !urlLocalized.isEmpty {
            return stripAppSuffix(urlLocalized)
        }

        if let localizedDisplay = bundle.localizedInfoDictionary?["CFBundleDisplayName"] as? String,
           !localizedDisplay.isEmpty {
            return localizedDisplay
        }

        if let localizedName = bundle.localizedInfoDictionary?["CFBundleName"] as? String,
           !localizedName.isEmpty {
            return localizedName
        }

        let fsDisplay = stripAppSuffix(FileManager.default.displayName(atPath: resolvedURL.path))
        if !fsDisplay.isEmpty && fsDisplay != resolvedURL.deletingPathExtension().lastPathComponent {
            return fsDisplay
        }

        if let infoDisplay = bundle.object(forInfoDictionaryKey: "CFBundleDisplayName") as? String,
           !infoDisplay.isEmpty {
            return infoDisplay
        }

        if let infoName = bundle.object(forInfoDictionaryKey: "CFBundleName") as? String,
           !infoName.isEmpty {
            return infoName
        }

        let fallback = originalURL.deletingPathExtension().lastPathComponent
        if bundleIdentifier == AppShortcutRule.finderBundleIdentifier && fallback == "Finder" {
            return "访达"
        }
        return fallback
    }

    private static func stripAppSuffix(_ name: String) -> String {
        if name.lowercased().hasSuffix(".app") {
            return String(name.dropLast(4))
        }
        return name
    }

    public static func scanSystemApps() -> [InstalledAppInfo] {
        let fileManager = FileManager.default
        let homeApps = fileManager.homeDirectoryForCurrentUser.appendingPathComponent("Applications", isDirectory: true)
        let roots: [URL] = [
            URL(fileURLWithPath: "/Applications", isDirectory: true),
            URL(fileURLWithPath: "/System/Applications", isDirectory: true),
            URL(fileURLWithPath: "/System/Applications/Utilities", isDirectory: true),
            URL(fileURLWithPath: "/System/Cryptexes/App/System/Applications", isDirectory: true),
            homeApps
        ]
        return scanApps(in: roots, includePinnedFinder: true)
    }

    internal static func scanApps(
        in roots: [URL],
        includePinnedFinder: Bool = false
    ) -> [InstalledAppInfo] {
        let fileManager = FileManager.default
        let protectedPrefixes = tccProtectedUserDirectoryPrefixes(homeDirectory: fileManager.homeDirectoryForCurrentUser)

        var seenBundleIDs = Set<String>()
        var pinnedFinder: InstalledAppInfo?
        if includePinnedFinder {
            let finderURL = URL(fileURLWithPath: AppShortcutRule.finderAppPath)
            if fileManager.fileExists(atPath: finderURL.path),
               let finderInfo = appInfo(at: finderURL) {
                pinnedFinder = finderInfo
                seenBundleIDs.insert(finderInfo.bundleIdentifier)
            }
        }

        var others: [InstalledAppInfo] = []
        for root in roots {
            guard !isSymbolicLink(root),
                  !isPathUnderProtectedPrefix(root.path, protectedPrefixes: protectedPrefixes),
                  fileManager.fileExists(atPath: root.path) else {
                continue
            }
            collectApps(
                in: root,
                depth: 0,
                maxDepth: 2,
                fileManager: fileManager,
                protectedPrefixes: protectedPrefixes,
                seen: &seenBundleIDs,
                results: &others
            )
        }

        others.sort {
            $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending
        }

        if let pinnedFinder {
            return [pinnedFinder] + others
        }
        return others
    }

    internal static func tccProtectedUserDirectoryPrefixes(homeDirectory: URL) -> [String] {
        let folderNames = [
            "Music",
            "Pictures",
            "Movies",
            "Documents",
            "Desktop",
            "Downloads",
            "Library"
        ]
        return folderNames.map {
            homeDirectory.appendingPathComponent($0, isDirectory: true).standardizedFileURL.path
        }
    }

    private static func isPathUnderProtectedPrefix(_ path: String, protectedPrefixes: [String]) -> Bool {
        let normalized = URL(fileURLWithPath: path).standardizedFileURL.path
        for prefix in protectedPrefixes {
            if normalized == prefix || normalized.hasPrefix(prefix + "/") {
                return true
            }
        }
        return false
    }

    private static func isSymbolicLink(_ url: URL) -> Bool {
        (try? url.resourceValues(forKeys: [.isSymbolicLinkKey]).isSymbolicLink) == true
    }

    private static func collectApps(
        in directory: URL,
        depth: Int,
        maxDepth: Int,
        fileManager: FileManager,
        protectedPrefixes: [String],
        seen: inout Set<String>,
        results: inout [InstalledAppInfo]
    ) {
        guard depth <= maxDepth else { return }
        guard let children = try? fileManager.contentsOfDirectory(
            at: directory,
            includingPropertiesForKeys: [.isDirectoryKey, .isSymbolicLinkKey, .isPackageKey],
            options: [.skipsHiddenFiles]
        ) else {
            return
        }

        for url in children {
            let values = try? url.resourceValues(forKeys: [.isDirectoryKey, .isSymbolicLinkKey, .isPackageKey])
            let isSymlink = values?.isSymbolicLink == true

            if url.pathExtension.lowercased() == "app" {
                let resolvedURL = url.resolvingSymlinksInPath()
                guard resolvedURL.pathExtension.lowercased() == "app",
                      !isPathUnderProtectedPrefix(resolvedURL.path, protectedPrefixes: protectedPrefixes) else {
                    continue
                }
                if let info = appInfo(at: url), !seen.contains(info.bundleIdentifier) {
                    seen.insert(info.bundleIdentifier)
                    results.append(info)
                }
            } else if depth < maxDepth && !isSymlink && values?.isPackage != true && values?.isDirectory == true {
                guard !isPathUnderProtectedPrefix(url.path, protectedPrefixes: protectedPrefixes) else {
                    continue
                }
                collectApps(
                    in: url,
                    depth: depth + 1,
                    maxDepth: maxDepth,
                    fileManager: fileManager,
                    protectedPrefixes: protectedPrefixes,
                    seen: &seen,
                    results: &results
                )
            }
        }
    }
}

struct AppPickerView: View {
    @Binding var selectedApps: [InstalledAppInfo]
    var maxSelectionCount: Int = 2
    var onSelectionLimitReached: (() -> Void)? = nil

    @State private var apps: [InstalledAppInfo] = []
    @State private var searchText: String = ""
    @State private var isLoading: Bool = true

    private var filteredApps: [InstalledAppInfo] {
        let query = searchText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !query.isEmpty else { return apps }
        return apps.filter {
            $0.searchKeywords.localizedCaseInsensitiveContains(query)
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                HStack(spacing: 6) {
                    Image(systemName: "magnifyingglass")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    TextField("搜索已安装应用、英文名或 Bundle ID…", text: $searchText)
                        .textFieldStyle(.plain)
                    if !searchText.isEmpty {
                        Button {
                            searchText = ""
                        } label: {
                            Image(systemName: "xmark.circle.fill")
                                .foregroundStyle(.secondary)
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(.horizontal, 9)
                .padding(.vertical, 6)
                .background(
                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                        .fill(Color(nsColor: .controlBackgroundColor))
                )
                .overlay(
                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                        .strokeBorder(Color.primary.opacity(0.10), lineWidth: 0.75)
                )

                Button {
                    browseForApp()
                } label: {
                    Label("浏览…", systemImage: "folder")
                        .font(.caption.weight(.medium))
                        .padding(.horizontal, 10)
                        .padding(.vertical, 6)
                        .background(
                            RoundedRectangle(cornerRadius: 8, style: .continuous)
                                .fill(Color(nsColor: .controlBackgroundColor))
                        )
                        .overlay(
                            RoundedRectangle(cornerRadius: 8, style: .continuous)
                                .strokeBorder(Color.primary.opacity(0.12), lineWidth: 0.75)
                        )
                }
                .buttonStyle(PressFeedbackButtonStyle())
            }

            ZStack {
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .fill(Color(nsColor: .controlBackgroundColor))

                Group {
                    if isLoading {
                        HStack(spacing: 8) {
                            ProgressView()
                                .controlSize(.small)
                            Text("正在扫描已安装应用…")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                        .frame(maxWidth: .infinity, minHeight: 150, maxHeight: 150)
                    } else if filteredApps.isEmpty {
                        VStack(spacing: 6) {
                            Image(systemName: "app.dashed")
                                .font(.title3)
                                .foregroundStyle(.secondary)
                            Text("未找到匹配的应用，可点击右侧「浏览…」手动选择 .app")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                        .frame(maxWidth: .infinity, minHeight: 150, maxHeight: 150)
                    } else {
                        ScrollView {
                            LazyVStack(spacing: 2) {
                                ForEach(filteredApps) { app in
                                    appRow(app)
                                }
                            }
                            .padding(4)
                        }
                        .frame(height: 150)
                    }
                }
                .padding(1)
                .clipShape(RoundedRectangle(cornerRadius: 9, style: .continuous))
                .compositingGroup()

                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .strokeBorder(Color.primary.opacity(0.10), lineWidth: 1.0)
                    .allowsHitTesting(false)
                    .zIndex(1)
            }
        }
        .task {
            let loaded = await AppCatalogScanner.shared.installedApps()
            await MainActor.run {
                apps = loaded
                isLoading = false
            }
        }
    }

    internal static func indexOfSelectedApp(
        _ app: InstalledAppInfo,
        in selectedApps: [InstalledAppInfo]
    ) -> Int? {
        selectedApps.firstIndex { existing in
            if !app.bundleIdentifier.isEmpty && !existing.bundleIdentifier.isEmpty {
                return existing.bundleIdentifier == app.bundleIdentifier
            }
            return existing.path == app.path
        }
    }

    private func selectedIndex(for app: InstalledAppInfo) -> Int? {
        Self.indexOfSelectedApp(app, in: selectedApps)
    }

    private func appRow(_ app: InstalledAppInfo) -> some View {
        let index = selectedIndex(for: app)
        let isSelected = index != nil

        return Button {
            if let index {
                selectedApps.remove(at: index)
            } else if selectedApps.count < maxSelectionCount {
                selectedApps.append(app)
            } else {
                onSelectionLimitReached?()
            }
        } label: {
            HStack(spacing: 10) {
                Image(nsImage: AppIconCache.shared.icon(bundleIdentifier: app.bundleIdentifier, appPath: app.path))
                    .resizable()
                    .interpolation(.high)
                    .frame(width: 22, height: 22)

                VStack(alignment: .leading, spacing: 1) {
                    Text(app.name)
                        .font(.subheadline.weight(.medium))
                        .foregroundStyle(.primary)
                        .lineLimit(1)
                    Text(app.bundleIdentifier)
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }

                Spacer()

                if let index {
                    if selectedApps.count >= 2 {
                        Text("\(index + 1)")
                            .font(.caption2.weight(.bold))
                            .foregroundStyle(.white)
                            .frame(width: 18, height: 18)
                            .background(Color.accentColor, in: Circle())
                    } else {
                        Image(systemName: "checkmark.circle.fill")
                            .foregroundStyle(Color.accentColor)
                    }
                }
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 5)
            .contentShape(Rectangle())
            .background(
                RoundedRectangle(cornerRadius: 7, style: .continuous)
                    .fill(isSelected ? Color.accentColor.opacity(0.13) : Color.clear)
            )
        }
        .buttonStyle(PressFeedbackButtonStyle(scaleAmount: 0.99))
    }

    private func browseForApp() {
        let panel = NSOpenPanel()
        panel.title = "选择要切换的应用程序"
        panel.prompt = "选择"
        panel.allowsMultipleSelection = false
        panel.canChooseDirectories = false
        panel.canChooseFiles = true
        panel.treatsFilePackagesAsDirectories = false
        panel.showsHiddenFiles = false
        panel.allowedContentTypes = [.applicationBundle]
        panel.directoryURL = URL(fileURLWithPath: "/Applications", isDirectory: true)

        if panel.runModal() == .OK, let url = panel.url,
           let info = AppCatalogScanner.appInfo(at: url) {
            if let existingCatalogIdx = apps.firstIndex(where: { $0.bundleIdentifier == info.bundleIdentifier }) {
                apps[existingCatalogIdx] = info
            } else {
                apps.insert(info, at: 0)
            }
            if let existingSelectedIdx = selectedIndex(for: info) {
                selectedApps[existingSelectedIdx] = info
            } else if selectedApps.count < maxSelectionCount {
                selectedApps.append(info)
            } else if !selectedApps.isEmpty {
                selectedApps[selectedApps.count - 1] = info
            }
        }
    }
}
