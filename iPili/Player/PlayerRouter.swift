//
//  PlayerRouter.swift
//  iPili
//
//  管理播放器的多层级视频栈，支持普通稿件、历史续播、离线本地文件与 PGC 番剧/影视播放。
//

import SwiftUI

struct PGCPlaybackContext: Hashable, Sendable {
    let seasonID: Int?
    let episodeID: Int
    let season: PGCSeason?
    /// 从浏览记录等入口进入时携带的续播秒数。
    var resumeSeconds: Int? = nil
}

struct VideoHistoryEntry: Identifiable, Hashable, Sendable {
    let id = UUID()
    let bvid: String
    let title: String
    var resume: PlaybackKey? = nil
    var resumeSeconds: Int? = nil
    var localFileURL: URL? = nil
    var pgcContext: PGCPlaybackContext? = nil
}

@Observable
@MainActor
final class PlayerRouter {
    /// 播放层级栈；非空时展示播放器，最后一个为当前视频。
    var stack: [VideoHistoryEntry] = []

    /// 通用连播队列：可供收藏夹、合集、订阅列表、稍后再看以及未来本地播放列表共享。
    let queue = PlaybackQueue()

    @ObservationIgnored private var replyVideos: [String: Task<Video, Error>] = [:]

    func replyVideo(bvid: String, repository: any VideoRepository) async throws -> Video {
        if let request = replyVideos[bvid] { return try await request.value }
        let request = Task { try await repository.videoDetail(bvid: bvid) }
        replyVideos[bvid] = request
        do {
            return try await request.value
        } catch {
            replyVideos[bvid] = nil
            throw error
        }
    }

    #if !os(macOS)
    private var pipRoute: VideoHistoryEntry?
    @ObservationIgnored private var pipPlayback: PlayerController?
    @ObservationIgnored private var pipRestorationCompletion: (@Sendable (Bool) -> Void)?
    #endif
    private(set) var presentationGeneration = 0

    #if !os(macOS)
    func suspendForPiP(_ controller: PlayerController, key: PlaybackKey?) {
        guard stack.count > 1, var route = current else { return }
        route.resume = key
        pipRoute = route
        pipPlayback = controller
        dismiss()
    }

    func restoreFromPiP(completion: @escaping @Sendable (Bool) -> Void) {
        guard var route = pipRoute, let playback = pipPlayback else {
            completion(isPresented)
            return
        }
        let seconds = playback.currentTime
        route.resumeSeconds = seconds.isFinite ? Int(max(0, seconds)) : nil
        pipRestorationCompletion = completion
        presentationGeneration += 1
        stack = [route]
    }

    var restoringPiPController: PlayerController? {
        current?.id == pipRoute?.id ? pipPlayback : nil
    }

    func completePiPRestoration() {
        guard restoringPiPController != nil else { return }
        let completion = pipRestorationCompletion
        pipRestorationCompletion = nil
        completion?(true)
    }

    func finishPiP() {
        if let playback = pipPlayback, restoringPiPController == nil {
            playback.historyRecorder.flush(.leaving)
            playback.pause()
        }
        pipRestorationCompletion?(false)
        pipRestorationCompletion = nil
        pipRoute = nil
        pipPlayback = nil
    }
    #endif

    var isPresented: Bool {
        get { !stack.isEmpty }
        set { if !newValue { stack.removeAll() } }
    }

    var current: VideoHistoryEntry? { stack.last }

    /// 当前视频之前的历史路径（用于左上角路径返回菜单）。
    var previousEntries: [VideoHistoryEntry] {
        stack.count > 1 ? Array(stack.dropLast()) : []
    }

    func open(_ video: Video) {
        queue.clear()
        stack = [VideoHistoryEntry(bvid: video.bvid, title: video.title)]
    }

    func open(bvid: String, title: String) {
        queue.clear()
        stack = [VideoHistoryEntry(bvid: bvid, title: title)]
    }

    func openPGC(
        seasonID: Int?, episodeID: Int, title: String,
        season: PGCSeason? = nil, resumeSeconds: Int? = nil
    ) {
        queue.clear()
        stack = [
            VideoHistoryEntry(
                bvid: "ep:\(episodeID)",
                title: title,
                pgcContext: PGCPlaybackContext(
                    seasonID: seasonID, episodeID: episodeID, season: season,
                    resumeSeconds: resumeSeconds
                )
            )
        ]
    }

    func open(_ entry: HistoryEntry) {
        if let key = entry.playbackKey {
            queue.clear()
            stack = [VideoHistoryEntry(bvid: key.video.bvid, title: entry.title,
                                       resume: key, resumeSeconds: entry.resumeSeconds)]
        } else if let episodeID = entry.pgcEpisodeID {
            // 番剧 / 影视：历史条目只给出 epid，由 PGC 播放路径补全季信息与分集列表。
            openPGC(seasonID: nil, episodeID: episodeID, title: entry.playbackTitle,
                    resumeSeconds: entry.resumeSeconds)
        }
    }

    func openLocalDownload(title: String, bvid: String, url: URL) {
        queue.clear()
        stack = [VideoHistoryEntry(bvid: bvid, title: title, localFileURL: url)]
    }

    /// 打开通用连播队列并从指定索引开始播放。
    func openQueue(
        title: String? = nil,
        source: PlaybackQueueSource,
        items: [PlaybackQueueItem],
        startIndex: Int = 0
    ) {
        guard !items.isEmpty else { return }
        queue.replace(title: title, source: source, items: items, startIndex: startIndex)
        guard let current = queue.currentItem else { return }
        stack = [Self.makeHistoryEntry(from: current)]
    }

    /// 跳转到当前队列中的指定条目。
    func playQueueItem(_ item: PlaybackQueueItem) {
        guard let target = queue.select(id: item.id) else { return }
        replaceCurrentWithQueueItem(target)
    }

    /// 自然播完当前条目后按顺序模式推进连播队列。
    @discardableResult
    func advanceQueueOnCompletion(mode: PlaybackOrderMode) -> PlaybackQueueAdvanceResult {
        let result = queue.advanceAfterCompletion(mode: mode)
        if case .play(let nextItem) = result {
            replaceCurrentWithQueueItem(nextItem)
        }
        return result
    }

    /// 手动切换队列下一条。
    @discardableResult
    func playNextInQueue(mode: PlaybackOrderMode) -> PlaybackQueueItem? {
        guard let nextItem = queue.stepNext(mode: mode) else { return nil }
        replaceCurrentWithQueueItem(nextItem)
        return nextItem
    }

    /// 手动切换队列上一条。
    @discardableResult
    func playPreviousInQueue(mode: PlaybackOrderMode) -> PlaybackQueueItem? {
        guard let prevItem = queue.stepPrevious(mode: mode) else { return nil }
        replaceCurrentWithQueueItem(prevItem)
        return prevItem
    }

    private func replaceCurrentWithQueueItem(_ item: PlaybackQueueItem) {
        let entry = Self.makeHistoryEntry(from: item)
        if stack.isEmpty {
            stack = [entry]
        } else {
            stack[stack.count - 1] = entry
        }
    }

    private static func makeHistoryEntry(from item: PlaybackQueueItem) -> VideoHistoryEntry {
        VideoHistoryEntry(
            bvid: item.bvid,
            title: item.title,
            localFileURL: item.localFileURL
        )
    }

    func push(_ video: Video) {
        stack.append(VideoHistoryEntry(bvid: video.bvid, title: video.title))
    }

    func push(bvid: String, title: String) {
        stack.append(VideoHistoryEntry(bvid: bvid, title: title))
    }

    /// 返回上一层级；若已在第一层则关闭播放器回到原列表。
    func pop() {
        guard !stack.isEmpty else { return }
        stack.removeLast()
        if stack.isEmpty {
            queue.clear()
        }
    }

    /// 跳回路径中指定的历史视频。
    func pop(to entry: VideoHistoryEntry) {
        guard let index = stack.firstIndex(of: entry) else { return }
        stack = Array(stack.prefix(index + 1))
    }

    func dismiss() {
        stack.removeAll()
        queue.clear()
    }

    /// 供画中画「返回播放页面」或回前台自动回归时无损还原视频栈。
    func restore(stack saved: [VideoHistoryEntry]) {
        guard !saved.isEmpty else { return }
        if stack.isEmpty {
            presentationGeneration += 1
        }
        if stack != saved {
            stack = saved
        }
    }
}
