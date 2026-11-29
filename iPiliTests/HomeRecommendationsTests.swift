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
}
