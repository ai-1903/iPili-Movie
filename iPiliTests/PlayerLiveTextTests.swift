#if os(iOS)
import XCTest
@testable import iPili

final class PlayerLiveTextTests: XCTestCase {
    func testAspectFillKeepsTheFullImageMappingOutsideTheViewport() {
        let rect = PlayerLiveTextCoordinator.normalizedContentRect(
            CGRect(x: -80, y: 0, width: 360, height: 200),
            in: CGRect(x: 0, y: 0, width: 200, height: 200)
        )
        XCTAssertEqual(rect, CGRect(x: -0.4, y: 0, width: 1.8, height: 1))
    }

    func testAspectFitKeepsTheLetterboxOffset() {
        let rect = PlayerLiveTextCoordinator.normalizedContentRect(
            CGRect(x: 0, y: 50, width: 200, height: 100),
            in: CGRect(x: 0, y: 0, width: 200, height: 200)
        )
        XCTAssertEqual(rect, CGRect(x: 0, y: 0.25, width: 1, height: 0.5))
    }

    @MainActor
    func testReadyPausedVideoRequiresDanmakuOffAndNoPlaybackTransition() async throws {
        let url = try XCTUnwrap(SampleData.sampleMediaURL)
        let info = PlayInfo(url: url, quality: 80, acceptQuality: [], acceptDesc: [], subtitles: [])
        let controller = PlayerController()
        controller.load(bvid: "live-text-test", cid: 1, info: info, autoplay: false)

        for _ in 0..<100 {
            if controller.isReadyToPlay { break }
            try await Task.sleep(for: .milliseconds(30))
        }
        XCTAssertTrue(controller.isReadyToPlay)
        XCTAssertFalse(controller.canAnalyzePausedFrame)

        controller.isDanmakuEnabled = false
        XCTAssertTrue(controller.canAnalyzePausedFrame)

        controller.beginScrubbing()
        XCTAssertFalse(controller.canAnalyzePausedFrame)
        controller.endScrubbing(at: 1)
        XCTAssertFalse(controller.canAnalyzePausedFrame)
        for _ in 0..<100 {
            if controller.canAnalyzePausedFrame { break }
            try await Task.sleep(for: .milliseconds(30))
        }
        XCTAssertTrue(controller.canAnalyzePausedFrame)

        let oldSource = UUID()
        let newSource = UUID()
        controller.beginSourceChange(oldSource)
        controller.beginSourceChange(newSource)
        controller.endSourceChange(oldSource)
        XCTAssertFalse(controller.canAnalyzePausedFrame)
        controller.endSourceChange(newSource)
        XCTAssertTrue(controller.canAnalyzePausedFrame)

        controller.isPiPActive = true
        XCTAssertFalse(controller.canAnalyzePausedFrame)
    }
}
#endif
