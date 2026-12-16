import XCTest

/// 第一次打开：填完四步就能开始用，挑的皮肤也记住了。
@MainActor
final class SetupTests: XCTestCase {
    func testFirstLaunchLeadsToTodayAndIsRemembered() {
        continueAfterFailure = false
        let app = XCUIApplication()
        let common = ["-ledger", "uitest-setup", "-now", "2026-12-16T12:00:00+08:00", "-AppleLanguages", "(zh-Hans)", "-AppleLocale", "zh_CN"]
        app.launchArguments = common + ["-reset", "1"]
        app.launch()

        let income = app.textFields["income"]
        XCTAssertTrue(income.waitForExistence(timeout: 10))
        XCTAssertFalse(app.buttons["next"].isEnabled)
        snapshot("1")
        income.tap()
        income.typeText("8000")
        app.textFields["reserved"].tap()
        app.textFields["reserved"].typeText("2000")
        snapshot("2")
        app.buttons["next"].tap()

        XCTAssertTrue(app.buttons["payday-31"].waitForExistence(timeout: 5))
        app.buttons["payday-31"].tap()
        snapshot("3")
        app.buttons["payday-1"].tap()
        app.buttons["next"].tap()

        XCTAssertTrue(app.buttons["¥50"].waitForExistence(timeout: 5))
        app.buttons["¥50"].tap()
        XCTAssertTrue(app.staticTexts["summary"].label.hasSuffix("分成 3 份"), app.staticTexts["summary"].label)
        snapshot("50")
        app.buttons["¥20"].tap()
        XCTAssertTrue(app.staticTexts["summary"].label.hasSuffix("分成 9 份"), app.staticTexts["summary"].label)
        snapshot("4")
        app.buttons["next"].tap()

        // 最后一步挑皮肤：点了就预览，份数不变。
        XCTAssertTrue(app.buttons["skin-sheep"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["skin-orange"].isSelected)
        app.buttons["skin-sheep"].tap()
        XCTAssertTrue(app.buttons["skin-sheep"].isSelected)
        snapshot("skin")
        app.buttons["next"].tap()

        let board = app.descendants(matching: .any)["board"]
        XCTAssertTrue(board.waitForExistence(timeout: 5))
        XCTAssertEqual(board.value as? String, "9 份，¥180")
        snapshot("5")

        app.launchArguments = common
        app.launch()
        XCTAssertTrue(board.waitForExistence(timeout: 10))
        XCTAssertEqual(board.value as? String, "9 份，¥180")
        board.press(forDuration: 1)
        XCTAssertTrue(app.buttons["skin-sheep"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["skin-sheep"].isSelected, "设置里挑的皮肤记进了账本")
    }

    private func snapshot(_ name: String) {
        Thread.sleep(forTimeInterval: 1)
        let shot = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        shot.name = "setup-\(name)"
        shot.lifetime = .keepAlways
        add(shot)
    }
}
