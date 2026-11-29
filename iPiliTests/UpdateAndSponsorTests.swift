import Foundation
import Testing
@testable import iPili

struct UpdateAndSponsorTests {
    @Test func releaseComparisonUsesNumericComponentsAndStableTags() {
        #expect(AppRelease.isNewer("v1.10.0", than: "1.9.9"))
        #expect(!AppRelease.isNewer("v1.2.0", than: "1.2"))
        #expect(!AppRelease.isNewer("v2.0.0-beta.1", than: "1.2"))
    }

    @Test func skipSegmentsUseHalfOpenIntervalsAndRejectMalformedData() throws {
        let json = #"[false,{"UUID":"bad","category":"sponsor","segment":"invalid"},{"UUID":"a","category":"sponsor","actionType":"skip","segment":[3,8]},{"UUID":"b","category":"intro","segment":[8,3]},{"UUID":"c","category":"poi_highlight","actionType":"poi","segment":[9,9]}]"#
        let segments = try SponsorBlockClient.decodeSegments(Data(json.utf8))
        try #require(segments.map(\.id) == ["a", "c"])
        #expect(segments[0].contains(3))
        #expect(!segments[0].contains(8))
        #expect(!segments[1].contains(9))
    }

    @Test func pgcSkipsAreIndependentOfCommunitySettings() throws {
        let json = #"""
        {"video_info":{"durl":[{"url":"https://example.com/clip.mp4"}],"clip_info_list":[
            {"clipType":"CLIP_TYPE_OP","start":0,"end":12.5},
            {"clipType":"CLIP_TYPE_ED","start":100,"end":110},
            {"clipType":"CLIP_TYPE_ED","start":42,"end":40}
        ]}}
        """#
        let payload = try JSONDecoder().decode(BiliJSON.self, from: Data(json.utf8))
        let info = try PGCService.decodePlayInfo(payload, cid: 1, quality: nil)
        #expect(info.chapterSkips.map(\.category) == [.intro, .outro])
        #expect(info.chapterSkips.map(\.end) == [12.5, 110])
        let intro = try #require(info.chapterSkips.first)
        var preferences = ContentPreferences()
        #expect(SponsorPlaybackSettings(preferences).mode(for: intro) == .manual)
        preferences.pgcSkipType = .off
        #expect(SponsorPlaybackSettings(preferences).mode(for: intro) == .off)
    }

    @Test func olderPreferencesRetainExistingTogglesAndUseNewDefaults() throws {
        let preferences = try JSONDecoder().decode(
            ContentPreferences.self, from: Data(#"{"enableSponsorBlock":true,"autoCheckUpdate":false}"#.utf8)
        )
        #expect(preferences.enableSponsorBlock)
        #expect(!preferences.autoCheckUpdate)
        #expect(preferences.sponsorBlockServer == SponsorBlockClient.defaultServer)
        #expect(preferences.sponsorUserID == nil)
        let sponsor = SponsorSegment(id: "one", category: .sponsor, start: 2, end: 4)
        #expect(SponsorPlaybackSettings(preferences).mode(for: sponsor) == .once)
    }
}
