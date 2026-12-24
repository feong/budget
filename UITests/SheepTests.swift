import XCTest

/// 小羊没有板子也没有羊圈，整块屏幕是一片草地，羊在上面到处走。点一只就花一份；从它身上拖开是走到别处，不花；
/// 点在草上什么都不发生，花掉的只能靠回退按钮放回。
/// `-calm 1`：羊待在原处只吃草、张望，在哪由看不见的 `animal-0`…报出来。
@MainActor
final class SheepTests: XCTestCase {
    private let app = XCUIApplication()

    override func setUp() async throws {
        continueAfterFailure = false
    }

    private func launch(now: String = "2026-12-16T12:00:00+08:00", calm: Bool = true) {
        app.launchArguments = ["-ledger", "uitest-sheep", "-seed", "1", "-now", now, "-skin", "sheep",
                               "-AppleLanguages", "(zh-Hans)", "-AppleLocale", "zh_CN"] + (calm ? ["-calm", "1"] : [])
        app.launch()
        XCTAssertTrue(board.waitForExistence(timeout: 10))
        expect("9 份，¥189")
    }

    private var board: XCUIElement { app.descendants(matching: .any)["board"] }
    private var undo: XCUIElement { app.buttons["undo"] }
    private func sheep(_ slot: Int) -> XCUIElement { app.descendants(matching: .any)["animal-\(slot)"] }

    /// 一只羊的正中，先等它在。按屏幕量，不挂在它身上：它跑掉以后，同一个地方还能再点。
    private func middle(_ slot: Int) -> XCUICoordinate {
        XCTAssertTrue(sheep(slot).waitForExistence(timeout: 5), "\(slot)")
        let frame = sheep(slot).frame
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

    func testTryingCountsBringsSheepAndSendsThemAway() {
        launch()
        tryCounts(app)
    }

    func testTappingASheepSpendsItAndTheGrassDoesNothing() {
        launch()
        snapshot("sheep-today")
        let place = middle(2)
        place.tap()
        expect("8 份，¥168")
        XCTAssertTrue(sheep(2).waitForNonExistence(timeout: 3), "跑掉了")
        // 同一个地方再点一下，那里只剩草。
        place.tap()
        Thread.sleep(forTimeInterval: 0.6)
        expect("8 份，¥168", "点在草上不花也不放回")
        for slot in [0, 5] { middle(slot).tap() }
        expect("6 份，¥126")
        snapshot("sheep-three-spent")
        for left in 7...9 {
            undo.tap()
            expect("\(left) 份，¥\(left * 21)")
        }
        for slot in [0, 2, 5] { XCTAssertTrue(sheep(slot).waitForExistence(timeout: 3), "\(slot) 跑回来了") }
    }

    func testDraggingFromASheepMovesTheCameraAndSpendsNothing() {
        launch()
        // 最靠下的一只，往上拖得开。
        let low = (0..<9).max { sheep($0).frame.midY < sheep($1).frame.midY }!
        middle(low).press(forDuration: 0.05, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.15)))
        XCTAssertTrue(app.descendants(matching: .any)["saved-total"].comesUp(), "从羊身上往上拖，进存放处")
        snapshot("sheep-store")
        app.buttons["store-close"].tap()
        expect("9 份，¥189")
        // 最靠右的一只，往左拖得开：去明天。
        let right = (0..<9).max { sheep($0).frame.midX < sheep($1).frame.midX }!
        middle(right).press(forDuration: 0.05, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.02, dy: 0.4)))
        XCTAssertTrue(app.buttons["today"].comesUp())
        app.buttons["today"].tap()
        expect("9 份，¥189", "拖了两回，一份都没花")
        // 底下那丛高草点一下也能进存放处。
        app.descendants(matching: .any)["store"].tap()
        XCTAssertTrue(app.descendants(matching: .any)["saved-total"].comesUp())
    }

    /// 明天还没轮到：天没亮，羊都在草地上睡。点一只，它抬抬头又睡了，不花。
    func testASleepingSheepIsNotSpent() {
        launch()
        board.swipeLeft()
        XCTAssertTrue(app.buttons["today"].comesUp())
        expect("9 份，¥189")
        middle(3).tap()
        middle(6).tap()
        Thread.sleep(forTimeInterval: 0.6)
        expect("9 份，¥189", "还没轮到的不能花")
        XCTAssertTrue(sheep(3).exists)
        XCTAssertFalse(undo.exists)
        snapshot("sheep-tomorrow")
    }

    /// 存放处点在草地上，近处的羊跑开，别的什么都不发生；架子、曲线、齿轮照旧归它们自己。
    func testTappingTheMeadowInTheStoreLeavesEverythingElseWorking() {
        launch(now: "2027-01-05T12:00:00+08:00")
        app.descendants(matching: .any)["store"].tap()
        let total = app.descendants(matching: .any)["saved-total"], december = app.buttons["shelf-2026-12-01"]
        XCTAssertTrue(total.comesUp())
        let before = total.label
        for y in [0.32, 0.40] { app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: y)).tap() }
        snapshot("sheep-scattered")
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

    func testHoldingASheepOpensThePickerWithoutSpending() {
        launch()
        middle(5).press(forDuration: 1)
        XCTAssertTrue(app.buttons["skin-sheep"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["skin-sheep"].isSelected)
        snapshot("sheep-picker")
        app.buttons["picker-back"].tap()
        XCTAssertTrue(board.comesUp())
        expect("9 份，¥189")
    }

    /// 今天花完了，点屏幕右边去明天，天亮了，点明天的羊用的是明天的。
    func testTomorrowsSheepCanBeSpentOnceTodayIsGone() {
        launch()
        for slot in 0..<9 { middle(slot).tap() }
        expect("0 份，¥0")
        app.buttons["next-day"].tap()
        XCTAssertTrue(app.buttons["today"].comesUp())
        expect("9 份，¥189")
        Thread.sleep(forTimeInterval: 1.5)
        middle(3).tap()
        expect("8 份，¥168")
        snapshot("sheep-tomorrow-open")
    }

    /// 提前存下，剩下的几只都跑下去；撤销，又跑回来。
    func testSavingEarlySendsTheRestAwayAndUndoBringsThemBack() {
        launch()
        middle(4).tap()
        expect("8 份，¥168")
        app.buttons["close-early"].tap()
        for slot in [0, 7] { XCTAssertTrue(sheep(slot).waitForNonExistence(timeout: 4), "\(slot) 去存放处了") }
        snapshot("sheep-saved-early")
        undo.tap()
        expect("8 份，¥168")
        for slot in [0, 7] { XCTAssertTrue(sheep(slot).waitForExistence(timeout: 4), "\(slot) 回来了") }
        XCTAssertFalse(sheep(4).exists, "花掉的那只不跟着回来")
    }

    /// 不加 `-calm`：一直在动。隔一会儿看一眼，草地上总和刚才不一样。
    func testTheMeadowNeverStandsStill() throws {
        launch(calm: false)
        Thread.sleep(forTimeInterval: 1.5)
        var last = try XCTUnwrap(XCUIScreen.main.screenshot().image.cgImage)
        for turn in 1...4 {
            Thread.sleep(forTimeInterval: 1)
            let now = try XCTUnwrap(XCUIScreen.main.screenshot().image.cgImage)
            XCTAssertGreaterThan(changed(last, now), 0.01, "第 \(turn) 眼")
            last = now
        }
    }

    /// 两张图有几成的地方不一样。只看中间一段，时钟不算。
    private func changed(_ a: CGImage, _ b: CGImage) -> Double {
        func gray(_ image: CGImage) -> [UInt8] {
            var pixels = [UInt8](repeating: 0, count: 100 * 200)
            pixels.withUnsafeMutableBytes { bytes in
                let canvas = CGContext(data: bytes.baseAddress, width: 100, height: 200, bitsPerComponent: 8, bytesPerRow: 100,
                                       space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.none.rawValue)
                canvas?.draw(image, in: CGRect(x: 0, y: 0, width: 100, height: 200))
            }
            return Array(pixels[(20 * 100)...])
        }
        let pairs = zip(gray(a), gray(b))
        return Double(pairs.count { abs(Int($0) - Int($1)) > 24 }) / Double(180 * 100)
    }
}
