//
//  PlayerSponsorOverlayViews.swift
//  iPili
//
//  内容跳过视觉浮层组件（iOS / iPadOS / macOS 共享）：
//  - 右下角 48pt 白色圆角胶囊「跳过」按钮（渐变出现/消失，前 1.5s 预告，最早第 2s 出现，至片段终点消失）
//  - 左上角「本视频包含赞助内容 / 本视频为独家抢先体验」三段式动画水印（支持 HDR + 大模糊 12% 黑阴影，动画结束后停留 4 秒）
//

import SwiftUI

/// 视频区域右下角白色圆角跳过按钮（48pt 高度规格，两侧留白，渐变进出）。
struct SponsorSkipButtonView: View {
    let segment: SponsorSegment?
    let videoDuration: Double
    let onSkip: (SponsorSegment) -> Void

    var body: some View {
        Group {
            if let segment {
                Button {
                    onSkip(segment)
                } label: {
                    Text(segment.skipButtonTitle(videoDuration: videoDuration))
                        .font(.system(size: 16, weight: .semibold))
                        .foregroundStyle(.black)
                        .padding(.horizontal, 28)
                        .frame(minWidth: 136, minHeight: 48, maxHeight: 48)
                        .background(.white, in: .capsule)
                        .shadow(color: .black.opacity(0.26), radius: 14, x: 0, y: 4)
                }
                .buttonStyle(.plain)
                .transition(.opacity)
                .accessibilityIdentifier("player.sponsorSkip")
            }
        }
        .animation(.easeInOut(duration: 0.35), value: segment?.id)
    }
}

/// 视频区域左上角内容提示水印：
/// [bolt.fill] | 本视频包含赞助内容 / 本视频为独家抢先体验
/// 三段式动画：图标渐显 → 竖分割线从行中线向上下非线性展开 → 文案渐显 → 停留 4 秒 → 整体渐隐。
struct SponsorWatermarkOverlayView: View {
    let kind: SponsorWatermarkKind?
    let isPlaying: Bool
    /// 当前播放源标识（如 "BVxxx#cid"），用于确保同一视频开始播放时触发一次。
    let sessionKey: String

    @State private var shownSessionKey: String?
    @State private var isVisible = false
    @State private var iconOpacity: Double = 0
    @State private var dividerScaleY: CGFloat = 0
    @State private var textOpacity: Double = 0
    @State private var containerOpacity: Double = 1
    @State private var animationTask: Task<Void, Never>?

    var body: some View {
        Group {
            if isVisible, let kind {
                HStack(spacing: 14) {
                    Image(systemName: "bolt.fill")
                        .font(.system(size: 20, weight: .semibold))
                        .foregroundStyle(.white)
                        .opacity(iconOpacity)

                    Rectangle()
                        .fill(.white)
                        .frame(width: 1.5, height: 24)
                        .scaleEffect(y: dividerScaleY, anchor: .center)

                    Text(kind.message)
                        .font(.subheadline.weight(.medium))
                        .foregroundStyle(.white)
                        .lineLimit(2)
                        .opacity(textOpacity)
                }
                .opacity(containerOpacity)
                .allowedDynamicRange(.high)
                .shadow(color: .black.opacity(0.12), radius: 28, x: 0, y: 0)
                .allowsHitTesting(false)
                .accessibilityIdentifier("player.sponsorWatermark")
            }
        }
        .onChange(of: sessionKey) { _, _ in
            resetState()
            triggerIfReady()
        }
        .onChange(of: kind) { _, _ in
            triggerIfReady()
        }
        .onChange(of: isPlaying) { _, _ in
            triggerIfReady()
        }
        .onAppear {
            triggerIfReady()
        }
        .onDisappear {
            animationTask?.cancel()
            animationTask = nil
        }
    }

    private func resetState() {
        animationTask?.cancel()
        animationTask = nil
        shownSessionKey = nil
        isVisible = false
        iconOpacity = 0
        dividerScaleY = 0
        textOpacity = 0
        containerOpacity = 1
    }

    private func triggerIfReady() {
        guard isPlaying, kind != nil, !sessionKey.isEmpty, shownSessionKey != sessionKey else { return }
        shownSessionKey = sessionKey
        animationTask?.cancel()

        iconOpacity = 0
        dividerScaleY = 0
        textOpacity = 0
        containerOpacity = 1
        isVisible = true

        animationTask = Task { @MainActor in
            // 1. 渐变显示闪电符号
            withAnimation(.easeOut(duration: 0.32)) {
                iconOpacity = 1
            }
            try? await Task.sleep(for: .milliseconds(260))
            guard !Task.isCancelled else { return }

            // 2. 竖分割线从行中线向上下非线性展开
            withAnimation(.timingCurve(0.22, 1.0, 0.36, 1.0, duration: 0.38)) {
                dividerScaleY = 1
            }
            try? await Task.sleep(for: .milliseconds(260))
            guard !Task.isCancelled else { return }

            // 3. 右侧文案渐显
            withAnimation(.easeOut(duration: 0.34)) {
                textOpacity = 1
            }
            try? await Task.sleep(for: .milliseconds(340))
            guard !Task.isCancelled else { return }

            // 4. 动画结束后持续 4 秒
            try? await Task.sleep(for: .seconds(4.0))
            guard !Task.isCancelled else { return }

            // 5. 整体渐变消失
            withAnimation(.easeInOut(duration: 0.5)) {
                containerOpacity = 0
            }
            try? await Task.sleep(for: .milliseconds(520))
            guard !Task.isCancelled else { return }
            isVisible = false
        }
    }
}
