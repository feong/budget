import XCTest

/// 锦鲤没有板子也没有罐子，整块屏幕是一片水，鱼在里面到处游。点一条就花一份；从它身上拖开是走到别处，不花；
/// 点在水上什么都不发生，花掉的只能靠回退按钮放回。
/// `-calm 1`：鱼待在原处只摆尾，在哪由看不见的 `animal-0`…报出来。
@MainActor
final class KoiTests: XCTestCase {
    private let app = XCUIApplication()

    override func setUp() async throws {
        continueAfterFailure = false
    }

    private func launch(now: String = "2026-12-16T12:00:00+08:00") {
        app.launchArguments = ["-ledger", "uitest-koi", "-seed", "1", "-now", now, "-skin", "koi", "-calm", "1",
                               "-AppleLanguages", "(zh-Hans)", "-AppleLocale", "zh_CN"]
        app.launch()
        XCTAssertTrue(board.waitForExistence(timeout: 10))
        expect("9 份，¥189")
    }

    private var board: XCUIElement { app.descendants(matching: .any)["board"] }
    private var undo: XCUIElement { app.buttons["undo"] }
    private func fish(_ slot: Int) -> XCUIElement { app.descendants(matching: .any)["animal-\(slot)"] }

    /// 一条鱼的正中，先等它在。按屏幕量，不挂在它身上：它花掉以后，同一个地方还能再点。
    private func middle(_ slot: Int) -> XCUICoordinate {
        XCTAssertTrue(fish(slot).waitForExistence(timeout: 5), "\(slot)")
        let frame = fish(slot).frame
        return app.coordinate(withNormalizedOffset: .zero).withOffset(CGVector(dx: frame.midX, dy: frame.midY))
    }

    private func expect(_ value: String, _ message: String = "", line: UInt = #line) {
        let match = expectation(for: NSPredicate(format: "value == %@", value), evaluatedWith: board)
        XCTAssertEqual(XCTWaiter().wait(for: [match], timeout: 4), .completed, "\(message) \(board.value ?? "")", line: line)
    }

    private func snapshot(_ name: String) {
        let shot = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        shot.name = name
        shot.lifetime = .keepAlways
        add(shot)
    }

    func testTryingCountsBringsFishAndSendsThemAway() {
        launch()
        tryCounts(app, under: true)
    }

    func testTappingAFishSpendsItAndTheWaterDoesNothing() {
        launch()
        snapshot("koi-today")
        let place = middle(2)
        place.tap()
        expect("8 份，¥168")
        XCTAssertTrue(fish(2).waitForNonExistence(timeout: 3), "潜下去了")
        // 同一个地方再点一下，那里只剩水。
        place.tap()
        Thread.sleep(forTimeInterval: 0.6)
        expect("8 份，¥168", "点在水上不花也不放回")
        for slot in [0, 5] { middle(slot).tap() }
        expect("6 份，¥126")
        snapshot("koi-three-spent")
        for left in 7...9 {
            undo.tap()
            expect("\(left) 份，¥\(left * 21)")
        }
        for slot in [0, 2, 5] { XCTAssertTrue(fish(slot).waitForExistence(timeout: 3), "\(slot) 浮上来了") }
    }

    func testDraggingFromAFishMovesTheCameraAndSpendsNothing() {
        launch()
        // 最靠下的一条，往上拖得开。
        let low = (0..<9).max { fish($0).frame.midY < fish($1).frame.midY }!
        middle(low).press(forDuration: 0.05, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.15)))
        XCTAssertTrue(app.descendants(matching: .any)["saved-total"].comesUp(), "从鱼身上往上拖，进存放处")
        snapshot("koi-store")
        app.buttons["store-close"].tap()
        expect("9 份，¥189")
        // 最靠右的一条，往左拖得开：去明天，荷叶还盖着，鱼都没露面。
        let right = (0..<9).max { fish($0).frame.midX < fish($1).frame.midX }!
        middle(right).press(forDuration: 0.05, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.02, dy: 0.4)))
        XCTAssertTrue(app.buttons["today"].comesUp())
        XCTAssertFalse(fish(0).exists)
        snapshot("koi-tomorrow")
        app.buttons["today"].tap()
        expect("9 份，¥189", "拖了两回，一份都没花")
        // 底下漂着的荷叶点一下也能进存放处。
        app.descendants(matching: .any)["store"].tap()
        XCTAssertTrue(app.descendants(matching: .any)["saved-total"].comesUp())
    }

    /// 存放处点在水上，近处的鱼蹿开，别的什么都不发生；架子、曲线、齿轮照旧归它们自己。
    func testTappingTheWaterInTheStoreLeavesEverythingElseWorking() {
        launch(now: "2027-01-05T12:00:00+08:00")
        app.descendants(matching: .any)["store"].tap()
        let total = app.descendants(matching: .any)["saved-total"], december = app.buttons["shelf-2026-12-01"]
        XCTAssertTrue(total.comesUp())
        let before = total.label
        for y in [0.32, 0.40] { app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: y)).tap() }
        snapshot("koi-scattered")
        XCTAssertTrue(total.isHittable, "还在存放处")
        XCTAssertEqual(total.label, before)
        december.tap()
        XCTAssertTrue(december.wait(for: \.isSelected, toEqual: true, timeout: 3), "架子照样翻到那个月")
        december.tap()
        XCTAssertTrue(december.wait(for: \.isSelected, toEqual: false, timeout: 3))
        app.descendants(matching: .any)["month-chart"].coordinate(withNormalizedOffset: CGVector(dx: 2.0 / 31, dy: 0.75)).tap()
        XCTAssertTrue(app.descendants(matching: .any)["day-purchases"].staticTexts.matching(NSPredicate(format: "label CONTAINS '1月2日'")).firstMatch
            .waitForExistence(timeout: 3), "曲线照样点得到一天")
        app.buttons["settings"].tap()
        XCTAssertTrue(app.buttons["settings-count"].comesUp())
    }

    func testHoldingAFishOpensThePickerWithoutSpending() {
        launch()
        middle(5).press(forDuration: 1)
        XCTAssertTrue(app.buttons["skin-koi"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["skin-koi"].isSelected)
        snapshot("koi-picker")
        app.buttons["picker-back"].tap()
        XCTAssertTrue(board.comesUp())
        expect("9 份，¥189")
    }

    /// 今天花完了，明天的荷叶漂开，点明天的鱼用的是明天的。
    func testTomorrowsFishCanBeSpentOnceTodayIsGone() {
        launch()
        for slot in 0..<9 { middle(slot).tap() }
        expect("0 份，¥0")
        app.buttons["next-day"].tap()
        XCTAssertTrue(app.buttons["today"].comesUp())
        expect("9 份，¥189")
        Thread.sleep(forTimeInterval: 1.5)
        middle(3).tap()
        expect("8 份，¥168")
        snapshot("koi-tomorrow-open")
    }
}
