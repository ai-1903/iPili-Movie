//
//  VideoRepository.swift
//  iPili
//
//  数据读取与界面分离的替换点：后续接入真实推荐、搜索、评论和播放地址时，
//  只需提供新的 `VideoRepository` 实现并注入 Environment。
//

import SwiftUI

nonisolated enum RepositoryError: Error, Sendable {
    case notFound
}

nonisolated protocol VideoRepository: Sendable {
    func recommendedVideos() async throws -> [Video]
    func searchVideos(matching query: String) async throws -> [Video]
    func video(id: Video.ID) async throws -> Video
    func comments(forVideoID id: Video.ID) async throws -> [Comment]
    func relatedVideos(toVideoID id: Video.ID) async throws -> [Video]
}

/// 本地示例数据实现，模拟器运行与 Preview 共用。
nonisolated struct SampleVideoRepository: VideoRepository {
    func recommendedVideos() async throws -> [Video] { SampleData.videos }

    func searchVideos(matching query: String) async throws -> [Video] {
        let key = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !key.isEmpty else { return [] }
        return SampleData.videos.filter {
            $0.title.localizedCaseInsensitiveContains(key)
                || $0.uploader.name.localizedCaseInsensitiveContains(key)
        }
    }

    func video(id: Video.ID) async throws -> Video {
        guard let video = SampleData.videos.first(where: { $0.id == id }) else { throw RepositoryError.notFound }
        return video
    }

    func comments(forVideoID id: Video.ID) async throws -> [Comment] {
        SampleData.comments[id] ?? []
    }

    func relatedVideos(toVideoID id: Video.ID) async throws -> [Video] {
        let all = SampleData.videos
        guard let index = all.firstIndex(where: { $0.id == id }) else { throw RepositoryError.notFound }
        // 从当前视频之后依次取其余视频，保证关联稳定且不含自身。
        return (1..<all.count).map { all[(index + $0) % all.count] }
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
