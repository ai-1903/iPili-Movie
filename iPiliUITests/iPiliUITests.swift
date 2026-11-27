//
//  iPiliUITests.swift
//  iPiliUITests
//
//  走通两条验收路径并把截图写到 SHOT_DIR（默认 /tmp/ipili-shots）。
//

import XCTest

final class iPiliUITests: XCTestCase {
    private var app: XCUIApplication!
    private var tag = "default"

    override func setUpWithError() throws {
        continueAfterFailure = false
        app = XCUIApplication()
    }

    private func shot(_ name: String) {
        let dir = "/tmp/ipili-shots/\(tag)"
        try? FileManager.default.createDirectory(atPath: dir, withIntermediateDirectories: true)
        let data = XCUIScreen.main.screenshot().pngRepresentation
        try? data.write(to: URL(fileURLWithPath: "\(dir)/\(name).png"))
        let att = XCTAttachment(data: data, uniformTypeIdentifier: "public.png")
        att.name = name; att.lifetime = .keepAlways; add(att)
    }

    private func openFeed(_ title: String) {
        let cell = app.buttons.matching(NSPredicate(format: "label CONTAINS %@", title)).firstMatch
        XCTAssertTrue(cell.waitForExistence(timeout: 8), "missing \(title)")
        cell.tap()
    }

    @MainActor
    func testBrowseFlow() throws {
        app.launch()
        sleep(1)
        shot("01-home")

        // 长标题详情
        app.swipeUp(); sleep(1); shot("02-home-scrolled"); app.swipeDown()
        openFeed("夜骑")
        sleep(1); shot("03-detail")

        // 播放 → 暂停 → 拖动进度
        app.buttons["player.play"].tap()
        sleep(3); shot("04-playing")
        let player = app.otherElements["player.view"]
        XCTAssertTrue(player.waitForExistence(timeout: 5))
        player.tap(); sleep(1); shot("05-player-controls")
        let pause = app.buttons.matching(NSPredicate(format: "label IN {'Pause','暂停'}")).firstMatch
        if pause.exists { pause.tap() }
        let slider = app.sliders.firstMatch
        if slider.waitForExistence(timeout: 3) {
            slider.adjust(toNormalizedSliderPosition: 0.7); sleep(1)
        }
        shot("06-player-paused-seeked")

        // 评论
        app.buttons["detail.comments"].tap()
        sleep(1); shot("07-comments")
        app.navigationBars.buttons.element(boundBy: 0).tap()

        // 相关视频流
        let related = app.buttons["detail.related"]
        for _ in 0..<4 where !related.isHittable { app.swipeUp() }
        related.tap()
        sleep(1); shot("08-related-feed")
        app.cells.element(boundBy: 0).tap()
        sleep(1); shot("09-related-detail")
        app.navigationBars.buttons.element(boundBy: 0).tap()
        sleep(1); shot("10-back-to-related")
        app.navigationBars.buttons.element(boundBy: 0).tap()
        sleep(1); shot("11-back-to-original-detail")
    }

    @MainActor
    func testSearchFlow() throws {
        app.launch()
        app.tabBars.buttons.matching(NSPredicate(format: "label IN {'搜索','Search'}")).firstMatch.tap()
        sleep(1); shot("20-search-empty")
        app.terminate(); app.launch(); shot("20b-tabbar-idle")
        app.tabBars.buttons.matching(NSPredicate(format: "label IN {'搜索','Search'}")).firstMatch.tap(); sleep(1)
        let field = app.searchFields.firstMatch
        XCTAssertTrue(field.waitForExistence(timeout: 5))
        if app.keyboards.count == 0 { field.tap() }
        field.typeText("咖啡")
        app.keyboards.buttons["search"].tap()
        sleep(1); shot("21-search-results")
        // 清除
        app.buttons["Clear text"].tap(); sleep(1); shot("22-search-cleared")
        field.typeText("不存在的词"); app.keyboards.buttons["search"].tap(); sleep(1); shot("23-search-noresult")
        app.buttons["Clear text"].tap()
        field.typeText("咖啡"); app.keyboards.buttons["search"].tap(); sleep(1)
        app.cells.element(boundBy: 0).tap()
        sleep(1); shot("24-search-detail")
    }

    @MainActor
    func testEdgeCases() throws {
        app.launch()
        app.swipeUp(); sleep(1)
        shot("30-home-edge-scrolled")
        app.swipeDown()
        // 评论为空
        openFeed("三分钟学会手冲咖啡"); sleep(1)
        app.buttons["detail.comments"].tap(); sleep(1); shot("31-comments-empty")
        app.navigationBars.buttons.element(boundBy: 0).tap()
        app.navigationBars.buttons.element(boundBy: 0).tap()
        // 缺失封面
        app.swipeUp(); sleep(1)
        openFeed("缺失封面示例"); sleep(1); shot("32-detail-missing-cover")
        app.navigationBars.buttons.element(boundBy: 0).tap()
        // 播放不可用
        app.swipeUp(); sleep(1)
        openFeed("暂无播放资源"); sleep(1)
        app.buttons["player.play"].tap(); sleep(1); shot("33-player-unavailable")
        app.navigationBars.buttons.element(boundBy: 0).tap()
        // 长标题
        app.swipeDown(); sleep(1)
        openFeed("4K 修复"); sleep(1); shot("34-detail-long-title")
    }

    @MainActor
    func testDarkLargeText() throws {
        tag = "dark-ax"
        app.launchArguments += ["-AppleInterfaceStyle", "Dark", "-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityL"]
        app.launch()
        sleep(1); shot("40-home")
        openFeed("夜骑"); sleep(1); shot("41-detail")
        app.buttons["detail.comments"].tap(); sleep(1); shot("42-comments")
        app.navigationBars.buttons.element(boundBy: 0).tap()
        app.navigationBars.buttons.element(boundBy: 0).tap()
        app.tabBars.buttons.matching(NSPredicate(format: "label IN {'搜索','Search'}")).firstMatch.tap(); sleep(1)
        let field = app.searchFields.firstMatch
        if app.keyboards.count == 0 { field.tap() }
        field.typeText("咖啡"); app.keyboards.buttons["search"].tap(); sleep(1); shot("43-search")
    }
}
