import Foundation
import Testing
@testable import iPili

struct RegionalFormattingTests {
    @Test func countsFollowLocale() {
        let china = Locale(identifier: "zh_CN")
        let us = Locale(identifier: "en_US")
        #expect(Format.count(12_000, locale: china) == "1.2万")
        #expect(Format.count(100_000_000, locale: china) == "1亿")
        #expect(Format.count(12_000, locale: us) == "12K")
        #expect(Format.count(100_000_000, locale: us) == "100M")
    }

    @Test func videoDateSwitchesAtSevenDaysAndUsesLocalTime() throws {
        let published = Date(timeIntervalSince1970: 1_767_254_400)
        let boundary = published.addingTimeInterval(7 * 24 * 60 * 60)
        let locale = Locale(identifier: "zh_CN")
        let zone = try #require(TimeZone(identifier: "Asia/Shanghai"))
        let recent = Format.videoDate(published, now: boundary.addingTimeInterval(-1), locale: locale, timeZone: zone)
        let old = Format.videoDate(published, now: boundary, locale: locale, timeZone: zone)
        #expect(!recent.contains("2026"))
        #expect(old.contains("2026"))
        #expect(old.contains("1月1日"))
        #expect(old.contains("16:00"))
    }

    @Test func readsBilibiliCountsForRegionalDisplay() {
        #expect(BiliJSON.string("1.2万").displayCount == 12_000)
        #expect(BiliJSON.string("1.5億").displayCount == 150_000_000)
        #expect(BiliJSON.int(12_000).displayCount == 12_000)
        #expect(BiliJSON.string("暂无").displayCount == nil)
    }

    @Test func episodePublicationUsesAvailableTimestamp() throws {
        let episode = try #require(PGCEpisode(.object([
            "id": .int(1), "cid": .int(2),
            "pub_time": .int(0), "release_date": .int(1_767_254_400)
        ])))
        #expect(episode.publishedAt == Date(timeIntervalSince1970: 1_767_254_400))
        let undated = try #require(PGCEpisode(.object(["id": .int(1), "cid": .int(2)])))
        #expect(undated.publishedAt == nil)
    }
}
