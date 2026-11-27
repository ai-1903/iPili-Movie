//
//  Models.swift
//  iPili
//
//  纯数据模型。字段全部由数据层提供，界面只读取，不写死任何内容。
//

import Foundation

/// UP 主 / 评论作者。`avatarAsset` 为 nil 时界面回退到系统图标。
nonisolated struct Person: Hashable, Sendable {
    let id: String
    let name: String
    /// 本地资源名；接入真实服务后可替换为远程 URL。
    let avatarAsset: String?
}

nonisolated struct Video: Identifiable, Hashable, Sendable {
    let id: String
    let title: String
    /// 本地封面资源名；nil 表示缺失封面。
    let coverAsset: String?
    let uploader: Person
    let duration: TimeInterval
    let summary: String
    let playCount: Int
    let danmakuCount: Int
    let publishedAt: Date
    /// 播放资源地址；nil 表示当前没有可用资源。
    let playbackURL: URL?
}

nonisolated struct Comment: Identifiable, Hashable, Sendable {
    let id: String
    let author: Person
    let body: String
    let postedAt: Date
}

/// 全局导航路由。所有页面用视频 ID 关联同一份数据。
nonisolated enum AppRoute: Hashable, Sendable {
    case video(Video.ID)
    case comments(Video.ID)
    case related(Video.ID)
}
