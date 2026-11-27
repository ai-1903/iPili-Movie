//
//  SampleData.swift
//  iPili
//
//  集中的占位数据：短标题、多行长标题、不同长度的作者名与评论、
//  缺失封面、无播放资源、评论为空等样例。
//

import Foundation

nonisolated enum SampleData {
    private static let hour: TimeInterval = 3600
    private static let day: TimeInterval = 86400
    private static let now = Date().timeIntervalSince1970

    static let sampleMediaURL = Bundle.main.url(forResource: "sample_clip", withExtension: "mp4")

    static func bvid(_ n: Int) -> String { "BV1sample" + String(format: "%04d", n) }

    /// 示例中 5 号视频没有播放资源，用于验证不可用状态。
    static func playbackURL(for bvid: String) -> URL? {
        bvid == Self.bvid(5) ? nil : sampleMediaURL
    }

    // MARK: Owners
    static let yue = Owner(mid: 101, name: "阿月", face: "avatar_01")
    static let cityLab = Owner(mid: 102, name: "城市观察研究所官方频道·建筑与空间叙事", face: "avatar_02")
    static let beans = Owner(mid: 103, name: "豆子老师", face: "avatar_03")
    static let sam = Owner(mid: 104, name: "Sam", face: nil)
    static let kitchen = Owner(mid: 105, name: "深夜食堂研究员", face: "avatar_04")
    static let coder = Owner(mid: 106, name: "代码与咖啡", face: "avatar_05")

    static let memberCards: [Int: MemberCard] = Dictionary(uniqueKeysWithValues: [
        MemberCard(mid: 101, name: yue.name, face: yue.face, follower: 128_000, archiveCount: 86),
        MemberCard(mid: 102, name: cityLab.name, face: cityLab.face, follower: 2_460_000, archiveCount: 312),
        MemberCard(mid: 103, name: beans.name, face: beans.face, follower: 45_300, archiveCount: 41),
        MemberCard(mid: 104, name: sam.name, face: sam.face, follower: 980, archiveCount: 7),
        MemberCard(mid: 105, name: kitchen.name, face: kitchen.face, follower: 720_000, archiveCount: 205),
        MemberCard(mid: 106, name: coder.name, face: coder.face, follower: 61_200, archiveCount: 58),
    ].map { ($0.mid, $0) })

    // MARK: Videos
    private static func video(_ n: Int, _ title: String, pic: String?, owner: Owner, duration: Int,
                              desc: String, view: Int, danmaku: Int, age: TimeInterval) -> Video {
        Video(bvid: bvid(n), aid: 1000 + n, cid: 2000 + n, pic: pic, title: title,
              pubdate: Int(now - age), desc: desc, duration: duration, owner: owner,
              stat: VideoStat(view: view, danmaku: danmaku, reply: replies[bvid(n)]?.count ?? 0,
                              favorite: view / 40, coin: view / 80, share: view / 200, like: view / 20),
              dimension: Dimension(width: 1920, height: 1080))
    }

    static let videos: [Video] = [
        video(1, "夜骑", pic: "cover_01", owner: yue, duration: 95,
              desc: "凌晨两点的环湖路，只有风声和车轮声。",
              view: 128_000, danmaku: 2_310, age: 3 * hour),
        video(2, "【4K 修复】一口气看完城市建筑纪录片：从老城街巷到玻璃幕墙，十年间一座城市如何重新长出天际线（完整版合集，附制作幕后花絮）",
              pic: "cover_02", owner: cityLab, duration: 5_025,
              desc: "本片跟拍了十年间同一座城市的十二处地标，从拆迁、设计、施工到落成，并采访了建筑师、结构工程师与居民。\n\n章节：\n00:00 开场\n12:30 老城街巷\n48:10 玻璃幕墙的诞生\n1:20:00 天际线\n\n素材由开放档案馆授权，修复使用了逐帧降噪与色彩还原。",
              view: 3_480_000, danmaku: 56_200, age: 2 * day),
        video(3, "三分钟学会手冲咖啡", pic: "cover_03", owner: beans, duration: 188,
              desc: "水温、粉水比、闷蒸时间，一次讲清楚。",
              view: 45_300, danmaku: 612, age: 5 * day),
        video(4, "缺失封面示例：本地拍摄素材整理与归档的一些小技巧", pic: nil, owner: sam, duration: 742,
              desc: "用于检查封面缺失与作者头像缺失时的回退显示。",
              view: 980, danmaku: 12, age: 20 * day),
        video(5, "暂无播放资源的视频（用于验证播放不可用状态）", pic: "cover_04", owner: kitchen, duration: 321,
              desc: "该视频没有可用的播放资源，播放器应展示明确的不可用状态并允许重试。",
              view: 7_204, danmaku: 88, age: 9 * hour),
        video(6, "咖啡馆里的白噪音 · 学习与工作 BGM", pic: "cover_05", owner: coder, duration: 3_600,
              desc: "适合写代码时循环播放的环境音。",
              view: 612_000, danmaku: 9_804, age: 40 * day),
        video(7, "一个人的厨房：二十分钟做完一周便当", pic: "cover_06", owner: kitchen, duration: 1_212,
              desc: "批量备菜、分装、冷冻与复热的完整流程。",
              view: 220_500, danmaku: 3_120, age: 1 * day),
        video(8, "SwiftUI 导航与搜索的原生写法", pic: "cover_07", owner: coder, duration: 905,
              desc: "TabView、NavigationStack 与 searchable 的组合方式。",
              view: 18_900, danmaku: 240, age: 6 * hour),
        video(9, "雨天的城市漫游", pic: "cover_08", owner: cityLab, duration: 436,
              desc: "没有旁白，只有街头的雨声。",
              view: 66_000, danmaku: 701, age: 12 * day),
    ]

    // MARK: Replies（3 号视频为空，用于空状态；1 号视频有多页用于验证加载更多）
    private static let people: [ReplyMember] = [
        ReplyMember(mid: "103", uname: "豆子老师", avatar: "avatar_03"),
        ReplyMember(mid: "102", uname: "城市观察研究所官方频道·建筑与空间叙事", avatar: "avatar_02"),
        ReplyMember(mid: "104", uname: "Sam", avatar: nil),
        ReplyMember(mid: "106", uname: "代码与咖啡", avatar: "avatar_05"),
        ReplyMember(mid: "105", uname: "深夜食堂研究员", avatar: "avatar_04"),
        ReplyMember(mid: "101", uname: "阿月", avatar: "avatar_01"),
    ]

    private static let texts: [String] = [
        "好安静，看完想出门骑车了。",
        "环湖路的夜景很有质感，构图和色调都很舒服，期待下一期去山路拍摄。",
        "第一！",
        "请问用的是什么相机？夜景噪点控制得很好，另外车灯的光晕也很自然，是后期加的吗？还是镜头本身的特性？如果方便的话可以出一期幕后讲解。",
        "👍",
        "收藏了，周末照着路线走一遍。",
        "配乐是什么？求歌名。",
    ]

    private static func makeReplies(_ n: Int, count: Int) -> [Reply] {
        (0..<count).map { i in
            Reply(rpid: n * 1000 + i, ctime: Int(now - Double(i + 1) * 2.5 * hour), like: (count - i) * 3,
                  member: people[(i + n) % people.count],
                  content: ReplyContent(message: texts[(i + n) % texts.count]))
        }
    }

    static let replies: [String: [Reply]] = [
        bvid(1): makeReplies(1, count: 14),
        bvid(2): makeReplies(2, count: 8),
        bvid(3): [],
        bvid(4): makeReplies(4, count: 1),
        bvid(6): makeReplies(6, count: 1),
        bvid(7): makeReplies(7, count: 2),
    ]

    // MARK: Subtitles（对应字幕 body 的 from / to / content）
    static let subtitles: [Subtitle] = [
        Subtitle(id: 1, lan: "ai-zh", lanDoc: "中文（自动生成）", cues: [
            SubtitleCue(from: 0, to: 3, content: "凌晨两点，环湖路上只有风声"),
            SubtitleCue(from: 3, to: 6, content: "路灯一盏一盏向后退去"),
            SubtitleCue(from: 6, to: 9, content: "湖面把月亮折成了碎片"),
            SubtitleCue(from: 9, to: 12, content: "再骑一圈就回家"),
        ]),
    ]
}
