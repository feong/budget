import XCTest

/// 热气球、企鹅、水母：和小羊一样，整块屏幕是它们待的地方，点一只就花一份；从它身上拖开是走到别处，不花；
/// 点在空的地方什么都不发生，花掉的只能靠回退按钮放回。三款走同一套，各自一个类，好分到几台模拟器上同时跑。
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

/// 热气球：花掉的点着火升出画面。还没轮到的那天底下是云海。
@MainActor
final class BalloonTests: WildCase {
    override var skin: String { "balloon" }
    func testTappingABalloonSpendsItAndTheSkyDoesNothing() { spending() }
    func testDraggingFromABalloonMovesTheCameraAndSpendsNothing() { dragging() }
    func testTomorrowsBalloonsWaitForTheirTurn() { tomorrow() }
    func testSavingEarlyLandsTheRestAndUndoBringsThemBack() { savingEarly() }
    func testTheSkyNeverStandsStill() throws { try neverStill() }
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
}
