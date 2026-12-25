import XCTest

/// 零点结算：新一天第一次打开时播一次，3 秒以内播完，点一下跳过，隔了几天合成一次，播过不再播。
/// 示例数据：12 月 1 日到 15 日每天 9 份，最后三天花了 9、6、2 份，所以存下 0、3、7 份。
@MainActor
final class SettleTests: XCTestCase {
    private let app = XCUIApplication()
    /// 结算先停这么久再开始落。测试启动后要三四秒才看得见画面，不停一下就已经播完了。
    private static let hold: TimeInterval = 8

    override func setUp() async throws {
        continueAfterFailure = false
    }

    private func launch(now: String = "2026-12-16T12:00:00+08:00", seed: Bool, unsettled: Int = 0, recap: Bool = false) {
        app.launchArguments = ["-ledger", "uitest-settle", "-seed", seed ? "1" : "0", "-unsettled", "\(unsettled)", "-now", now, "-hold", "\(Self.hold)",
                               "-recap", recap ? "1" : "0", "-AppleLanguages", "(zh-Hans)", "-AppleLocale", "zh_CN"]
        app.launch()
    }

    private var board: XCUIElement { app.descendants(matching: .any)["board"] }
    private var settlement: XCUIElement { app.buttons["settlement"] }

    /// 橘子第 `index` 瓣的中心，共 9 瓣，从正上方顺时针数。
    private func wedge(_ index: Int) -> XCUICoordinate {
        let angle = -Double.pi / 2 + (Double(index) + 0.5) * 2 * .pi / 9
        return board.coordinate(withNormalizedOffset: CGVector(dx: 0.5 + cos(angle) * 0.25, dy: 0.5 + sin(angle) * 0.25))
    }

    private func expectGone(_ element: XCUIElement, within seconds: TimeInterval, line: UInt = #line) {
        let gone = expectation(for: NSPredicate(format: "exists == false"), evaluatedWith: element)
        XCTAssertEqual(XCTWaiter().wait(for: [gone], timeout: seconds), .completed, line: line)
    }

    func testYesterdayPlaysOnceAndFinishesWithinThreeSeconds() {
        launch(seed: true, unsettled: 1)
        XCTAssertTrue(settlement.waitForExistence(timeout: 10))
        XCTAssertEqual(settlement.label, "昨天存下 7 份")
        let started = Date()
        expectGone(settlement, within: Self.hold + 4)
        XCTAssertLessThan(Date().timeIntervalSince(started), Self.hold + 3)
        XCTAssertEqual(board.value as? String, "9 份，¥189")

        launch(seed: false)
        XCTAssertTrue(board.waitForExistence(timeout: 10))
        XCTAssertFalse(settlement.waitForExistence(timeout: 1.5), "播过了不再播")
    }

    func testSeveralDaysPlayAsOneAndATapSkipsIt() {
        launch(seed: true, unsettled: 3)
        XCTAssertTrue(settlement.waitForExistence(timeout: 10))
        XCTAssertEqual(settlement.label, "这 3 天存下 10 份")
        settlement.tap()
        // 每秒才看一次，所以给 2 秒；自己播完要比这久得多。
        expectGone(settlement, within: 2)
        XCTAssertTrue(board.waitForExistence(timeout: 2))

        launch(seed: false)
        XCTAssertTrue(board.waitForExistence(timeout: 10))
        XCTAssertFalse(settlement.waitForExistence(timeout: 1.5), "跳过也算播过")
    }

    /// 提前存下的那天，存的时候已经看着落进去了：第二天打开时不再播一遍，今天照常打开。
    func testADaySavedEarlyIsNotPlayedAgain() {
        launch(seed: true)
        XCTAssertTrue(board.waitForExistence(timeout: 10))
        XCTAssertFalse(settlement.waitForExistence(timeout: 1.5), "示例数据已经结算到今天")
        wedge(0).tap()
        let close = app.buttons["close-early"]
        XCTAssertTrue(close.waitForExistence(timeout: 3))
        close.tap()
        let saved = expectation(for: NSPredicate(format: "value == %@", "0 份，¥0"), evaluatedWith: board)
        XCTAssertEqual(XCTWaiter().wait(for: [saved], timeout: 4), .completed)

        launch(now: "2026-12-17T09:00:00+08:00", seed: false)
        XCTAssertTrue(board.waitForExistence(timeout: 10))
        XCTAssertFalse(settlement.waitForExistence(timeout: 1.5), "昨天提前存下了，不再播")
        XCTAssertEqual(board.value as? String, "9 份，¥189")
    }

    func testTheNextDayDropsWhatWasLeft() {
        launch(seed: true)
        XCTAssertTrue(board.waitForExistence(timeout: 10))
        XCTAssertFalse(settlement.waitForExistence(timeout: 1.5), "示例数据已经结算到今天")
        wedge(0).tap()
        wedge(4).tap()
        let spent = expectation(for: NSPredicate(format: "value == %@", "7 份，¥147"), evaluatedWith: board)
        XCTAssertEqual(XCTWaiter().wait(for: [spent], timeout: 4), .completed)

        launch(now: "2026-12-17T09:00:00+08:00", seed: false)
        XCTAssertTrue(settlement.waitForExistence(timeout: 10))
        XCTAssertEqual(settlement.label, "昨天存下 7 份")
        let shot = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        shot.name = "settle"
        shot.lifetime = .keepAlways
        add(shot)
        expectGone(settlement, within: Self.hold + 4)
        XCTAssertEqual(board.value as? String, "9 份，¥189")
    }

    /// 2026-12-17 零点前几秒（本地时间），给 `-now` 用。App 开着过零点要自己等到那一刻（`CanvasView.debugMidnight`）。
    private static func beforeMidnight(_ seconds: TimeInterval) -> String {
        let midnight = Calendar.current.date(from: DateComponents(year: 2026, month: 12, day: 17))!
        return ISO8601DateFormatter().string(from: midnight.addingTimeInterval(-seconds))
    }

    /// 开着 App 过零点，旧的那天还有剩，正看着明天：镜头先滑回旧的那天存进去，再到新的一天（12-21 Feong）。
    func testAtMidnightWhatWasLeftIsSavedFromTheOldDay() {
        launch(now: Self.beforeMidnight(15), seed: true)
        XCTAssertTrue(board.waitForExistence(timeout: 10))
        XCTAssertFalse(settlement.exists, "还没到零点")
        app.buttons["next-day"].tap()
        XCTAssertTrue(settlement.waitForExistence(timeout: 20))
        XCTAssertEqual(settlement.label, "昨天存下 9 份")
        expectGone(settlement, within: Self.hold + 5)
        XCTAssertEqual(board.value as? String, "9 份，¥189")
    }

    /// 从设置里打开换样子，锁了屏，过了零点再打开：一页页自己退回今天，看着昨天剩下的存进去（12-25）。
    /// 同一天里回来的，原来在哪一页还在哪一页。
    func testComingBackTheNextDayReturnsToToday() {
        launch(now: Self.beforeMidnight(28), seed: true)
        XCTAssertTrue(board.waitForExistence(timeout: 10))
        let opened = Date()
        app.buttons["store"].tap()
        XCTAssertTrue(app.buttons["settings"].comesUp())
        app.buttons["settings"].tap()
        XCTAssertTrue(app.buttons["settings-skin"].comesUp())
        app.buttons["settings-skin"].tap()
        XCTAssertTrue(app.buttons["picker-back"].comesUp())
        XCUIDevice.shared.press(.home)
        app.activate()
        XCTAssertTrue(app.buttons["picker-back"].comesUp(), "还是同一天，换样子还开着")
        XCTAssertLessThan(Date().timeIntervalSince(opened), 26, "太慢了，已经过了零点，上面那一步不算数")

        XCUIDevice.shared.press(.home)
        Thread.sleep(forTimeInterval: max(30 - Date().timeIntervalSince(opened), 0))
        app.activate()
        XCTAssertTrue(settlement.waitForExistence(timeout: 10))
        XCTAssertEqual(settlement.label, "昨天存下 9 份")
        expectGone(settlement, within: Self.hold + 5)
        XCTAssertTrue(board.comesUp())
        XCTAssertFalse(app.buttons["picker-back"].exists)
        XCTAssertEqual(board.value as? String, "9 份，¥189")
        XCTAssertEqual(board.label, "今天还剩")
    }

    /// 开着 App 过零点，旧的那天没剩（提前存下了）：不播存钱，旧的那天淡掉，新的一天打开。
    func testAtMidnightADayWithNothingLeftJustMakesWayForTheNewOne() {
        launch(now: Self.beforeMidnight(15), seed: true)
        XCTAssertTrue(board.waitForExistence(timeout: 10))
        let close = app.buttons["close-early"]
        XCTAssertTrue(close.waitForExistence(timeout: 3))
        close.tap()
        let saved = expectation(for: NSPredicate(format: "value == %@", "0 份，¥0"), evaluatedWith: board)
        XCTAssertEqual(XCTWaiter().wait(for: [saved], timeout: 4), .completed)
        let opened = expectation(for: NSPredicate(format: "value == %@", "9 份，¥189"), evaluatedWith: board)
        XCTAssertEqual(XCTWaiter().wait(for: [opened], timeout: 20 + Self.hold), .completed)
        XCTAssertFalse(settlement.exists, "没有存下的，不播存钱")
    }

    /// 每个月一个罐子：1 号打开，12 月 31 日剩下的落进 12 月的罐子，盖好走开，1 月的空罐子进来。点一下也能跳过。
    /// 存放处里 12 月的罐子摆在架子上，大罐子是空的。
    func testTheFirstOfTheMonthPutsLastMonthsJarOnTheShelf() {
        launch(now: "2027-01-01T09:00:00+08:00", seed: true, unsettled: 1)
        XCTAssertTrue(settlement.waitForExistence(timeout: 10))
        XCTAssertEqual(settlement.label, "昨天存下 7 份")
        let value = settlement.value as? String ?? ""
        XCTAssertTrue(value.contains("12月一共存下 ¥"), value)
        settlement.tap()
        expectGone(settlement, within: 2)
        XCTAssertTrue(board.waitForExistence(timeout: 2))

        app.buttons["store"].tap()
        let december = app.buttons["shelf-2026-12-01"]
        XCTAssertTrue(december.waitForExistence(timeout: 5))
        XCTAssertTrue(value.hasSuffix(december.label.components(separatedBy: "，存下 ").last ?? "-"), "\(value) \(december.label)")
        XCTAssertEqual(app.staticTexts["saved-month"].label, "1月存下 ¥0", "新罐子是空的，31 日的没有落进来")
    }

    /// 一播完马上点露出的罐子，点得中：盖在最上面「点哪都是跳过」的那层已经拿掉了，不会还在淡出。
    func testTheJarCanBeTappedAsSoonAsTheDayHasOpened() {
        launch(seed: true, unsettled: 1)
        XCTAssertTrue(settlement.waitForExistence(timeout: 10))
        let screen = app.windows.firstMatch.frame.size
        let jar = app.coordinate(withNormalizedOffset: .zero).withOffset(CGVector(dx: screen.width / 2, dy: screen.height * 0.965))
        while settlement.exists {}
        jar.tap()
        XCTAssertTrue(app.buttons["settings"].comesUp(), "进了存放处")
    }

    /// 1 号没打开、2 号才打开：先换罐子，1 号剩下的落进 1 月的新罐子。
    func testSkippingTheFirstStillStartsANewJar() {
        launch(now: "2027-01-02T09:00:00+08:00", seed: true, unsettled: 2)
        XCTAssertTrue(settlement.waitForExistence(timeout: 10))
        XCTAssertEqual(settlement.label, "这 2 天存下 10 份")
        expectGone(settlement, within: Self.hold + 5)
        app.buttons["store"].tap()
        XCTAssertTrue(app.buttons["shelf-2026-12-01"].waitForExistence(timeout: 5))
        XCTAssertEqual(app.staticTexts["saved-month"].label, "1月存下 ¥147", "1 号存下的 7 份在新罐子里")
    }

    /// 新的一个月第一次打开：换完罐子，上个月的回顾盖在今天上面，写 12 月存下多少（和换罐子时写的一样）、提前用过几天。
    /// 点一下收掉，这个月再打开也不出现。
    func testTheFirstOpenOfTheMonthShowsLastMonthsRecapOnce() {
        launch(now: "2027-01-01T09:00:00+08:00", seed: true, unsettled: 1, recap: true)
        XCTAssertTrue(settlement.waitForExistence(timeout: 10))
        let saved = (settlement.value as? String ?? "").components(separatedBy: "12月一共存下 ").last ?? "-"
        settlement.tap()
        let recap = app.descendants(matching: .any)["recap"]
        XCTAssertTrue(recap.waitForExistence(timeout: 3))
        XCTAssertTrue(recap.label.contains("12月"), recap.label)
        XCTAssertTrue(recap.label.contains("存下 " + saved), "\(recap.label) \(saved)")
        XCTAssertTrue(recap.label.contains("一天都没提前用"), recap.label)
        recap.tap()
        expectGone(recap, within: 2)
        XCTAssertEqual(board.value as? String, "9 份，¥189", "收掉以后就是今天")

        app.terminate()
        launch(now: "2027-01-01T20:00:00+08:00", seed: false, recap: true)
        XCTAssertTrue(board.waitForExistence(timeout: 10))
        XCTAssertFalse(recap.exists, "这个月已经看过")
    }
}
