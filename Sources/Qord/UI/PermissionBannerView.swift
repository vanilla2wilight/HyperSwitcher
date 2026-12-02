import SwiftUI

struct PermissionBannerView: View {
    @EnvironmentObject private var appState: AppState

    var body: some View {
        if !appState.isAccessibilityTrusted || !appState.isTapActive {
            VStack(alignment: .leading, spacing: 10) {
                HStack(alignment: .top, spacing: 12) {
                    Image(systemName: "exclamationmark.triangle.fill")
                        .font(.system(size: 18))
                        .foregroundStyle(.orange)
                        .padding(.top, 1)

                    VStack(alignment: .leading, spacing: 3) {
                        Text(
                            appState.isAccessibilityTrusted
                                ? "全局事件监听未启动"
                                : "需要开启「\(AppState.systemPermissionDisplayName)」权限"
                        )
                        .font(.subheadline.weight(.semibold))

                        Text(
                            "自编译 macOS 应用拦截全局按键需在「系统设置 → 隐私与安全 → \(AppState.systemPermissionDisplayName)」授权（若遇到 System & App Protection Override 提示请一并允许）。纯本地运行，无网络、无内核驱动、无需 root。"
                        )
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                    }

                    Spacer(minLength: 0)
                }

                HStack(spacing: 8) {
                    if !appState.isAccessibilityTrusted {
                        Button {
                            appState.openAccessibilitySettings()
                        } label: {
                            Label("前往系统设置授权", systemImage: "gearshape.fill")
                        }
                        .buttonStyle(PrimaryPillButtonStyle(tintColor: .orange))
                    }

                    Button {
                        appState.refreshPermissions(promptIfNeeded: true)
                    } label: {
                        Label("重新检测", systemImage: "arrow.clockwise")
                            .font(.caption.weight(.medium))
                            .padding(.horizontal, 10)
                            .padding(.vertical, 5)
                            .background(Color.primary.opacity(0.07), in: RoundedRectangle(cornerRadius: 7, style: .continuous))
                    }
                    .buttonStyle(PressFeedbackButtonStyle())

                    Spacer()
                }
            }
            .padding(14)
            .background(
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .fill(Color.orange.opacity(0.09))
            )
            .overlay(
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .strokeBorder(Color.orange.opacity(0.28), lineWidth: 0.75)
            )
        }
    }
}
