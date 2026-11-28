//
//  BiliEmoteText.swift
//  iPili
//
//  内嵌 B 站表情的富文本渲染组件（复用于私信、评论区、评论详情与动态流）：
//  - 纯函数 `BiliRichTextParser.segments(in:emotes:)` 拆分文本与 `[表情]` Token，便于单测
//  - `EmoteImageCache` 异步拉取并按行高缩放缓存表情图，借助 SwiftUI 原生 `Text` + `Image` 实现自然换行。
//

import Foundation
import Observation
import SwiftUI

#if os(iOS)
import UIKit
typealias PlatformEmoteImage = UIImage
#elseif os(macOS)
import AppKit
typealias PlatformEmoteImage = NSImage
#endif

nonisolated enum BiliRichTextSegment: Equatable, Hashable, Sendable {
    case text(String)
    case emote(name: String, url: URL)
}

nonisolated enum BiliRichTextParser {
    /// 将包含 `[表情名]` 的正文拆分为纯文本与表情片段。
    static func segments(in text: String, emotes: [String: URL]) -> [BiliRichTextSegment] {
        guard !text.isEmpty, !emotes.isEmpty else {
            return text.isEmpty ? [] : [.text(text)]
        }

        var result: [BiliRichTextSegment] = []
        var buffer = ""
        var index = text.startIndex

        while index < text.endIndex {
            if text[index] == "[",
               let close = text[text.index(after: index)...].firstIndex(of: "]") {
                let candidate = String(text[index...close])
                if let url = emotes[candidate] {
                    if !buffer.isEmpty {
                        result.append(.text(buffer))
                        buffer.removeAll(keepingCapacity: true)
                    }
                    result.append(.emote(name: candidate, url: url))
                    index = text.index(after: close)
                    continue
                }
            }
            buffer.append(text[index])
            index = text.index(after: index)
        }

        if !buffer.isEmpty {
            result.append(.text(buffer))
        }
        return result
    }
}

@MainActor @Observable
final class EmoteImageCache {
    static let shared = EmoteImageCache()

    /// 缓存已缩放至行内尺寸的表情图片（key 为 `"<url>|<pointSize>"`）。
    private(set) var images: [String: PlatformEmoteImage] = [:]
    /// 全局已知表情名 -> URL 映射（由 EmoteService 或评论响应持续补充，便于渲染未附带 emote 字典的场景）。
    private(set) var knownEmotes: [String: URL] = [:]

    @ObservationIgnored private var inFlight: Set<String> = []
    @ObservationIgnored private let session: URLSession

    private init() {
        let config = URLSessionConfiguration.default
        config.requestCachePolicy = .returnCacheDataElseLoad
        config.urlCache = URLCache(memoryCapacity: 32 * 1024 * 1024, diskCapacity: 128 * 1024 * 1024)
        self.session = URLSession(configuration: config)
    }

    func register(_ emotes: [String: URL]) {
        for (name, url) in emotes where knownEmotes[name] == nil {
            knownEmotes[name] = url
        }
    }

    func image(for url: URL, pointSize: CGFloat) -> PlatformEmoteImage? {
        let key = cacheKey(url: url, pointSize: pointSize)
        if let cached = images[key] {
            return cached
        }
        loadIfNeeded(url: url, pointSize: pointSize, key: key)
        return nil
    }

    private func cacheKey(url: URL, pointSize: CGFloat) -> String {
        "\(url.absoluteString)|\(Int(pointSize.rounded()))"
    }

    private func loadIfNeeded(url: URL, pointSize: CGFloat, key: String) {
        guard !inFlight.contains(key) else { return }
        inFlight.insert(key)
        Task { [weak self] in
            defer { self?.inFlight.remove(key) }
            guard let self else { return }
            var req = URLRequest(url: url)
            req.setValue(BilibiliConstants.referer, forHTTPHeaderField: "Referer")
            req.setValue(BilibiliConstants.pcUserAgent, forHTTPHeaderField: "User-Agent")
            guard let (data, response) = try? await session.data(for: req),
                  (response as? HTTPURLResponse)?.statusCode == 200 else { return }
            guard let rendered = Self.renderScaled(data: data, pointSize: pointSize) else { return }
            self.images[key] = rendered
        }
    }

    private static func renderScaled(data: Data, pointSize: CGFloat) -> PlatformEmoteImage? {
        #if os(iOS)
        guard let source = UIImage(data: data) else { return nil }
        let target = CGSize(width: pointSize, height: pointSize)
        let format = UIGraphicsImageRendererFormat()
        format.opaque = false
        let renderer = UIGraphicsImageRenderer(size: target, format: format)
        return renderer.image { _ in
            source.draw(in: CGRect(origin: .zero, size: target))
        }
        #elseif os(macOS)
        guard let source = NSImage(data: data) else { return nil }
        let target = NSSize(width: pointSize, height: pointSize)
        let out = NSImage(size: target)
        out.lockFocus()
        source.draw(in: NSRect(origin: .zero, size: target), from: .zero, operation: .copy, fraction: 1.0)
        out.unlockFocus()
        return out
        #endif
    }
}

/// 支持 B 站 `[表情]` 图文混排 + 普通链接自动识别点击（可选，默认用于评论区与富文本）的原生 `Text` 视图。
struct BiliRichTextView: View {
    let text: String
    var emotes: [String: URL] = [:]
    var emoteSize: CGFloat = 20
    /// 是否自动识别普通外部链接并渲染为可点击链接（排除已渲染为视频卡片的 BV/B 站视频链接）。
    var detectLinks: Bool = false
    /// 点击普通链接时的回调（通常弹出 Safari Sheet）。
    var onTapURL: ((URL) -> Void)? = nil

    private var cache: EmoteImageCache { EmoteImageCache.shared }

    var body: some View {
        let merged = mergedEmoteMap()
        let segments = BiliRichTextParser.segments(in: text, emotes: merged)
        composedText(segments)
            .environment(\.openURL, OpenURLAction { url in
                if let onTapURL {
                    onTapURL(url)
                    return .handled
                }
                return .systemAction
            })
            .onAppear {
                if !emotes.isEmpty {
                    cache.register(emotes)
                }
            }
    }

    private func mergedEmoteMap() -> [String: URL] {
        guard text.contains("[") else { return [:] }
        if emotes.isEmpty { return cache.knownEmotes }
        if cache.knownEmotes.isEmpty { return emotes }
        return cache.knownEmotes.merging(emotes) { _, explicit in explicit }
    }

    private func composedText(_ segments: [BiliRichTextSegment]) -> Text {
        segments.reduce(Text("")) { partial, segment in
            switch segment {
            case .text(let chunk):
                if detectLinks {
                    return Text("\(partial)\(linkifiedText(chunk))")
                } else {
                    return Text("\(partial)\(Text(chunk))")
                }
            case .emote(let name, let url):
                if let img = cache.image(for: url, pointSize: emoteSize) {
                    #if os(iOS)
                    return Text("\(partial)\(Text(Image(uiImage: img)).baselineOffset(-3))")
                    #elseif os(macOS)
                    return Text("\(partial)\(Text(Image(nsImage: img)).baselineOffset(-3))")
                    #endif
                } else {
                    return Text("\(partial)\(Text(name))")
                }
            }
        }
    }

    private func linkifiedText(_ chunk: String) -> Text {
        let links = BiliCommentLinkAnalyzer.detectExternalLinks(in: chunk)
        guard !links.isEmpty else { return Text(chunk) }

        var attributed = AttributedString(chunk)
        for item in links {
            guard let attrRange = Range(item.range, in: attributed) else { continue }
            attributed[attrRange].link = item.url
            attributed[attrRange].foregroundColor = .accentColor
            attributed[attrRange].underlineStyle = .single
        }
        return Text(attributed)
    }
}

/// 评论区视频卡片异步元数据缓存（避免滚动时反复请求同一 BV 号）。
@MainActor @Observable
final class CommentVideoPreviewCache {
    static let shared = CommentVideoPreviewCache()

    private(set) var videos: [String: Video] = [:]
    @ObservationIgnored private var inFlight: Set<String> = []

    private init() {}

    func video(for bvid: String) -> Video? {
        videos[bvid]
    }

    func loadIfNeeded(bvid: String, using repository: any VideoRepository) {
        guard videos[bvid] == nil, !inFlight.contains(bvid) else { return }
        inFlight.insert(bvid)
        Task {
            defer { inFlight.remove(bvid) }
            if let loaded = try? await repository.videoDetail(bvid: bvid) {
                videos[bvid] = loaded
            }
        }
    }
}

/// 评论正文下方的 BV / B 站站内视频卡片列表（点击直接跳转播放）。
struct CommentVideoCardsView: View {
    @Environment(\.videoRepository) private var repository

    let cards: [CommentVideoCardRef]
    let onSelectVideo: (String, String) -> Void

    private var cache: CommentVideoPreviewCache { CommentVideoPreviewCache.shared }

    var body: some View {
        if !cards.isEmpty {
            VStack(alignment: .leading, spacing: 6) {
                ForEach(cards) { ref in
                    let resolved = cache.video(for: ref.bvid)
                    let displayTitle = resolved?.title ?? ref.title ?? ref.bvid

                    Button {
                        onSelectVideo(ref.bvid, displayTitle)
                    } label: {
                        HStack(spacing: 10) {
                            CoverView(
                                assetName: resolved?.pic,
                                duration: resolved.map { TimeInterval($0.duration) }
                            )
                            .frame(width: 88)
                            .clipShape(.rect(cornerRadius: 8, style: .continuous))

                            VStack(alignment: .leading, spacing: 3) {
                                Text(displayTitle)
                                    .font(.caption.weight(.semibold))
                                    .foregroundStyle(.white)
                                    .lineLimit(2)
                                    .multilineTextAlignment(.leading)

                                HStack(spacing: 6) {
                                    Image(systemName: "play.rectangle.fill")
                                        .font(.caption2)
                                        .foregroundStyle(Color.accentColor)
                                    Text(resolved?.owner.name ?? ref.bvid)
                                        .font(.caption2)
                                        .foregroundStyle(.white.opacity(0.68))
                                        .lineLimit(1)
                                }
                            }
                            .frame(maxWidth: .infinity, alignment: .leading)

                            Image(systemName: "chevron.right")
                                .font(.caption2.weight(.semibold))
                                .foregroundStyle(.white.opacity(0.45))
                        }
                        .padding(8)
                        .background(Color.white.opacity(0.09), in: .rect(cornerRadius: 12, style: .continuous))
                        .contentShape(.rect)
                    }
                    .buttonStyle(.plain)
                    .onAppear {
                        cache.loadIfNeeded(bvid: ref.bvid, using: repository)
                    }
                }
            }
        }
    }
}

/// 评论中的视频引用按原文顺序提取，保留其他文字及表情。
nonisolated struct ReplyVideoReferences {
    let text: String
    let ids: [String]

    init(_ message: String) {
        let pattern = #"(?<![A-Za-z0-9_/.])(?:https?://)?(?:www\.|m\.)?bilibili\.com/video/(BV[0-9A-Za-z]{10})(?![0-9A-Za-z])(?:/?[?#][A-Za-z0-9_~%&=+./?#-]*|/)?|(?<![A-Za-z0-9_/])(BV[0-9A-Za-z]{10})(?![0-9A-Za-z])"#
        let expression = try! NSRegularExpression(pattern: pattern)
        let source = message as NSString
        let matches = expression.matches(in: message, range: NSRange(location: 0, length: source.length))
        ids = matches.map { match in
            let urlID = match.range(at: 1)
            return source.substring(with: urlID.location == NSNotFound ? match.range(at: 2) : urlID)
        }
        let remainder = NSMutableString(string: message)
        for match in matches.reversed() {
            remainder.replaceCharacters(in: match.range, with: "")
        }
        text = (remainder as String).trimmingCharacters(in: .whitespacesAndNewlines)
    }
}

struct ReplyRichContentView: View {
    let content: ReplyContent
    let emoteSize: CGFloat
    var onOpenVideo: ((Video) -> Void)? = nil

    @State private var expanded = false
    @State private var contentHeight: CGFloat = 0
    private let collapsedHeight: CGFloat = 200

    var body: some View {
        let references = ReplyVideoReferences(content.message)
        VStack(alignment: .leading, spacing: 6) {
            VStack(alignment: .leading, spacing: 8) {
                if !references.text.isEmpty {
                    BiliRichTextView(text: references.text, emotes: content.emotes, emoteSize: emoteSize)
                }
                ForEach(Array(references.ids.enumerated()), id: \.offset) { _, bvid in
                    ReplyVideoReferenceRow(bvid: bvid, onOpenVideo: onOpenVideo)
                        .id(bvid)
                }
            }
            .fixedSize(horizontal: false, vertical: true)
            .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { contentHeight = $0 }
            .frame(maxHeight: expanded ? nil : collapsedHeight, alignment: .top)
            .clipped()
            .contentShape(.interaction, Rectangle())
            if contentHeight > collapsedHeight {
                Button(expanded ? "收起" : "展开") {
                    withAnimation(.snappy) { expanded.toggle() }
                }
                .font(.footnote.weight(.semibold))
                .buttonStyle(.plain)
                .foregroundStyle(Color.accentColor)
            }
        }
    }
}

private struct ReplyVideoReferenceRow: View {
    let bvid: String
    let onOpenVideo: ((Video) -> Void)?
    @Environment(PlayerRouter.self) private var router: PlayerRouter?
    @Environment(\.videoRepository) private var repository
    private enum State {
        case loading, empty, failed
        case loaded(Video)
    }

    @State private var state: State = .loading

    var body: some View {
        Group {
            switch state {
            case .loading:
                placeholder("正在加载视频", icon: "play.rectangle")
            case .loaded(let video):
                Button {
                    if let onOpenVideo {
                        onOpenVideo(video)
                    } else if router?.isPresented == true {
                        router?.push(video)
                    } else {
                        router?.open(video)
                    }
                } label: {
                    #if os(macOS)
                    LibraryMediaRow(
                        title: video.title,
                        subtitle: video.owner.name,
                        detail: nil,
                        coverURL: video.pic.flatMap(URL.init(string:)),
                        duration: video.duration,
                        isPlayable: true
                    )
                    .padding(8)
                    .background(.primary.opacity(0.05), in: .rect(cornerRadius: 12))
                    #else
                    RelatedVideoRow(video: video)
                    #endif
                }
                .buttonStyle(.plain)
            case .empty:
                placeholder("视频不存在", icon: "video.slash")
            case .failed:
                Button {
                    Task { await load() }
                } label: {
                    placeholder("视频加载失败，点击重试", icon: "arrow.clockwise")
                }
                .buttonStyle(.plain)
            }
        }
        .task(id: bvid) { await load() }
    }

    private func placeholder(_ title: String, icon: String) -> some View {
        HStack(spacing: 12) {
            Image(systemName: icon)
                .frame(width: 124, height: 70)
                .background(.quaternary, in: .rect(cornerRadius: 8))
            Text(title)
                .font(.subheadline)
            Spacer(minLength: 0)
        }
        .padding(8)
        .background(.primary.opacity(0.05), in: .rect(cornerRadius: 14))
    }

    private func load() async {
        state = .loading
        do {
            let video: Video
            if let router {
                video = try await router.replyVideo(bvid: bvid, repository: repository)
            } else {
                video = try await repository.videoDetail(bvid: bvid)
            }
            guard !Task.isCancelled else { return }
            state = .loaded(video)
        } catch BilibiliAPIError.apiError(let code, _) where [-404, 62002, 62004].contains(code) {
            state = .empty
        } catch {
            if !Task.isCancelled { state = .failed }
        }
    }
}
