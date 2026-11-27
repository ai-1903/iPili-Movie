//
//  PlayerSurfaceView.swift
//  iPili
//
//  底层渲染与系统桥接：
//  1. PlayerSurfaceView: 基于 AVPlayerLayer 渲染画面（AVKit.VideoPlayer 无法隐藏内置控件以承载自定义弹幕/面板交互）。
//  2. AirPlayButton: 桥接 AVKit 的 AVRoutePickerView 系统隔空播放选择器。
//  3. MarqueeText: 标题超长时水平渐隐滚动（SwiftUI iOS SDK 无内置跑马灯修饰器）。
//

import AVFoundation
import AVKit
import SwiftUI

struct PlayerSurfaceView: UIViewRepresentable {
    let controller: PlayerController

    func makeUIView(context: Context) -> PlayerLayerUIView {
        let view = PlayerLayerUIView()
        view.playerLayer.player = controller.player
        view.playerLayer.videoGravity = .resizeAspect
        view.backgroundColor = .black
        controller.attachPiP(to: view.playerLayer)
        return view
    }

    func updateUIView(_ uiView: PlayerLayerUIView, context: Context) {
        if uiView.playerLayer.player !== controller.player {
            uiView.playerLayer.player = controller.player
        }
        controller.attachPiP(to: uiView.playerLayer)
    }
}

final class PlayerLayerUIView: UIView {
    override static var layerClass: AnyClass { AVPlayerLayer.self }
    var playerLayer: AVPlayerLayer { layer as! AVPlayerLayer }
}

/// 系统 AirPlay 路由选择器（AVKit.AVRoutePickerView）。
struct AirPlayButton: UIViewRepresentable {
    func makeUIView(context: Context) -> AVRoutePickerView {
        let picker = AVRoutePickerView()
        picker.tintColor = .white
        picker.activeTintColor = .systemBlue
        picker.prioritizesVideoDevices = true
        return picker
    }

    func updateUIView(_ uiView: AVRoutePickerView, context: Context) {}
}

/// 标题超长时渐隐滚动显示；未超长时原样静态显示。
/// 能力缺口：SwiftUI iOS SDK 无内置超长文本自动滚动修饰器。
struct MarqueeText: View {
    let text: String
    var font: Font = .headline.weight(.bold)

    @State private var containerWidth: CGFloat = 0
    @State private var textWidth: CGFloat = 0
    @State private var offset: CGFloat = 0

    private let gap: CGFloat = 40
    private var shouldScroll: Bool { textWidth > containerWidth + 2 && containerWidth > 0 }

    var body: some View {
        // 用 Color.clear 约束布局宽度，避免隐藏测量文本撑破父容器宽度。
        Color.clear
            .frame(maxWidth: .infinity)
            .frame(height: 26)
            .background(alignment: .leading) {
                Text(text)
                    .font(font)
                    .lineLimit(1)
                    .fixedSize(horizontal: true, vertical: false)
                    .hidden()
                    .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { textWidth = $0 }
            }
            .overlay(alignment: .leading) {
                if shouldScroll {
                    HStack(spacing: gap) {
                        Text(text).font(font).lineLimit(1).fixedSize(horizontal: true, vertical: false)
                        Text(text).font(font).lineLimit(1).fixedSize(horizontal: true, vertical: false)
                    }
                    .offset(x: offset)
                } else {
                    Text(text)
                        .font(font)
                        .lineLimit(1)
                }
            }
            .clipped()
            .mask {
                if shouldScroll {
                    LinearGradient(
                        stops: [
                            .init(color: .clear, location: 0),
                            .init(color: .black, location: 0.04),
                            .init(color: .black, location: 0.92),
                            .init(color: .clear, location: 1),
                        ],
                        startPoint: .leading,
                        endPoint: .trailing
                    )
                } else {
                    Color.black
                }
            }
            .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { containerWidth = $0 }
            .task(id: "\(text)-\(Int(textWidth))-\(Int(containerWidth))") {
                offset = 0
                guard shouldScroll else { return }
                try? await Task.sleep(for: .seconds(1.2))
                let distance = textWidth + gap
                let duration = Double(distance) / 36.0
                withAnimation(.linear(duration: duration).repeatForever(autoreverses: false)) {
                    offset = -distance
                }
            }
            .accessibilityLabel(text)
    }
}
