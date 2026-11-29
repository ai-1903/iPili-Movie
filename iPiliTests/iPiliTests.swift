//
//  iPiliTests.swift
//  iPiliTests
//
//  验证 WBI 签名、弹幕 Protobuf 解码、分享链接构造与 URL 规范化。
//

import Foundation
import Testing
@testable import iPili

struct iPiliTests {
    @Test func searchDecodesUserFilmAnimeAndArticleRows() throws {
        func response(_ rows: String) -> Data {
            Data("{\"code\":0,\"data\":{\"result\":\(rows)}}".utf8)
        }

        let users = try SearchService.decodeResults(response(
            #"[{"mid":1e24,"uname":"Invalid"},{"mid":12,"uname":"<em>央视新闻</em>"},{"mid":12,"uname":"Duplicate"}]"#
        ), category: .user)
        guard case .users(let userRows) = users else { Issue.record("Expected user results"); return }
        #expect(userRows.map(\.uname) == ["央视新闻"])

        let film = try SearchService.decodeResults(response(
            #"[{"season_id":84,"title":"三体","media_score":{"score":8.6}}]"#
        ), category: .mediaFT)
        guard case .pgc(let filmRows) = film else { Issue.record("Expected film results"); return }
        #expect(filmRows.map(\.title) == ["三体"])

        let anime = try SearchService.decodeResults(response(
            #"[{"pgc_season_id":"28747","title":"凡人修仙传"}]"#
        ), category: .bangumi)
        guard case .pgc(let animeRows) = anime else { Issue.record("Expected anime results"); return }
        #expect(animeRows.map(\.seasonID) == [28747])

        let articles = try SearchService.decodeResults(response(
            #"[{"id":31,"title":"<em>原神</em>攻略","author":"作者","view":1e24}]"#
        ), category: .article)
        guard case .articles(let articleRows) = articles else { Issue.record("Expected article results"); return }
        #expect(articleRows.first?.title == "原神攻略")
        #expect(articleRows.first?.views == 0)
    }

    @Test func receivedLikesMergeLatestAndTotalWithoutDuplicates() throws {
        let value = try JSONDecoder().decode(BiliJSON.self, from: Data(
            #"{"latest":{"items":[{"id":2}]},"total":{"items":[{"id":2},{"id":1}],"cursor":{"id":1,"time":9,"is_end":false}}}"#.utf8
        ))
        let page = InboxService.feedPage(value, kind: .likes, timeKey: "like_time", after: nil)
        #expect(page.items.map(\.id) == [2, 1])
        #expect(page.next != nil)
    }

    @Test func missingMembershipFieldsRemainUnknown() throws {
        let value = try JSONDecoder().decode(BiliJSON.self, from: Data(#"{"isLogin":true,"mid":23,"uname":"viewer"}"#.utf8))
        let profile = try AccountProfile(value)
        #expect(profile.mid == 23)
        #expect(profile.vip.isActive == nil)
    }

    @Test func accountProfileParsesCoinsExpAndVipAprilFoolsHighlight() throws {
        let json = #"{"isLogin":true,"mid":1001,"uname":"大会员测试","money":128.5,"vipStatus":1,"vipType":2,"level_info":{"current_level":5,"current_exp":12345,"next_exp":28800}}"#
        let value = try JSONDecoder().decode(BiliJSON.self, from: Data(json.utf8))
        let profile = try AccountProfile(value)
        #expect(profile.coins == 128.5)
        #expect(profile.currentExp == 12345)
        #expect(profile.level == 5)

        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = TimeZone(secondsFromGMT: 8 * 3600)!
        let normalDate = cal.date(from: DateComponents(year: 2026, month: 11, day: 27))!
        let aprilFools = cal.date(from: DateComponents(year: 2026, month: 4, day: 1))!
        #expect(profile.nameHighlight(on: normalDate, calendar: cal) == .pink)
        #expect(profile.nameHighlight(on: aprilFools, calendar: cal) == .aprilFoolsGreen)
    }

    @Test func recentCollectionsMergeAndCapAtTwenty() {
        let base = Date(timeIntervalSince1970: 1_700_000_000)
        let folders = (1...15).map { idx in
            FavoriteFolder(
                id: idx,
                title: "收藏夹 \(idx)",
                containsVideo: false,
                mediaCount: idx,
                mtime: base.addingTimeInterval(Double(idx * 100))
            )
        }
        let subs = (1...10).map { idx in
            SubscriptionItem(
                id: 100 + idx,
                title: "订阅 \(idx)",
                coverURL: nil,
                upperName: "UP",
                mediaCount: idx * 2,
                kind: .season,
                mtime: base.addingTimeInterval(Double(idx * 250)),
                ctime: nil
            )
        }
        let merged = LibraryService.mergeRecentCollections(folders: folders, subscriptions: subs, limit: 20)
        #expect(merged.count == 20)
        #expect(merged.first?.title == "订阅 10")
    }

    @Test func inboxOfficialAccountFilterRecognizesSystemHelpers() {
        #expect(InboxService.isOfficialAccount(mid: 844424930131966, sessionType: 1, systemMsgType: 0, title: "创作助手", officialVerifyType: nil))
        #expect(InboxService.isOfficialAccount(mid: 999, sessionType: 1, systemMsgType: 0, title: "社区中心", officialVerifyType: nil))
        #expect(InboxService.isOfficialAccount(mid: 999, sessionType: 1, systemMsgType: 0, title: "直播助手", officialVerifyType: nil))
        #expect(!InboxService.isOfficialAccount(mid: 123456, sessionType: 1, systemMsgType: 0, title: "普通好友", officialVerifyType: -1))
    }

    @Test func biliAppSignProducesDeterministicSignature() {
        let signed = BiliAppSign.signed(
            ["local_id": "0", "platform": "android"],
            appKey: "dfca71928277209b",
            appSec: "b5475a8825547a4fc26c7d518eaaa02e",
            timestamp: 1_700_000_000
        )
        #expect(signed["appkey"] == "dfca71928277209b")
        #expect(signed["ts"] == "1700000000")
        #expect(signed["sign"]?.count == 32)
    }

    @Test func inboxSequencePreservesIntegerPrecision() throws {
        let value = try JSONDecoder().decode(BiliJSON.self, from: Data(#"{"seqno":1705288500000000001}"#.utf8))
        #expect(value["seqno"].integer == 1_705_288_500_000_000_001)
    }

    @Test func completedHistoryStartsPlaybackAtBeginning() throws {
        let row = try JSONDecoder().decode(BiliJSON.self, from: Data(#"{"title":"Video","progress":-1,"history":{"business":"archive","oid":12,"bvid":"BV1","cid":34}}"#.utf8))
        let entry = try #require(HistoryEntry(row))
        #expect(entry.isComplete)
        #expect(entry.resumeSeconds == 0)
        #expect(entry.playbackKey?.cid == 34)
        #expect(entry.deleteKey == "archive_12")
    }

    @Test func pgcHistoryEntryResolvesEpisodeForPlayback() throws {
        let row = try JSONDecoder().decode(BiliJSON.self, from: Data(#"""
        {"title":"百妖谱","show_title":"第8话 庆忌（下）","badge":"国创","kid":26193,
         "duration":1402,"progress":533,
         "history":{"business":"pgc","oid":370908663,"epid":326789,"bvid":"","cid":199204975}}
        """#.utf8))
        let entry = try #require(HistoryEntry(row))
        #expect(entry.canOpen)
        #expect(entry.pgcEpisodeID == 326789)
        #expect(entry.playbackKey == nil)
        #expect(entry.id == "pgc_370908663")
        #expect(entry.deleteKey == "pgc_26193")
        #expect(entry.typeLabel == "国创")
        #expect(entry.playbackTitle == "百妖谱 第8话 庆忌（下）")
        #expect(entry.subtitle == "第8话 庆忌（下）")
    }

    @Test func pgcHistoryEntryWithoutKidFallsBackToOid() throws {
        let row = try JSONDecoder().decode(BiliJSON.self, from: Data(#"{"title":"番剧","history":{"business":"pgc","oid":900,"epid":12}}"#.utf8))
        let entry = try #require(HistoryEntry(row))
        #expect(entry.canOpen)
        #expect(entry.deleteKey == "pgc_900")
        #expect(entry.typeLabel == "番剧")
    }

    @Test func liveHistoryEntryStaysUnplayableButLabelled() throws {
        let row = try JSONDecoder().decode(BiliJSON.self, from: Data(#"{"title":"直播","badge":"直播中","kid":14047,"history":{"business":"live","oid":14047,"bvid":"","cid":0}}"#.utf8))
        let entry = try #require(HistoryEntry(row))
        #expect(!entry.canOpen)
        #expect(entry.pgcEpisodeID == nil)
        #expect(entry.playbackKey == nil)
        #expect(entry.typeLabel == "直播中")
        #expect(entry.deleteKey == "live_14047")
    }

    @Test func archiveHistoryFormsKeepTypeThree() {
        let target = PlaybackHistoryTarget.archive(
            PlaybackKey(video: VideoKey(aid: 12, bvid: "BV1"), cid: 34)
        )
        #expect(PlaybackHistoryForm.reportBody(target: target) == ["aid": "12", "type": "3"])
        #expect(PlaybackHistoryForm.heartbeatBody(target: target, positionSeconds: 5, isCompleted: false)
            == ["bvid": "BV1", "cid": "34", "type": "3", "played_time": "5"])
    }

    @Test func pgcHistoryHeartbeatCarriesEpisodeAndSeason() {
        let target = PlaybackHistoryTarget.pgc(
            episodeID: 326789, seasonID: 26193, bvid: nil, cid: 199204975, subType: 4
        )
        // 番剧不写 /history/report，心跳本身即可建档
        #expect(PlaybackHistoryForm.reportBody(target: target) == nil)
        let body = PlaybackHistoryForm.heartbeatBody(target: target, positionSeconds: 533, isCompleted: false)
        #expect(body?["type"] == "4")
        #expect(body?["epid"] == "326789")
        #expect(body?["sid"] == "26193")
        #expect(body?["sub_type"] == "4")
        #expect(body?["cid"] == "199204975")
        #expect(body?["played_time"] == "533")
        #expect(body?["bvid"] == nil)
        #expect(PlaybackHistoryForm.heartbeatBody(target: target, positionSeconds: 1400, isCompleted: true)?["played_time"] == "-1")
    }

    @Test func historyFormsRejectIncompleteTargets() {
        let noEpisode = PlaybackHistoryTarget.pgc(episodeID: 0, seasonID: nil, bvid: nil, cid: 5, subType: nil)
        #expect(PlaybackHistoryForm.heartbeatBody(target: noEpisode, positionSeconds: 1, isCompleted: false) == nil)
        let noCID = PlaybackHistoryTarget.archive(PlaybackKey(video: VideoKey(aid: 1, bvid: "BV1"), cid: 0))
        #expect(PlaybackHistoryForm.heartbeatBody(target: noCID, positionSeconds: 1, isCompleted: false) == nil)
        #expect(PlaybackHistoryForm.reportBody(target: noEpisode) == nil)
    }

    @Test @MainActor func routerOpensPGCHistoryEntryWithResume() throws {
        let row = try JSONDecoder().decode(BiliJSON.self, from: Data(#"""
        {"title":"百妖谱","show_title":"第8话 庆忌（下）","badge":"国创","kid":26193,"progress":533,
         "history":{"business":"pgc","oid":370908663,"epid":326789,"bvid":"","cid":199204975}}
        """#.utf8))
        let entry = try #require(HistoryEntry(row))
        let router = PlayerRouter()
        router.open(entry)
        #expect(router.isPresented)
        #expect(router.current?.bvid == "ep:326789")
        #expect(router.current?.title == "百妖谱 第8话 庆忌（下）")
        #expect(router.current?.pgcContext?.episodeID == 326789)
        #expect(router.current?.pgcContext?.resumeSeconds == 533)
        #expect(router.queue.isEmpty)
    }

    @Test func writeFormEncodesLiteralPlusAndUnicode() {
        let body = BiliAccountTransport.formBody(["csrf": "a+b&c", "value": "空 格"])
        #expect(String(decoding: body, as: UTF8.self) == "csrf=a%2Bb%26c&value=%E7%A9%BA+%E6%A0%BC")
    }

    @Test func writeResponseAcceptsSuccessWithoutDataAndRejectsBusinessError() throws {
        _ = try BiliAccountTransport.decodeResponse(Data(#"{"code":0,"data":null}"#.utf8), writes: true)
        do {
            _ = try BiliAccountTransport.decodeResponse(Data(#"{"code":-101,"message":"登录失效"}"#.utf8), writes: true)
            Issue.record("Expected an expired session")
        } catch ServiceError.sessionExpired {}
    }

    @Test func wbiKeyExtractionAndMixin() {
        let imgKey = WBISigner.extractKey(from: "https://i0.hdslb.com/bfs/wbi/7cd084941338484aae1ad9425b84077c.png")
        let subKey = WBISigner.extractKey(from: "https://i0.hdslb.com/bfs/wbi/4932caff0ff746eab6f01bf08b70ac45.png")
        #expect(imgKey == "7cd084941338484aae1ad9425b84077c")
        #expect(subKey == "4932caff0ff746eab6f01bf08b70ac45")

        let mixin = WBISigner.mixinKey(imgKey: imgKey, subKey: subKey)
        #expect(mixin == "ea1db124af3c7062474693fa704f4ff8")
    }

    @Test func wbiSigningDeterminismAndFiltering() {
        let imgKey = "7cd084941338484aae1ad9425b84077c"
        let subKey = "4932caff0ff746eab6f01bf08b70ac45"
        let query = WBISigner.sign(
            params: [
                "foo": "114",
                "bar": "514",
                "baz": "1919810!*'()",
            ],
            imgKey: imgKey,
            subKey: subKey,
            wts: 1702204169
        )
        #expect(query.contains("bar=514&baz=1919810&foo=114&wts=1702204169&w_rid="))
        #expect(!query.contains("!"))
        #expect(!query.contains("*"))
    }

    @Test func danmakuProtobufDecode() {
        // 构造单条 DanmakuElem：
        // id=1001, progress=2500, mode=5(top), fontsize=25, color=0xFFD700, content="前方高能", weight=8, pool=0
        var elem = Data()
        elem.append(contentsOf: Self.varintField(1, 1001))
        elem.append(contentsOf: Self.varintField(2, 2500))
        elem.append(contentsOf: Self.varintField(3, 5))
        elem.append(contentsOf: Self.varintField(4, 25))
        elem.append(contentsOf: Self.varintField(5, 0xFFD700))
        elem.append(contentsOf: Self.bytesField(7, Data("前方高能".utf8)))
        elem.append(contentsOf: Self.varintField(9, 8))
        elem.append(contentsOf: Self.varintField(11, 0))

        var replyData = Data()
        replyData.append(contentsOf: Self.bytesField(1, elem))
        replyData.append(contentsOf: Self.varintField(2, 0))

        let decoded = DanmakuProtobufDecoder.decode(replyData)
        #expect(!decoded.isClosed)
        #expect(decoded.items.count == 1)
        let first = decoded.items[0]
        #expect(first.id == 1001)
        #expect(first.progressMs == 2500)
        #expect(first.mode == .top)
        #expect(first.fontSize == 25)
        #expect(first.colorRGB == 0xFFD700)
        #expect(first.content == "前方高能")
        #expect(first.weight == 8)
    }

    @Test func shareURLConstruction() {
        let base = VideoShareHelper.videoURL(bvid: "BV1xx411c7mD")
        #expect(base.absoluteString == "https://www.bilibili.com/video/BV1xx411c7mD/")

        let part2 = VideoShareHelper.videoURL(bvid: "BV1xx411c7mD", page: 2)
        #expect(part2.absoluteString == "https://www.bilibili.com/video/BV1xx411c7mD/?p=2")

        let timed = VideoShareHelper.videoURL(bvid: "BV1xx411c7mD", page: 1, timestamp: 95.8)
        #expect(timed.absoluteString == "https://www.bilibili.com/video/BV1xx411c7mD/?t=95")

        let both = VideoShareHelper.videoURL(bvid: "BV1xx411c7mD", page: 3, timestamp: 120)
        #expect(both.absoluteString == "https://www.bilibili.com/video/BV1xx411c7mD/?p=3&t=120")

        let text = VideoShareHelper.shareText(title: "测试视频", ownerName: "阿月", bvid: "BV1xx411c7mD")
        #expect(text == "测试视频 UP主: 阿月 - https://www.bilibili.com/video/BV1xx411c7mD/")
    }

    @Test func urlNormalization() {
        #expect(BilibiliConstants.normalizedHTTPSURL(from: "http://i0.hdslb.com/a.jpg")?.absoluteString == "https://i0.hdslb.com/a.jpg")
        #expect(BilibiliConstants.normalizedHTTPSURL(from: "//i0.hdslb.com/b.jpg")?.absoluteString == "https://i0.hdslb.com/b.jpg")
        #expect(BilibiliConstants.normalizedHTTPSURL(from: "https://i0.hdslb.com/c.jpg")?.absoluteString == "https://i0.hdslb.com/c.jpg")
        #expect(BilibiliConstants.normalizedHTTPSURL(from: "cover_01") == nil)
        #expect(BilibiliConstants.normalizedHTTPSURL(from: nil) == nil)
    }

    @Test @MainActor func searchHistoryPinFilterDelete() {
        let suiteName = "ipili.test.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suiteName)!
        defer { defaults.removePersistentDomain(forName: suiteName) }

        let store = SearchHistoryStore(defaults: defaults, storageKey: "history")
        store.record("原神")
        store.record("手冲咖啡")
        store.record("SwiftUI")

        #expect(store.filteredItems(matching: "").map(\.query) == ["SwiftUI", "手冲咖啡", "原神"])
        #expect(store.filteredItems(matching: "原").map(\.query) == ["原神"])

        let genshin = store.items.first(where: { $0.query == "原神" })!
        store.togglePin(genshin)
        #expect(store.filteredItems(matching: "").first?.query == "原神")

        store.delete(genshin)
        #expect(!store.items.contains(where: { $0.query == "原神" }))
    }

    // MARK: - Protobuf Wire Test Helpers

    private static func encodeVarint(_ value: UInt64) -> [UInt8] {
        var v = value
        var bytes: [UInt8] = []
        repeat {
            var byte = UInt8(v & 0x7F)
            v >>= 7
            if v != 0 { byte |= 0x80 }
            bytes.append(byte)
        } while v != 0
        return bytes
    }

    private static func varintField(_ field: UInt64, _ value: UInt64) -> [UInt8] {
        encodeVarint((field << 3) | 0) + encodeVarint(value)
    }

    private static func bytesField(_ field: UInt64, _ payload: Data) -> [UInt8] {
        encodeVarint((field << 3) | 2) + encodeVarint(UInt64(payload.count)) + Array(payload)
    }
}

@MainActor
struct FeatureSettingsTests {
    @Test func usernameRulesMatchWholeNamesInTheirOwnScope() throws {
        let settings = SettingsStore()
        try settings.addBlockedName("  Example  ", scope: .comments)
        #expect(settings.blocks("example", in: .comments))
        #expect(!settings.blocks("example", in: .creators))
        #expect(!settings.blocks("examples", in: .comments))
    }
}

struct DynamicsAndPGCTests {
    @Test func dynamicCursorKeepsEmptyPageAndStopsRepeatedOffset() throws {
        let json = try JSONDecoder().decode(BiliJSON.self, from: Data(
            #"{"has_more":true,"offset":"opaque","items":[]}"#.utf8
        ))
        let empty = try DynamicsService.feedPage(json, feed: .all, offset: nil, generation: 1)
        #expect(empty.items.isEmpty)
        #expect(empty.next != nil)
        let repeated = try DynamicsService.feedPage(json, feed: .all, offset: "opaque", generation: 1)
        #expect(repeated.next == nil)
    }

    @Test func dynamicIDsRemainStringsAndTopicCardsUnwrap() throws {
        let json = try JSONDecoder().decode(BiliJSON.self, from: Data(
            #"{"has_more":false,"items":[{"dynamic_card_item":{"id_str":"178901234567890123456789","modules":{"module_author":{"name":"Author","mid":14}}}}]}"#.utf8
        ))
        let page = try DynamicsService.feedPage(json, feed: .topic(id: "42", sort: 0), offset: nil, generation: 1)
        #expect(page.items.first?.id == "178901234567890123456789")
        #expect(page.items.first?.authorName == "Author")
        #expect(page.next == nil)
    }

    @Test func pgcPlayURLUnwrapsResultAndUsesServerQuality() throws {
        let result = try BiliAccountTransport.decodeResponse(Data(
            #"{"code":0,"result":{"video_info":{"quality":64,"durl":[{"url":"https://dou.example.com/a.mp4","backup_url":["//dou.example.com/b.mp4"]}]}}}"#.utf8
        ), writes: false)
        let info = try PGCService.decodePlayInfo(result, cid: 20, quality: 80)
        #expect(info.cid == 20)
        #expect(info.quality == 64)
        #expect(info.candidateURLs.count == 2)
    }
}

extension FeatureSettingsTests {
    @Test func preferencesAndRulesRestoreTogether() throws {
        let suite = "iPili.FeatureSettingsTests.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let settings = SettingsStore(defaults: defaults)
        try settings.addBlockedName("Example", scope: .both)
        settings.setPreferences(ContentPreferences(autoplay: false, defaultReplySort: .latest))
        let restored = SettingsStore(defaults: defaults)
        #expect(restored.blocks("EXAMPLE", in: .creators))
        #expect(restored.blocks("example", in: .comments))
        #expect(restored.preferences == settings.preferences)
        let rule = try #require(restored.blockedNames.first)
        restored.removeBlockedName(rule.id)
        #expect(!SettingsStore(defaults: defaults).blocks("Example", in: .creators))
    }
}

struct RoundTwoRegressionTests {
    @Test func inboxUserCardsHandlesBothArrayAndObject() throws {
        let arrayJSON = try JSONDecoder().decode(BiliJSON.self, from: Data(
            #"[{"mid":101,"name":"小电视","face":"https://i0.hdslb.com/a.jpg"},{"mid":202,"name":"创作助手"}]"#.utf8
        ))
        let fromArray = InboxService.indexUserCards(arrayJSON)
        #expect(fromArray[101]?["name"].text == "小电视")
        #expect(fromArray[202]?["name"].text == "创作助手")

        let dictJSON = try JSONDecoder().decode(BiliJSON.self, from: Data(
            #"{"303":{"mid":303,"name":"对象格式"}}"#.utf8
        ))
        let fromDict = InboxService.indexUserCards(dictJSON)
        #expect(fromDict[303]?["name"].text == "对象格式")
    }

    @Test func inboxStructuredMessagesDecodeNotifyVideoMultiAndTip() throws {
        let notifyRow = try JSONDecoder().decode(BiliJSON.self, from: Data(
            #"{"msg_type":10,"content":"{\"title\":\"系统通知\",\"text\":\"稿件已过审\",\"modules\":[{\"title\":\"状态\",\"detail\":\"已发布\"}],\"jump_uri\":\"https://www.bilibili.com/video/BV1xx411c7mD\"}"}"#.utf8
        ))
        if case .notifyCard(let card) = InboxMessage.content(of: notifyRow) {
            #expect(card.title == "系统通知")
            #expect(card.modules.count == 1)
            #expect(card.jumps.count == 1)
        } else {
            Issue.record("Expected notifyCard")
        }

        let videoRow = try JSONDecoder().decode(BiliJSON.self, from: Data(
            #"{"msg_type":11,"content":"{\"bvid\":\"BV1xx411c7mD\",\"title\":\"新视频上线\",\"times\":180}"}"#.utf8
        ))
        if case .videoCard(let card) = InboxMessage.content(of: videoRow) {
            #expect(card.bvid == "BV1xx411c7mD")
            #expect(card.durationSeconds == 180)
        } else {
            Issue.record("Expected videoCard")
        }

        let tipRow = try JSONDecoder().decode(BiliJSON.self, from: Data(
            #"{"msg_type":18,"content":"{\"content\":\"[{\\\"text\\\":\\\"最多发送1条消息\\\"}]\"}"}"#.utf8
        ))
        #expect(InboxMessage.content(of: tipRow) == .tip("最多发送1条消息"))
    }

    @Test func videoRelationTransitionsRemainDeterministic() {
        let initial = VideoRelation(attention: true, favorite: false, like: false, dislike: true, coin: 0)
        let liked = LibraryService.applyLikeTransition(true, to: initial)
        #expect(liked.like && !liked.dislike)

        let unliked = LibraryService.applyLikeTransition(false, to: liked)
        #expect(!unliked.like && !unliked.dislike)

        let disliked = LibraryService.applyDislikeTransition(true, to: liked)
        #expect(disliked.dislike && !disliked.like)

        let coined = LibraryService.applyCoinTransition(.two, alsoLike: true, to: disliked)
        #expect(coined.coin == 2 && coined.like && !coined.dislike)
    }

    @Test func biliRichTextParserSplitsInlineEmotes() throws {
        let url = try #require(URL(string: "https://i0.hdslb.com/bfs/emote/doge.png"))
        let segments = BiliRichTextParser.segments(
            in: "怕刷怪[脱单doge]哈哈[不存在][脱单doge]",
            emotes: ["[脱单doge]": url]
        )
        #expect(segments == [
            .text("怕刷怪"),
            .emote(name: "[脱单doge]", url: url),
            .text("哈哈[不存在]"),
            .emote(name: "[脱单doge]", url: url),
        ])
    }

    #if !os(macOS)
    @Test @MainActor func danmakuRebuildScreenRestoresCurrentSpritesDeterministically() {
        let controller = DanmakuController()
        controller.injectItems([
            DanmakuItem(id: 1, progressMs: 1_000, mode: .scroll, fontSize: 25, colorRGB: 0xFFFFFF, content: "很早之前的弹幕", weight: 5, pool: 0),
            DanmakuItem(id: 2, progressMs: 28_000, mode: .scroll, fontSize: 25, colorRGB: 0xFFFFFF, content: "刚飘到屏幕中间", weight: 5, pool: 0),
            DanmakuItem(id: 3, progressMs: 35_000, mode: .scroll, fontSize: 25, colorRGB: 0xFFFFFF, content: "未来的弹幕", weight: 5, pool: 0),
        ], for: 999)

        controller.rebuildScreen(at: 30.0, canvasSize: CGSize(width: 400, height: 240))
        #expect(controller.activeSprites.map(\.id) == [2])
        #expect(controller.activeSprites.first?.spawnMediaTime == 28.0)
    }

    @Test @MainActor func restoringPiPRestoresTheSuspendedVideo() {
        let router = PlayerRouter()
        let controller = PlayerController()
        router.open(bvid: "A", title: "A")
        router.push(bvid: "B", title: "B")
        controller.currentTime = 18
        router.suspendForPiP(controller, key: nil)
        #expect(!router.isPresented)

        router.open(bvid: "C", title: "C")
        router.restoreFromPiP { _ in }
        #expect(router.current?.bvid == "B")
        #expect(router.current?.resumeSeconds == 18)
        #expect(router.restoringPiPController === controller)
        router.completePiPRestoration()
        router.finishPiP()
        #expect(router.current?.bvid == "B")
    }

    #endif

    @Test func mobileDanmakuUsesUncompressedGRPCFraming() {
        let expected = Data([0, 0, 0, 0, 7, 0x10, 0x96, 0x01, 0x18, 0x01, 0x20, 0x01])
        let request = DanmakuProtobufDecoder.mobileSegmentRequest(cid: 150, segmentIndex: 1)
        #expect(request == expected)
        #expect(DanmakuProtobufDecoder.mobileSegmentPayload(request) == Data(expected.dropFirst(5)))
        #expect(DanmakuProtobufDecoder.mobileSegmentPayload(Data(expected.dropLast())) == nil)
    }

    @Test func replyVideoReferencesKeepOrderAndIgnoreForeignURLs() {
        let content = ReplyVideoReferences(
            "推荐 https://www.bilibili.com/video/BV1riGw6zELu/?p=2\nBV1xx411c7mD/这段很好，另外 https://example.com/BV1xx411c7mD"
        )
        #expect(content.ids == ["BV1riGw6zELu", "BV1xx411c7mD"])
        #expect(content.text.contains("/这段很好"))
        #expect(content.text.contains("https://example.com/BV1xx411c7mD"))
    }

    @Test func inboxInteractionBadgeExcludesPrivateMessagesAndSystem() {
        let unread = InboxUnread(privateMessages: 8, replies: 2, mentions: nil, likes: 3, system: 7)
        #expect(unread.interactionBadgeCount == 5)
    }

    #if !os(macOS)
    @Test @MainActor func denseScrollingDanmakuCanShareTracks() {
        let controller = DanmakuController()
        let items = (1...150).map { id in
            DanmakuItem(id: Int64(id), progressMs: 1_000, mode: .scroll, fontSize: 25,
                        colorRGB: 0xFFFFFF, content: "弹幕 \(id)", weight: 5, pool: 0)
        }
        controller.injectItems(items, for: 999)
        let canvas = CGSize(width: 400, height: 240)
        controller.rebuildScreen(at: 1.1, canvasSize: canvas)
        #expect(controller.activeSprites.count == items.count)

        controller.preferences.danmakuAvoidOverlap = true
        controller.rebuildScreen(at: 1.1, canvasSize: canvas)
        #expect(controller.activeSprites.count < items.count)
        #expect(Set(controller.activeSprites.map(\.track)).count == controller.activeSprites.count)
    }

    #endif

    @Test func pgcSeasonDecodesMultiSeasonsAndBadges() throws {
        let json = try JSONDecoder().decode(BiliJSON.self, from: Data(
            #"{"season_id":1001,"title":"测试番剧","cover":"https://i0.hdslb.com/cover.jpg","badge":"大会员","evaluate":"简介内容","rating":{"score":9.6,"count":1200},"styles":["科幻","悬疑"],"seasons":[{"season_id":1001,"season_title":"第一季"},{"season_id":1002,"season_title":"第二季"}],"episodes":[{"id":501,"aid":701,"cid":801,"title":"1","long_title":"序章","duration":1440000,"badge":"限免"}]}"#.utf8
        ))
        let season = try PGCService.decodeSeason(json)
        #expect(season.seasons.count == 2)
        #expect(season.badges.contains("大会员"))
        #expect(season.badges.contains("限免"))
        #expect(season.episodes.first?.durationSeconds == 1440)
        #expect(season.episodes.first?.displayTitle == "第1集 序章")
    }

    @Test func officialVerifyKindMapsPersonalAndOrganization() {
        #expect(OfficialVerifyKind(type: 0) == .personalYellow)
        #expect(OfficialVerifyKind(type: 1) == .organizationBlue)
        #expect(OfficialVerifyKind(type: -1) == .none)
    }

    @Test func searchFilterStateBuildsExpectedQueryParameters() {
        var filter = SearchFilterState()
        filter.category = .video
        filter.sort = .dm
        filter.duration = .between10And30m
        filter.zone = .tech
        filter.pubTime = .week
        let params = filter.queryParameters(keyword: "SwiftUI", page: 2)
        #expect(params["search_type"] == "video")
        #expect(params["order"] == "dm")
        #expect(params["duration"] == "2")
        #expect(params["tids"] == "188")
        #expect(params["pubtime_begin_s"] != nil)
        #expect(params["pubtime_end_s"] != nil)
    }

    @Test @MainActor func settingsStoreRuleFoldersControlRuleActivationAndReset() {
        let store = SettingsStore()
        store.addFolder(name: "剧透屏蔽", kind: .danmaku)
        let folderID = store.ruleFolders.first?.id
        #expect(folderID != nil)

        store.upsertRule(BlockRuleItem(pattern: "大结局", kind: .danmaku, folderID: folderID))
        #expect(store.matchesBlockedDanmaku("这里是大结局剧透") == true)

        if let folderID {
            store.setFolderEnabled(folderID, enabled: false)
        }
        #expect(store.matchesBlockedDanmaku("这里是大结局剧透") == false)

        store.preferences.danmakuFontSize = 26
        store.resetDanmakuSettings()
        #expect(store.preferences.danmakuFontSize == 16.0)
    }

    #if !os(macOS)
    @Test @MainActor func playerControllerRecoversAfterUnavailableEpisode() throws {
        let controller = PlayerController()
        let ep1JSON = try JSONDecoder().decode(BiliJSON.self, from: Data(#"{"id":1,"aid":101,"cid":201,"bvid":"BV1","title":"1","long_title":"不可播"}"#.utf8))
        let ep2JSON = try JSONDecoder().decode(BiliJSON.self, from: Data(#"{"id":2,"aid":102,"cid":202,"bvid":"BV2","title":"2","long_title":"可播放"}"#.utf8))
        let ep1 = try #require(PGCEpisode(ep1JSON))
        let ep2 = try #require(PGCEpisode(ep2JSON))

        let emptyInfo = PlayInfo(url: nil, backupURLs: [], cid: 201, quality: 80, acceptQuality: [], acceptDesc: [], subtitles: [])
        controller.load(episode: ep1, info: emptyInfo, autoplay: false, unavailableReason: "需大会员")
        #expect(controller.isUnavailable == true)

        let validInfo = PlayInfo(url: URL(string: "https://example.com/v.mp4"), backupURLs: [], cid: 202, quality: 80, acceptQuality: [80], acceptDesc: ["1080P"], subtitles: [])
        controller.load(episode: ep2, info: validInfo, autoplay: false)
        #expect(controller.isUnavailable == false)
        #expect(controller.unavailableReason == nil)
    }
    #endif

    @Test func danmakuProtobufDecodesVIPColorfulField24() {
        // DanmakuElem: field 1 (id=7), field 2 (progress=5000), field 3 (mode=1),
        // field 7 (content="VIP"), field 24 (colorful=60001)
        func varint(_ value: UInt64) -> [UInt8] {
            var v = value
            var out: [UInt8] = []
            repeat {
                var byte = UInt8(v & 0x7F)
                v >>= 7
                if v != 0 { byte |= 0x80 }
                out.append(byte)
            } while v != 0
            return out
        }
        var elem: [UInt8] = []
        elem += varint((1 << 3) | 0) + varint(7)
        elem += varint((2 << 3) | 0) + varint(5000)
        elem += varint((3 << 3) | 0) + varint(1)
        let text = Array("VIP".utf8)
        elem += varint((7 << 3) | 2) + varint(UInt64(text.count)) + text
        elem += varint((24 << 3) | 0) + varint(60001)

        var reply: [UInt8] = []
        reply += varint((1 << 3) | 2) + varint(UInt64(elem.count)) + elem

        let decoded = DanmakuProtobufDecoder.decode(Data(reply))
        #expect(decoded.items.count == 1)
        #expect(decoded.items.first?.isVIPColorful == true)
    }

    @Test func danmakuCRC32AndCloudMergeWorkCorrectly() {
        #expect(DanmakuBlockCloudService.crc32Hex(for: "123456") == "972d361")
    }

    @Test @MainActor func settingsStoreWebDAVExportImportAndCloudDanmakuMerge() throws {
        let source = SettingsStore()
        source.preferences.webdav.uri = "https://dav.example.com/dav"
        source.preferences.minLikeRatioPercent = 3
        source.mergeCloudDanmakuRules([
            CloudDanmakuFilterRule(id: 11, type: .keyword, filter: "剧透"),
            CloudDanmakuFilterRule(id: 12, type: .regex, filter: "^广告.*"),
            CloudDanmakuFilterRule(id: 13, type: .user, filter: "972d361"),
        ])
        #expect(source.matchesBlockedDanmaku("不要剧透") == true)
        #expect(source.matchesBlockedDanmaku("广告推广") == true)

        let data = try source.exportJSONData()
        let restored = SettingsStore()
        try restored.importJSONData(data)
        #expect(restored.preferences.webdav.uri == "https://dav.example.com/dav")
        #expect(restored.preferences.minLikeRatioPercent == 3)
        #expect(restored.ruleItems.count == 3)
    }

    @Test func videoNoteHTMLExtractsParagraphsAndImages() {
        let html = #"<p>第一段笔记内容</p><img data-src="//i0.hdslb.com/bfs/note/demo.jpg"><p>第二段&amp;重点</p>"#
        let extracted = VideoNoteService.extractHTML(html)
        #expect(extracted.paragraphs == ["第一段笔记内容", "第二段&重点"])
        #expect(extracted.images.first?.absoluteString == "https://i0.hdslb.com/bfs/note/demo.jpg")
    }

    @Test func bilibiliLinkParserRecognizesBVAVAndShortLinks() {
        #expect(BilibiliLinkParser.parse("BV1xx411c7mD") == .bvid("BV1xx411c7mD"))
        #expect(BilibiliLinkParser.parse("bv1xx411c7mD") == .bvid("BV1xx411c7mD"))
        #expect(
            BilibiliLinkParser.parse("【超精彩视频】https://www.bilibili.com/video/BV1GJ411x7h7/?spm_id_from=333")
                == .bvid("BV1GJ411x7h7")
        )
        #expect(
            BilibiliLinkParser.parse("https://m.bilibili.com/video/av170001")
                == .bvid("BV17x411w7KC")
        )
        #expect(BilibiliLinkParser.parse("av170001") == .bvid("BV17x411w7KC"))

        if case .shortURL(let url) = BilibiliLinkParser.parse("快来看 https://b23.tv/abc123XYZ 哈哈") {
            #expect(url.absoluteString == "https://b23.tv/abc123XYZ")
        } else {
            Issue.record("Expected b23.tv short URL")
        }

        if case .shortURL(let url) = BilibiliLinkParser.parse("btv.cn/xyz789") {
            #expect(url.absoluteString == "https://btv.cn/xyz789")
        } else {
            Issue.record("Expected btv short URL")
        }

        #expect(BilibiliLinkParser.parse("普通搜索关键词 avatar2026") == .none)
    }

    @Test @MainActor func playbackQueueSupportsOrderModesReorderAndInsertNext() {
        let queue = PlaybackQueue()
        let items = [
            PlaybackQueueItem(bvid: "BV1000000001", title: "第一集"),
            PlaybackQueueItem(bvid: "BV1000000002", title: "第二集"),
            PlaybackQueueItem(bvid: "BV1000000003", title: "第三集"),
        ]
        queue.replace(source: .favoriteFolder(id: 9, title: "测试收藏夹"), items: items, startIndex: 0)
        #expect(queue.currentItem?.bvid == "BV1000000001")

        // 顺序播放推进
        #expect(queue.advanceAfterCompletion(mode: .sequential) == .play(items[1]))
        #expect(queue.currentIndex == 1)
        // 单集循环保持原位
        #expect(queue.advanceAfterCompletion(mode: .singleLoop) == .replayCurrent)
        #expect(queue.currentIndex == 1)
        // 播完暂停不推进
        #expect(queue.advanceAfterCompletion(mode: .pauseAfter) == .pause)
        // 顺序播到末尾
        #expect(queue.advanceAfterCompletion(mode: .sequential) == .play(items[2]))
        #expect(queue.advanceAfterCompletion(mode: .sequential) == .endOfQueue)
        // 列表循环回绕到第一条
        #expect(queue.advanceAfterCompletion(mode: .listLoop) == .play(items[0]))
        #expect(queue.currentIndex == 0)

        // 下一首插队
        let inserted = PlaybackQueueItem(bvid: "BV1000000099", title: "插队视频")
        queue.insertNext(inserted)
        #expect(queue.items[1].bvid == "BV1000000099")
    }

    @Test func downloadItemDecodesLegacyPayloadWithoutCoverURL() throws {
        let legacyJSON = """
        {
          "id": "11111111-1111-1111-1111-111111111111",
          "key": {"video": {"aid": 42, "bvid": "BV1xx411c7mD"}, "cid": 100},
          "title": "旧版下载任务",
          "option": {"quality": 80, "title": "1080P", "estimatedBytes": 1024},
          "phase": "completed",
          "progress": 1.0
        }
        """
        let decoded = try JSONDecoder().decode(DownloadItem.self, from: Data(legacyJSON.utf8))
        #expect(decoded.title == "旧版下载任务")
        #expect(decoded.coverURL == nil)
    }

    @Test func bilibiliIDCodecRoundtripMatchesKnownBVAndAV() {
        // B 站经典公开测试视频 av170001 <-> BV17x411w7KC
        #expect(BilibiliIDCodec.bv2av("BV17x411w7KC") == 170001)
        #expect(BilibiliIDCodec.av2bv(170001) == "BV17x411w7KC")
        #expect(BilibiliIDCodec.bv2av("invalid") == nil)
        #expect(BilibiliIDCodec.extractBVID(from: "推荐看 https://www.bilibili.com/video/BV17x411w7KC/?p=1") == "BV17x411w7KC")
    }

    @Test func commentLinkAnalyzerSplitsVideoCardsAndExternalLinks() {
        let text = "参考视频 https://www.bilibili.com/video/BV17x411w7KC/ 和文档 https://developer.apple.com/documentation/avkit 还有 BV17x411w7KC"
        let cards = BiliCommentLinkAnalyzer.extractVideoCards(in: text)
        #expect(cards.count == 1)
        #expect(cards.first?.bvid == "BV17x411w7KC")

        let external = BiliCommentLinkAnalyzer.detectExternalLinks(in: text)
        #expect(external.count == 1)
        #expect(external.first?.url.absoluteString == "https://developer.apple.com/documentation/avkit")

        let allLinks = BiliCommentLinkAnalyzer.detectAllLinks(in: text)
        #expect(allLinks.count == 2)
    }

    @Test func systemNoticeParserHandlesCategoriesStructuredFieldsAndLinks() {
        #expect(SystemNoticeCategory.classify(title: "举报进展反馈") == .reportFeedback)
        #expect(SystemNoticeCategory.classify(title: "登录操作通知") == .loginNotice)
        #expect(SystemNoticeCategory.classify(title: "服务通知") == .serviceNotice)

        let raw = """
        您的账号在新设备完成登录。
        登录时间：2026-11-28 14:00
        登录地点：上海
        如非本人操作请点击 #{修改密码}{"https://passport.bilibili.com/security"}
        """
        let parsed = SystemNoticeParser.parse(rawText: raw)
        #expect(parsed.extractedFields.count == 2)
        #expect(parsed.extractedFields[0].title == "登录时间")
        #expect(parsed.extractedFields[1].detail == "上海")
        #expect(parsed.inlineLinks.count == 1)
        #expect(parsed.inlineLinks.first?.label == "修改密码")
        #expect(parsed.inlineLinks.first?.rawTarget == "https://passport.bilibili.com/security")
    }

    @Test @MainActor func playerRouterRestoreAndPiPManagerRoutePersistence() {
        let router = PlayerRouter()
        let pip = PictureInPictureManager()
        pip.router = router

        router.open(bvid: "BV17x411w7KC", title: "测试视频")
        pip.recordRouteStack(router.stack)
        #expect(pip.savedRouteStack.count == 1)

        router.dismiss()
        #expect(!router.isPresented)

        router.restore(stack: pip.savedRouteStack)
        #expect(router.isPresented)
        #expect(router.current?.bvid == "BV17x411w7KC")
    }

    @Test func htmlEntityDecoderHandlesNamedAndNumericEntities() {
        #expect(HTMLEntityDecoder.decode("他说：&quot;Hello &amp; &#39;World&#39;&quot;") == "他说：\"Hello & 'World'\"")
        #expect(HTMLEntityDecoder.decode("&ldquo;引用&rdquo; &mdash; &#x27;hex&#x27; &lt;tag&gt;") == "“引用” — 'hex' <tag>")
        #expect(HTMLEntityDecoder.decode("无实体普通文本") == "无实体普通文本")
    }

    @Test func richContentAnalyzerExtractsBilibiliAndWebLinksAndStripsBody() {
        // 独立链接隐藏本体
        let standalone = BiliCommentLinkAnalyzer.extractRichContent(in: "https://b23.tv/abc1234")
        #expect(standalone.cleanedText.isEmpty)
        #expect(standalone.cards == [.bilibiliShortLink(url: URL(string: "https://b23.tv/abc1234")!)])

        // 行内链接拆分为卡片并保留周围文字，且解码 HTML 实体
        let inline = BiliCommentLinkAnalyzer.extractRichContent(
            in: "推荐&quot;好视频&quot; https://www.bilibili.com/BV17x411w7KC 和文档 https://apple.com/swift"
        )
        #expect(inline.cleanedText == "推荐\"好视频\"  和文档")
        #expect(inline.cards.count == 2)
        #expect(inline.cards[0] == .bilibiliVideo(bvid: "BV17x411w7KC", title: nil))
        #expect(inline.cards[1] == .webLink(url: URL(string: "https://apple.com/swift")!))
    }

    @Test func webLinkMetadataParsesSEOTitleSummaryAndFavicon() {
        let html = """
        <html><head>
        <title>Fallback &amp; Title</title>
        <meta property="og:title" content="Apple &quot;SwiftUI&quot; Docs" />
        <meta name="description" content="Build apps across all Apple platforms." />
        <link rel="icon" href="/assets/favicon.png" />
        </head><body></body></html>
        """
        let pageURL = URL(string: "https://developer.apple.com/xcode/swiftui/")!
        let meta = WebLinkMetadataCache.parseHTML(html, pageURL: pageURL)
        #expect(meta.title == "Apple \"SwiftUI\" Docs")
        #expect(meta.summary == "Build apps across all Apple platforms.")
        #expect(meta.faviconURL?.absoluteString == "https://developer.apple.com/assets/favicon.png")
    }

    @Test func bilibiliCDNOptimizerPrioritizesMirrorOverMCDN() {
        let mcdn = URL(string: "https://xy123x45x67x89xy.mcdn.bilivideo.cn:4483/upgcxcode/01/02/test.m4s?os=mcdn")!
        let mirror = URL(string: "https://upos-sz-mirrorcos.bilivideo.com/upgcxcode/01/02/test.m4s?os=cos")!
        let sorted = BilibiliCDNOptimizer.prioritizedURLs(from: [mcdn, mirror])
        #expect(sorted.first == mirror)
        #expect(sorted.last == mcdn)

        // 若全部为 mcdn 且路径为 /upgcxcode/，应自动前置重写镜像节点
        let onlyMcdn = BilibiliCDNOptimizer.prioritizedURLs(from: [mcdn])
        #expect(onlyMcdn.first?.host == "upos-sz-mirrorcos.bilivideo.com")
        #expect(onlyMcdn.last == mcdn)
    }
}
