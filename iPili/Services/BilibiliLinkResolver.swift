//
//  BilibiliLinkResolver.swift
//  iPili
//
//  B 站视频链接、b23.tv / btv 短链接、BV 号与 AV 号解析器（算法参考 PiliPlus IdUtils / UrlUtils），
//  以及 Today 剪贴板视频探测状态机（仅冷启动与真正从后台恢复至前台时触发一次读取）。
//

import Foundation
import Observation
import SwiftUI

#if os(iOS)
import UIKit
#elseif os(macOS)
import AppKit
#endif

// MARK: - 链接与 BV/AV 解析器（参考 PiliPlus lib/utils/id_utils.dart & url_utils.dart）

nonisolated enum BilibiliLinkParser {
    enum ParseResult: Equatable, Sendable {
        case bvid(String)
        case shortURL(URL)
        case none
    }

    private static let xorCode: Int64 = 23442827791579
    private static let maxAid: Int64 = 1 << 51
    private static let base: Int64 = 58
    private static let alphabet: [Character] = Array("FcwAPNKTMug3GV5Lj7EJnHpWsx4tb8haYeviqBz6rkCy12mUSDQX9RdoZf")

    private static let bvRegex = try! NSRegularExpression(
        pattern: #"(?<![0-9A-Za-z_])[Bb][Vv]1[0-9A-Za-z]{9}(?![0-9A-Za-z_])"#
    )
    private static let biliURLAVRegex = try! NSRegularExpression(
        pattern: #"(?i)bilibili\.com/(?:video/|s/video/)av(\d+)"#
    )
    private static let exactAVRegex = try! NSRegularExpression(
        pattern: #"(?i)^av(\d+)$"#
    )
    /// 支持 b23.tv、bili2233.cn、b22.top、b23.wtf 以及 btv 短链域名变体（含无 scheme 写法）。
    private static let shortLinkRegex = try! NSRegularExpression(
        pattern: #"(?i)(?:https?://)?((?:b23\.tv|bili2233\.cn|b22\.top|b23\.wtf|btv\.[a-z]{2,10})/[A-Za-z0-9_\-/?=&.%]+)"#
    )

    /// AV 号转标准 BV 号（对齐 PiliPlus IdUtils.av2bv）。
    static func av2bv(_ aid: Int) -> String? {
        guard aid > 0 else { return nil }
        var bytes: [Character] = ["B", "V", "1", "0", "0", "0", "0", "0", "0", "0", "0", "0"]
        var index = bytes.count - 1
        var tmp = (maxAid | Int64(aid)) ^ xorCode
        while tmp > 0 && index >= 0 {
            let rem = Int(tmp % base)
            bytes[index] = alphabet[rem]
            tmp /= base
            index -= 1
        }
        bytes.swapAt(3, 9)
        bytes.swapAt(4, 7)
        return String(bytes)
    }

    /// 同步解析输入文本中的 BV 号、bilibili.com 视频链接或 B 站短链。
    static func parse(_ rawInput: String) -> ParseResult {
        let trimmed = rawInput.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return .none }
        let fullRange = NSRange(trimmed.startIndex..<trimmed.endIndex, in: trimmed)

        // 1. 直接匹配 BV 号（涵盖独立 BV 号与任意 bilibili.com/video/BV... 分享文案）
        if let match = bvRegex.firstMatch(in: trimmed, range: fullRange),
           let range = Range(match.range, in: trimmed) {
            let matched = String(trimmed[range])
            let normalized = "BV" + matched.dropFirst(2)
            return .bvid(normalized)
        }

        // 2. 匹配 bilibili.com/video/av12345 链接
        if let match = biliURLAVRegex.firstMatch(in: trimmed, range: fullRange),
           let numRange = Range(match.range(at: 1), in: trimmed),
           let aid = Int(trimmed[numRange]),
           let bvid = av2bv(aid) {
            return .bvid(bvid)
        }

        // 3. 匹配纯 av12345 输入
        if let match = exactAVRegex.firstMatch(in: trimmed, range: fullRange),
           let numRange = Range(match.range(at: 1), in: trimmed),
           let aid = Int(trimmed[numRange]),
           let bvid = av2bv(aid) {
            return .bvid(bvid)
        }

        // 4. 匹配 b23.tv / bili2233.cn / b22.top / btv 等短链接
        if let match = shortLinkRegex.firstMatch(in: trimmed, range: fullRange),
           let hostAndPathRange = Range(match.range(at: 1), in: trimmed) {
            let rawSegment = String(trimmed[hostAndPathRange])
                .trimmingCharacters(in: CharacterSet(charactersIn: ".,;!?)]}》】」』\"'"))
            if let url = URL(string: "https://\(rawSegment)") {
                return .shortURL(url)
            }
        }

        return .none
    }

    /// 搜索只对独立 BV / AV 号走详情查询，标题中的 BV 号仍按关键词搜索。
    static func standaloneBVID(in input: String) -> String? {
        let text = input.trimmingCharacters(in: .whitespacesAndNewlines)
        let range = NSRange(text.startIndex..., in: text)
        guard bvRegex.firstMatch(in: text, range: range)?.range == range
                || exactAVRegex.firstMatch(in: text, range: range)?.range == range,
              case .bvid(let bvid) = parse(text) else { return nil }
        return bvid
    }

    /// 异步解析文本为最终 BVID（若是短链接则跟随最多 4 跳 HTTP 302/301 重定向提取目标视频）。
    static func resolveBVID(from rawInput: String) async -> String? {
        switch parse(rawInput) {
        case .bvid(let bvid):
            return bvid
        case .shortURL(let url):
            return await resolveShortLink(url)
        case .none:
            return nil
        }
    }

    private static func resolveShortLink(_ initialURL: URL) async -> String? {
        let delegate = NoRedirectDelegate()
        let config = URLSessionConfiguration.ephemeral
        config.timeoutIntervalForRequest = 8
        config.timeoutIntervalForResource = 10
        let session = URLSession(configuration: config, delegate: delegate, delegateQueue: nil)
        defer { session.invalidateAndCancel() }

        var currentURL = initialURL
        for _ in 0..<4 {
            // 先尝试 HEAD（参考 PiliPlus UrlUtils.parseRedirectUrl），失败时退回 GET
            var next = await fetchRedirectLocation(url: currentURL, method: "HEAD", session: session)
            if next == nil {
                next = await fetchRedirectLocation(url: currentURL, method: "GET", session: session)
            }
            if let next {
                if case .bvid(let bvid) = parse(next.absoluteString) {
                    return bvid
                }
                if next == currentURL { break }
                currentURL = next
            } else {
                break
            }
        }
        return nil
    }

    private static func fetchRedirectLocation(url: URL, method: String, session: URLSession) async -> URL? {
        var request = URLRequest(url: url)
        request.httpMethod = method
        request.setValue(BilibiliConstants.pcUserAgent, forHTTPHeaderField: "User-Agent")
        guard let (_, response) = try? await session.data(for: request),
              let http = response as? HTTPURLResponse else {
            return nil
        }
        if let location = http.value(forHTTPHeaderField: "Location") ?? http.value(forHTTPHeaderField: "location") {
            if let absolute = URL(string: location, relativeTo: url)?.absoluteURL {
                return absolute
            }
        }
        if let finalURL = http.url, finalURL != url {
            return finalURL
        }
        return nil
    }

    private final class NoRedirectDelegate: NSObject, URLSessionTaskDelegate, @unchecked Sendable {
        func urlSession(
            _ session: URLSession,
            task: URLSessionTask,
            willPerformHTTPRedirection response: HTTPURLResponse,
            newRequest request: URLRequest,
            completionHandler: @escaping (URLRequest?) -> Void
        ) {
            completionHandler(nil)
        }
    }
}

// MARK: - 剪贴板视频探测控制器（每个前台周期至多触发一次；冷启动或下拉刷新后旧剪贴板不再保留）

@MainActor
@Observable
final class ClipboardVideoMonitor {
    /// 当前需要在 Today 顶部呈现的剪贴板识别视频。
    var detectedVideo: Video? = nil
    /// 用于驱动 Today 顶部新识别视频的浮现过渡动画。
    var appearanceGeneration: Int = 0

    private static let persistedChangeCountKey = "iPili.clipboard.lastHandledChangeCount"

    @ObservationIgnored private var hasCheckedColdStart = false
    @ObservationIgnored private var didEnterBackground = false
    /// 本次前台周期是否已经执行过一次剪贴板识别（严格保证一个前台周期至多一次）。
    @ObservationIgnored private var hasCheckedInCurrentForegroundCycle = false
    /// 本次回前台时若不在 Today，则记为待补检；首次切回 Today 时触发一次后立即清空。
    @ObservationIgnored private var pendingCheckOnReturningToToday = false
    @ObservationIgnored private var lastProcessedChangeCount: Int? = nil
    @ObservationIgnored private var lastResolvedBVID: String? = nil
    @ObservationIgnored private var activeTask: Task<Void, Never>? = nil

    init() {
        // 读取跨冷启动持久化的已处理 changeCount，保证关后台冷启动后旧剪贴板内容不会再次滞留显示
        if UserDefaults.standard.object(forKey: Self.persistedChangeCountKey) != nil {
            lastProcessedChangeCount = UserDefaults.standard.integer(forKey: Self.persistedChangeCountKey)
        }
    }

    /// 供 Today 首次出现时调用：仅触发一次冷启动检测。
    func handleTodayColdStartIfNeeded(repository: any VideoRepository) {
        guard !hasCheckedColdStart else { return }
        hasCheckedColdStart = true
        hasCheckedInCurrentForegroundCycle = true
        pendingCheckOnReturningToToday = false
        triggerClipboardCheck(repository: repository)
    }

    /// 监听全局 `scenePhase` 变迁：
    /// - 仅在真正进入 `.background` 后重新回到 `.active` 时开启新的前台周期；
    /// - 若回前台时已在 Today，立即触发本周期唯一一次识别；
    /// - 若回前台时不在 Today，则记为待补检，待本周期内首次返回 Today 时触发（一个前台周期仍至多一次）。
    func handleScenePhaseChange(
        _ newPhase: ScenePhase,
        isCurrentlyOnToday: Bool,
        repository: any VideoRepository
    ) {
        switch newPhase {
        case .background:
            didEnterBackground = true
        case .active:
            guard didEnterBackground else { return }
            didEnterBackground = false
            hasCheckedInCurrentForegroundCycle = false
            if isCurrentlyOnToday {
                pendingCheckOnReturningToToday = false
                hasCheckedInCurrentForegroundCycle = true
                triggerClipboardCheck(repository: repository)
            } else {
                pendingCheckOnReturningToToday = true
            }
        case .inactive:
            break
        @unknown default:
            break
        }
    }

    /// 供 RootView 在用户切回 Today 或关闭播放器回到 Today 时调用：
    /// 若本次前台周期尚未识别且存在待补检标记，则触发本周期唯一一次剪贴板识别。
    func handleReturnedToTodayIfNeeded(repository: any VideoRepository) {
        guard pendingCheckOnReturningToToday, !hasCheckedInCurrentForegroundCycle else { return }
        pendingCheckOnReturningToToday = false
        hasCheckedInCurrentForegroundCycle = true
        triggerClipboardCheck(repository: repository)
    }

    /// 首页下拉刷新时将已识别的剪贴板卡片一并刷新走，不再始终保留。
    func clearOnRefresh() {
        activeTask?.cancel()
        activeTask = nil
        lastResolvedBVID = nil
        if detectedVideo != nil {
            withAnimation(.timingCurve(0.22, 1.0, 0.36, 1.0, duration: 0.3)) {
                detectedVideo = nil
            }
        }
    }

    func dismissDetectedVideo() {
        withAnimation(.timingCurve(0.22, 1.0, 0.36, 1.0, duration: 0.35)) {
            detectedVideo = nil
        }
    }

    private func recordProcessedChangeCount(_ count: Int) {
        lastProcessedChangeCount = count
        UserDefaults.standard.set(count, forKey: Self.persistedChangeCountKey)
    }

    private func triggerClipboardCheck(repository: any VideoRepository) {
        #if os(iOS) || os(macOS)
        #if os(iOS)
        let pasteboard = UIPasteboard.general
        let currentCount = pasteboard.changeCount
        if lastProcessedChangeCount == currentCount {
            return
        }
        let hasStrings = pasteboard.hasStrings
        let hasURLs = pasteboard.hasURLs
        guard hasStrings || hasURLs else {
            activeTask?.cancel()
            activeTask = nil
            recordProcessedChangeCount(currentCount)
            return
        }
        // 有些分享入口只写入 URL 类型，即使剪贴板没有纯文本也可以解析。
        let rawText = (hasStrings ? pasteboard.string : nil)
            ?? (hasURLs ? pasteboard.url?.absoluteString : nil)
        #else
        let pasteboard = NSPasteboard.general
        let currentCount = pasteboard.changeCount
        if lastProcessedChangeCount == currentCount {
            return
        }
        let rawText = pasteboard.string(forType: .string) ?? pasteboard.string(forType: .URL)
        #endif

        activeTask?.cancel()
        activeTask = nil

        guard let rawText else { return }
        let parsed = BilibiliLinkParser.parse(rawText)
        guard parsed != .none else {
            recordProcessedChangeCount(currentCount)
            return
        }

        activeTask = Task { [weak self] in
            guard let bvid = await BilibiliLinkParser.resolveBVID(from: rawText) else { return }
            guard !Task.isCancelled, let self else { return }
            if self.detectedVideo?.bvid == bvid && self.lastResolvedBVID == bvid {
                self.recordProcessedChangeCount(currentCount)
                return
            }
            guard let video = try? await repository.videoDetail(bvid: bvid) else { return }
            guard !Task.isCancelled, pasteboard.changeCount == currentCount else { return }
            self.recordProcessedChangeCount(currentCount)
            self.lastResolvedBVID = bvid
            // 非线性缓动动画：Today 现有视频平滑下移，剪贴板视频以渐变+模糊+放大浮现于首位
            withAnimation(.timingCurve(0.16, 1.0, 0.3, 1.0, duration: 0.62)) {
                self.detectedVideo = video
                self.appearanceGeneration &+= 1
            }
        }
        #endif
    }
}
