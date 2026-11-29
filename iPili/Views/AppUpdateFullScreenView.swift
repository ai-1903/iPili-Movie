//
//  AppUpdateFullScreenView.swift
//  iPili
//
//  应用更新全屏引导页（对齐 Sketch iPiliDesign/Homepage/update-1 与 update-2）：
//  - 小更新（update-1）：arrow.trianglehead.2.clockwise.rotate.90 +「iPili Movie App 现已更新」
//  - 主版本号大更新（update-2）：exclamationmark.arrow.trianglehead.2.clockwise.rotate.90 +「iPili Movie App 需要更新」
//  - 底部双液态玻璃胶囊按钮（「更新」Primary +「稍后」）与「</> iCerya OpenSource」底部署名。
//

import SwiftUI

struct AppUpdateFullScreenView: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.openURL) private var openURL

    let release: AppRelease
    var currentVersion: String = AppUpdateService.currentBundleVersion

    private var isMajorUpdate: Bool {
        release.isMajorUpdate(from: currentVersion)
    }

    private var iconName: String {
        isMajorUpdate
            ? "exclamationmark.arrow.trianglehead.2.clockwise.rotate.90"
            : "arrow.trianglehead.2.clockwise.rotate.90"
    }

    private var iconColor: Color {
        isMajorUpdate ? .indigo : .accentColor
    }

    private var headline: String {
        isMajorUpdate ? "iPili Movie App 需要更新" : "iPili Movie App 现已更新"
    }

    var body: some View {
        VStack(spacing: 0) {
            Spacer(minLength: 40)

            VStack(spacing: 14) {
                Image(systemName: iconName)
                    .font(.system(size: 54, weight: .medium))
                    .foregroundStyle(iconColor)
                    .padding(.bottom, 6)

                Text(headline)
                    .font(.title2.weight(.bold))
                    .foregroundStyle(.primary)
                    .multilineTextAlignment(.center)

                Text("请从 GitHub 下载全新版本。")
                    .font(.body)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
            }
            .padding(.horizontal, 28)

            Spacer(minLength: 40)

            GlassEffectContainer(spacing: 14) {
                VStack(spacing: 14) {
                    Button {
                        openURL(release.preferredDownloadURL)
                        dismiss()
                    } label: {
                        Text("更新")
                            .font(.body.weight(.semibold))
                            .foregroundStyle(.white)
                            .frame(width: 184, height: 50)
                    }
                    .buttonStyle(.plain)
                    .glassEffect(.regular.tint(.accentColor).interactive(), in: .capsule)
                    .accessibilityIdentifier("update.now")

                    Button {
                        dismiss()
                    } label: {
                        Text("稍后")
                            .font(.body.weight(.medium))
                            .foregroundStyle(.primary)
                            .frame(width: 184, height: 46)
                    }
                    .buttonStyle(.plain)
                    .glassEffect(.regular.interactive(), in: .capsule)
                    .accessibilityIdentifier("update.later")
                }
            }
            .padding(.bottom, 34)

            HStack(spacing: 5) {
                Image(systemName: "chevron.left.forwardslash.chevron.right")
                    .font(.caption.weight(.medium))
                Text("iCerya OpenSource")
                    .font(.caption.weight(.medium))
            }
            .foregroundStyle(.tertiary)
            .padding(.bottom, 16)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color.platformContentBackground.ignoresSafeArea())
    }
}
