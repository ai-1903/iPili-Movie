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
    /// 将包含 `[表情名]` 的正文先做 HTML 实体解码，再拆分为纯文本与表情片段。
    static func segments(in rawText: String, emotes: [String: URL]) -> [BiliRichTextSegment] {
        let text = HTMLEntityDecoder.decode(rawText)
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
    var onTapURL: ((URL) -> Void)? = nil

    @State private var expanded = false
    @State private var contentHeight: CGFloat = 0
    private let collapsedHeight: CGFloat = 200

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            BiliRichContentWithCardsView(
                text: content.message,
                emotes: content.emotes,
                jumpURLs: content.jumpURLs,
                emoteSize: emoteSize,
                style: .adaptive,
                onOpenVideoModel: onOpenVideo,
                onTapURL: onTapURL
            )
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

// MARK: - 网页链接 SEO 元数据缓存与统一富文本链接/视频卡片组件

nonisolated struct WebLinkMetadata: Equatable, Sendable {
    let url: URL
    let title: String
    let summary: String?
    let faviconURL: URL?
}

@MainActor @Observable
final class WebLinkMetadataCache {
    static let shared = WebLinkMetadataCache()

    private(set) var metadata: [URL: WebLinkMetadata] = [:]
    private(set) var resolvedShortLinks: [URL: String] = [:]
    private(set) var nonVideoShortLinks: Set<URL> = []
    @ObservationIgnored private var inFlightMeta: Set<URL> = []
    @ObservationIgnored private var inFlightShort: Set<URL> = []
    @ObservationIgnored private let session: URLSession

    private init() {
        let config = URLSessionConfiguration.default
        config.timeoutIntervalForRequest = 6
        config.timeoutIntervalForResource = 8
        config.requestCachePolicy = .returnCacheDataElseLoad
        config.urlCache = URLCache(memoryCapacity: 16 * 1024 * 1024, diskCapacity: 64 * 1024 * 1024)
        self.session = URLSession(configuration: config)
    }

    func loadMetadataIfNeeded(for url: URL) {
        guard metadata[url] == nil, !inFlightMeta.contains(url) else { return }
        inFlightMeta.insert(url)
        Task { [weak self] in
            guard let self else { return }
            defer { self.inFlightMeta.remove(url) }
            let fetched = await Self.fetchMetadata(for: url, session: self.session)
            self.metadata[url] = fetched
        }
    }

    func resolveShortLinkIfNeeded(for url: URL) {
        guard resolvedShortLinks[url] == nil,
              !nonVideoShortLinks.contains(url),
              !inFlightShort.contains(url) else { return }
        inFlightShort.insert(url)
        Task { [weak self] in
            guard let self else { return }
            defer { self.inFlightShort.remove(url) }
            if let bvid = await BilibiliLinkParser.resolveBVID(from: url.absoluteString) {
                self.resolvedShortLinks[url] = bvid
            } else {
                self.nonVideoShortLinks.insert(url)
                self.loadMetadataIfNeeded(for: url)
            }
        }
    }

    private nonisolated static func fetchMetadata(for url: URL, session: URLSession) async -> WebLinkMetadata {
        let fallbackTitle = url.host ?? url.absoluteString
        let fallbackFavicon = defaultFaviconURL(for: url)
        var request = URLRequest(url: url)
        request.setValue(BilibiliConstants.pcUserAgent, forHTTPHeaderField: "User-Agent")
        request.setValue("text/html,application/xhtml+xml;q=0.9,*/*;q=0.8", forHTTPHeaderField: "Accept")
        do {
            let (bytes, response) = try await session.bytes(for: request)
            guard let http = response as? HTTPURLResponse, (200...299).contains(http.statusCode) else {
                return WebLinkMetadata(url: url, title: fallbackTitle, summary: url.absoluteString, faviconURL: fallbackFavicon)
            }
            let contentType = (http.value(forHTTPHeaderField: "Content-Type") ?? "").lowercased()
            guard contentType.isEmpty || contentType.contains("html") || contentType.contains("xml") else {
                return WebLinkMetadata(url: url, title: fallbackTitle, summary: url.absoluteString, faviconURL: fallbackFavicon)
            }
            var data = Data()
            data.reserveCapacity(32 * 1024)
            let maxBytes = 128 * 1024
            for try await byte in bytes {
                data.append(byte)
                if data.count >= maxBytes { break }
            }
            let html = String(data: data, encoding: .utf8)
                ?? String(data: data, encoding: .isoLatin1)
                ?? ""
            let effectiveURL = http.url ?? url
            return parseHTML(html, pageURL: effectiveURL)
        } catch {
            return WebLinkMetadata(url: url, title: fallbackTitle, summary: url.absoluteString, faviconURL: fallbackFavicon)
        }
    }

    nonisolated static func parseHTML(_ html: String, pageURL: URL) -> WebLinkMetadata {
        let ogTitle = extractMetaContent(in: html, attrName: "property", attrValue: "og:title")
            ?? extractMetaContent(in: html, attrName: "name", attrValue: "twitter:title")
        let htmlTitle = extractTitleTag(in: html)
        let rawTitle = [ogTitle, htmlTitle]
            .compactMap { $0?.trimmingCharacters(in: .whitespacesAndNewlines) }
            .first(where: { !$0.isEmpty })
        let title = rawTitle.map(HTMLEntityDecoder.decode) ?? (pageURL.host ?? pageURL.absoluteString)

        let rawSummary = [
            extractMetaContent(in: html, attrName: "property", attrValue: "og:description"),
            extractMetaContent(in: html, attrName: "name", attrValue: "twitter:description"),
            extractMetaContent(in: html, attrName: "name", attrValue: "description"),
        ]
        .compactMap { $0?.trimmingCharacters(in: .whitespacesAndNewlines) }
        .first(where: { !$0.isEmpty })
        let summary = rawSummary.map(HTMLEntityDecoder.decode)

        let iconHref = extractFaviconHref(in: html)
        let faviconURL = iconHref.flatMap { URL(string: $0, relativeTo: pageURL)?.absoluteURL }
            ?? defaultFaviconURL(for: pageURL)

        return WebLinkMetadata(url: pageURL, title: title, summary: summary, faviconURL: faviconURL)
    }

    private nonisolated static func defaultFaviconURL(for url: URL) -> URL? {
        guard let scheme = url.scheme, let host = url.host else { return nil }
        return URL(string: "\(scheme)://\(host)/favicon.ico")
    }

    private nonisolated static func extractTitleTag(in html: String) -> String? {
        guard let regex = try? NSRegularExpression(pattern: #"<title[^>]*>([\s\S]*?)</title>"#, options: [.caseInsensitive]),
              let match = regex.firstMatch(in: html, range: NSRange(html.startIndex..<html.endIndex, in: html)),
              let range = Range(match.range(at: 1), in: html) else {
            return nil
        }
        return String(html[range]).replacingOccurrences(of: #"\s+"#, with: " ", options: .regularExpression)
    }

    private nonisolated static func extractMetaContent(in html: String, attrName: String, attrValue: String) -> String? {
        let escaped = NSRegularExpression.escapedPattern(for: attrValue)
        let patterns = [
            #"<meta[^>]*\#(attrName)\s*=\s*["']\#(escaped)["'][^>]*content\s*=\s*["']([^"']+)["'][^>]*>"#,
            #"<meta[^>]*content\s*=\s*["']([^"']+)["'][^>]*\#(attrName)\s*=\s*["']\#(escaped)["'][^>]*>"#,
        ]
        let nsRange = NSRange(html.startIndex..<html.endIndex, in: html)
        for p in patterns {
            if let regex = try? NSRegularExpression(pattern: p, options: [.caseInsensitive]),
               let match = regex.firstMatch(in: html, range: nsRange),
               let range = Range(match.range(at: 1), in: html) {
                return String(html[range])
            }
        }
        return nil
    }

    private nonisolated static func extractFaviconHref(in html: String) -> String? {
        let patterns = [
            #"<link[^>]*rel\s*=\s*["'][^"']*(?:apple-touch-icon|shortcut icon|icon)[^"']*["'][^>]*href\s*=\s*["']([^"']+)["'][^>]*>"#,
            #"<link[^>]*href\s*=\s*["']([^"']+)["'][^>]*rel\s*=\s*["'][^"']*(?:apple-touch-icon|shortcut icon|icon)[^"']*["'][^>]*>"#,
        ]
        let nsRange = NSRange(html.startIndex..<html.endIndex, in: html)
        for p in patterns {
            if let regex = try? NSRegularExpression(pattern: p, options: [.caseInsensitive]),
               let match = regex.firstMatch(in: html, range: nsRange),
               let range = Range(match.range(at: 1), in: html) {
                return String(html[range])
            }
        }
        return nil
    }
}

enum RichCardVisualStyle {
    /// 播放器深色面板样式（白字 + 半透明浅白底）
    case darkPlayer
    /// 自适应亮暗模式样式（用于动态流、动态详情、私信对话）
    case adaptive
}

/// 统一渲染正文（自动解码 HTML 实体 + 隐藏已转卡片的链接本体）与下方独立行的 B 站视频卡片 / SEO 网页链接卡片。
struct BiliRichContentWithCardsView: View {
    @Environment(\.videoRepository) private var repository
    @Environment(\.openURL) private var openURL
    @Environment(PlayerRouter.self) private var router: PlayerRouter?

    let text: String
    var emotes: [String: URL] = [:]
    var jumpURLs: [String: ReplyJumpLink] = [:]
    var emoteSize: CGFloat = 19
    var style: RichCardVisualStyle = .adaptive
    var lineLimit: Int? = nil
    var onOpenVideo: ((String, String) -> Void)? = nil
    var onOpenVideoModel: ((Video) -> Void)? = nil
    var onTapURL: ((URL) -> Void)? = nil

    var body: some View {
        let extraction = BiliCommentLinkAnalyzer.extractRichContent(
            in: text,
            jumpURLs: jumpURLs,
            stripLinksFromText: true
        )
        VStack(alignment: .leading, spacing: 8) {
            if !extraction.cleanedText.isEmpty {
                BiliRichTextView(
                    text: extraction.cleanedText,
                    emotes: emotes,
                    emoteSize: emoteSize,
                    detectLinks: false
                )
                .lineLimit(lineLimit)
            }

            if !extraction.cards.isEmpty {
                RichLinkCardsStackView(
                    cards: extraction.cards,
                    style: style,
                    onOpenVideo: { bvid, title in
                        if let onOpenVideo {
                            onOpenVideo(bvid, title)
                        } else if let onOpenVideoModel, let cached = CommentVideoPreviewCache.shared.video(for: bvid) {
                            onOpenVideoModel(cached)
                        } else if router?.isPresented == true {
                            router?.push(bvid: bvid, title: title)
                        } else {
                            router?.open(bvid: bvid, title: title)
                        }
                    },
                    onTapURL: { url in
                        if let onTapURL {
                            onTapURL(url)
                        } else {
                            openURL(url)
                        }
                    }
                )
            }
        }
    }
}

/// 独立的链接卡片列表（支持 B 站视频卡片、`b23.tv` 自动解析为视频/网页卡片、以及其他普通 SEO 链接卡片）。
struct RichLinkCardsStackView: View {
    let cards: [RichLinkCardItem]
    var style: RichCardVisualStyle = .adaptive
    let onOpenVideo: (String, String) -> Void
    let onTapURL: (URL) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            ForEach(cards) { card in
                switch card {
                case .bilibiliVideo(let bvid, let title):
                    RichBilibiliVideoCard(
                        bvid: bvid,
                        fallbackTitle: title,
                        style: style,
                        onOpenVideo: onOpenVideo
                    )
                case .bilibiliShortLink(let url):
                    RichBilibiliShortLinkCard(
                        url: url,
                        style: style,
                        onOpenVideo: onOpenVideo,
                        onTapURL: onTapURL
                    )
                case .webLink(let url):
                    WebLinkCardView(
                        url: url,
                        style: style,
                        onTapURL: onTapURL
                    )
                }
            }
        }
    }
}

private struct RichBilibiliShortLinkCard: View {
    let url: URL
    let style: RichCardVisualStyle
    let onOpenVideo: (String, String) -> Void
    let onTapURL: (URL) -> Void

    private var cache: WebLinkMetadataCache { WebLinkMetadataCache.shared }

    var body: some View {
        Group {
            if let bvid = cache.resolvedShortLinks[url] {
                RichBilibiliVideoCard(bvid: bvid, fallbackTitle: nil, style: style, onOpenVideo: onOpenVideo)
            } else if cache.nonVideoShortLinks.contains(url) {
                WebLinkCardView(url: url, style: style, onTapURL: onTapURL)
            } else {
                WebLinkCardView(url: url, style: style, onTapURL: onTapURL)
            }
        }
        .onAppear {
            cache.resolveShortLinkIfNeeded(for: url)
        }
    }
}

private struct RichBilibiliVideoCard: View {
    @Environment(\.videoRepository) private var repository

    let bvid: String
    let fallbackTitle: String?
    let style: RichCardVisualStyle
    let onOpenVideo: (String, String) -> Void

    private var cache: CommentVideoPreviewCache { CommentVideoPreviewCache.shared }

    var body: some View {
        let resolved = cache.video(for: bvid)
        let displayTitle = resolved?.title ?? fallbackTitle ?? bvid
        let titleColor: Color = style == .darkPlayer ? .white : .primary
        let subColor: Color = style == .darkPlayer ? .white.opacity(0.68) : .secondary
        let chevronColor: Color = style == .darkPlayer ? .white.opacity(0.45) : .secondary.opacity(0.6)
        let bgColor: Color = style == .darkPlayer ? Color.white.opacity(0.09) : Color.primary.opacity(0.06)

        Button {
            onOpenVideo(bvid, displayTitle)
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
                        .foregroundStyle(titleColor)
                        .lineLimit(2)
                        .multilineTextAlignment(.leading)

                    HStack(spacing: 6) {
                        Image(systemName: "play.rectangle.fill")
                            .font(.caption2)
                            .foregroundStyle(Color.accentColor)
                        Text(resolved?.owner.name ?? bvid)
                            .font(.caption2)
                            .foregroundStyle(subColor)
                            .lineLimit(1)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)

                Image(systemName: "chevron.right")
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(chevronColor)
            }
            .padding(8)
            .background(bgColor, in: .rect(cornerRadius: 12, style: .continuous))
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .onAppear {
            cache.loadIfNeeded(bvid: bvid, using: repository)
        }
    }
}

/// SEO 网页链接卡片（样式参考评论区 BV 视频卡片：左侧站点图标 + 右侧标题/摘要/域名 + 箭头）。
struct WebLinkCardView: View {
    let url: URL
    var style: RichCardVisualStyle = .adaptive
    let onTapURL: (URL) -> Void

    private var cache: WebLinkMetadataCache { WebLinkMetadataCache.shared }

    var body: some View {
        let meta = cache.metadata[url]
        let titleText = meta?.title ?? url.host ?? url.absoluteString
        let summaryText = meta?.summary
        let hostText = meta?.url.host ?? url.host ?? url.absoluteString

        let titleColor: Color = style == .darkPlayer ? .white : .primary
        let subColor: Color = style == .darkPlayer ? .white.opacity(0.68) : .secondary
        let chevronColor: Color = style == .darkPlayer ? .white.opacity(0.45) : .secondary.opacity(0.6)
        let bgColor: Color = style == .darkPlayer ? Color.white.opacity(0.09) : Color.primary.opacity(0.06)
        let iconBgColor: Color = style == .darkPlayer ? Color.white.opacity(0.12) : Color.primary.opacity(0.08)

        Button {
            onTapURL(url)
        } label: {
            HStack(spacing: 10) {
                ZStack {
                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                        .fill(iconBgColor)
                    if let faviconURL = meta?.faviconURL {
                        AsyncImage(url: faviconURL) { phase in
                            switch phase {
                            case .success(let image):
                                image
                                    .resizable()
                                    .scaledToFit()
                                    .padding(8)
                            default:
                                Image(systemName: "globe")
                                    .font(.title3)
                                    .foregroundStyle(Color.accentColor)
                            }
                        }
                    } else {
                        Image(systemName: "globe")
                            .font(.title3)
                            .foregroundStyle(Color.accentColor)
                    }
                }
                .frame(width: 48, height: 48)
                .clipShape(.rect(cornerRadius: 8, style: .continuous))

                VStack(alignment: .leading, spacing: 3) {
                    Text(titleText)
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(titleColor)
                        .lineLimit(2)
                        .multilineTextAlignment(.leading)

                    if let summaryText, !summaryText.isEmpty, summaryText != titleText {
                        Text(summaryText)
                            .font(.caption2)
                            .foregroundStyle(subColor)
                            .lineLimit(2)
                            .multilineTextAlignment(.leading)
                    }

                    HStack(spacing: 4) {
                        Image(systemName: "link")
                            .font(.caption2)
                            .foregroundStyle(Color.accentColor)
                        Text(hostText)
                            .font(.caption2)
                            .foregroundStyle(subColor)
                            .lineLimit(1)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)

                Image(systemName: "chevron.right")
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(chevronColor)
            }
            .padding(8)
            .background(bgColor, in: .rect(cornerRadius: 12, style: .continuous))
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .onAppear {
            cache.loadMetadataIfNeeded(for: url)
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
