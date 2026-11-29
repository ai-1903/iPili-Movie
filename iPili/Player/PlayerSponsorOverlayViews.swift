//
//  PlayerSponsorOverlayViews.swift
//  iPili
//
//  内容跳过视觉浮层组件（iOS / iPadOS / macOS 共享）：
//  - 右下角 48pt 白色圆角胶囊「跳过」按钮（宽留白、平滑渐变出现/消失，控制栏激活时淡出隐藏、控制栏消失时重新显示）
//  - 左上角「本视频包含赞助内容 / 本视频为独家抢先体验」三段式动画水印（锚定视频画面左上角、iPad 2x 等比放大、HDR + 24% 阴影、动画结束后停留 6 秒）
//

import SwiftUI

/// 计算 `AVLayerVideoGravity.resizeAspect` 下视频画面在容器内的实际渲染矩形。
func aspectFitVideoRect(in containerSize: CGSize, naturalSize: CGSize) -> CGRect {
    guard containerSize.width > 0, containerSize.height > 0 else { return .zero }
    let aspectW = naturalSize.width > 0 ? naturalSize.width : 16
    let aspectH = naturalSize.height > 0 ? naturalSize.height : 9
    let videoAspect = aspectW / aspectH
    let containerAspect = containerSize.width / containerSize.height

    let fittedWidth: CGFloat
    let fittedHeight: CGFloat
    if videoAspect > containerAspect {
        fittedWidth = containerSize.width
        fittedHeight = containerSize.width / videoAspect
    } else {
        fittedHeight = containerSize.height
        fittedWidth = containerSize.height * videoAspect
    }
    let originX = (containerSize.width - fittedWidth) * 0.5
    let originY = (containerSize.height - fittedHeight) * 0.5
    return CGRect(x: originX, y: originY, width: fittedWidth, height: fittedHeight)
}

/// 视频区域右下角白色圆角跳过按钮（48pt 高度规格，宽两侧留白，平滑渐变出现/消失，控制栏激活时自动淡出隐藏）。
struct SponsorSkipButtonView: View {
    let segment: SponsorSegment?
    let isHiddenByControls: Bool
    let videoDuration: Double
    var isPad: Bool = false
    let onSkip: (SponsorSegment) -> Void

    @State private var renderedSegment: SponsorSegment?

    private var isShown: Bool {
        segment != nil && !isHiddenByControls
    }

    var body: some View {
        Group {
            if let displaySegment = segment ?? renderedSegment {
                Button {
                    onSkip(displaySegment)
                } label: {
                    Text(displaySegment.skipButtonTitle(videoDuration: videoDuration))
                        .font(.system(size: 16, weight: .semibold))
                        .foregroundStyle(.black)
                        .padding(.horizontal, 44)
                        .frame(minWidth: isPad ? 212 : 188, minHeight: 48, maxHeight: 48)
                        .background(.white, in: .capsule)
                        .shadow(color: .black.opacity(0.26), radius: 14, x: 0, y: 4)
                }
                .buttonStyle(.plain)
                .opacity(isShown ? 1 : 0)
                .allowsHitTesting(isShown)
                .accessibilityHidden(!isShown)
                .accessibilityIdentifier("player.sponsorSkip")
                .animation(.easeInOut(duration: 0.32), value: isShown)
            }
        }
        .onChange(of: segment, initial: true) { _, newValue in
            if let newValue {
                renderedSegment = newValue
            }
        }
    }
}

/// 视频区域左上角内容提示水印：
/// [bolt.fill] | 本视频包含赞助内容 / 本视频为独家抢先体验
/// 三段式动画：图标渐显 → 竖分割线从行中线向上下非线性展开 → 文案渐显 → 停留 6 秒 → 整体渐隐。
struct SponsorWatermarkOverlayView: View {
    let kind: SponsorWatermarkKind?
    let isPlaying: Bool
    /// 当前播放源标识（如 "BVxxx#cid"），用于确保同一视频开始播放时触发一次。
    let sessionKey: String
    /// 缩放倍率（iPad 端等比放大 1 倍，即 2.0；iPhone / macOS 为 1.0）。
    var scale: CGFloat = 1.0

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
                HStack(spacing: 14 * scale) {
                    Image(systemName: "bolt.fill")
                        .font(.system(size: 20 * scale, weight: .semibold))
                        .foregroundStyle(.white)
                        .opacity(iconOpacity)

                    Rectangle()
                        .fill(.white)
                        .frame(width: 1.5 * scale, height: 24 * scale)
                        .scaleEffect(y: dividerScaleY, anchor: .center)

                    Text(kind.message)
                        .font(.system(size: 15 * scale, weight: .medium))
                        .foregroundStyle(.white)
                        .lineLimit(2)
                        .opacity(textOpacity)
                }
                .opacity(containerOpacity)
                .compositingGroup()
                .allowedDynamicRange(.high)
                .shadow(color: .black.opacity(0.24), radius: 24 * scale, x: 0, y: 2 * scale)
                .shadow(color: .black.opacity(0.24), radius: 8 * scale, x: 0, y: 1 * scale)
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

            // 4. 动画结束后持续 6 秒
            try? await Task.sleep(for: .seconds(6.0))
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
