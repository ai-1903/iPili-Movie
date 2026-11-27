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
