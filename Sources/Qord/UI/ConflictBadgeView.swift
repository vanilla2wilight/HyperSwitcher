import SwiftUI

struct ConflictBadgePill: View {
    let conflicts: [ShortcutConflict]

    private var topSeverity: ConflictSeverity? {
        conflicts.map(\.severity).max()
    }

    var body: some View {
        if let topSeverity {
            let style = badgeStyle(for: topSeverity)
            HStack(spacing: 4) {
                Image(systemName: style.icon)
                    .font(.system(size: 9.5, weight: .semibold))
                Text(conflicts.count > 1 ? "\(style.text) · \(conflicts.count)" : style.text)
                    .font(.caption2.weight(.medium))
            }
            .foregroundStyle(style.color)
            .padding(.horizontal, 7)
            .padding(.vertical, 2.5)
            .background(style.color.opacity(0.11), in: Capsule())
            .overlay(
                Capsule()
                    .strokeBorder(style.color.opacity(0.24), lineWidth: 0.5)
            )
            .help(conflicts.map { "[\($0.source.label)] \($0.title)：\($0.detail)" }.joined(separator: "\n"))
        }
    }

    private func badgeStyle(for severity: ConflictSeverity) -> (icon: String, text: String, color: Color) {
        switch severity {
        case .error:
            return ("xmark.octagon.fill", "规则重复", .red)
        case .warning:
            return ("exclamationmark.triangle.fill", "系统冲突", .orange)
        case .info:
            return ("info.circle.fill", "应用提示", .blue)
        }
    }
}

struct ConflictListView: View {
    let conflicts: [ShortcutConflict]
    let hasValidCombo: Bool

    private var visibleConflicts: [ShortcutConflict] {
        Array(conflicts.prefix(2))
    }

    private var hiddenCount: Int {
        max(0, conflicts.count - visibleConflicts.count)
    }

    var body: some View {
        if !hasValidCombo {
            HStack(spacing: 7) {
                Image(systemName: "shield.lefthalf.filled")
                    .font(.caption)
                    .foregroundStyle(.tertiary)
                Text("录制快捷键后将自动执行四层冲突检测。")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Spacer()
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 8)
            .background(
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .fill(Color.primary.opacity(0.03))
            )
        } else if conflicts.isEmpty {
            HStack(spacing: 7) {
                Image(systemName: "checkmark.circle.fill")
                    .font(.caption)
                    .foregroundStyle(.green)
                Text("未检测到快捷键冲突，可安全保存。")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Spacer()
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 8)
            .background(
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .fill(Color.green.opacity(0.08))
            )
            .overlay(
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .strokeBorder(Color.green.opacity(0.20), lineWidth: 0.75)
            )
        } else {
            VStack(alignment: .leading, spacing: 6) {
                ForEach(visibleConflicts) { conflict in
                    conflictRow(conflict)
                }

                if hiddenCount > 0 {
                    Text("另有 \(hiddenCount) 条较低优先级提示（如常见应用快捷键）。")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                        .padding(.horizontal, 4)
                }
            }
        }
    }

    private func conflictRow(_ conflict: ShortcutConflict) -> some View {
        let color = colorForSeverity(conflict.severity)
        let icon = iconForSeverity(conflict.severity)

        return HStack(alignment: .top, spacing: 8) {
            Image(systemName: icon)
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(color)
                .padding(.top, 1.5)

            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 6) {
                    Text(conflict.title)
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.primary)
                        .lineLimit(1)

                    Text(conflict.source.label)
                        .font(.caption2.weight(.medium))
                        .foregroundStyle(color)
                        .padding(.horizontal, 6)
                        .padding(.vertical, 1)
                        .background(color.opacity(0.12), in: Capsule())

                    if let appName = conflict.appName, !appName.isEmpty {
                        Text(appName)
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    }
                }

                Text(conflict.detail)
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                    .lineLimit(2)
            }

            Spacer(minLength: 0)
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 7)
        .background(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .fill(color.opacity(0.07))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .strokeBorder(color.opacity(0.22), lineWidth: 0.75)
        )
    }

    private func colorForSeverity(_ severity: ConflictSeverity) -> Color {
        switch severity {
        case .error: return .red
        case .warning: return .orange
        case .info: return .blue
        }
    }

    private func iconForSeverity(_ severity: ConflictSeverity) -> String {
        switch severity {
        case .error: return "xmark.octagon.fill"
        case .warning: return "exclamationmark.triangle.fill"
        case .info: return "info.circle.fill"
        }
    }
}
