import Foundation

nonisolated struct HomeRecommendationRequest {
    let source: RcmdSourceOption
    let page: Int

    var path: String {
        switch source {
        case .app: "/x/v2/feed/index"
        case .web, .desktop: "/x/web-interface/wbi/index/top/feed/rcmd"
        }
    }

    var query: [String: String] {
        let index = max(1, page) - 1
        switch source {
        case .web:
            let page = String(index + 1)
            return [
                "version": "1", "feed_version": "V8", "homepage_ver": "1",
                "ps": "12", "fresh_idx": page, "brush": page, "fresh_type": "4",
            ]
        case .desktop:
            return [
                "plat": "1", "feed_version": "V1", "ps": "30",
                "fresh_idx": String(index), "fresh_type": index == 0 ? "0" : "4",
                "x_num": "3", "y_num": "4", "pc_wx_install": "0", "pc_wx_gm_install": "0",
            ]
        case .app:
            return [
                "build": "8430300", "mobi_app": "android_i", "platform": "android",
                "c_locale": "zh_CN", "s_locale": "zh_CN", "channel": "master",
                "column": "2", "device": "phone", "device_name": "android", "device_type": "0",
                "disable_rcmd": "0", "flush": "8", "fnval": "976", "fnver": "0",
                "force_host": "2", "fourk": "1", "guidance": "1", "https_url_req": "1",
                "idx": String(index), "network": "wifi", "player_net": "1",
                "pull": index == 0 ? "true" : "false", "qn": "32", "recsys_mode": "0",
                "splash_id": "", "voice_balance": "0",
                "statistics": #"{"appId":1,"platform":3,"version":"8.43.0","abtest":""}"#,
            ]
        }
    }

    func videos(from data: BiliJSON) -> [Video] {
        switch source {
        case .app: (data["items"].items ?? []).compactMap(Self.appVideo)
        case .web, .desktop: (data["item"].items ?? []).compactMap(Self.webVideo)
        }
    }

    private static func webVideo(_ item: BiliJSON) -> Video? {
        if let destination = item["goto"].text, destination != "av" { return nil }
        guard let bvid = item["bvid"].text, !bvid.isEmpty,
              let title = item["title"].text, !title.isEmpty else { return nil }
        let owner = item["owner"]
        let stat = item["stat"]
        return Video(
            bvid: bvid, aid: item["id"].int ?? 0, cid: item["cid"].int ?? 0,
            pic: item["pic"].mediaURL?.absoluteString, title: title,
            pubdate: item["pubdate"].int ?? 0, desc: "", duration: item["duration"].int ?? 0,
            owner: Owner(mid: owner["mid"].int ?? 0, name: owner["name"].text ?? "未知 UP 主",
                         face: owner["face"].mediaURL?.absoluteString),
            stat: VideoStat(view: stat["view"].int ?? 0, danmaku: stat["danmaku"].int ?? 0,
                            reply: stat["reply"].int ?? 0, favorite: stat["favorite"].int ?? 0,
                            coin: stat["coin"].int ?? 0, share: stat["share"].int ?? 0, like: stat["like"].int ?? 0),
            dimension: Dimension(width: 1920, height: 1080)
        )
    }

    private static func appVideo(_ item: BiliJSON) -> Video? {
        guard item["card_goto"].text == "av", item["can_play"].flag == true,
              case .null = item["ad_info"],
              let title = item["title"].text, !title.isEmpty else { return nil }
        let args = item["args"]
        let player = item["player_args"]
        let suppliedID = item["bvid"].text ?? ""
        let aid = player["aid"].int ?? item["param"].int ?? BilibiliIDCodec.bv2av(suppliedID) ?? 0
        guard let bvid = suppliedID.isEmpty ? BilibiliIDCodec.av2bv(aid) : suppliedID else { return nil }

        return Video(
            bvid: bvid, aid: aid, cid: player["cid"].int ?? 0,
            pic: item["cover"].mediaURL?.absoluteString, title: title,
            pubdate: item["pubdate"].int ?? 0, desc: item["desc"].text ?? "", duration: player["duration"].int ?? 0,
            owner: Owner(mid: args["up_id"].int ?? 0, name: args["up_name"].text ?? "未知 UP 主", face: nil),
            stat: VideoStat(view: count(item["cover_left_text_1"]), danmaku: count(item["cover_left_text_2"]),
                            reply: 0, favorite: 0, coin: 0, share: 0, like: 0),
            dimension: Dimension(width: 1920, height: 1080)
        )
    }

    private static func count(_ value: BiliJSON) -> Int {
        if let number = value.int { return max(0, number) }
        let text = (value.text ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        let multiplier: Double
        switch text.last {
        case "万": multiplier = 10_000
        case "亿": multiplier = 100_000_000
        default: return 0
        }
        guard let number = Double(text.dropLast()), number >= 0 else { return 0 }
        return Int(exactly: (number * multiplier).rounded()) ?? 0
    }
}
