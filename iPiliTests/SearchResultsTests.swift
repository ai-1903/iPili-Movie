//
//  SearchResultsTests.swift
//  iPiliTests
//
//  搜索结果解析与渲染数据单元测试：
//  - 用户 / 番剧 / 影视 / 专栏 四类结果的字段解析
//  - 分组返回（data.result.<category>）与直接数组两种负载形态
//  - 重复条目去重、非法行跳过、超出 Int 范围的数字兜底
//  - 影视签名接口返回空页时的回退判定
//  - 可选：联网端到端验证（默认关闭，见文件末尾说明）
//

import Foundation
import Testing
@testable import iPili

struct SearchResultsTests {

    /// 联网端到端开关：环境变量或模拟器内写 UserDefaults 任一满足即开启。
    static var liveE2EEnabled: Bool {
        ProcessInfo.processInfo.environment["IPILI_LIVE_SEARCH_E2E"] == "1"
            || UserDefaults.standard.bool(forKey: "IPILI.LiveSearchE2E")
    }

    // MARK: - 工具

    private func decode(_ json: String, _ category: SearchCategory) throws -> SearchResultPayload {
        try SearchService.decodeResults(Data(json.utf8), category: category)
    }

    @Test func searchPageUsesServerPageCountForShortPages() throws {
        let data = Data("""
            {"code":0,"data":{"numPages":3,"result":[{"mid":101,"uname":"结果"}]}}
            """.utf8)
        let second = try SearchService.decodePage(data, category: .user, page: 2)
        let last = try SearchService.decodePage(data, category: .user, page: 3)
        #expect(second.nextPage == 3)
        #expect(last.nextPage == nil)
    }

    @Test func appendingSearchPagesPreservesOrderAndDeduplicates() throws {
        let first = try decode("""
            {"code":0,"data":{"result":[{"mid":101,"uname":"原始结果"}]}}
            """, .user)
        let next = try decode("""
            {"code":0,"data":{"result":[{"mid":101,"uname":"重复"},{"mid":202,"uname":"下一页"}]}}
            """, .user)
        guard case .users(let users) = first.appending(next) else {
            Issue.record("期望用户列表")
            return
        }
        #expect(users.map(\.mid) == [101, 202])
        #expect(users.first?.uname == "原始结果")
    }

    @Test func clipboardBVIDAcceptsAdjacentChineseButRejectsLongerIdentifiers() {
        #expect(BilibiliLinkParser.parse("视频BV1sz4y1Q7p9可以看") == .bvid("BV1sz4y1Q7p9"))
        #expect(BilibiliLinkParser.parse("BV1sz4y1Q7p9x") == .none)
    }

    @Test func directSearchLookupRequiresAStandaloneVideoID() {
        #expect(BilibiliLinkParser.standaloneBVID(in: " bv1sz4y1Q7p9 ") == "BV1sz4y1Q7p9")
        #expect(BilibiliLinkParser.standaloneBVID(in: "视频BV1sz4y1Q7p9") == nil)
    }

    // MARK: - 用户

    @Test func userResultsParseFieldsStripHTMLAndDedupe() throws {
        let payload = try decode(
            """
            {"code":0,"data":{"result":[
              {"mid":101,"uname":"<em class=\\"keyword\\">老</em>番茄","upic":"//i0.hdslb.com/bfs/face/a.jpg",
               "usign":"游戏区UP","fans":20000000,"videos":1234,"official_verify":{"type":0}},
              {"mid":101,"uname":"重复条目","fans":1,"videos":1,"official_verify":{"type":0}},
              {"mid":0,"uname":"非法 mid","fans":1},
              {"mid":-5,"uname":"负数 mid","fans":1},
              {"mid":202,"uname":"第二位","fans":10,"videos":2,"official_verify":{"type":1}}
            ]}}
            """,
            .user
        )
        guard case .users(let users) = payload else {
            Issue.record("期望用户列表")
            return
        }
        #expect(users.count == 2, "重复 mid 与非法 mid 都应被剔除")
        #expect(users.map(\.mid) == [101, 202])
        #expect(users[0].uname == "老番茄", "富文本标签应被清理")
        #expect(users[0].fans == 20_000_000)
        #expect(users[0].videos == 1234)
        #expect(users[0].avatarURL?.absoluteString == "https://i0.hdslb.com/bfs/face/a.jpg")
        #expect(users[0].verify == .personalYellow)
        #expect(users[1].verify == .organizationBlue)
    }

    @Test func userResultsClampOutOfRangeNumbers() throws {
        let payload = try decode(
            """
            {"code":0,"data":{"result":[
              {"mid":303,"uname":"溢出统计","fans":99999999999999999999999,"videos":-3,
               "official_verify":{"type":-1}}
            ]}}
            """,
            .user
        )
        guard case .users(let users) = payload, let user = users.first else {
            Issue.record("期望至少一条用户结果")
            return
        }
        #expect(user.fans == 0, "超出 Int 范围的粉丝数应兜底为 0")
        #expect(user.videos == -3)
        #expect(user.verify == .none)
    }

    @Test func userResultsAcceptStringNumbers() throws {
        let payload = try decode(
            """
            {"code":0,"data":{"result":[
              {"mid":"404","uname":"字符串数字","fans":"12","videos":"34","official_verify":{"type":"0"}}
            ]}}
            """,
            .user
        )
        guard case .users(let users) = payload, let user = users.first else {
            Issue.record("期望一条用户结果")
            return
        }
        #expect(user.mid == 404)
        #expect(user.fans == 12)
        #expect(user.videos == 34)
        #expect(user.verify == .personalYellow)
    }

    // MARK: - 番剧 / 影视（共用 PGC 解析）

    @Test func bangumiResultsParseSeasonScoreAndIndex() throws {
        let payload = try decode(
            """
            {"code":0,"data":{"result":[
              {"season_id":9527,"title":"<em class=\\"keyword\\">孤独</em>摇滚","cover":"//i0.hdslb.com/bfs/bangumi/a.jpg",
               "season_type_name":"番剧","areas":"日本","media_score":{"score":9.6},"index_show":"全12话"},
              {"season_id":0,"title":"非法季"},
              {"pgc_season_id":9528,"title":"第二部","season_type_name":"番剧","index_show":""}
            ]}}
            """,
            .bangumi
        )
        guard case .pgc(let items) = payload else {
            Issue.record("期望 PGC 列表")
            return
        }
        #expect(items.count == 2, "season_id 为 0 的行应被跳过")
        #expect(items[0].seasonID == 9527)
        #expect(items[0].title == "孤独摇滚")
        #expect(items[0].score == "9.6 分")
        #expect(items[0].indexShow == "全12话")
        #expect(items[0].coverURL?.absoluteString == "https://i0.hdslb.com/bfs/bangumi/a.jpg")
        #expect(items[1].seasonID == 9528, "pgc_season_id 也应被识别")
        #expect(items[1].score == nil, "评分为 0 时不展示分数")
    }

    @Test func mediaFTResultsParseMovieFields() throws {
        let payload = try decode(
            """
            {"code":0,"data":{"result":[
              {"season_id":7001,"title":"流浪地球","cover":"//i0.hdslb.com/bfs/movie/a.jpg",
               "season_type_name":"电影","areas":"中国大陆","media_score":{"score":0},"index_show":"HD"}
            ]}}
            """,
            .mediaFT
        )
        guard case .pgc(let items) = payload, let movie = items.first else {
            Issue.record("期望一部影视条目")
            return
        }
        #expect(movie.seasonID == 7001)
        #expect(movie.seasonTypeName == "电影")
        #expect(movie.areas == "中国大陆")
        #expect(movie.score == nil)
        #expect(movie.indexShow == "HD")
    }

    // MARK: - 专栏

    @Test func articleResultsParseCoverAuthorAndStats() throws {
        let payload = try decode(
            """
            {"code":0,"data":{"result":[
              {"id":8801,"title":"<em>编程</em>入门","desc":"简介&amp;更多",
               "image_urls":["//i0.hdslb.com/bfs/article/a.jpg"],"author_name":"作者甲",
               "view":15000,"like":230},
              {"cvid":8802,"title":"第二篇","author":{"name":"作者乙"},"view":1},
              {"id":0,"title":"非法专栏"},
              {"id":8801,"title":"重复专栏"}
            ]}}
            """,
            .article
        )
        guard case .articles(let items) = payload else {
            Issue.record("期望专栏列表")
            return
        }
        #expect(items.count == 2, "非法 id 与重复 id 都应被剔除")
        #expect(items[0].id == 8801)
        #expect(items[0].title == "编程入门")
        #expect(items[0].desc == "简介&更多", "HTML 实体应被还原")
        #expect(items[0].coverURL?.absoluteString == "https://i0.hdslb.com/bfs/article/a.jpg")
        #expect(items[0].authorName == "作者甲")
        #expect(items[0].views == 15000)
        #expect(items[0].likes == 230)
        #expect(items[1].id == 8802, "cvid 也应被识别")
        #expect(items[1].authorName == "作者乙", "作者名支持 author.name 兜底")
    }

    // MARK: - 负载形态与错误码

    @Test func groupedPayloadIsSupported() throws {
        let payload = try decode(
            """
            {"code":0,"data":{"result":{"article":[{"id":1,"title":"分组专栏"}]}}}
            """,
            .article
        )
        guard case .articles(let items) = payload else {
            Issue.record("期望专栏列表")
            return
        }
        #expect(items.map(\.id) == [1])
        #expect(items.first?.title == "分组专栏")
    }

    @Test func directArrayPayloadIsSupported() throws {
        let payload = try decode(
            """
            {"code":0,"data":{"result":[{"id":2,"title":"直接数组"}]}}
            """,
            .article
        )
        guard case .articles(let items) = payload else {
            Issue.record("期望专栏列表")
            return
        }
        #expect(items.map(\.id) == [2])
    }

    @Test func emptyResultArrayYieldsEmptyPayload() throws {
        let payload = try decode(#"{"code":0,"data":{"result":[]}}"#, .bangumi)
        #expect(payload.isEmpty)
    }

    @Test func nonZeroCodeThrowsRejected() {
        #expect(throws: ServiceError.self) {
            _ = try decode(#"{"code":-412,"message":"请求被拦截"}"#, .video)
        }
    }

    // MARK: - 视频行顺带覆盖时长与控制字符

    @Test func videoRowsParseDurationAndDropRowsWithoutBVID() throws {
        let payload = try decode(
            """
            {"code":0,"data":{"result":[
              {"bvid":"BV1xx411c7mD","aid":17,"title":"<em>十二</em>分钟","pic":"//i0.hdslb.com/a.jpg",
               "author":"UP主","mid":5,"pubdate":1700000000,"description":"说明","duration":"12:34",
               "play":100,"video_review":2,"review":3,"favorites":4,"like":5},
              {"bvid":"","aid":18,"title":"缺少 bvid"},
              {"aid":19,"title":"缺少 bvid 字段"}
            ]}}
            """,
            .video
        )
        guard case .videos(let videos) = payload else {
            Issue.record("期望视频列表")
            return
        }
        #expect(videos.count == 1, "缺少 bvid 的行应被剔除")
        #expect(videos[0].duration == 754)
        #expect(videos[0].title == "十二分钟")
        #expect(videos[0].stat.view == 100)
        #expect(videos[0].stat.danmaku == 2)
        #expect(videos[0].owner.mid == 5)
    }

    // MARK: - 影视回退判定

    @Test func onlyMediaFTRetriesUnsignedEndpointOnEmptyPage() {
        #expect(SearchService.needsUnsignedRetry(category: .mediaFT, signedResults: .pgc([])))
        #expect(!SearchService.needsUnsignedRetry(category: .bangumi, signedResults: .pgc([])),
                "番剧空页属于正常结果，不应二次请求")
        #expect(!SearchService.needsUnsignedRetry(category: .mediaFT, signedResults: .pgc([
            SearchPGCResult(id: 1, seasonID: 1, title: "t", coverURL: nil,
                            seasonTypeName: "电影", areas: "", score: nil, indexShow: "")
        ])))
        #expect(!SearchService.needsUnsignedRetry(category: .video, signedResults: .videos([])))
        #expect(!SearchService.needsUnsignedRetry(category: .user, signedResults: .users([])))
        #expect(!SearchService.needsUnsignedRetry(category: .article, signedResults: .articles([])))
    }

    // MARK: - 联网端到端验证（默认关闭）

    /// 开启方式（在模拟器 App 容器写入开关后运行）：
    ///   xcrun simctl spawn <UDID> defaults write com.icerya.iPili IPILI.LiveSearchE2E -bool YES
    /// 关闭：
    ///   xcrun simctl spawn <UDID> defaults delete com.icerya.iPili IPILI.LiveSearchE2E
    ///
    /// 覆盖四类结果走真实 B 站搜索接口（含影视签名接口空页回退），用于本地验收，
    /// 不进入默认测试集，避免网络波动让 CI 变红。
    @Test(.enabled(if: SearchResultsTests.liveE2EEnabled))
    func liveSearchReturnsResultsForFourCategories() async throws {
        let cases: [(SearchCategory, String)] = [
            (.user, "老番茄"),
            (.bangumi, "孤独摇滚"),
            (.mediaFT, "流浪地球"),
            (.article, "编程"),
        ]
        for (category, keyword) in cases {
            var filter = SearchFilterState()
            filter.category = category
            let payload = try await SearchService.shared.search(keyword: keyword, filter: filter, page: 1)
            let count: Int
            switch payload {
            case .videos(let list): count = list.count
            case .pgc(let list): count = list.count
            case .live(let list): count = list.count
            case .users(let list): count = list.count
            case .articles(let list): count = list.count
            }
            print("[live-e2e] category=\(category.rawValue) keyword=\(keyword) count=\(count)")
            #expect(count > 0, "\(category.rawValue) 分类的联网搜索结果为空")
        }
    }

    @Test func accountSearchNodeDecodesPaginationLikeEnvelope() throws {
        let node = try JSONDecoder().decode(BiliJSON.self, from: Data(#"{"result":[],"numPages":3,"numResults":42}"#.utf8))

        let first = try SearchService.decodePage(node: node, category: .video, page: 1)
        #expect(first.payload.isEmpty)
        #expect(first.nextPage == 2)

        let last = try SearchService.decodePage(node: node, category: .video, page: 3)
        #expect(last.nextPage == nil)
    }

    @Test func accountSearchNodeRejectsRiskControlVoucher() throws {
        let node = try JSONDecoder().decode(BiliJSON.self, from: Data(#"{"v_voucher":"voucher"}"#.utf8))
        #expect(throws: ServiceError.self) {
            try SearchService.decodePage(node: node, category: .video, page: 1)
        }
    }
}
