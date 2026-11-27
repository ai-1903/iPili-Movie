//
//  VideoRepository.swift
//  iPili
//
//  数据读取与界面分离的替换点。方法与 PiliPlus 的接口一一对应：
//  推荐 / 搜索 / 视频详情 / UP 名片 / 互动关系 / 播放信息 / 字幕 / 弹幕 / 相关视频 / 评论。
//

import SwiftUI

nonisolated enum RepositoryError: Error, Sendable {
    case notFound
}

nonisolated protocol VideoRepository: Sendable {
    func recommendedVideos(page: Int) async throws -> [Video]
    func searchVideos(matching query: String) async throws -> [Video]
    func videoDetail(bvid: String) async throws -> Video
    func memberCard(mid: Int) async throws -> MemberCard
    func videoRelation(bvid: String) async throws -> VideoRelation
    func playInfo(bvid: String, cid: Int, quality: Int?) async throws -> PlayInfo
    func subtitleCues(from url: URL) async throws -> [SubtitleCue]
    func danmakuSegment(cid: Int, segmentIndex: Int) async throws -> [DanmakuItem]
    func relatedVideos(bvid: String, cursor: Int) async throws -> Page<Video>
    func replies(aid: Int, bvid: String, sort: ReplySortMode, cursor: Int, nextOffset: String?) async throws -> Page<Reply>
    func subReplies(aid: Int, rootRPID: Int, page: Int) async throws -> Page<Reply>
}

/// 本地示例数据实现，Preview 与 UI 测试（`-useSampleData`）共用。
nonisolated struct SampleVideoRepository: VideoRepository {
    private static let relatedPageSize = 4
    private static let replyPageSize = 6

    func recommendedVideos(page: Int) async throws -> [Video] {
        page == 1 ? SampleData.videos : []
    }

    func searchVideos(matching query: String) async throws -> [Video] {
        let key = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !key.isEmpty else { return [] }
        return SampleData.videos.filter {
            $0.title.localizedCaseInsensitiveContains(key) || $0.owner.name.localizedCaseInsensitiveContains(key)
        }
    }

    func videoDetail(bvid: String) async throws -> Video {
        guard let video = SampleData.videos.first(where: { $0.bvid == bvid }) else { throw RepositoryError.notFound }
        return video
    }

    func memberCard(mid: Int) async throws -> MemberCard {
        guard let card = SampleData.memberCards[mid] else { throw RepositoryError.notFound }
        return card
    }

    func videoRelation(bvid: String) async throws -> VideoRelation { VideoRelation() }

    func playInfo(bvid: String, cid: Int, quality: Int?) async throws -> PlayInfo {
        PlayInfo(
            url: SampleData.playbackURL(for: bvid),
            cid: cid,
            quality: quality ?? 80,
            acceptQuality: [80, 64, 32],
            acceptDesc: ["1080P 高清", "720P 清晰", "480P 流畅"],
            subtitles: SampleData.subtitles
        )
    }

    func subtitleCues(from url: URL) async throws -> [SubtitleCue] { [] }

    func danmakuSegment(cid: Int, segmentIndex: Int) async throws -> [DanmakuItem] {
        guard segmentIndex == 1 else { return [] }
        return [
            DanmakuItem(id: 1, progressMs: 1000, mode: .scroll, fontSize: 25, colorRGB: 0xFFFFFF, content: "前方高能", weight: 5, pool: 0),
            DanmakuItem(id: 2, progressMs: 2500, mode: .top, fontSize: 25, colorRGB: 0xFFD700, content: "画面好有质感", weight: 5, pool: 0),
            DanmakuItem(id: 3, progressMs: 4200, mode: .scroll, fontSize: 25, colorRGB: 0xFFFFFF, content: "太治愈了", weight: 5, pool: 0),
        ]
    }

    func relatedVideos(bvid: String, cursor: Int) async throws -> Page<Video> {
        let all = SampleData.videos
        guard let index = all.firstIndex(where: { $0.bvid == bvid }) else { throw RepositoryError.notFound }
        let ordered = (1..<all.count).map { all[(index + $0) % all.count] }
        if cursor > 0 { try await Task.sleep(for: .milliseconds(400)) }
        let slice = Array(ordered.dropFirst(cursor).prefix(Self.relatedPageSize))
        let next = cursor + slice.count
        return Page(items: slice, next: next, isEnd: next >= ordered.count)
    }

    func replies(aid: Int, bvid: String, sort: ReplySortMode, cursor: Int, nextOffset: String?) async throws -> Page<Reply> {
        let all = SampleData.replies[bvid] ?? []
        let sorted = sort == .latest ? all.sorted { $0.ctime > $1.ctime } : all
        if cursor > 0 { try await Task.sleep(for: .milliseconds(400)) }
        let slice = Array(sorted.dropFirst(cursor).prefix(Self.replyPageSize))
        let next = cursor + slice.count
        return Page(items: slice, next: next, isEnd: next >= sorted.count, allCount: sorted.count)
    }

    func subReplies(aid: Int, rootRPID: Int, page: Int) async throws -> Page<Reply> {
        guard page == 1 else { return Page(items: [], next: page, isEnd: true) }
        let sample = [
            Reply(
                rpid: rootRPID * 10 + 1,
                ctime: Int(Date().timeIntervalSince1970 - 1800),
                like: 5,
                member: ReplyMember(mid: "101", uname: "阿月", avatar: "avatar_01"),
                content: ReplyContent(message: "同感，这段氛围感拉满了！")
            ),
            Reply(
                rpid: rootRPID * 10 + 2,
                ctime: Int(Date().timeIntervalSince1970 - 900),
                like: 2,
                member: ReplyMember(mid: "106", uname: "代码与咖啡", avatar: "avatar_05"),
                content: ReplyContent(message: "谢谢支持，后面会继续更新的。")
            ),
        ]
        return Page(items: sample, next: 2, isEnd: true, allCount: sample.count)
    }
}

private struct VideoRepositoryKey: EnvironmentKey {
    static let defaultValue: any VideoRepository = SampleVideoRepository()
}

extension EnvironmentValues {
    var videoRepository: any VideoRepository {
        get { self[VideoRepositoryKey.self] }
        set { self[VideoRepositoryKey.self] = newValue }
    }
}
