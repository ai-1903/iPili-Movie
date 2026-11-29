//
//  DanmakuOverlayView.swift
//  iPili
//
//  基于 TimelineView + Canvas 的高性能原生弹幕渲染层：
//  - 等待视频真正载入就绪并起播后再同步播放弹幕，避免缓冲期弹幕闪烁
//  - 关闭弹幕后再开启时立即按当前时间点回溯重建在屏弹幕及精确位置。
//

import SwiftUI

struct DanmakuOverlayView: View {
    let playerController: PlayerController
    let danmakuController: DanmakuController
    let topInset: CGFloat

    @Environment(\.displayScale) private var displayScale
    @Environment(\.layoutDirection) private var layoutDirection
    @State private var anchorMediaTime: Double = 0
    @State private var anchorWallTime: Date = .now
    @State private var canvasSize: CGSize = .zero
    @State private var spriteImages = SpriteImageCache()

    private var canRender: Bool {
        playerController.isDanmakuEnabled
            && playerController.isReadyToPlay
            && !playerController.isUnavailable
    }

    private var shouldAnimate: Bool {
        canRender && playerController.isActuallyPlaying
    }

    var body: some View {
        TimelineView(.animation(paused: !shouldAnimate)) { timeline in
            let mediaTime = interpolatedMediaTime(at: timeline.date)

            Canvas { context, size in
                guard canRender else { return }
                let trackHeight = danmakuController.effectiveTrackHeight
                let opacity = max(0.1, min(1.0, danmakuController.preferences.danmakuOpacity))
                let showVIPColorful = danmakuController.preferences.danmakuShowVIPColorful
                spriteImages.beginFrame(at: mediaTime)

                for sprite in danmakuController.activeSprites {
                    let elapsed = mediaTime - sprite.spawnMediaTime
                    guard elapsed >= 0, elapsed <= sprite.duration else { continue }
                    let progress = CGFloat(elapsed / sprite.duration)

                    let x: CGFloat
                    let y: CGFloat
                    switch sprite.mode {
                    case .scroll:
                        x = size.width - (size.width + sprite.textWidth) * progress + sprite.textWidth / 2
                        y = topInset + CGFloat(sprite.track) * trackHeight + trackHeight / 2
                    case .reverse:
                        x = -sprite.textWidth / 2 + (size.width + sprite.textWidth) * progress
                        y = topInset + CGFloat(sprite.track) * trackHeight + trackHeight / 2
                    case .top:
                        x = size.width / 2
                        y = topInset + CGFloat(sprite.track) * trackHeight + trackHeight / 2
                    case .bottom:
                        x = size.width / 2
                        y = size.height - 24 - CGFloat(sprite.track) * trackHeight - trackHeight / 2
                    }

                    let style = SpriteStyle(
                        fontSize: sprite.fontSize,
                        colorRGB: sprite.colorRGB,
                        colorful: sprite.isVIPColorful && showVIPColorful,
                        opacity: opacity,
                        scale: displayScale,
                        layoutDirection: layoutDirection
                    )
                    let center = CGPoint(x: x, y: y)
                    if let image = spriteImages.image(for: sprite, style: style) {
                        context.draw(image, at: center, anchor: .center)
                    } else {
                        context.draw(style.shadow(sprite.content), at: CGPoint(x: x + 1, y: y + 1), anchor: .center)
                        context.draw(style.foreground(sprite.content), at: center, anchor: .center)
                    }
                }
            }
            .onChange(of: timeline.date) { _, newDate in
                guard shouldAnimate else { return }
                let t = interpolatedMediaTime(at: newDate)
                danmakuController.update(
                    mediaTime: t,
                    isEnabled: playerController.isDanmakuEnabled,
                    canvasSize: canvasSize
                )
            }
        }
        .onGeometryChange(for: CGSize.self) { $0.size } action: { newSize in
            canvasSize = newSize
            if playerController.isReadyToPlay && playerController.isDanmakuEnabled {
                danmakuController.rebuildScreen(at: playerController.currentTime, canvasSize: newSize)
            }
        }
        .onChange(of: danmakuController.preferences.danmakuAvoidOverlap) { _, _ in
            if playerController.isReadyToPlay && playerController.isDanmakuEnabled {
                danmakuController.rebuildScreen(at: playerController.currentTime, canvasSize: canvasSize)
            }
        }
        .onChange(of: playerController.currentTime) { _, newTime in
            anchorMediaTime = newTime
            anchorWallTime = .now
            guard shouldAnimate else { return }
            danmakuController.update(
                mediaTime: newTime,
                isEnabled: playerController.isDanmakuEnabled,
                canvasSize: canvasSize
            )
        }
        .onChange(of: playerController.isReadyToPlay) { _, ready in
            anchorMediaTime = playerController.currentTime
            anchorWallTime = .now
            if !ready {
                spriteImages.removeAll()
                danmakuController.clearScreen(at: 0)
            } else if playerController.isDanmakuEnabled {
                danmakuController.rebuildScreen(at: playerController.currentTime, canvasSize: canvasSize)
            }
        }
        .onChange(of: playerController.isActuallyPlaying) { _, actuallyPlaying in
            anchorMediaTime = playerController.currentTime
            anchorWallTime = .now
            if actuallyPlaying && playerController.isDanmakuEnabled && danmakuController.activeSprites.isEmpty {
                danmakuController.rebuildScreen(at: playerController.currentTime, canvasSize: canvasSize)
            }
        }
        .onChange(of: playerController.playbackRate) { _, _ in
            anchorMediaTime = playerController.currentTime
            anchorWallTime = .now
        }
        .onChange(of: playerController.seekGeneration) { _, _ in
            anchorMediaTime = playerController.currentTime
            anchorWallTime = .now
            spriteImages.removeAll()
            if playerController.isReadyToPlay && playerController.isDanmakuEnabled {
                danmakuController.rebuildScreen(at: playerController.currentTime, canvasSize: canvasSize)
            } else {
                danmakuController.clearScreen(at: playerController.currentTime)
            }
        }
        .onChange(of: playerController.isDanmakuEnabled) { _, enabled in
            anchorMediaTime = playerController.currentTime
            anchorWallTime = .now
            if enabled {
                if playerController.isReadyToPlay {
                    danmakuController.rebuildScreen(at: playerController.currentTime, canvasSize: canvasSize)
                }
            } else {
                spriteImages.removeAll()
                danmakuController.clearScreen(at: playerController.currentTime)
            }
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    private func interpolatedMediaTime(at date: Date) -> Double {
        guard shouldAnimate else {
            return anchorMediaTime
        }
        let delta = max(0, date.timeIntervalSince(anchorWallTime))
        return anchorMediaTime + delta * Double(playerController.playbackRate)
    }

    private struct SpriteStyle: Equatable {
        let fontSize: CGFloat
        let colorRGB: UInt32
        let colorful: Bool
        let opacity: Double
        let scale: CGFloat
        let layoutDirection: LayoutDirection

        private func text(_ content: String) -> Text {
            Text(content).font(.system(size: fontSize, weight: .semibold))
        }

        func shadow(_ content: String) -> Text {
            text(content).foregroundStyle(Color.black.opacity(0.72 * opacity))
        }

        func foreground(_ content: String) -> Text {
            if colorful {
                return text(content).foregroundStyle(LinearGradient(
                    colors: [
                        Color(red: 1.0, green: 0.45, blue: 0.72).opacity(opacity),
                        Color(red: 1.0, green: 0.78, blue: 0.30).opacity(opacity),
                        Color(red: 0.56, green: 0.85, blue: 1.0).opacity(opacity),
                    ],
                    startPoint: .leading,
                    endPoint: .trailing
                ))
            }
            let r = Double((colorRGB >> 16) & 0xFF) / 255.0
            let g = Double((colorRGB >> 8) & 0xFF) / 255.0
            let b = Double(colorRGB & 0xFF) / 255.0
            return text(content).foregroundStyle(Color(red: r, green: g, blue: b).opacity(opacity))
        }
    }

    @MainActor
    private final class SpriteImageCache {
        private struct Entry {
            let content: String
            let style: SpriteStyle
            let image: Image?
            let cost: Int
            let spawnTime: Double
            let expiresAt: Double
        }

        private let byteBudget = 24 * 1_024 * 1_024
        private var entries: [Int64: Entry] = [:]
        private var bytesUsed = 0
        private var lastPruneTime = -Double.infinity
        private var rasterDeadline = DispatchTime.now()

        func beginFrame(at mediaTime: Double) {
            // Dense bursts can use direct text drawing while the image cache warms up.
            rasterDeadline = .now() + .milliseconds(2)
            guard mediaTime < lastPruneTime || mediaTime - lastPruneTime >= 0.25 else { return }
            lastPruneTime = mediaTime
            for (id, entry) in entries where mediaTime > entry.expiresAt {
                entries.removeValue(forKey: id)
                bytesUsed -= entry.cost
            }
        }

        func removeAll() {
            entries.removeAll()
            bytesUsed = 0
            lastPruneTime = -.infinity
        }

        func image(for sprite: DanmakuController.ActiveSprite, style: SpriteStyle) -> Image? {
            let expiresAt = sprite.spawnMediaTime + sprite.duration
            if let entry = entries[sprite.id], entry.content == sprite.content, entry.style == style,
               entry.spawnTime == sprite.spawnMediaTime, entry.expiresAt == expiresAt {
                return entry.image
            }
            guard DispatchTime.now() < rasterDeadline else { return nil }
            bytesUsed -= entries.removeValue(forKey: sprite.id)?.cost ?? 0

            let image = makeImage(for: sprite, style: style)
            entries[sprite.id] = Entry(
                content: sprite.content,
                style: style,
                image: image?.bitmap,
                cost: image?.cost ?? 0,
                spawnTime: sprite.spawnMediaTime,
                expiresAt: expiresAt
            )
            bytesUsed += image?.cost ?? 0
            return image?.bitmap
        }

        private func makeImage(
            for sprite: DanmakuController.ActiveSprite,
            style: SpriteStyle
        ) -> (bitmap: Image, cost: Int)? {
            let available = byteBudget - bytesUsed
            guard available > 0 else { return nil }
            let renderer = ImageRenderer(content: ZStack {
                style.shadow(sprite.content).offset(x: 1, y: 1)
                style.foreground(sprite.content)
            }
            .fixedSize()
            .padding(2)
            .environment(\.layoutDirection, style.layoutDirection))
            renderer.scale = style.scale
            var result: (Image, Int)?
            renderer.render { size, render in
                let width = ceil(size.width * style.scale)
                let height = ceil(size.height * style.scale)
                guard width > 0, height > 0, width * height * 4 <= CGFloat(available),
                      let context = CGContext(
                        data: nil, width: Int(width), height: Int(height),
                        bitsPerComponent: 8, bytesPerRow: 0,
                        space: CGColorSpace(name: CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB(),
                        bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
                      ) else { return }
                let cost = context.bytesPerRow * context.height
                guard cost <= available else { return }
                context.scaleBy(x: style.scale, y: style.scale)
                render(context)
                guard let bitmap = context.makeImage() else { return }
                result = (Image(decorative: bitmap, scale: style.scale, orientation: .up), cost)
            }
            return result
        }
    }
}
