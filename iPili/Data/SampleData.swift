//
//  SampleData.swift
//  iPili
//
//  集中的占位数据：短标题、多行长标题、不同长度的作者名与评论、
//  缺失封面、无播放资源、评论为空等样例。
//

import Foundation

nonisolated enum SampleData {
    private static func ago(_ seconds: TimeInterval) -> Date { Date(timeIntervalSinceNow: -seconds) }
    private static let hour: TimeInterval = 3600
    private static let day: TimeInterval = 86400

    static let sampleMediaURL = Bundle.main.url(forResource: "sample_clip", withExtension: "mp4")

    // MARK: People
    static let yue = Person(id: "p1", name: "阿月", avatarAsset: "avatar_01")
    static let cityLab = Person(id: "p2", name: "城市观察研究所官方频道·建筑与空间叙事", avatarAsset: "avatar_02")
    static let beans = Person(id: "p3", name: "豆子老师", avatarAsset: "avatar_03")
    static let sam = Person(id: "p4", name: "Sam", avatarAsset: nil)
    static let kitchen = Person(id: "p5", name: "深夜食堂研究员", avatarAsset: "avatar_04")
    static let coder = Person(id: "p6", name: "代码与咖啡", avatarAsset: "avatar_05")

    // MARK: Videos
    static let videos: [Video] = [
        Video(id: "v1", title: "夜骑", coverAsset: "cover_01", uploader: yue, duration: 95,
              summary: "凌晨两点的环湖路，只有风声和车轮声。",
              playCount: 128_000, danmakuCount: 2_310, publishedAt: ago(3 * hour), playbackURL: sampleMediaURL),
        Video(id: "v2",
              title: "【4K 修复】一口气看完城市建筑纪录片：从老城街巷到玻璃幕墙，十年间一座城市如何重新长出天际线（完整版合集，附制作幕后花絮）",
              coverAsset: "cover_02", uploader: cityLab, duration: 5_025,
              summary: "本片跟拍了十年间同一座城市的十二处地标，从拆迁、设计、施工到落成，并采访了建筑师、结构工程师与居民。\n\n章节：\n00:00 开场\n12:30 老城街巷\n48:10 玻璃幕墙的诞生\n1:20:00 天际线\n\n素材由开放档案馆授权，修复使用了逐帧降噪与色彩还原。",
              playCount: 3_480_000, danmakuCount: 56_200, publishedAt: ago(2 * day), playbackURL: sampleMediaURL),
        Video(id: "v3", title: "三分钟学会手冲咖啡", coverAsset: "cover_03", uploader: beans, duration: 188,
              summary: "水温、粉水比、闷蒸时间，一次讲清楚。",
              playCount: 45_300, danmakuCount: 612, publishedAt: ago(5 * day), playbackURL: sampleMediaURL),
        Video(id: "v4", title: "缺失封面示例：本地拍摄素材整理与归档的一些小技巧", coverAsset: nil, uploader: sam, duration: 742,
              summary: "用于检查封面缺失与作者头像缺失时的回退显示。",
              playCount: 980, danmakuCount: 12, publishedAt: ago(20 * day), playbackURL: sampleMediaURL),
        Video(id: "v5", title: "暂无播放资源的视频（用于验证播放不可用状态）", coverAsset: "cover_04", uploader: kitchen, duration: 321,
              summary: "该视频没有可用的播放资源，点击播放应展示明确的不可用状态并允许重试。",
              playCount: 7_204, danmakuCount: 88, publishedAt: ago(9 * hour), playbackURL: nil),
        Video(id: "v6", title: "咖啡馆里的白噪音 · 学习与工作 BGM", coverAsset: "cover_05", uploader: coder, duration: 3_600,
              summary: "适合写代码时循环播放的环境音。",
              playCount: 612_000, danmakuCount: 9_804, publishedAt: ago(40 * day), playbackURL: sampleMediaURL),
        Video(id: "v7", title: "一个人的厨房：二十分钟做完一周便当", coverAsset: "cover_06", uploader: kitchen, duration: 1_212,
              summary: "批量备菜、分装、冷冻与复热的完整流程。",
              playCount: 220_500, danmakuCount: 3_120, publishedAt: ago(1 * day), playbackURL: sampleMediaURL),
        Video(id: "v8", title: "SwiftUI 导航与搜索的原生写法", coverAsset: "cover_07", uploader: coder, duration: 905,
              summary: "TabView、NavigationStack 与 searchable 的组合方式。",
              playCount: 18_900, danmakuCount: 240, publishedAt: ago(6 * hour), playbackURL: sampleMediaURL),
        Video(id: "v9", title: "雨天的城市漫游", coverAsset: "cover_08", uploader: cityLab, duration: 436,
              summary: "没有旁白，只有街头的雨声。",
              playCount: 66_000, danmakuCount: 701, publishedAt: ago(12 * day), playbackURL: sampleMediaURL),
    ]

    // MARK: Comments（v3 为空，用于空状态）
    static let comments: [Video.ID: [Comment]] = [
        "v1": [
            Comment(id: "c1", author: beans, body: "好安静，看完想出门骑车了。", postedAt: ago(2 * hour)),
            Comment(id: "c2", author: cityLab, body: "环湖路的夜景很有质感，构图和色调都很舒服，期待下一期去山路拍摄。", postedAt: ago(5 * hour)),
            Comment(id: "c3", author: sam, body: "第一！", postedAt: ago(8 * hour)),
            Comment(id: "c4", author: coder, body: "请问用的是什么相机？夜景噪点控制得很好，另外车灯的光晕也很自然，是后期加的吗？还是镜头本身的特性？如果方便的话可以出一期幕后讲解。", postedAt: ago(1 * day)),
            Comment(id: "c5", author: kitchen, body: "👍", postedAt: ago(2 * day)),
        ],
        "v2": [
            Comment(id: "c6", author: yue, body: "看了整整一个下午，值得。", postedAt: ago(1 * day)),
            Comment(id: "c7", author: sam, body: "玻璃幕墙那一段的讲解太棒了，原来幕墙的单元板块是在工厂预制再现场吊装的。", postedAt: ago(1 * day)),
        ],
        "v3": [],
        "v4": [Comment(id: "c8", author: yue, body: "素材归档思路很清晰。", postedAt: ago(15 * day))],
        "v6": [Comment(id: "c9", author: beans, body: "写代码必备。", postedAt: ago(30 * day))],
        "v7": [Comment(id: "c10", author: kitchen, body: "冷冻之后复热口感怎么样？", postedAt: ago(3 * hour))],
    ]
}
