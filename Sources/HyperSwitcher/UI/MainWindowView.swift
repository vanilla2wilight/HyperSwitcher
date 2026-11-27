import AppKit
import SwiftUI

struct MainWindowView: View {
    @EnvironmentObject private var appState: AppState
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency

    @State private var isPresentingAddSheet = false
    @State private var editingRule: AppShortcutRule?
    @State private var hoveredRuleID: UUID?
    @State private var isShowingStatusPopover = false

    private var isSystemReady: Bool {
        appState.isAccessibilityTrusted && appState.isTapActive
    }

    private var duplicateAppNames: Set<String> {
        var counts: [String: Int] = [:]
        for rule in appState.rules {
            counts[rule.appName, default: 0] += 1
        }
        return Set(counts.filter { $0.value > 1 }.keys)
    }

    var body: some View {
        ZStack(alignment: .bottom) {
            VStack(spacing: 0) {
                headerChrome

                ScrollView {
                    VStack(alignment: .leading, spacing: 14) {
                        if !isSystemReady {
                            PermissionBannerView()
                                .transition(
                                    reduceMotion
                                        ? .opacity
                                        : .opacity.combined(with: .move(edge: .top))
                                )
                        }

                        HyperKeyCardView()

                        rulesSection
                    }
                    .padding(16)
                    .padding(.bottom, 36)
                }
                .animation(AppleMotion.layout(reduceMotion: reduceMotion), value: isSystemReady)
            }

            if let message = appState.lastTriggeredMessage {
                floatingToast(message: message)
                    .padding(.bottom, 14)
                    .transition(
                        reduceMotion
                            ? .opacity
                            : .opacity.combined(with: .move(edge: .bottom))
                    )
                    .zIndex(10)
            }
        }
        .animation(AppleMotion.layout(reduceMotion: reduceMotion), value: appState.lastTriggeredMessage)
        .frame(minWidth: 560, minHeight: 480)
        .background(Color(nsColor: .windowBackgroundColor))
        .sheet(isPresented: $isPresentingAddSheet) {
            RuleEditorSheet(editingRule: nil)
                .environmentObject(appState)
        }
        .sheet(item: $editingRule) { rule in
            RuleEditorSheet(editingRule: rule)
                .environmentObject(appState)
        }
    }

    private var headerChrome: some View {
        HStack(spacing: 11) {
            Image(nsImage: NSApp.applicationIconImage)
                .resizable()
                .interpolation(.high)
                .frame(width: 34, height: 34)
                .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))

            VStack(alignment: .leading, spacing: 1) {
                Text("HyperSwitcher")
                    .font(.title3.weight(.semibold))
                    .tracking(-0.3)
                Text("Caps Lock Hyper 键与单键三态应用切换")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            Spacer()

            statusPillButton

            Button {
                isPresentingAddSheet = true
            } label: {
                Label("添加快捷键", systemImage: "plus")
            }
            .buttonStyle(PrimaryPillButtonStyle())
        }
        .padding(.horizontal, 16)
        .padding(.top, 6)
        .padding(.bottom, 12)
        .background(headerChromeBackground)
        .overlay(alignment: .bottom) {
            Rectangle()
                .fill(Color.primary.opacity(0.07))
                .frame(height: 0.5)
        }
    }

    @ViewBuilder
    private var headerChromeBackground: some View {
        if reduceTransparency {
            Color(nsColor: .windowBackgroundColor)
                .ignoresSafeArea(.container, edges: .top)
        } else {
            Rectangle()
                .fill(.bar)
                .ignoresSafeArea(.container, edges: .top)
        }
    }

    private var statusPillButton: some View {
        Button {
            isShowingStatusPopover.toggle()
        } label: {
            HStack(spacing: 5) {
                if isSystemReady {
                    Circle()
                        .fill(Color.green)
                        .frame(width: 6.5, height: 6.5)
                    Text("已就绪")
                        .font(.caption.weight(.medium))
                        .foregroundStyle(.green)
                } else {
                    Image(systemName: "exclamationmark.triangle.fill")
                        .font(.system(size: 10))
                        .foregroundStyle(.orange)
                    Text("需授权")
                        .font(.caption.weight(.medium))
                        .foregroundStyle(.orange)
                }
            }
            .padding(.horizontal, 9)
            .padding(.vertical, 5)
            .background(
                (isSystemReady ? Color.green : Color.orange).opacity(0.11),
                in: Capsule()
            )
            .overlay(
                Capsule()
                    .strokeBorder(
                        (isSystemReady ? Color.green : Color.orange).opacity(0.24),
                        lineWidth: 0.5
                    )
            )
        }
        .buttonStyle(PressFeedbackButtonStyle())
        .popover(isPresented: $isShowingStatusPopover, arrowEdge: .bottom) {
            statusPopoverContent
        }
    }

    private var statusPopoverContent: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                Image(systemName: isSystemReady ? "checkmark.shield.fill" : "exclamationmark.shield.fill")
                    .foregroundStyle(isSystemReady ? .green : .orange)
                Text(isSystemReady ? "系统监听与隐私安全已就绪" : "等待系统权限授权")
                    .font(.subheadline.weight(.semibold))
            }

            Text("HyperSwitcher 纯本地运行，不连接网络、不安装内核驱动、无需 root 权限。所有按键映射由系统原生 hidutil 与 CGEventTap 完成，并在退出时自动还原 Caps Lock。")
                .font(.caption)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)

            HStack(spacing: 8) {
                Button("重新检测") {
                    appState.refreshPermissions(promptIfNeeded: true)
                }
                .buttonStyle(.bordered)
                .controlSize(.small)

                if !appState.isAccessibilityTrusted {
                    Button("前往系统设置") {
                        isShowingStatusPopover = false
                        appState.openAccessibilitySettings()
                    }
                    .buttonStyle(.borderedProminent)
                    .controlSize(.small)
                }
            }
        }
        .padding(14)
        .frame(width: 280)
    }

    private var rulesSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .firstTextBaseline) {
                Text("应用切换规则")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(.secondary)

                Spacer()

                Text("已启用 \(appState.rules.filter(\.isEnabled).count) / \(appState.rules.count)")
                    .font(.caption)
                    .foregroundStyle(.tertiary)
            }
            .padding(.horizontal, 4)

            Group {
                if appState.rules.isEmpty {
                    emptyRulesCard
                } else {
                    VStack(spacing: 0) {
                        ForEach(Array(appState.rules.enumerated()), id: \.element.id) { index, rule in
                            if index > 0 {
                                Divider()
                                    .padding(.leading, 56)
                            }
                            ruleRow(rule)
                        }
                    }
                }
            }
            .background(
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .fill(Color(nsColor: .controlBackgroundColor))
            )
            .overlay(
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .strokeBorder(Color.primary.opacity(0.08), lineWidth: 0.75)
            )
        }
    }

    private var emptyRulesCard: some View {
        VStack(spacing: 10) {
            Image(systemName: "keyboard.badge.ellipsis")
                .font(.system(size: 26))
                .foregroundStyle(.secondary)

            Text("暂无应用切换规则")
                .font(.subheadline.weight(.medium))

            Text("点击右上角「添加快捷键」，即可单键启动、隐藏或置顶任意应用。")
                .font(.caption)
                .foregroundStyle(.secondary)

            Button("恢复 Safari 示例 (⌥ S)") {
                appState.restoreDefaultSafariRuleIfMissing()
            }
            .buttonStyle(.bordered)
            .controlSize(.small)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 26)
        .padding(.horizontal, 16)
    }

    private func ruleRow(_ rule: AppShortcutRule) -> some View {
        let conflicts = appState.conflicts(for: rule)
        let isHovered = hoveredRuleID == rule.id
        let showBundleSubtitle = duplicateAppNames.contains(rule.appName)

        return HStack(spacing: 12) {
            Image(nsImage: AppIconCache.shared.icon(bundleIdentifier: rule.bundleIdentifier, appPath: rule.appPath))
                .resizable()
                .interpolation(.high)
                .frame(width: 32, height: 32)
                .opacity(rule.isEnabled ? 1.0 : 0.48)

            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 6) {
                    Text(rule.appName)
                        .font(.subheadline.weight(.medium))
                        .foregroundStyle(rule.isEnabled ? .primary : .secondary)
                        .lineLimit(1)

                    ConflictBadgePill(conflicts: conflicts)
                }

                if rule.isFinder, let folder = rule.displayTargetFolder {
                    HStack(spacing: 4) {
                        Image(systemName: "folder.fill")
                            .font(.system(size: 9.5))
                        Text(folder)
                            .font(.caption2)
                            .lineLimit(1)
                            .truncationMode(.middle)
                    }
                    .foregroundStyle(.secondary)
                } else if showBundleSubtitle {
                    Text(rule.bundleIdentifier)
                        .font(.caption2)
                        .foregroundStyle(.tertiary)
                        .lineLimit(1)
                }
            }
            .help(
                rule.isFinder && rule.displayTargetFolder != nil
                    ? "\(rule.bundleIdentifier) · \(rule.displayTargetFolder!)"
                    : rule.bundleIdentifier
            )

            Spacer(minLength: 8)

            if isHovered {
                HStack(spacing: 4) {
                    Button {
                        appState.triggerRule(rule)
                    } label: {
                        Image(systemName: "play.fill")
                            .font(.system(size: 11))
                            .frame(width: 24, height: 24)
                            .background(Color.primary.opacity(0.06), in: Circle())
                    }
                    .buttonStyle(PressFeedbackButtonStyle())
                    .help("立即切换 \(rule.appName)")

                    Button {
                        editingRule = rule
                    } label: {
                        Image(systemName: "pencil")
                            .font(.system(size: 11, weight: .medium))
                            .frame(width: 24, height: 24)
                            .background(Color.primary.opacity(0.06), in: Circle())
                    }
                    .buttonStyle(PressFeedbackButtonStyle())
                    .help("编辑规则")

                    Button(role: .destructive) {
                        appState.deleteRule(rule.id)
                    } label: {
                        Image(systemName: "trash")
                            .font(.system(size: 11))
                            .foregroundStyle(.red)
                            .frame(width: 24, height: 24)
                            .background(Color.red.opacity(0.09), in: Circle())
                    }
                    .buttonStyle(PressFeedbackButtonStyle())
                    .help("删除规则")
                }
                .transition(.opacity)
            }

            SculptedKeycapsRowView(combo: rule.shortcut, isDimmed: !rule.isEnabled)

            Toggle(
                "",
                isOn: Binding(
                    get: { rule.isEnabled },
                    set: { _ in appState.toggleRule(rule) }
                )
            )
            .toggleStyle(.switch)
            .controlSize(.small)
            .labelsHidden()
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
        .contentShape(Rectangle())
        .background(isHovered ? Color.primary.opacity(0.03) : Color.clear)
        .animation(.easeOut(duration: 0.14), value: isHovered)
        .onHover { hovering in
            hoveredRuleID = hovering ? rule.id : (hoveredRuleID == rule.id ? nil : hoveredRuleID)
        }
        .contextMenu {
            Button {
                appState.triggerRule(rule)
            } label: {
                Label("立即切换", systemImage: "play.fill")
            }
            Button {
                editingRule = rule
            } label: {
                Label("编辑规则", systemImage: "pencil")
            }
            Button {
                appState.toggleRule(rule)
            } label: {
                Label(rule.isEnabled ? "停用规则" : "启用规则", systemImage: rule.isEnabled ? "pause.circle" : "checkmark.circle")
            }
            Divider()
            Button(role: .destructive) {
                appState.deleteRule(rule.id)
            } label: {
                Label("删除规则", systemImage: "trash")
            }
        }
    }

    @ViewBuilder
    private func floatingToast(message: String) -> some View {
        HStack(spacing: 7) {
            Image(systemName: "bolt.horizontal.circle.fill")
                .font(.caption.weight(.semibold))
                .foregroundStyle(Color.accentColor)
            Text(message)
                .font(.caption.weight(.medium))
                .foregroundStyle(.primary)
                .lineLimit(1)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 8)
        .background {
            if reduceTransparency {
                Capsule()
                    .fill(Color(nsColor: .controlBackgroundColor))
            } else {
                Capsule()
                    .fill(.ultraThinMaterial)
            }
        }
        .overlay(
            Capsule()
                .strokeBorder(Color.primary.opacity(0.10), lineWidth: 0.5)
        )
        .shadow(color: Color.black.opacity(0.14), radius: 10, y: 4)
    }
}
