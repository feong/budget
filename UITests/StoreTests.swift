import XCTest

/// 存放处：往上滑或点罐口进来，往下滑或点按钮回去。设置只从这里的齿轮进。
/// 示例数据：12 月 1 日到 15 日一共存下 56 份，15 日存下 7 份。
@MainActor
final class StoreTests: XCTestCase {
    private let app = XCUIApplication()

    override func setUp() async throws {
        continueAfterFailure = false
    }

    private func launch() {
        app.launchArguments = ["-ledger", "uitest-store", "-seed", "1", "-now", "2026-12-16T12:00:00+08:00",
                               "-AppleLanguages", "(zh-Hans)", "-AppleLocale", "zh_CN"]
        app.launch()
        XCTAssertTrue(board.waitForExistence(timeout: 10))
    }

    private var board: XCUIElement { app.descendants(matching: .any)["board"] }
    private var total: XCUIElement { app.descendants(matching: .any)["saved-total"] }

    /// 橘子第 `index` 瓣的中心，共 9 瓣，从正上方顺时针数。
    private func wedge(_ index: Int) -> XCUICoordinate {
        let angle = -Double.pi / 2 + (Double(index) + 0.5) * 2 * .pi / 9
        return board.coordinate(withNormalizedOffset: CGVector(dx: 0.5 + cos(angle) * 0.25, dy: 0.5 + sin(angle) * 0.25))
    }

    private func expect(_ value: String, line: UInt = #line) {
        let match = expectation(for: NSPredicate(format: "value == %@", value), evaluatedWith: board)
        XCTAssertEqual(XCTWaiter().wait(for: [match], timeout: 4), .completed, "\(board.value ?? "")", line: line)
    }

    func testSwipingUpShowsWhatWasSavedAndSwipingDownGoesBack() {
        launch()
        let bottom = app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.93))
        bottom.press(forDuration: 0.05, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)))
        XCTAssertTrue(total.waitForExistence(timeout: 5))
        XCTAssertTrue(total.label.hasSuffix("56 份"), total.label)
        XCTAssertTrue(app.staticTexts["saved-period"].label.hasPrefix("这一期 56 份"), app.staticTexts["saved-period"].label)

        let day = app.descendants(matching: .any)["day-2026-12-15"]
        XCTAssertEqual(day.value as? String, "存下 7 份")
        XCTAssertEqual(app.staticTexts["month"].label, "2026年12月")
        XCTAssertFalse(app.buttons["month-previous"].isEnabled, "12 月以前没有账")
        XCTAssertFalse(app.buttons["month-next"].isEnabled)
        let shot = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        shot.name = "store"
        shot.lifetime = .keepAlways
        add(shot)

        app.swipeDown()
        XCTAssertTrue(board.waitForExistence(timeout: 5))
        XCTAssertFalse(total.waitForExistence(timeout: 1))

        // 拖一小段慢慢松手：画面跟着走一点，再弹回今天。
        bottom.press(forDuration: 0.05, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.85)),
                     withVelocity: .slow, thenHoldForDuration: 0.3)
        XCTAssertFalse(total.waitForExistence(timeout: 1.5), "拖得不够远，应该回到今天")
        XCTAssertTrue(board.isHittable)
        XCTAssertFalse(total.exists)

        // 不滑也能进出。
        app.buttons["store"].tap()
        XCTAssertTrue(total.waitForExistence(timeout: 5))
        app.buttons["store-close"].tap()
        XCTAssertTrue(board.waitForExistence(timeout: 5))
        expect("9 份，¥180")
    }

    /// 今天已经花了一份，所以新的分法从明天起用，今天照旧。
    func testChangingThePlanOnlyAffectsUntouchedDays() {
        launch()
        wedge(0).tap()
        expect("8 份，¥160")

        app.buttons["store"].tap()
        XCTAssertTrue(app.buttons["settings"].waitForExistence(timeout: 5))
        app.buttons["settings"].tap()
        XCTAssertTrue(app.buttons["settings-plan"].waitForExistence(timeout: 5))
        app.buttons["settings-plan"].tap()

        let income = app.textFields["income"]
        XCTAssertTrue(income.waitForExistence(timeout: 5))
        XCTAssertEqual(income.value as? String, "8000", "先填好现在的分法")
        app.buttons["next"].tap()
        XCTAssertTrue(app.buttons["payday-1"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["payday-1"].isSelected)
        app.buttons["next"].tap()
        XCTAssertTrue(app.buttons["¥50"].waitForExistence(timeout: 5))
        app.buttons["¥50"].tap()
        XCTAssertTrue(app.staticTexts["effective"].label.contains("12月17日"), app.staticTexts["effective"].label)
        app.buttons["next"].tap()

        XCTAssertTrue(app.buttons["settings-plan"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["settings-plan"].label.contains("一份 ¥50"), app.buttons["settings-plan"].label)
        app.buttons["settings-close"].tap()
        app.buttons["store-close"].tap()
        expect("8 份，¥160")

        // 花完今天，看明天：按新的分。
        for index in 1..<9 { wedge(index).tap() }
        expect("0 份，¥0")
        app.buttons["next-day"].tap()
        expect("3 份，¥150")
    }

    func testTheSkinCanBeChangedFromSettings() {
        launch()
        app.buttons["store"].tap()
        XCTAssertTrue(app.buttons["settings"].waitForExistence(timeout: 5))
        app.buttons["settings"].tap()
        app.buttons["settings-skin"].tap()
        let sheep = app.buttons["skin-sheep"]
        XCTAssertTrue(sheep.waitForExistence(timeout: 5))
        for _ in 0..<6 where !sheep.isHittable { app.swipeLeft() }
        sheep.tap()
        XCTAssertTrue(app.buttons["settings-skin"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["settings-skin"].label.contains("数羊"), app.buttons["settings-skin"].label)
    }
}
