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

    func testSlidingAcrossSpendsSeveralAtOnce() {
        launch()
        wedge(0).press(forDuration: 0.1, thenDragTo: wedge(2), withVelocity: .slow, thenHoldForDuration: 0.2)
        expect("6 份，¥120")
        // 滑到外面再松手，什么也不花。
        let outside = app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.82))
        wedge(5).press(forDuration: 0.1, thenDragTo: outside, withVelocity: .fast, thenHoldForDuration: 0.1)
        expect("6 份，¥120")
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
}
