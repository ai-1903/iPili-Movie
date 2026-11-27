//
//  EpisodeCarouselSection.swift
//  iPili
//
//  统一的 Apple TV 风格横向 Season + 选集卡片组件（用于分 P、UGC 合集及番剧选集），
//  以及全 App 统一的黄/蓝认证徽章（checkmark.seal.fill）。
//

import SwiftUI

/// 认证徽章：黄色闪电（个人认证）= yellow，蓝色闪电（机构/官号认证）= blue。
struct OfficialVerifyBadge: View {
    let kind: OfficialVerifyKind
    var font: Font = .caption

    var body: some View {
        switch kind {
        case .none:
            EmptyView()
        case .personalYellow:
            Image(systemName: "checkmark.seal.fill")
                .font(font)
                .foregroundStyle(.yellow)
                .accessibilityLabel("个人认证")
        case .organizationBlue:
            Image(systemName: "checkmark.seal.fill")
                .font(font)
                .foregroundStyle(.blue)
                .accessibilityLabel("机构认证")
        }
    }
}

struct CarouselSeasonGroup: Identifiable, Hashable {
    struct Item: Identifiable, Hashable {
        let id: String
        let indexLabel: String
        let title: String
        let coverURL: String?
        let durationSeconds: Int?
        let badge: String?
        let isCurrent: Bool
    }

    let id: String
    let title: String
    let items: [Item]
}

/// 统一横向 Season + 分集卡片轮播（对齐番剧详情页样式，支持多季 Menu 切换与自动定位当前集）。
struct EpisodeCarouselSection: View {
    let seasons: [CarouselSeasonGroup]
    let initialSeasonID: String?
    let onSelectItem: (String, CarouselSeasonGroup.Item) -> Void

    @State private var selectedSeasonID: String?
    @State private var scrolledItemID: String?
    @State private var isSuppressingSync = false

    private var activeSeason: CarouselSeasonGroup? {
        if let selectedSeasonID, let match = seasons.first(where: { $0.id == selectedSeasonID }) {
            return match
        }
        if let initialSeasonID, let match = seasons.first(where: { $0.id == initialSeasonID }) {
            return match
        }
        return seasons.first
    }

    private var flattenedItems: [(seasonID: String, item: CarouselSeasonGroup.Item)] {
        seasons.flatMap { group in
            group.items.map { (group.id, $0) }
        }
    }

    var body: some View {
        if !flattenedItems.isEmpty {
            VStack(alignment: .leading, spacing: 10) {
                ScrollViewReader { proxy in
                    HStack {
                        if seasons.count > 1 {
                            Menu {
                                ForEach(seasons) { group in
                                    Button {
                                        selectSeason(group, proxy: proxy)
                                    } label: {
                                        HStack {
                                            Text(group.title)
                                            if group.id == activeSeason?.id {
                                                Image(systemName: "checkmark")
                                            }
                                        }
                                    }
                                }
                            } label: {
                                HStack(spacing: 5) {
                                    Text(activeSeason?.title ?? "选集")
                                        .font(.headline.weight(.bold))
                                        .foregroundStyle(.white)
                                    Image(systemName: "chevron.up.chevron.down")
                                        .font(.caption.weight(.bold))
                                        .foregroundStyle(.white.opacity(0.75))
                                }
                            }
                        } else if let only = activeSeason {
                            Text(only.title)
                                .font(.headline.weight(.bold))
                                .foregroundStyle(.white)
                        }
                        Spacer()
                    }

                    ScrollView(.horizontal, showsIndicators: false) {
                        LazyHStack(spacing: 12) {
                            ForEach(flattenedItems, id: \.item.id) { entry in
                                episodeCard(entry.item, seasonID: entry.seasonID)
                                    .id(entry.item.id)
                            }
                        }
                        .scrollTargetLayout()
                    }
                    .scrollTargetBehavior(.viewAligned)
                    .scrollPosition(id: $scrolledItemID)
                    .onChange(of: scrolledItemID) { _, newID in
                        guard !isSuppressingSync,
                              let newID,
                              let match = flattenedItems.first(where: { $0.item.id == newID }),
                              match.seasonID != selectedSeasonID else { return }
                        selectedSeasonID = match.seasonID
                    }
                    .onAppear {
                        let current = flattenedItems.first(where: { $0.item.isCurrent })
                        let targetSeasonID = current?.seasonID ?? initialSeasonID ?? seasons.first?.id
                        selectedSeasonID = targetSeasonID
                        if let targetID = current?.item.id ?? activeSeason?.items.first?.id {
                            jumpTo(targetID, proxy: proxy, animated: false)
                        }
                    }
                }
            }
        }
    }

    private func selectSeason(_ group: CarouselSeasonGroup, proxy: ScrollViewProxy) {
        selectedSeasonID = group.id
        if let first = group.items.first {
            jumpTo(first.id, proxy: proxy, animated: true)
        }
    }

    private func jumpTo(_ itemID: String, proxy: ScrollViewProxy, animated: Bool) {
        isSuppressingSync = true
        Task { @MainActor in
            if animated {
                withAnimation(.snappy(duration: 0.28)) {
                    scrolledItemID = itemID
                    proxy.scrollTo(itemID, anchor: .leading)
                }
            } else {
                scrolledItemID = itemID
                proxy.scrollTo(itemID, anchor: .leading)
            }
            try? await Task.sleep(for: .milliseconds(260))
            isSuppressingSync = false
        }
    }

    private func episodeCard(_ item: CarouselSeasonGroup.Item, seasonID: String) -> some View {
        Button {
            onSelectItem(seasonID, item)
        } label: {
            ZStack(alignment: .bottomLeading) {
                BilibiliImage(source: item.coverURL) {
                    Rectangle().fill(Color.white.opacity(0.1))
                }
                .frame(width: 224, height: 156)
                .clipped()

                LinearGradient(
                    colors: [.clear, .black.opacity(0.45), .black.opacity(0.92)],
                    startPoint: .top,
                    endPoint: .bottom
                )

                if let badge = item.badge, !badge.isEmpty {
                    VStack {
                        HStack {
                            Spacer()
                            Text(badge)
                                .font(.caption2.weight(.bold))
                                .foregroundStyle(.white)
                                .padding(.horizontal, 7)
                                .padding(.vertical, 3)
                                .background(badge.contains("会员") ? Color.pink : Color.blue, in: .capsule)
                                .padding(8)
                        }
                        Spacer()
                    }
                }

                VStack(alignment: .leading, spacing: 3) {
                    HStack(spacing: 6) {
                        Text(item.indexLabel)
                            .font(.caption2.weight(.semibold))
                            .foregroundStyle(.white.opacity(0.75))
                        if item.isCurrent {
                            Text("正在播放")
                                .font(.caption2.weight(.bold))
                                .foregroundStyle(Color.accentColor)
                        }
                    }

                    Text(item.title)
                        .font(.subheadline.weight(.bold))
                        .foregroundStyle(.white)
                        .lineLimit(2)
                        .multilineTextAlignment(.leading)

                    if let dur = item.durationSeconds, dur > 0 {
                        HStack(spacing: 4) {
                            Image(systemName: "play.fill")
                                .font(.system(size: 9))
                            Text(Format.duration(TimeInterval(dur)))
                        }
                        .font(.caption2.monospacedDigit())
                        .foregroundStyle(.white.opacity(0.72))
                    }
                }
                .padding(11)
            }
            .frame(width: 224, height: 156)
            .clipShape(.rect(cornerRadius: 16, style: .continuous))
            .overlay {
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .strokeBorder(item.isCurrent ? Color.accentColor : Color.white.opacity(0.14), lineWidth: item.isCurrent ? 2 : 0.75)
            }
        }
        .buttonStyle(.plain)
    }
}
