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
#if os(macOS)
import AppKit
#endif

#if os(iOS)
struct PlayerSurfaceView: UIViewRepresentable {
    let controller: PlayerController
    var pipManager: PictureInPictureManager? = nil

    func makeUIView(context: Context) -> UIView {
        if let pipManager {
            let container = PlayerSurfaceHostContainer()
            container.backgroundColor = .black
            container.onDismantle = { [weak pipManager, weak container] in
                guard let pipManager, let container else { return }
                pipManager.detachFromInlineContainer(container)
            }
            pipManager.attachToInlineContainer(container)
            return container
        }
        let view = PlayerLayerUIView()
        view.playerLayer.player = controller.player
        view.playerLayer.videoGravity = .resizeAspect
        view.backgroundColor = .black
        controller.attachPiP(to: view.playerLayer)
        return view
    }

    func updateUIView(_ uiView: UIView, context: Context) {
        if let pipManager {
            pipManager.attachToInlineContainer(uiView)
            return
        }
        if let layerView = uiView as? PlayerLayerUIView {
            if layerView.playerLayer.player !== controller.player {
                layerView.playerLayer.player = controller.player
            }
            controller.attachPiP(to: layerView.playerLayer)
        }
    }

    static func dismantleUIView(_ uiView: UIView, coordinator: ()) {
        // 交由生命周期回调或容器自身在移除窗口时迁回后台宿主
        if let container = uiView as? PlayerSurfaceHostContainer {
            container.onDismantle?()
        }
    }
}

final class PlayerSurfaceHostContainer: UIView {
    var onDismantle: (() -> Void)?

    override func layoutSubviews() {
        super.layoutSubviews()
        for sub in subviews {
            sub.frame = bounds
        }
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
#elseif os(macOS)
struct PlayerSurfaceView: NSViewRepresentable {
    let controller: PlayerController

    func makeNSView(context: Context) -> PlayerLayerNSView {
        let view = PlayerLayerNSView()
        view.playerLayer.player = controller.player
        view.playerLayer.videoGravity = .resizeAspect
        controller.attachPiP(to: view.playerLayer)
        return view
    }

    func updateNSView(_ nsView: PlayerLayerNSView, context: Context) {
        if nsView.playerLayer.player !== controller.player {
            nsView.playerLayer.player = controller.player
        }
        controller.attachPiP(to: nsView.playerLayer)
    }
}

final class PlayerLayerNSView: NSView {
    let playerLayer = AVPlayerLayer()

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        wantsLayer = true
        layer?.backgroundColor = NSColor.black.cgColor
        playerLayer.videoGravity = .resizeAspect
        layer?.addSublayer(playerLayer)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func layout() {
        super.layout()
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        playerLayer.frame = bounds
        CATransaction.commit()
    }
}

/// macOS AirPlay 路由选择器（AVKit.AVRoutePickerView）。
struct AirPlayButton: NSViewRepresentable {
    func makeNSView(context: Context) -> AVRoutePickerView {
        let picker = AVRoutePickerView()
        picker.isRoutePickerButtonBordered = false
        picker.setRoutePickerButtonColor(.white, for: .normal)
        picker.setRoutePickerButtonColor(.systemBlue, for: .active)
        return picker
    }

    func updateNSView(_ nsView: AVRoutePickerView, context: Context) {}
}
#endif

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
