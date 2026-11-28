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

    private var pipRoute: VideoHistoryEntry?
    @ObservationIgnored private var pipPlayback: PlayerController?
    @ObservationIgnored private var pipRestorationCompletion: (@Sendable (Bool) -> Void)?
    private(set) var presentationGeneration = 0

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
        stack = [VideoHistoryEntry(bvid: video.bvid, title: video.title)]
    }

    func open(bvid: String, title: String) {
        stack = [VideoHistoryEntry(bvid: bvid, title: title)]
    }

    func openPGC(seasonID: Int?, episodeID: Int, title: String, season: PGCSeason? = nil) {
        stack = [
            VideoHistoryEntry(
                bvid: "ep:\(episodeID)",
                title: title,
                pgcContext: PGCPlaybackContext(seasonID: seasonID, episodeID: episodeID, season: season)
            )
        ]
    }

    func open(_ entry: HistoryEntry) {
        guard let key = entry.playbackKey else { return }
        stack = [VideoHistoryEntry(bvid: key.video.bvid, title: entry.title,
                                   resume: key, resumeSeconds: entry.resumeSeconds)]
    }

    func openLocalDownload(title: String, bvid: String, url: URL) {
        stack = [VideoHistoryEntry(bvid: bvid, title: title, localFileURL: url)]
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
    }

    /// 跳回路径中指定的历史视频。
    func pop(to entry: VideoHistoryEntry) {
        guard let index = stack.firstIndex(of: entry) else { return }
        stack = Array(stack.prefix(index + 1))
    }

    func dismiss() {
        stack.removeAll()
    }
}
