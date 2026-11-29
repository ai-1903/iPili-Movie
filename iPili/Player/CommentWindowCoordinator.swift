//
//  CommentWindowCoordinator.swift
//  iPili
//
//  跨窗口评论协同层（iPadOS 与 macOS 共享协议，按平台区分窗口生命周期边界）：
//  - iPadOS（.followActivePlayer）：单评论窗口，切换视频时原地刷新内容，退出播放器或旋回竖屏时自动关闭；
//  - macOS（.independentPerVideo）：预留按视频 ID 独立开窗的生命周期，不强制原地替换或自动关闭。
//

import Foundation
import Observation

enum VideoCommentsWindow {
    static let sceneID = "comment-window"
    /// iPadOS 单评论窗口固定标识：确保 `openWindow` / `dismissWindow` 始终定位同一窗口并在切视频时原地刷新。
    static let sharedIPadSceneValue = "__active_ipad_player__"

    enum BehaviorMode: Sendable {
        /// iPadOS：跟随主播放器原地刷新，离开播放器或切回竖屏时自动关闭。
        case followActivePlayer
        /// macOS：每个视频可独立开窗，不受主播放器切视频/退出自动关闭约束。
        case independentPerVideo
    }

    static var platformBehavior: BehaviorMode {
        #if os(macOS)
        return .independentPerVideo
        #else
        return .followActivePlayer
        #endif
    }

    static func windowValue(for bvid: String) -> String {
        switch platformBehavior {
        case .followActivePlayer:
            return sharedIPadSceneValue
        case .independentPerVideo:
            return bvid
        }
    }
}

struct ActivePlayerCommentContext: Equatable {
    var video: Video
    var currentPage: Int?
    var relation: VideoRelation
}

struct CommentWindowOpenVideoRequest: Equatable {
    let id = UUID()
    let bvid: String
    let title: String
}

struct CommentWindowRelationSync: Equatable {
    let id = UUID()
    let bvid: String
    let relation: VideoRelation
    let stat: VideoStat
}

@MainActor
@Observable
final class CommentWindowCoordinator {
    /// 主播放器当前活跃视频的实时上下文（供 iPadOS 独立评论窗口原地跟随刷新）。
    var activeContext: ActivePlayerCommentContext?
    /// 当前存活的主窗口数量（仅 iPadOS 用于在主窗口全部关闭时自动退出孤立的评论窗口）。
    var activeMainWindowCount = 0
    /// iPadOS 独立评论窗口当前是否处于打开状态。
    var isFollowWindowOpen = false
    /// 评论窗口发起的「在主播放器中打开视频」请求。
    var pendingVideoOpenRequest: CommentWindowOpenVideoRequest?
    /// 评论窗口内完成点赞/点踩/投币/收藏后回写给主播放器的状态同步。
    var pendingRelationSync: CommentWindowRelationSync?

    @ObservationIgnored var currentTimeProvider: (() -> Double)?

    var currentPlaybackTime: Double {
        currentTimeProvider?() ?? 0
    }

    func registerMainWindow() {
        activeMainWindowCount += 1
    }

    func unregisterMainWindow() {
        activeMainWindowCount = max(0, activeMainWindowCount - 1)
        if activeMainWindowCount == 0 {
            clearActivePlayer()
        }
    }

    func updateActivePlayer(
        video: Video?,
        currentPage: Int?,
        relation: VideoRelation,
        currentTimeProvider: (() -> Double)? = nil
    ) {
        if let currentTimeProvider {
            self.currentTimeProvider = currentTimeProvider
        }
        guard let video else {
            activeContext = nil
            return
        }
        let next = ActivePlayerCommentContext(video: video, currentPage: currentPage, relation: relation)
        if activeContext != next {
            activeContext = next
        }
    }

    func clearActivePlayer() {
        activeContext = nil
        currentTimeProvider = nil
    }

    func requestOpenVideo(bvid: String, title: String) {
        pendingVideoOpenRequest = CommentWindowOpenVideoRequest(bvid: bvid, title: title)
    }

    func publishRelationUpdate(for video: Video, relation: VideoRelation) {
        if activeContext?.video.bvid == video.bvid {
            activeContext = ActivePlayerCommentContext(
                video: video,
                currentPage: activeContext?.currentPage,
                relation: relation
            )
        }
        pendingRelationSync = CommentWindowRelationSync(
            bvid: video.bvid,
            relation: relation,
            stat: video.stat
        )
    }
}
