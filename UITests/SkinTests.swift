import XCTest

/// 换皮肤：长按今天的画面打开，点一张卡片换上。只换样子，份数和金额不变；长按本身什么都不花。
@MainActor
final class SkinTests: XCTestCase {
    private let app = XCUIApplication()

    override func setUp() async throws {
        continueAfterFailure = false
    }

    private func launch(seed: Bool) {
        app.launchArguments = ["-ledger", "uitest-skin", "-seed", seed ? "1" : "0", "-now", "2026-12-16T12:00:00+08:00",
                               "-AppleLanguages", "(zh-Hans)", "-AppleLocale", "zh_CN"]
        app.launch()
        XCTAssertTrue(board.waitForExistence(timeout: 10))
    }

    private var board: XCUIElement { app.descendants(matching: .any)["board"] }

    func testHoldingTodayOpensThePickerWithoutSpending() {
        launch(seed: true)
        XCTAssertEqual(board.value as? String, "9 份，¥180")
        // 按在一瓣上不动：抬起来的那瓣落回去，不花。
        board.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.25)).press(forDuration: 1)
        XCTAssertTrue(app.buttons["skin-orange"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["skin-orange"].isSelected)
        app.buttons["picker-done"].tap()
        XCTAssertTrue(board.waitForExistence(timeout: 5))
        XCTAssertEqual(board.value as? String, "9 份，¥180")
    }

    func testChoosingACardKeepsPortionsAndIsRemembered() {
        launch(seed: true)
        board.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).press(forDuration: 1)
        let cash = app.buttons["skin-cash"]
        XCTAssertTrue(cash.waitForExistence(timeout: 5))
        // 卡片排成一行，往左滑到钞票那张。
        for _ in 0..<6 where !cash.isHittable { app.swipeLeft() }
        cash.tap()
        XCTAssertTrue(board.waitForExistence(timeout: 5))
        XCTAssertEqual(board.value as? String, "9 份，¥180")
        let shot = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        shot.name = "skin-cash"
        shot.lifetime = .keepAlways
        add(shot)

        launch(seed: false)
        XCTAssertEqual(board.value as? String, "9 份，¥180")
        board.press(forDuration: 1)
        XCTAssertTrue(app.buttons["skin-cash"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["skin-cash"].isSelected)
    }
}
