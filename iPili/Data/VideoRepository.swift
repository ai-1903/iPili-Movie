//
//  VideoRepository.swift
//  iPili
//
//  数据读取与界面分离的替换点。方法与 PiliPlus 的接口一一对应：
//  推荐 / 搜索 / 视频详情 / UP 名片 / 互动关系 / 播放信息 / 相关视频（游标）/ 评论（游标）。
//

import SwiftUI

nonisolated enum RepositoryError: Error, Sendable {
    case notFound
}

nonisolated protocol VideoRepository: Sendable {
    func recommendedVideos() async throws -> [Video]
    func searchVideos(matching query: String) async throws -> [Video]
    func videoDetail(bvid: String) async throws -> Video
    func memberCard(mid: Int) async throws -> MemberCard
    func videoRelation(bvid: String) async throws -> VideoRelation
    func playInfo(bvid: String) async throws -> PlayInfo
    func relatedVideos(bvid: String, cursor: Int) async throws -> Page<Video>
    func replies(bvid: String, cursor: Int) async throws -> Page<Reply>
}

/// 本地示例数据实现，模拟器运行与 Preview 共用。
nonisolated struct SampleVideoRepository: VideoRepository {
    private static let relatedPageSize = 4
    private static let replyPageSize = 6

    func recommendedVideos() async throws -> [Video] { SampleData.videos }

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

    func playInfo(bvid: String) async throws -> PlayInfo {
        PlayInfo(url: SampleData.playbackURL(for: bvid), quality: 80,
                 acceptQuality: [80, 64, 32], acceptDesc: ["1080P 高清", "720P 清晰", "480P 流畅"],
                 subtitles: SampleData.subtitles)
    }

    func relatedVideos(bvid: String, cursor: Int) async throws -> Page<Video> {
        let all = SampleData.videos
        guard let index = all.firstIndex(where: { $0.bvid == bvid }) else { throw RepositoryError.notFound }
        let ordered = (1..<all.count).map { all[(index + $0) % all.count] }
        if cursor > 0 { try await Task.sleep(for: .milliseconds(400)) }   // 模拟网络，便于观察加载更多
        let slice = Array(ordered.dropFirst(cursor).prefix(Self.relatedPageSize))
        let next = cursor + slice.count
        return Page(items: slice, next: next, isEnd: next >= ordered.count)
    }

    func replies(bvid: String, cursor: Int) async throws -> Page<Reply> {
        let all = SampleData.replies[bvid] ?? []
        if cursor > 0 { try await Task.sleep(for: .milliseconds(400)) }
        let slice = Array(all.dropFirst(cursor).prefix(Self.replyPageSize))
        let next = cursor + slice.count
        return Page(items: slice, next: next, isEnd: next >= all.count, allCount: all.count)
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
