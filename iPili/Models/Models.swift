//
//  Models.swift
//  iPili
//
//  纯数据模型。字段名与取值刻意对齐 PiliPlus 的接口模型
//  （VideoDetailData / VideoStat / MemberCardInfoData / VideoRelation /
//  ReplyItemModel / PlayUrlModel / Subtitle），接入真实接口时只需做 JSON 解码。
//

import Foundation

/// 对应 `Owner`（mid / name / face）。`face` 为本地资源名，接入后换成 URL。
nonisolated struct Owner: Hashable, Sendable {
    let mid: Int
    let name: String
    let face: String?
}

/// 对应 `VideoStat`。
nonisolated struct VideoStat: Hashable, Sendable {
    var view: Int
    var danmaku: Int
    var reply: Int
    var favorite: Int
    var coin: Int
    var share: Int
    var like: Int
}

nonisolated struct Dimension: Hashable, Sendable {
    let width: Int
    let height: Int
}

/// 对应 `VideoDetailData`（以及推荐 / 相关视频条目）。`pubdate` 为秒级时间戳，`duration` 为秒。
nonisolated struct Video: Identifiable, Hashable, Sendable {
    let bvid: String
    let aid: Int
    let cid: Int
    /// 封面（接口字段 `pic`）。nil 表示缺失封面。
    let pic: String?
    let title: String
    let pubdate: Int
    let desc: String
    let duration: Int
    let owner: Owner
    let stat: VideoStat
    let dimension: Dimension

    var id: String { bvid }
    var publishedAt: Date { Date(timeIntervalSince1970: TimeInterval(pubdate)) }
}

/// 对应 `MemberCardInfoData`（card + follower + archive_count）。
nonisolated struct MemberCard: Hashable, Sendable {
    let mid: Int
    let name: String
    let face: String?
    let follower: Int
    let archiveCount: Int
}

/// 对应 `VideoRelation`：当前登录态与视频的互动关系（游客均为 false / 0）。
nonisolated struct VideoRelation: Hashable, Sendable {
    var attention = false
    var favorite = false
    var like = false
    var dislike = false
    var coin = 0
}

/// 对应 `Subtitle` 及字幕 body（from / to / content）。
nonisolated struct SubtitleCue: Hashable, Sendable {
    let from: Double
    let to: Double
    let content: String
}

nonisolated struct Subtitle: Identifiable, Hashable, Sendable {
    let id: Int
    let lan: String
    let lanDoc: String
    let cues: [SubtitleCue]
}

/// 对应 `PlayUrlModel`：播放地址 + 可选清晰度（accept_quality / accept_description）+ 字幕。
nonisolated struct PlayInfo: Sendable {
    let url: URL?
    let quality: Int
    let acceptQuality: [Int]
    let acceptDesc: [String]
    let subtitles: [Subtitle]

    func desc(for quality: Int) -> String {
        guard let i = acceptQuality.firstIndex(of: quality), acceptDesc.indices.contains(i) else { return "" }
        return acceptDesc[i]
    }
}

/// 对应 `ReplyMember` / `ReplyContent` / `ReplyItemModel`。
nonisolated struct ReplyMember: Hashable, Sendable {
    let mid: String
    let uname: String
    let avatar: String?
}

nonisolated struct ReplyContent: Hashable, Sendable {
    let message: String
}

nonisolated struct Reply: Identifiable, Hashable, Sendable {
    let rpid: Int
    let ctime: Int
    let like: Int
    let member: ReplyMember
    let content: ReplyContent

    var id: Int { rpid }
    var postedAt: Date { Date(timeIntervalSince1970: TimeInterval(ctime)) }
}

/// 游标分页，对应接口的 cursor（next / is_end）。
nonisolated struct Page<Item: Sendable>: Sendable {
    let items: [Item]
    let next: Int
    let isEnd: Bool
    /// 评论总数（cursor.all_count）；其他列表为 nil。
    var allCount: Int? = nil
}

nonisolated enum AppRoute: Hashable, Sendable {
    case video(Video.ID)
}
