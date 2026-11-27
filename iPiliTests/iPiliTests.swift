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
