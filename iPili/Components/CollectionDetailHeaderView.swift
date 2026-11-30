//
//  CollectionDetailHeaderView.swift
//  iPili
//
//  iPadOS / macOS 合集与收藏夹详情页顶部 Hero 头部组件（参考 PiliPlus FavDetailPage / SubDetailPage
//  与 Apple Music 专辑/播放列表头部布局）：
//  - 左侧：合集/收藏夹大封面
//  - 右侧：名称、作者（支持点击跳转空间）、元信息、简介（支持展开）、醒目「播放」按钮与更多操作。
//

import SwiftUI

struct CollectionDetailHeaderView<SecondaryActions: View>: View {
    let title: String
    let coverURL: URL?
    let kindLabel: String
    let authorName: String?
    let authorFaceURL: URL?
    let intro: String
    let mediaCount: Int
    var viewCount: Int? = nil
    var isPrivate: Bool? = nil
    var canPlay: Bool = true
    var onTapAuthor: (() -> Void)? = nil
    let onPlayAll: () -> Void
    @ViewBuilder let secondaryActions: () -> SecondaryActions

    @State private var isIntroExpanded = false

    private var metaLine: String {
        var parts: [String] = [kindLabel]
        if mediaCount > 0 {
            parts.append("\(Format.count(mediaCount)) 个视频")
        }
        if let isPrivate {
            parts.append(isPrivate ? "私密" : "公开")
        }
        if let viewCount, viewCount > 0 {
            parts.append("\(Format.count(viewCount)) 次播放")
        }
        return parts.joined(separator: " · ")
    }

    var body: some View {
        HStack(alignment: .top, spacing: 24) {
            // 左侧：合集 / 收藏夹封面
            Color(.secondarySystemFill)
                .aspectRatio(16.0 / 10.0, contentMode: .fit)
                .overlay {
                    BilibiliImage(source: coverURL?.absoluteString) {
                        ZStack {
                            Color(.secondarySystemFill)
                            Image(systemName: "rectangle.stack.fill")
                                .font(.largeTitle)
                                .foregroundStyle(.secondary)
                        }
                    }
                }
                .clipped()
                .frame(width: 264)
                .clipShape(.rect(cornerRadius: 16, style: .continuous))
                .overlay {
                    RoundedRectangle(cornerRadius: 16, style: .continuous)
                        .strokeBorder(Color.platformSeparator.opacity(0.35), lineWidth: 0.5)
                }
                .shadow(color: .black.opacity(0.12), radius: 12, y: 6)

            // 右侧：名称、作者、元信息、简介、播放按钮
            VStack(alignment: .leading, spacing: 10) {
                Text(title)
                    .font(.title.weight(.bold))
                    .foregroundStyle(.primary)
                    .lineLimit(2)
                    .multilineTextAlignment(.leading)

                HStack(spacing: 10) {
                    if let authorName, !authorName.isEmpty {
                        if let onTapAuthor {
                            Button(action: onTapAuthor) {
                                authorLabel(name: authorName)
                            }
                            .buttonStyle(.plain)
                        } else {
                            authorLabel(name: authorName)
                        }
                    }

                    Text(metaLine)
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }

                let trimmedIntro = intro.trimmingCharacters(in: .whitespacesAndNewlines)
                if !trimmedIntro.isEmpty {
                    Text(trimmedIntro)
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                        .lineLimit(isIntroExpanded ? nil : 3)
                        .multilineTextAlignment(.leading)
                        .frame(maxWidth: 680, alignment: .leading)
                        .onTapGesture {
                            withAnimation(.snappy(duration: 0.2)) {
                                isIntroExpanded.toggle()
                            }
                        }
                }

                Spacer(minLength: 4)

                HStack(spacing: 12) {
                    Button(action: onPlayAll) {
                        Label("播放", systemImage: "play.fill")
                            .font(.subheadline.weight(.semibold))
                            .padding(.horizontal, 18)
                            .padding(.vertical, 6)
                    }
                    .buttonStyle(.borderedProminent)
                    .controlSize(.regular)
                    .disabled(!canPlay)

                    secondaryActions()
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(20)
        .background(Color.platformGroupedBackground, in: .rect(cornerRadius: 20, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: 20, style: .continuous)
                .strokeBorder(Color.platformSeparator.opacity(0.25), lineWidth: 0.5)
        }
    }

    private func authorLabel(name: String) -> some View {
        HStack(spacing: 6) {
            if let face = authorFaceURL {
                AvatarView(assetName: face.absoluteString, size: 22)
            } else {
                Image(systemName: "person.crop.circle.fill")
                    .font(.subheadline)
                    .foregroundStyle(Color.accentColor)
            }
            Text(name)
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(Color.accentColor)
                .lineLimit(1)
        }
    }
}

extension CollectionDetailHeaderView where SecondaryActions == EmptyView {
    init(
        title: String,
        coverURL: URL?,
        kindLabel: String,
        authorName: String?,
        authorFaceURL: URL?,
        intro: String,
        mediaCount: Int,
        viewCount: Int? = nil,
        isPrivate: Bool? = nil,
        canPlay: Bool = true,
        onTapAuthor: (() -> Void)? = nil,
        onPlayAll: @escaping () -> Void
    ) {
        self.title = title
        self.coverURL = coverURL
        self.kindLabel = kindLabel
        self.authorName = authorName
        self.authorFaceURL = authorFaceURL
        self.intro = intro
        self.mediaCount = mediaCount
        self.viewCount = viewCount
        self.isPrivate = isPrivate
        self.canPlay = canPlay
        self.onTapAuthor = onTapAuthor
        self.onPlayAll = onPlayAll
        self.secondaryActions = { EmptyView() }
    }
}
