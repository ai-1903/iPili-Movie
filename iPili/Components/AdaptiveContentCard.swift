//
//  AdaptiveContentCard.swift
//  iPili
//
//  通用自适应内容卡片组件与网格容器：
//  - 支持视频、收藏夹、合集、订阅列表、离线下载 5 类内容形态；
//  - 整卡包裹在不透明圆角矩形内并显式声明 `.contentShape(.contextMenuPreview, ...)`，
//    确保长按菜单将整个卡片区域悬浮抬起时文字背景不透明、位置不偏移、不发生文字重叠；
//  - 网格列数参考 PiliPlus `GridMixin` 思想，按容器宽度自适应重排，配合稳定主键避免闪现。
//

import SwiftUI

/// 通用自适应内容卡片的数据描述，屏蔽具体业务模型差异。
struct AdaptiveCardDescriptor: Hashable {
    enum MediaKind: Hashable {
        case video
        case favoriteFolder
        case collection
        case subscription
        case download
    }

    struct Badge: Hashable {
        let text: String
        let systemImage: String?
        let tint: Color

        init(_ text: String, systemImage: String? = nil, tint: Color = .accentColor) {
            self.text = text
            self.systemImage = systemImage
            self.tint = tint
        }
    }

    let kind: MediaKind
    let title: String
    var subtitle: String? = nil
    var footnote: String? = nil
    var coverURL: URL? = nil
    var placeholderSymbol: String = "play.rectangle"
    var placeholderTint: Color = .secondary
    var durationSeconds: Int? = nil
    var countBadgeText: String? = nil
    var topLeadingBadge: Badge? = nil
    var topTrailingBadge: Badge? = nil
    /// 底部进度条（0...1），可用于观看进度或离线下载进度。
    var progress: Double? = nil
    var progressTint: Color = .accentColor
    var isPlayable: Bool = true
}

/// 通用自适应内容卡片视觉底板（供 `Button` 与 `NavigationLink` 共享，保证不透明圆角矩形背景与一致排版）。
struct AdaptiveCardSurface<TrailingAccessory: View>: View {
    let descriptor: AdaptiveCardDescriptor
    @ViewBuilder let trailingAccessory: () -> TrailingAccessory

    static var cornerRadius: CGFloat { 14 }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            mediaHeader
            textBody
        }
        // 必须为完全不透明背景，保证长按菜单抬起卡片后底色与文字稳定、不会透底重叠
        .background(Color.platformGroupedBackground, in: .rect(cornerRadius: Self.cornerRadius, style: .continuous))
        .clipShape(.rect(cornerRadius: Self.cornerRadius, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: Self.cornerRadius, style: .continuous)
                .strokeBorder(Color.platformSeparator.opacity(0.28), lineWidth: 0.5)
        }
    }

    private var mediaHeader: some View {
        Color(.tertiarySystemFill)
            .aspectRatio(16.0 / 9.0, contentMode: .fit)
            .overlay {
                BilibiliImage(source: descriptor.coverURL?.absoluteString) {
                    ZStack {
                        Color(.tertiarySystemFill)
                        Image(systemName: descriptor.placeholderSymbol)
                            .font(.title2.weight(.medium))
                            .foregroundStyle(descriptor.placeholderTint)
                    }
                }
            }
            .clipped()
            .opacity(descriptor.isPlayable ? 1.0 : 0.55)
            .overlay(alignment: .topLeading) {
                if let badge = descriptor.topLeadingBadge {
                    badgePill(badge)
                        .padding(8)
                }
            }
            .overlay(alignment: .topTrailing) {
                if let badge = descriptor.topTrailingBadge {
                    badgePill(badge)
                        .padding(8)
                }
            }
            .overlay(alignment: .bottomTrailing) {
                if let duration = descriptor.durationSeconds, duration > 0 {
                    Text(Format.duration(TimeInterval(duration)))
                        .font(.caption2.monospacedDigit().weight(.semibold))
                        .foregroundStyle(.white)
                        .padding(.horizontal, 7)
                        .padding(.vertical, 3)
                        .background(.black.opacity(0.68), in: .capsule)
                        .padding(8)
                } else if let countBadge = descriptor.countBadgeText, !countBadge.isEmpty {
                    Text(countBadge)
                        .font(.caption2.monospacedDigit().weight(.semibold))
                        .foregroundStyle(.white)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 3)
                        .background(.black.opacity(0.68), in: .capsule)
                        .padding(8)
                }
            }
            .overlay(alignment: .bottom) {
                if let progress = descriptor.progress {
                    GeometryReader { geo in
                        ZStack(alignment: .leading) {
                            Rectangle()
                                .fill(.black.opacity(0.35))
                            Rectangle()
                                .fill(descriptor.progressTint)
                                .frame(width: geo.size.width * min(max(progress, 0), 1))
                        }
                    }
                    .frame(height: 3)
                }
            }
            .accessibilityHidden(true)
    }

    private var textBody: some View {
        HStack(alignment: .bottom, spacing: 8) {
            VStack(alignment: .leading, spacing: 4) {
                Text(descriptor.title)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(descriptor.isPlayable ? .primary : .secondary)
                    .lineLimit(2, reservesSpace: true)
                    .multilineTextAlignment(.leading)

                if let subtitle = descriptor.subtitle, !subtitle.isEmpty {
                    Text(subtitle)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }

                if let footnote = descriptor.footnote, !footnote.isEmpty {
                    Text(footnote)
                        .font(.caption2.monospacedDigit())
                        .foregroundStyle(.tertiary)
                        .lineLimit(1)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            trailingAccessory()
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 10)
    }

    private func badgePill(_ badge: AdaptiveCardDescriptor.Badge) -> some View {
        HStack(spacing: 3) {
            if let systemImage = badge.systemImage {
                Image(systemName: systemImage)
                    .font(.system(size: 10, weight: .bold))
            }
            Text(badge.text)
                .font(.caption2.weight(.semibold))
        }
        .foregroundStyle(.white)
        .padding(.horizontal, 7)
        .padding(.vertical, 3)
        .background(badge.tint.opacity(0.92), in: .capsule)
    }
}

extension AdaptiveCardSurface where TrailingAccessory == EmptyView {
    init(descriptor: AdaptiveCardDescriptor) {
        self.descriptor = descriptor
        self.trailingAccessory = { EmptyView() }
    }
}

/// 通用自适应内容卡片：整卡使用不透明圆角矩形底板，长按菜单悬浮时不出现文字错位或重叠。
struct AdaptiveContentCard<TrailingAccessory: View, ContextMenuContent: View>: View {
    let descriptor: AdaptiveCardDescriptor
    let onTap: (() -> Void)?
    @ViewBuilder let trailingAccessory: () -> TrailingAccessory
    @ViewBuilder let contextMenuContent: () -> ContextMenuContent

    var body: some View {
        Group {
            if let onTap {
                Button(action: onTap) {
                    AdaptiveCardSurface(descriptor: descriptor, trailingAccessory: trailingAccessory)
                }
                .buttonStyle(.plain)
            } else {
                AdaptiveCardSurface(descriptor: descriptor, trailingAccessory: trailingAccessory)
            }
        }
        .adaptiveCardContextMenu(menuItems: contextMenuContent)
    }
}

extension View {
    /// 统一的不透明圆角矩形长按预览轮廓与上下文菜单修饰器。
    func adaptiveCardContextMenu<M: View>(@ViewBuilder menuItems: @escaping () -> M) -> some View {
        let radius = AdaptiveCardSurface<EmptyView>.cornerRadius
        return self
            .modifier(AdaptiveCardShapeModifier(radius: radius))
            .contextMenu {
                menuItems()
            }
    }
}

/// 长按抬起预览轮廓：iOS 额外声明 `.contextMenuPreview`，macOS 无该形状类型故只保留点击轮廓。
private struct AdaptiveCardShapeModifier: ViewModifier {
    let radius: CGFloat

    func body(content: Content) -> some View {
        #if os(macOS)
        content
            .contentShape(.rect(cornerRadius: radius, style: .continuous))
        #else
        content
            .contentShape(.rect(cornerRadius: radius, style: .continuous))
            .contentShape(.contextMenuPreview, RoundedRectangle(cornerRadius: radius, style: .continuous))
        #endif
    }
}

extension AdaptiveContentCard where TrailingAccessory == EmptyView {
    init(
        descriptor: AdaptiveCardDescriptor,
        onTap: (() -> Void)? = nil,
        @ViewBuilder contextMenu: @escaping () -> ContextMenuContent
    ) {
        self.descriptor = descriptor
        self.onTap = onTap
        self.trailingAccessory = { EmptyView() }
        self.contextMenuContent = contextMenu
    }
}

/// 自适应卡片网格容器：侧边栏展开/收起时自动平滑增减列数。
struct AdaptiveCardGrid<Content: View>: View {
    var minColumnWidth: CGFloat = 250
    var maxColumnWidth: CGFloat = 380
    var columnSpacing: CGFloat = 16
    var rowSpacing: CGFloat = 18
    @ViewBuilder let content: () -> Content

    var body: some View {
        LazyVGrid(
            columns: [
                GridItem(
                    .adaptive(minimum: minColumnWidth, maximum: maxColumnWidth),
                    spacing: columnSpacing,
                    alignment: .top
                )
            ],
            spacing: rowSpacing
        ) {
            content()
        }
    }
}
