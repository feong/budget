import XCTest

/// 热气球、企鹅、水母、螃蟹、水豚、刺猬：和小羊一样，整块屏幕是它们待的地方，点一只就花一份；从它身上拖开是走到别处，不花；
/// 点在空的地方什么都不发生，花掉的只能靠回退按钮放回。六款走同一套，各自一个类，好分到几台模拟器上同时跑。
/// `-calm 1`：都待在原处，在哪由看不见的 `animal-0`…报出来。
@MainActor
class WildCase: XCTestCase {
    let app = XCUIApplication()
    /// 测哪一款。
    var skin: String { "" }

    override func setUp() async throws {
        continueAfterFailure = false
    }

    private func launch(calm: Bool = true) {
        app.launchArguments = ["-ledger", "uitest-\(skin)", "-seed", "1", "-now", "2026-12-16T12:00:00+08:00", "-skin", skin,
                               "-AppleLanguages", "(zh-Hans)", "-AppleLocale", "zh_CN"] + (calm ? ["-calm", "1"] : [])
        app.launch()
        XCTAssertTrue(board.waitForExistence(timeout: 10))
        expect("9 份，¥189")
    }

    private var board: XCUIElement { app.descendants(matching: .any)["board"] }
    private var undo: XCUIElement { app.buttons["undo"] }
    private func one(_ slot: Int) -> XCUIElement { app.descendants(matching: .any)["animal-\(slot)"] }

    /// 一只的正中，先等它在。按屏幕量，不挂在它身上：它走掉以后，同一个地方还能再点。
    private func middle(_ slot: Int) -> XCUICoordinate {
        XCTAssertTrue(one(slot).waitForExistence(timeout: 5), "\(slot)")
        let frame = one(slot).frame
        return app.coordinate(withNormalizedOffset: .zero).withOffset(CGVector(dx: frame.midX, dy: frame.midY))
    }

    private func expect(_ value: String, _ message: String = "", line: UInt = #line) {
        let match = expectation(for: NSPredicate(format: "value == %@", value), evaluatedWith: board)
        XCTAssertEqual(XCTWaiter().wait(for: [match], timeout: 4), .completed, "\(message) \(board.value ?? "")", line: line)
    }

    private func snapshot(_ name: String) {
        let shot = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        shot.name = "\(skin)-\(name)"
        shot.lifetime = .keepAlways
        add(shot)
    }

    /// 点一只花一份，走了以后同一个地方再点什么都没有；一份一份退回来，走掉的都回来。
    func spending() {
        launch()
        snapshot("today")
        let place = middle(2)
        place.tap()
        expect("8 份，¥168")
        XCTAssertTrue(one(2).waitForNonExistence(timeout: 4), "走掉了")
        place.tap()
        Thread.sleep(forTimeInterval: 0.6)
        expect("8 份，¥168", "点在空的地方不花也不放回")
        for slot in [0, 5] { middle(slot).tap() }
        expect("6 份，¥126")
        snapshot("three-spent")
        for left in 7...9 {
            undo.tap()
            expect("\(left) 份，¥\(left * 21)")
        }
        for slot in [0, 2, 5] { XCTAssertTrue(one(slot).waitForExistence(timeout: 4), "\(slot) 回来了") }
    }

    /// 从一只身上拖开是走到别处，一份都不花；存放处点在它们身上，别的什么都不发生；底下露出来的那几个头点一下也能进去。
    func dragging() {
        launch()
        // 最靠下的一只，往上拖得开。
        let low = (0..<9).max { one($0).frame.midY < one($1).frame.midY }!, total = app.descendants(matching: .any)["saved-total"]
        middle(low).press(forDuration: 0.05, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.12)))
        XCTAssertTrue(total.comesUp(), "从它身上往上拖，进存放处")
        let before = total.label
        for y in [0.32, 0.40] { app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: y)).tap() }
        snapshot("store")
        XCTAssertTrue(total.isHittable, "还在存放处")
        XCTAssertEqual(total.label, before)
        app.buttons["store-close"].tap()
        expect("9 份，¥189")
        // 最靠右的一只，往左拖得开：去明天。
        let right = (0..<9).max { one($0).frame.midX < one($1).frame.midX }!
        middle(right).press(forDuration: 0.05, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.02, dy: 0.4)))
        XCTAssertTrue(app.buttons["today"].comesUp())
        app.buttons["today"].tap()
        expect("9 份，¥189", "拖了两回，一份都没花")
        app.descendants(matching: .any)["store"].tap()
        XCTAssertTrue(total.comesUp())
    }

    /// 明天还没轮到，点了不花；今天花完了，去明天，点明天的用的是明天的。
    func tomorrow() {
        launch()
        board.swipeLeft()
        XCTAssertTrue(app.buttons["today"].comesUp())
        middle(3).tap()
        middle(6).tap()
        Thread.sleep(forTimeInterval: 0.6)
        expect("9 份，¥189", "还没轮到的不能花")
        XCTAssertTrue(one(3).exists)
        XCTAssertFalse(undo.exists)
        snapshot("tomorrow")
        app.buttons["today"].tap()
        XCTAssertTrue(app.buttons["today"].waitForNonExistence(timeout: 4))
        for slot in 0..<9 { middle(slot).tap() }
        expect("0 份，¥0")
        app.buttons["next-day"].tap()
        XCTAssertTrue(app.buttons["today"].comesUp())
        expect("9 份，¥189")
        Thread.sleep(forTimeInterval: 1.5)
        middle(3).tap()
        expect("8 份，¥168")
        snapshot("tomorrow-open")
    }

    /// 提前存下，剩下的都去了存放处；撤销，又都回来，花掉的那只不跟着回来。按住一只不放是换样子，也不花。
    func savingEarly() {
        launch()
        middle(4).tap()
        expect("8 份，¥168")
        app.buttons["close-early"].tap()
        for slot in [0, 7] { XCTAssertTrue(one(slot).waitForNonExistence(timeout: 5), "\(slot) 去存放处了") }
        snapshot("saved-early")
        undo.tap()
        expect("8 份，¥168")
        for slot in [0, 7] { XCTAssertTrue(one(slot).waitForExistence(timeout: 5), "\(slot) 回来了") }
        XCTAssertFalse(one(4).exists, "花掉的那只不跟着回来")
        middle(5).press(forDuration: 1)
        XCTAssertTrue(app.buttons["skin-\(skin)"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["skin-\(skin)"].isSelected)
        snapshot("picker")
        app.buttons["picker-back"].tap()
        XCTAssertTrue(board.comesUp())
        expect("8 份，¥168")
    }

    func tryingCounts() {
        launch()
        tryCounts(app)
    }

    /// 不加 `-calm`：一直在动。隔一会儿看一眼，总和刚才不一样。
    func neverStill() throws {
        launch(calm: false)
        Thread.sleep(forTimeInterval: 1.5)
        var last = try XCTUnwrap(XCUIScreen.main.screenshot().image.cgImage)
        for turn in 1...4 {
            Thread.sleep(forTimeInterval: 1)
            let now = try XCTUnwrap(XCUIScreen.main.screenshot().image.cgImage)
            XCTAssertGreaterThan(changed(last, now), 0.005, "第 \(turn) 眼")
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
        return Double(pairs.count { abs(Int($0) - Int($1)) > 16 }) / Double(180 * 100)
    }
}

/// 设置里的「分成几份」那一页也是活的：正在试的几只待在上半截，不压着标题和按钮；点别的份数，多的来、少的走。没存就回去，今天的还是原来几份；
/// 存了，今天的跟着变。八种没有容器的皮肤都走这一遍（要 `-calm 1`），从今天的画面开始，停在今天的画面上，剩 4 份。
/// `under`：锦鲤在水底下，可以从标题、返回底下过（变淡），`-calm 1` 又让它停在刚浮上来的地方，不查压没压着。
@MainActor
func tryCounts(_ app: XCUIApplication, under: Bool = false, line: UInt = #line) {
    let board = app.descendants(matching: .any)["board"], before = board.value as? String
    func one(_ slot: Int) -> XCUIElement { app.descendants(matching: .any)["animal-\(slot)"] }
    /// 正好有这么多只，一只不多，一只不少。先看一眼，不对才等：等一次少说一秒，十只都等太慢。
    func expect(_ count: Int, _ message: String) {
        for slot in 0..<count where !one(slot).exists { XCTAssertTrue(one(slot).waitForExistence(timeout: 6), "\(message)：第 \(slot) 只没来", line: line) }
        for slot in count..<10 where one(slot).exists { XCTAssertTrue(one(slot).waitForNonExistence(timeout: 6), "\(message)：第 \(slot) 只没走", line: line) }
    }
    func open() {
        app.descendants(matching: .any)["store"].tap()
        XCTAssertTrue(app.buttons["settings"].comesUp(), line: line)
        app.buttons["settings"].tap()
        XCTAssertTrue(app.buttons["settings-count"].comesUp(), line: line)
        app.buttons["settings-count"].tap()
        XCTAssertTrue(app.buttons["count-9"].comesUp(), line: line)
    }
    func close() {
        XCTAssertTrue(app.buttons["settings-close"].comesUp(), line: line)
        app.buttons["settings-close"].tap()
        XCTAssertTrue(app.buttons["store-close"].comesUp(), line: line)
        app.buttons["store-close"].tap()
        XCTAssertTrue(board.comesUp(), line: line)
    }

    open()
    expect(9, "一进来是现在的份数")
    app.buttons["count-3"].tap()
    expect(3, "9 份改成 3 份")
    app.buttons["count-10"].tap()
    expect(10, "3 份改成 10 份")
    // 连着点几下，停在最后点的那种。
    for count in [5, 8, 4, 6] { app.buttons["count-\(count)"].tap() }
    expect(6, "连着点，停在 6 份")
    Thread.sleep(forTimeInterval: 2)
    let title = app.staticTexts["每天分成几份？"].frame, summary = app.staticTexts["summary"].frame, back = app.buttons["setup-back"].frame, width = app.frame.width
    for slot in 0..<6 {
        let frame = one(slot).frame, middle = CGPoint(x: frame.midX, y: frame.midY)
        XCTAssertTrue(middle.x > 0 && middle.x < width && middle.y > 40 && middle.y < summary.minY, "第 \(slot) 只在 \(middle)", line: line)
        XCTAssertFalse(!under && [title, back].contains { $0.contains(middle) }, "第 \(slot) 只压着标题或者返回", line: line)
    }
    app.buttons["setup-back"].tap()
    close()
    XCTAssertEqual(board.value as? String, before, "没存，今天的不变", line: line)
    expect(9, "没存，今天的还是 9 份")

    open()
    app.buttons["count-4"].tap()
    app.buttons["next"].tap()
    close()
    XCTAssertTrue((board.value as? String)?.hasPrefix("4 份") == true, "\(board.value ?? "")", line: line)
    expect(4, "存了，今天的跟着变")
}

/// 热气球：花掉的点着火升出画面。还没轮到的那天底下是云海。
@MainActor
final class BalloonTests: WildCase {
    override var skin: String { "balloon" }
    func testTappingABalloonSpendsItAndTheSkyDoesNothing() { spending() }
    func testDraggingFromABalloonMovesTheCameraAndSpendsNothing() { dragging() }
    func testTomorrowsBalloonsWaitForTheirTurn() { tomorrow() }
    func testSavingEarlyLandsTheRestAndUndoBringsThemBack() { savingEarly() }
    func testTheSkyNeverStandsStill() throws { try neverStill() }
    func testTryingCountsBringsBalloonsAndSendsThemAway() { tryingCounts() }
}

/// 企鹅：花掉的趴下来滑出画面。还没轮到的那天站着睡，头上落着雪。
@MainActor
final class PenguinTests: WildCase {
    override var skin: String { "penguin" }
    func testTappingAPenguinSpendsItAndTheSnowDoesNothing() { spending() }
    func testDraggingFromAPenguinMovesTheCameraAndSpendsNothing() { dragging() }
    func testTomorrowsPenguinsWaitForTheirTurn() { tomorrow() }
    func testSavingEarlySendsTheRestAwayAndUndoBringsThemBack() { savingEarly() }
    func testTheSnowNeverStandsStill() throws { try neverStill() }
    func testTryingCountsBringsPenguinsAndSendsThemAway() { tryingCounts() }
}

/// 水母：花掉的往上一蹿游出画面。还没轮到的那天没亮。
@MainActor
final class JellyfishTests: WildCase {
    override var skin: String { "jellyfish" }
    func testTappingAJellyfishSpendsItAndTheWaterDoesNothing() { spending() }
    func testDraggingFromAJellyfishMovesTheCameraAndSpendsNothing() { dragging() }
    func testTomorrowsJellyfishWaitForTheirTurn() { tomorrow() }
    func testSavingEarlySinksTheRestAndUndoBringsThemBack() { savingEarly() }
    func testTheSeaNeverStandsStill() throws { try neverStill() }
    func testTryingCountsBringsJellyfishAndSendsThemAway() { tryingCounts() }
}

/// 螃蟹：花掉的举着钳子横着跑出画面。还没轮到的那天埋在沙里，只露着眼睛。
@MainActor
final class CrabTests: WildCase {
    override var skin: String { "crab" }
    func testTappingACrabSpendsItAndTheSandDoesNothing() { spending() }
    func testDraggingFromACrabMovesTheCameraAndSpendsNothing() { dragging() }
    func testTomorrowsCrabsWaitForTheirTurn() { tomorrow() }
    func testSavingEarlySendsTheRestAwayAndUndoBringsThemBack() { savingEarly() }
    func testTheBeachNeverStandsStill() throws { try neverStill() }
    func testTryingCountsBringsCrabsAndSendsThemAway() { tryingCounts() }
}

/// 水豚：花掉的直直地开出画面，头上的橘子留在水里。还没轮到的那天闭着眼睡，头上没有橘子。
@MainActor
final class CapybaraTests: WildCase {
    override var skin: String { "capybara" }
    func testTappingACapybaraSpendsItAndTheWaterDoesNothing() { spending() }
    func testDraggingFromACapybaraMovesTheCameraAndSpendsNothing() { dragging() }
    func testTomorrowsCapybarasWaitForTheirTurn() { tomorrow() }
    func testSavingEarlySendsTheRestAwayAndUndoBringsThemBack() { savingEarly() }
    func testTheSpringNeverStandsStill() throws { try neverStill() }
    func testTryingCountsBringsCapybarasAndSendsThemAway() { tryingCounts() }
}

/// 刺猬：花掉的团成球滚出画面。还没轮到的那天盖着叶子睡。
@MainActor
final class HedgehogTests: WildCase {
    override var skin: String { "hedgehog" }
    func testTappingAHedgehogSpendsItAndTheLeavesDoNothing() { spending() }
    func testDraggingFromAHedgehogMovesTheCameraAndSpendsNothing() { dragging() }
    func testTomorrowsHedgehogsWaitForTheirTurn() { tomorrow() }
    func testSavingEarlySendsTheRestAwayAndUndoBringsThemBack() { savingEarly() }
    func testTheLeavesNeverStandStill() throws { try neverStill() }
    func testTryingCountsBringsHedgehogsAndSendsThemAway() { tryingCounts() }
}
