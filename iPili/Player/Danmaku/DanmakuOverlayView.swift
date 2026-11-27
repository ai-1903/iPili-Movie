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

    @State private var anchorMediaTime: Double = 0
    @State private var anchorWallTime: Date = .now
    @State private var canvasSize: CGSize = .zero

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
                let trackHeight = DanmakuController.trackHeight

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

                    let color = Self.swiftUIColor(fromRGB: sprite.colorRGB)
                    let font = Font.system(size: sprite.fontSize, weight: .semibold)

                    let shadowText = Text(sprite.content).font(font).foregroundStyle(Color.black.opacity(0.72))
                    let mainText = Text(sprite.content).font(font).foregroundStyle(color.opacity(0.92))

                    context.draw(shadowText, at: CGPoint(x: x + 1, y: y + 1), anchor: .center)
                    context.draw(mainText, at: CGPoint(x: x, y: y), anchor: .center)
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

    private static func swiftUIColor(fromRGB rgb: UInt32) -> Color {
        let r = Double((rgb >> 16) & 0xFF) / 255.0
        let g = Double((rgb >> 8) & 0xFF) / 255.0
        let b = Double(rgb & 0xFF) / 255.0
        return Color(red: r, green: g, blue: b)
    }
}
