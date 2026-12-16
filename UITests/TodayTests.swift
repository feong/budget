import XCTest

/// 今天的画面：花、放回、连花、用明天的。
@MainActor
final class TodayTests: XCTestCase {
    private let app = XCUIApplication()

    override func setUp() async throws {
        continueAfterFailure = false
    }

    private func launch(now: String = "2026-12-16T12:00:00+08:00", seed: Bool = true) {
        app.launchArguments = ["-ledger", "uitest", "-seed", seed ? "1" : "0", "-now", now,
                               "-AppleLanguages", "(zh-Hans)", "-AppleLocale", "zh_CN"]
        app.launch()
        XCTAssertTrue(board.waitForExistence(timeout: 10))
    }

    private var board: XCUIElement { app.descendants(matching: .any)["board"] }

    /// 橘子第 `index` 瓣的中心，共 9 瓣，从正上方顺时针数。
    private func wedge(_ index: Int, distance: Double = 0.25) -> XCUICoordinate {
        let angle = -Double.pi / 2 + (Double(index) + 0.5) * 2 * .pi / 9
        return board.coordinate(withNormalizedOffset: CGVector(dx: 0.5 + cos(angle) * distance, dy: 0.5 + sin(angle) * distance))
    }

    private func expect(_ value: String, _ message: String = "", line: UInt = #line) {
        let match = expectation(for: NSPredicate(format: "value == %@", value), evaluatedWith: board)
        XCTAssertEqual(XCTWaiter().wait(for: [match], timeout: 4), .completed, "\(board.value ?? "") \(message)", line: line)
    }

    func testTapSpendsAndTappingTheGapPutsItBack() {
        launch()
        XCTAssertEqual(board.label, "今天还剩")
        expect("9 份，¥180")
        wedge(2).tap()
        expect("8 份，¥160")
        wedge(2).tap()
        expect("9 份，¥180")
    }

    /// 点在橘子外面的空白处什么都不花。
    func testTappingOutsideTheOrangeSpendsNothing() {
        launch()
        for corner in [CGVector(dx: 0.04, dy: 0.04), CGVector(dx: 0.96, dy: 0.04), CGVector(dx: 0.04, dy: 0.96), CGVector(dx: 0.96, dy: 0.96)] {
            board.coordinate(withNormalizedOffset: corner).tap()
        }
        Thread.sleep(forTimeInterval: 1)
        expect("9 份，¥180", "点空白不该花")
        wedge(3).tap()
        expect("8 份，¥160")
    }

    func testSlidingAcrossSpendsSeveralAtOnce() {
        launch()
        wedge(0).press(forDuration: 0.1, thenDragTo: wedge(2), withVelocity: .slow, thenHoldForDuration: 0.2)
        expect("6 份，¥120")
    }

    /// 往任何方向甩出去都算花掉，滑出橘子也一样。
    func testFlickingAPortionOutInAnyDirectionSpendsIt() {
        launch()
        func flick(_ index: Int, dx: CGFloat, dy: CGFloat) {
            let start = wedge(index)
            start.press(forDuration: 0.02, thenDragTo: start.withOffset(CGVector(dx: dx, dy: dy)), withVelocity: .fast, thenHoldForDuration: 0)
        }
        flick(0, dx: 0, dy: -200)
        expect("8 份，¥160", "往上")
        flick(4, dx: 0, dy: 220)
        expect("7 份，¥140", "往下")
        flick(2, dx: 80, dy: 0)
        expect("6 份，¥120", "往右")
        flick(6, dx: -80, dy: 0)
        expect("5 份，¥100", "往左")
    }

    /// 往中心推不算花，哪怕一下甩穿整个橘子。
    func testPushingAPortionTowardsTheMiddleKeepsIt() {
        launch()
        for (index, dx, dy) in [(0, -15.0, 45.0), (4, 0, -45), (2, -45, 5), (6, 45, -20), (0, -55, 420)] {
            let start = wedge(index)
            start.press(forDuration: 0.05, thenDragTo: start.withOffset(CGVector(dx: dx, dy: dy)), withVelocity: .fast, thenHoldForDuration: 0)
        }
        Thread.sleep(forTimeInterval: 1)
        expect("9 份，¥180")
        wedge(0).tap()
        expect("8 份，¥160", "之后还能正常花")
    }

    func testTomorrowOpensOnceTodayIsGone() {
        launch()
        app.buttons["next-day"].tap()
        expect("9 份，¥180", "今天没花完，镜头不该过去")
        for index in 0..<9 { wedge(index).tap() }
        expect("0 份，¥0")
        app.buttons["next-day"].tap()
        expect("9 份，¥180")
        wedge(4).tap()
        expect("8 份，¥160")
        // 停一会儿自己回到今天。
        expect("0 份，¥0")
        // 过了零点，明天变成今天，缺口还在。
        launch(now: "2026-12-17T09:00:00+08:00", seed: false)
        expect("8 份，¥160")
    }

    /// 左右拖，只要没按在还能花的一份上就翻页：跟点两边露出的几天一样。今天没花完拖不过去，往回最多到今天。
    func testDraggingSidewaysOutsideTheBoardChangesTheDay() {
        launch()
        func drag(from: CGFloat, to: CGFloat) {
            let start = app.coordinate(withNormalizedOffset: CGVector(dx: from, dy: 0.12))
            start.press(forDuration: 0.05, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: to, dy: 0.12)))
        }
        drag(from: 0.85, to: 0.15)
        expect("9 份，¥180", "今天没花完，拖不过去")
        for index in 0..<9 { wedge(index).tap() }
        expect("0 份，¥0")
        drag(from: 0.85, to: 0.15)
        expect("9 份，¥180", "到了明天")
        drag(from: 0.85, to: 0.15)
        expect("9 份，¥180", "明天是最后一个能去的日子，再往后拖停在明天，不弹回今天")
        // 明天还没花，从板子角上的空白往右拖：没按在哪一瓣上，是翻页，一份都不花。
        let corner = board.coordinate(withNormalizedOffset: CGVector(dx: 0.04, dy: 0.04))
        corner.press(forDuration: 0.05, thenDragTo: board.coordinate(withNormalizedOffset: CGVector(dx: 0.9, dy: 0.04)))
        expect("0 份，¥0", "从板子空白处拖回了今天")
        drag(from: 0.85, to: 0.15)
        expect("9 份，¥180", "明天一份都没少")
        drag(from: 0.15, to: 0.85)
        expect("0 份，¥0", "回到今天")
        drag(from: 0.15, to: 0.85)
        expect("0 份，¥0", "过去的日子不显示")
        // 今天花完了，在板子上左右拖也换日子，不会放回一份。
        let onBoard = board.coordinate(withNormalizedOffset: CGVector(dx: 0.8, dy: 0.5))
        onBoard.press(forDuration: 0.05, thenDragTo: board.coordinate(withNormalizedOffset: CGVector(dx: 0.1, dy: 0.5)))
        expect("9 份，¥180", "从花完的板子上拖到了明天")
        drag(from: 0.15, to: 0.85)
        expect("0 份，¥0", "回到今天，什么都没放回")
    }
}
