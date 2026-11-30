//
//  iPiliUITests.swift
//  iPiliUITests
//
//  验证重构后的播放器（竖屏/横屏、简介展开、五连按钮、评论/相关流加载、多层级路径返回、搜索与异常态）并保存截图。
//

import XCTest

#if !os(macOS)

final class iPiliUITests: XCTestCase {
    private var app: XCUIApplication!
    private var tag = "player-v2"

    override func setUpWithError() throws {
        continueAfterFailure = false
        app = XCUIApplication()
        app.launchArguments = ["-useSampleData"]
        XCUIDevice.shared.orientation = .portrait
    }

    override func tearDownWithError() throws {
        XCUIDevice.shared.orientation = .portrait
    }

    private func shot(_ name: String) {
        let dir = "/tmp/ipili-shots/\(tag)"
        try? FileManager.default.createDirectory(atPath: dir, withIntermediateDirectories: true)
        let data = XCUIScreen.main.screenshot().pngRepresentation
        try? data.write(to: URL(fileURLWithPath: "\(dir)/\(name).png"))
        let att = XCTAttachment(data: data, uniformTypeIdentifier: "public.png")
        att.name = name
        att.lifetime = .keepAlways
        add(att)
    }

    private func openFeed(_ title: String) {
        let btn = app.buttons.matching(NSPredicate(format: "label CONTAINS %@", title)).firstMatch
        for _ in 0..<4 where !btn.isHittable { app.swipeUp() }
        XCTAssertTrue(btn.waitForExistence(timeout: 8), "missing \(title)")
        btn.tap()
    }

    @MainActor
    func testPadPhoneLoginContinueWithKeyboardOpen() {
        app.launch()

        let account = app.buttons["toolbar.account"]
        XCTAssertTrue(account.waitForExistence(timeout: 10))
        account.tap()

        let phone = app.textFields["电话号码"]
        XCTAssertTrue(phone.waitForExistence(timeout: 5))
        phone.tap()
        phone.typeText("1")
        app.buttons["继续"].tap()

        let code = app.textFields["短信验证码"]
        let advanced = code.waitForExistence(timeout: 5)
        shot("phone-login-continue")
        XCTAssertTrue(advanced)
    }

    @MainActor
    func testPlayerSurfaceTapTogglesControls() {
        app.launch()
        openFeed("夜骑")

        let playPause = app.buttons["player.playPause"]
        XCTAssertTrue(playPause.waitForExistence(timeout: 8))
        let blankSurface = app.coordinate(withNormalizedOffset: .zero).withOffset(
            CGVector(dx: app.frame.width * 0.08, dy: playPause.frame.midY - app.frame.minY)
        )

        blankSurface.tap()
        XCTAssertTrue(playPause.waitForNonExistence(timeout: 5))
        blankSurface.tap()
        XCTAssertTrue(playPause.waitForExistence(timeout: 5))
    }

    @MainActor
    func testPlayerPortraitAndLandscape() throws {
        app.launch()
        sleep(1)
        shot("01-home")

        // 1. 点击视频立即进入播放器（竖屏）
        openFeed("夜骑")
        sleep(2)
        shot("02-player-portrait")

        // 2. 简介：默认隐藏详情 -> 点击「显示视频详情」展开
        let infoTab = app.buttons["tab.简介"]
        XCTAssertTrue(infoTab.waitForExistence(timeout: 6))
        infoTab.tap()
        sleep(1)
        shot("03-portrait-info-collapsed")

        let toggleDesc = app.buttons["info.toggleDesc"]
        XCTAssertTrue(toggleDesc.waitForExistence(timeout: 5))
        toggleDesc.tap()
        sleep(1)
        shot("04-portrait-info-expanded")

        // 3. 评论：上方五个互动按钮 + 评论列表
        app.buttons["tab.评论"].tap()
        sleep(1)
        shot("05-portrait-comments")
        app.buttons["action.like"].tap()
        app.buttons["action.coin"].tap()
        app.buttons["action.favorite"].tap()
        sleep(1)
        shot("06-portrait-comments-interacted")

        // 4. 相关视频：点击进入第二层，再返回回到第一层（不直接回首页）
        app.buttons["tab.相关视频"].tap()
        sleep(1)
        shot("07-portrait-related")

        let nextVideo = app.buttons.matching(NSPredicate(format: "label CONTAINS %@", "4K 修复")).firstMatch
        XCTAssertTrue(nextVideo.waitForExistence(timeout: 6))
        nextVideo.tap()
        sleep(2)
        shot("08-level2-long-title")

        // 5. 横屏全屏播放 + 横屏简介（带封面、无 UP 信息）+ 横屏相关视频（横向卡片）
        XCUIDevice.shared.orientation = .landscapeLeft
        sleep(2)
        // 若面板开着先收起以截全屏控件
        if app.buttons["tab.相关视频"].exists {
            app.buttons["tab.相关视频"].tap()
            sleep(1)
        }
        shot("09-landscape-controls")

        app.buttons["tab.简介"].tap()
        sleep(1)
        shot("10-landscape-info")

        app.buttons["tab.相关视频"].tap()
        sleep(1)
        shot("11-landscape-related")

        // 切回竖屏并验证路径返回：点击返回应回到「夜骑」，而不是直接回到首页
        XCUIDevice.shared.orientation = .portrait
        sleep(1)
        app.buttons["player.back"].tap()
        sleep(1)
        shot("12-back-to-level1")

        // 再次点击返回回到首页
        app.buttons["player.back"].tap()
        sleep(1)
        XCTAssertTrue(app.navigationBars["Today"].waitForExistence(timeout: 5))
    }

    @MainActor
    func testRelatedVideosContinueAfterScrolling() {
        app.launch()
        openFeed("夜骑")

        let relatedTab = app.buttons["tab.相关视频"]
        XCTAssertTrue(relatedTab.waitForExistence(timeout: 6))
        relatedTab.tap()

        let finalVideo = app.buttons.matching(NSPredicate(format: "label CONTAINS %@", "雨天的城市漫游")).firstMatch
        let relatedList = app.collectionViews["player.related.list"]
        XCTAssertTrue(relatedList.waitForExistence(timeout: 6))
        for _ in 0..<5 where !finalVideo.isHittable {
            relatedList.swipeUp()
        }
        XCTAssertTrue(finalVideo.waitForExistence(timeout: 6))
        XCTAssertTrue(finalVideo.isHittable)
    }

    @MainActor
    func testVideoDetailDisplaysRegionalCountAndOlderPublicationDate() {
        app.launch()
        openFeed("咖啡馆里的白噪音")

        let infoTab = app.buttons["tab.简介"]
        XCTAssertTrue(infoTab.waitForExistence(timeout: 8))
        infoTab.tap()

        let formatter = DateFormatter()
        formatter.setLocalizedDateFormatFromTemplate("yMMMMdjm")
        // The sample was published 40 days before launch. Allow for time spent navigating.
        let estimate = Date.now.addingTimeInterval(-40 * 86_400)
        let possibleDates = (-2...0).map { formatter.string(from: estimate.addingTimeInterval(Double($0) * 60)) }
        let publication = app.staticTexts.matching(
            NSPredicate(format: "label IN %@", possibleDates)
        ).firstMatch
        XCTAssertTrue(publication.waitForExistence(timeout: 5), app.debugDescription)
        let playCount = 612_000.formatted(.number.notation(.compactName))
        XCTAssertTrue(app.staticTexts.matching(identifier: playCount).allElementsBoundByIndex.contains { $0.isHittable })
    }

    @MainActor
    func testVideoDetailOpensSubtitleAndDanmakuSettings() throws {
        app.launch()
        openFeed("夜骑")
        let more = app.buttons["player.more"]
        XCTAssertTrue(more.waitForExistence(timeout: 8))
        more.tap()
        XCTAssertTrue(app.buttons["字幕"].firstMatch.waitForExistence(timeout: 4))
        app.buttons["弹幕设置"].firstMatch.tap()
        let avoidOverlap = app.switches["弹幕不重叠"]
        XCTAssertTrue(avoidOverlap.waitForExistence(timeout: 4))
        XCTAssertEqual(avoidOverlap.value as? String, "0")
        avoidOverlap.coordinate(withNormalizedOffset: CGVector(dx: 0.90, dy: 0.5)).tap()
        let enabled = XCTNSPredicateExpectation(
            predicate: NSPredicate(format: "value == %@", "1"), object: avoidOverlap
        )
        shot("danmaku-settings-overlap")
        XCTAssertEqual(XCTWaiter.wait(for: [enabled], timeout: 4), .completed)
    }

    @MainActor
    func testSubmittedSearchKeepsNativeFilterVisible() throws {
        app.launch()
        app.tabBars.buttons.matching(NSPredicate(format: "label IN {'搜索','Search'}")).firstMatch.tap()
        let field = app.searchFields.firstMatch
        XCTAssertTrue(field.waitForExistence(timeout: 8))
        field.tap()
        field.typeText("Swift")
        let submit = app.keyboards.buttons.matching(
            NSPredicate(format: "label IN {'search','Search','搜索'}")
        ).firstMatch
        XCTAssertTrue(submit.waitForExistence(timeout: 5))
        submit.tap()

        let filters = app.buttons["search.filters"]
        XCTAssertTrue(filters.waitForExistence(timeout: 8))
        XCTAssertTrue(filters.isHittable)
        XCTAssertTrue(app.buttons["search.sort"].isHittable)
        XCTAssertTrue(app.buttons["search.category"].isHittable)
        XCTAssertLessThan(filters.frame.midX, app.buttons["search.sort"].frame.midX)
        filters.tap()
        XCTAssertTrue(app.navigationBars["筛选条件"].waitForExistence(timeout: 5))
    }

    @MainActor
    func testSearchAndEdgeCases() throws {
        app.launch()
        sleep(1)

        // 搜索路径
        app.tabBars.buttons.matching(NSPredicate(format: "label IN {'搜索','Search'}")).firstMatch.tap()
        sleep(1)
        let field = app.searchFields.firstMatch
        XCTAssertTrue(field.waitForExistence(timeout: 5))
        if app.keyboards.count == 0 { field.tap() }
        field.typeText("咖啡" + XCUIKeyboardKey.return.rawValue)
        sleep(1)
        shot("20-search-results")

        // 点击「三分钟学会手冲咖啡」检查空评论
        let coffee = app.buttons.matching(NSPredicate(format: "label CONTAINS %@", "三分钟学会手冲咖啡")).firstMatch
        XCTAssertTrue(coffee.waitForExistence(timeout: 5))
        coffee.tap()
        sleep(1)
        app.buttons["tab.评论"].tap()
        sleep(1)
        shot("21-comments-empty")
        app.buttons["player.back"].tap()
        sleep(1)

        // 回到 Today 检查播放不可用与缺失封面
        app.tabBars.buttons["Today"].tap()
        sleep(1)
        openFeed("暂无播放资源")
        sleep(1)
        shot("22-player-unavailable")
        app.buttons["player.back"].tap()
    }

    /// iPhone 搜索结果页：顶部「筛选 / 排序 / 类型」三个按钮 + 类型菜单 + 四类结果列表渲染。
    ///
    /// 该用例走真实搜索接口，默认跳过；需要验证时用：
    ///   TEST_RUNNER_IPILI_LIVE_E2E=1 xcodebuild test ... -only-testing:iPiliUITests/iPiliUITests/testSearchToolbarAndFourResultTypesOnPhone
    @MainActor
    func testSearchToolbarAndFourResultTypesOnPhone() throws {
        try XCTSkipUnless(
            ProcessInfo.processInfo.environment["IPILI_LIVE_E2E"] == "1",
            "联网端到端用例，默认跳过"
        )
        app.launchArguments = []
        app.launch()
        sleep(1)

        app.tabBars.buttons.matching(NSPredicate(format: "label IN {'搜索','Search'}")).firstMatch.tap()
        submitSearch("编程")

        // 三个按钮
        let filters = app.buttons["search.filters"]
        XCTAssertTrue(filters.waitForExistence(timeout: 10), "缺少「筛选」按钮")
        XCTAssertTrue(app.buttons["search.sort"].waitForExistence(timeout: 5), "缺少「排序」按钮")
        let category = app.buttons["search.category"]
        XCTAssertTrue(category.waitForExistence(timeout: 5), "缺少「类型」按钮")

        // 默认视频结果
        XCTAssertTrue(
            app.buttons["search.result.video"].firstMatch.waitForExistence(timeout: 25),
            "视频结果未渲染"
        )

        // 排序菜单
        app.buttons["search.sort"].tap()
        XCTAssertTrue(app.buttons["推荐"].waitForExistence(timeout: 5), "排序菜单缺少「推荐」")
        app.buttons["推荐"].tap()

        // 类型菜单六类
        category.tap()
        for title in ["视频", "番剧", "影视", "直播间", "用户", "专栏"] {
            XCTAssertTrue(app.buttons[title].waitForExistence(timeout: 5), "类型菜单缺少「\(title)」")
        }
        // 用户
        app.buttons["用户"].tap()
        XCTAssertTrue(
            app.buttons["search.result.user"].firstMatch.waitForExistence(timeout: 25),
            "用户结果未渲染"
        )
        // 专栏
        selectSearchCategory("专栏")
        XCTAssertTrue(
            app.buttons["search.result.article"].firstMatch.waitForExistence(timeout: 25),
            "专栏结果未渲染"
        )

        // 番剧：换成有命中的关键词
        selectSearchCategory("番剧")
        submitSearch("孤独摇滚")
        XCTAssertTrue(
            app.buttons["search.result.pgc"].firstMatch.waitForExistence(timeout: 25),
            "番剧结果未渲染"
        )

        // 影视：签名接口空页时回退普通接口
        selectSearchCategory("影视")
        submitSearch("流浪地球")
        XCTAssertTrue(
            app.buttons["search.result.pgc"].firstMatch.waitForExistence(timeout: 25),
            "影视结果未渲染"
        )

        // 回到视频打开筛选面板
        selectSearchCategory("视频")
        app.buttons["search.filters"].tap()
        XCTAssertTrue(app.navigationBars["筛选条件"].waitForExistence(timeout: 6), "筛选面板未打开")
        shot("23-search-toolbar-four-types")
    }

    private func submitSearch(_ keyword: String) {
        let field = app.searchFields.firstMatch
        XCTAssertTrue(field.waitForExistence(timeout: 10), "缺少搜索输入框")
        field.tap()
        field.typeText(String(repeating: XCUIKeyboardKey.delete.rawValue, count: 24))
        field.typeText(keyword)
        let submit = app.keyboards.buttons.matching(
            NSPredicate(format: "label IN {'search','Search','搜索'}")
        ).firstMatch
        if submit.waitForExistence(timeout: 5) {
            submit.tap()
        } else {
            XCTAssertTrue(app.keyboards.buttons["Return"].exists, "缺少键盘搜索键")
            app.keyboards.buttons["Return"].tap()
        }
    }

    private func selectSearchCategory(_ title: String) {
        let category = app.buttons["search.category"]
        XCTAssertTrue(category.waitForExistence(timeout: 10), "缺少「类型」按钮")
        category.tap()
        let option = app.buttons[title]
        XCTAssertTrue(option.waitForExistence(timeout: 5), "类型菜单缺少「\(title)」")
        option.tap()
    }
}


#else
final class MacHomeUITests: XCTestCase {
    @MainActor
    func testDesktopSidebarSearchAndAccount() {
        let app = XCUIApplication()
        app.launchArguments = ["-useSampleData"]
        app.launch()
        let home = app.links["夜骑"]
        XCTAssertTrue(home.waitForExistence(timeout: 10))

        app.activate()
        app.typeKey("f", modifierFlags: .command)
        let search = app.descendants(matching: .any)["mac.search.field"].firstMatch
        XCTAssertTrue(search.waitForExistence(timeout: 5))
        search.typeText("咖啡\r")
        XCTAssertTrue(app.links["三分钟学会手冲咖啡"].waitForExistence(timeout: 8))
        XCTAssertFalse(app.buttons["刷新推荐"].exists)

        let screenshot = XCTAttachment(screenshot: app.windows.firstMatch.screenshot())
        screenshot.name = "macOS 搜索"
        screenshot.lifetime = .keepAlways
        add(screenshot)

        let today = app.descendants(matching: .any)["mac.sidebar.today"].firstMatch
        today.click()
        XCTAssertTrue(home.isHittable)
        let account = app.buttons["mac.sidebar.account"]
        XCTAssertTrue(account.isHittable)
        account.click()
        XCTAssertTrue(app.staticTexts["二维码登录"].waitForExistence(timeout: 5))
    }

    @MainActor
    func testTodayShowsRecommendationsAndRefreshes() {
        let app = XCUIApplication()
        app.launchArguments = ["-useSampleData"]
        app.launch()

        let recommendation = app.links["夜骑"]
        XCTAssertTrue(recommendation.waitForExistence(timeout: 10))
        let refresh = app.buttons["刷新推荐"]
        XCTAssertTrue(refresh.exists)
        app.activate()
        refresh.click()
        XCTAssertTrue(recommendation.waitForExistence(timeout: 5))

        let screenshot = XCTAttachment(screenshot: app.windows.firstMatch.screenshot())
        screenshot.name = "macOS Today"
        screenshot.lifetime = .keepAlways
        add(screenshot)
    }
}
#endif
