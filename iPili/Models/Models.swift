//
//  Models.swift
//  iPili
//
//  纯数据模型。字段名与取值对齐 PiliPlus 的接口模型
//  （VideoDetailData / VideoStat / MemberCardInfoData / VideoRelation /
//  ReplyItemModel / PlayUrlModel / Subtitle / DanmakuElem）。
//

import Foundation

/// 认证类型（黄色闪电=个人认证，蓝色闪电=机构/官方认证）。
nonisolated enum OfficialVerifyKind: Hashable, Sendable {
    case none
    case personalYellow
    case organizationBlue

    init(role: Int? = nil, type: Int? = nil) {
        if let role {
            switch role {
            case 1, 2, 7: self = .personalYellow; return
            case 3, 4, 5, 6, 9: self = .organizationBlue; return
            default: break
            }
        }
        if let type {
            switch type {
            case 0: self = .personalYellow; return
            case 1: self = .organizationBlue; return
            default: break
            }
        }
        self = .none
    }
}

/// 对应 `Owner`（mid / name / face）。`face` 支持网络 URL 或本地 Asset 名。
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

/// 对应分 P 信息 `PageItem`（cid / page / part / duration / first_frame）。
nonisolated struct VideoPage: Identifiable, Hashable, Sendable {
    let cid: Int
    let page: Int
    let part: String
    let duration: Int
    var firstFrame: String? = nil

    var id: Int { cid }
}

/// 对应 UP 主合集分集 `ugc_season.sections[].episodes[]`。
nonisolated struct UGCSeasonEpisode: Identifiable, Hashable, Sendable {
    let bvid: String
    let aid: Int
    let cid: Int
    let title: String
    let cover: String?
    let duration: Int

    var id: String { "\(bvid)#\(cid)" }
}

nonisolated struct UGCSeasonSection: Identifiable, Hashable, Sendable {
    let id: Int
    let title: String
    let episodes: [UGCSeasonEpisode]
}

/// 对应合作视频成员 `staff[]`（参照 PiliPlus `Staff`）。
nonisolated struct VideoStaff: Identifiable, Hashable, Sendable {
    let mid: Int
    /// 合作职责，如「UP主」「参演」「后期」「配音」。
    let title: String
    let name: String
    let face: String?
    let follower: Int
    var isVIP: Bool = false
    var officialVerify: OfficialVerifyKind = .none

    var id: Int { mid }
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
    var stat: VideoStat
    let dimension: Dimension
    var pages: [VideoPage] = []
    var ugcSeasonTitle: String? = nil
    var ugcSeasonEpisodes: [UGCSeasonEpisode] = []
    var ugcSeasonSections: [UGCSeasonSection] = []
    /// 合作视频成员列表（非合作视频为空）。
    var staff: [VideoStaff] = []

    var id: String { bvid }
    var publishedAt: Date? {
        guard pubdate > 0 else { return nil }
        return Date(timeIntervalSince1970: TimeInterval(pubdate))
    }
}

/// 对应 `MemberCardInfoData`（card + follower + archive_count + officialVerify）。
nonisolated struct MemberCard: Hashable, Sendable {
    let mid: Int
    let name: String
    let face: String?
    let follower: Int
    let archiveCount: Int
    var officialVerify: OfficialVerifyKind = .none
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
    var url: URL? = nil
    var cues: [SubtitleCue] = []
}

/// DASH 单条音/视频轨道描述（对应 B 站 playurl `dash.video` / `dash.audio`）。
nonisolated struct DashMediaStream: Hashable, Sendable {
    let id: Int
    let url: URL
    let backupURLs: [URL]
    let bandwidth: Int
    let codecs: String
    let width: Int
    let height: Int
    let frameRate: String
    let initRange: String
    let indexRange: String
    let mimeType: String

    var allURLs: [URL] {
        var list = [url]
        for b in backupURLs where !list.contains(b) { list.append(b) }
        return list
    }
}

/// DASH 音视频分离播放源（可桥接为虚拟 HLS fMP4 给 AVPlayer 原生播放，也可无损封装为本地 MP4）。
nonisolated struct DashPlaybackSource: Hashable, Sendable {
    let durationSeconds: Double
    let video: DashMediaStream
    let audio: DashMediaStream?
}

/// 对应 `PlayUrlModel`：播放地址 + 备用地址 + 可选清晰度（accept_quality / accept_description）+ 字幕 + DASH 源。
nonisolated struct PlayInfo: Sendable {
    let url: URL?
    var backupURLs: [URL] = []
    var cid: Int = 0
    let quality: Int
    let acceptQuality: [Int]
    let acceptDesc: [String]
    var subtitles: [Subtitle]
    var dash: DashPlaybackSource? = nil
    var chapterSkips: [SponsorSegment] = []

    var candidateURLs: [URL] {
        var result: [URL] = []
        if let url { result.append(url) }
        for backup in backupURLs where !result.contains(backup) {
            result.append(backup)
        }
        return result
    }

    func desc(for quality: Int) -> String {
        guard let i = acceptQuality.firstIndex(of: quality), acceptDesc.indices.contains(i) else { return "" }
        return acceptDesc[i]
    }
}

/// 评论排序方式（对应 `/x/v2/reply/main` 的 `mode` 参数）。
nonisolated enum ReplySortMode: Int, Codable, CaseIterable, Identifiable, Hashable, Sendable {
    case hot = 3
    case latest = 2

    var id: Int { rawValue }
    var title: String {
        switch self {
        case .hot: return "最热"
        case .latest: return "最新"
        }
    }
}

/// 对应 `ReplyMember` / `ReplyContent` / `ReplyItemModel`。
nonisolated struct ReplyMember: Hashable, Sendable {
    let mid: String
    let uname: String
    let avatar: String?
    var isVIP: Bool = false
    var officialVerify: OfficialVerifyKind = .none
}

/// 评论正文中的跳转链接元信息（对应 B 站评论接口 `content.jump_url`）。
nonisolated struct ReplyJumpLink: Hashable, Sendable {
    let key: String
    let title: String
    let url: URL?
    let isWordSearch: Bool
}

nonisolated struct ReplyContent: Hashable, Sendable {
    let message: String
    var emotes: [String: URL] = [:]
    var pictures: [URL] = []
    var jumpURLs: [String: ReplyJumpLink] = [:]
}

nonisolated struct Reply: Identifiable, Hashable, Sendable {
    let rpid: Int
    let ctime: Int
    var like: Int
    let member: ReplyMember
    let content: ReplyContent
    var location: String? = nil
    var subReplyCount: Int = 0
    var previewReplies: [Reply] = []
    var isLiked: Bool = false
    var dialogID: Int? = nil
    var parentRPID: Int? = nil

    var id: Int { rpid }
    var postedAt: Date { Date(timeIntervalSince1970: TimeInterval(ctime)) }
}

/// 弹幕类型（对应 `DanmakuElem.mode`）。
nonisolated enum DanmakuMode: Int, Hashable, Sendable {
    case scroll = 1
    case bottom = 4
    case top = 5
    case reverse = 6

    init(rawMode: Int) {
        switch rawMode {
        case 4: self = .bottom
        case 5: self = .top
        case 6: self = .reverse
        default: self = .scroll
        }
    }
}

/// 单条弹幕（对应 Protobuf `DanmakuElem`）。
nonisolated struct DanmakuItem: Identifiable, Hashable, Sendable {
    let id: Int64
    let progressMs: Int
    let mode: DanmakuMode
    let fontSize: Int
    let colorRGB: UInt32
    let content: String
    let weight: Int
    let pool: Int
    var colorful: Int = 0

    var progressSeconds: Double { Double(progressMs) / 1000.0 }
    var isVIPColorful: Bool { colorful == 60001 }
}

/// 游标分页，对应接口的 cursor（next / nextOffset / is_end）。
nonisolated struct Page<Item: Sendable>: Sendable {
    let items: [Item]
    let next: Int
    let isEnd: Bool
    var nextOffset: String? = nil
    /// 评论总数（cursor.all_count）；其他列表为 nil。
    var allCount: Int? = nil
}

nonisolated enum AppRoute: Hashable, Sendable {
    case video(Video.ID)
}
