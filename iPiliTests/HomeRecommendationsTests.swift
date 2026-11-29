import Foundation
import Testing
@testable import iPili

struct HomeRecommendationsTests {
    @Test func routesEachSourceWithItsOwnPagination() {
        let web = HomeRecommendationRequest(source: .web, page: 2)
        let desktop = HomeRecommendationRequest(source: .desktop, page: 2)
        let app = HomeRecommendationRequest(source: .app, page: 2)

        #expect(web.path == "/x/web-interface/wbi/index/top/feed/rcmd")
        #expect(web.query["feed_version"] == "V8")
        #expect(web.query["brush"] == "2")
        #expect(desktop.path == web.path)
        #expect(desktop.query["feed_version"] == "V1")
        #expect(desktop.query["plat"] == "1")
        #expect(desktop.query["ps"] == "30")
        #expect(desktop.query["fresh_type"] == "4")
        #expect(HomeRecommendationRequest(source: .desktop, page: 1).query["fresh_type"] == "0")
        #expect(app.path == "/x/v2/feed/index")
        #expect(app.query["idx"] == "1")
        #expect(app.query["pull"] == "false")
        #expect(HomeRecommendationRequest(source: .app, page: 1).query["pull"] == "true")
    }

    @Test func appCardsDeriveVideoIDsAndSkipAds() throws {
        let data = Data("""
        {"items":[
          {"card_goto":"av","can_play":1,"param":"170001","title":"Video","cover":"//i0.hdslb.com/cover.jpg",
           "args":{"up_id":"42","up_name":"Creator"},"player_args":{"cid":123,"duration":45},
           "cover_left_text_1":"1.2万","cover_left_text_2":"55"},
          {"card_goto":"av","can_play":1,"param":"170001","title":"Ad","ad_info":{}},
          {"card_goto":"live","can_play":1,"param":"170001","title":"Live"}
        ]}
        """.utf8)
        let payload = try JSONDecoder().decode(BiliJSON.self, from: data)
        let videos = HomeRecommendationRequest(source: .app, page: 1).videos(from: payload)
        #expect(videos.count == 1)
        let video = try #require(videos.first)
        #expect(video.bvid == "BV17x411w7KC")
        #expect(video.cid == 123)
        #expect(video.duration == 45)
        #expect(video.owner.mid == 42)
        #expect(video.stat.view == 12_000)
        #expect(video.stat.danmaku == 55)
    }

    @Test func facesFillOnlyMissingOwnersAndKeepExisting() {
        func make(mid: Int, face: String?, title: String) -> Video {
            Video(
                bvid: "BV1\(title)", aid: mid, cid: 1, pic: nil, title: title, pubdate: 0, desc: "",
                duration: 60,
                owner: Owner(mid: mid, name: "UP\(mid)", face: face),
                stat: VideoStat(view: 0, danmaku: 0, reply: 0, favorite: 0, coin: 0, share: 0, like: 0),
                dimension: Dimension(width: 1920, height: 1080)
            )
        }

        let missing = make(mid: 42, face: nil, title: "A")
        let existing = make(mid: 43, face: "https://i0.hdslb.com/bfs/face/keep.jpg", title: "B")
        let unknownUP = make(mid: 0, face: nil, title: "C")

        let filled = BilibiliVideoRepository.applyingFaces(
            [42: "https://i0.hdslb.com/bfs/face/new.jpg", 0: "https://i0.hdslb.com/bfs/face/ignored.jpg"],
            to: [missing, existing, unknownUP]
        )

        #expect(filled.count == 3)
        #expect(filled[0].owner.face == "https://i0.hdslb.com/bfs/face/new.jpg")
        #expect(filled[1].owner.face == "https://i0.hdslb.com/bfs/face/keep.jpg")
        #expect(filled[2].owner.face == nil)
        #expect(BilibiliVideoRepository.applyingFaces([:], to: [missing]).first?.owner.face == nil)
    }

    @Test func avatarCacheExpiresEntries() async {
        let cache = UPFaceCache(ttl: 60, capacity: 8)
        let start = Date(timeIntervalSince1970: 3_000_000)
        await cache.store("A", for: 1, now: start)

        let fresh = await cache.face(for: 1, now: start.addingTimeInterval(59))
        #expect(fresh == "A")

        let stale = await cache.face(for: 1, now: start.addingTimeInterval(61))
        #expect(stale == nil)
        let remaining = await cache.count
        #expect(remaining == 0)
    }

    @Test func avatarCacheEvictsOldestBeyondCapacity() async {
        let cache = UPFaceCache(ttl: 600, capacity: 2)
        let now = Date(timeIntervalSince1970: 4_000_000)
        await cache.store("A", for: 1, now: now)
        await cache.store("B", for: 2, now: now)
        await cache.store("C", for: 3, now: now)

        let count = await cache.count
        #expect(count == 2)
        let evicted = await cache.face(for: 1, now: now)
        #expect(evicted == nil)
        let kept = await cache.face(for: 3, now: now)
        #expect(kept == "C")
    }
}
