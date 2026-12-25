import XCTest

/// 桌面上的小组件：点板子花一份，点角上的按钮放回，点别的地方打开今天；App 回到前台时读到小组件记下的账。
/// 小组件只读得到 App Group 里那本真的账，所以这里从示例数据开始，会清掉这台模拟器上原来记的账。
/// 桌面上还没有小预算的小号小组件时先加一个，加上的留在桌面上。系统界面的字按简体中文找。
@MainActor
final class WidgetTests: XCTestCase {
    private let app = XCUIApplication()
    private let springboard = XCUIApplication(bundleIdentifier: "com.apple.springboard")

    override func setUp() async throws {
        continueAfterFailure = false
        guard Locale.preferredLanguages.first?.hasPrefix("zh-Hans") == true else {
            throw XCTSkip("桌面上的字按简体中文找，这台模拟器的语言是 \(Locale.preferredLanguages.first ?? "?")")
        }
    }

    private var board: XCUIElement { app.descendants(matching: .any)["board"] }

    private func expect(_ element: XCUIElement, _ value: String, _ message: String = "", line: UInt = #line) {
        let match = expectation(for: NSPredicate(format: "value == %@", value), evaluatedWith: element)
        XCTAssertEqual(XCTWaiter().wait(for: [match], timeout: 6), .completed, "\(element.value ?? "") \(message)", line: line)
    }

    /// 桌面上小预算的小号小组件（方的；中号是扁的）。桌面有好几页，它可能不在眼前这一页。
    private func smallWidget() -> XCUIElement? {
        let widgets = springboard.icons.matching(NSPredicate(format: "identifier == '小预算' AND value BEGINSWITH '小组件'"))
        for index in 0..<widgets.count {
            let widget = widgets.element(boundBy: index)
            if widget.frame.width < widget.frame.height { return widget }
        }
        return nil
    }

    /// 翻到小组件所在的那一页。
    private func show(_ widget: XCUIElement) {
        let width = springboard.frame.width
        for _ in 0..<6 where widget.frame.minX >= width { springboard.swipeLeft() }
        for _ in 0..<6 where widget.frame.maxX <= 0 { springboard.swipeRight() }
    }

    private func tap(_ element: XCUIElement, line: UInt = #line) {
        XCTAssertTrue(element.waitForExistence(timeout: 5), "\(element)", line: line)
        element.tap()
    }

    /// 按住桌面的空处进编辑，从小组件库里加一个小预算的小号的（库里先给看的就是小号）。
    private func addSmallWidget() {
        springboard.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.75)).press(forDuration: 1.6)
        // 按到了图标上是那个图标的菜单。
        if springboard.buttons["编辑主屏幕"].exists { springboard.buttons["编辑主屏幕"].tap() }
        tap(springboard.buttons["编辑"])
        tap(springboard.buttons["添加小组件"])
        tap(springboard.cells["小预算"])
        // 库里那一页底下的按钮，字前面有个空格。
        tap(springboard.buttons[" 添加小组件"])
        tap(springboard.buttons["完成"])
    }

    func testTapTheBoardToSpendAndTheCornerToPutBack() throws {
        app.launchArguments = ["-ledger", "shared", "-seed", "1", "-AppleLanguages", "(zh-Hans)", "-AppleLocale", "zh_CN"]
        app.launch()
        expect(board, "9 份，¥189")
        XCUIDevice.shared.press(.home)
        if smallWidget() == nil { addSmallWidget() }
        let widget = try XCTUnwrap(smallWidget(), "桌面上没加上小组件")
        show(widget)
        let spend = widget.buttons["花一份"]
        expect(spend, "9 份，¥189", "App 换了账本，小组件没跟着重画")

        spend.tap()
        expect(spend, "8 份，¥168", "点小组件的板子没花掉一份")
        app.activate()
        expect(board, "8 份，¥168", "App 回到前台，没读到小组件记下的那份")

        XCUIDevice.shared.press(.home)
        show(widget)
        tap(widget.buttons["回退一份"])
        expect(spend, "9 份，¥189", "角上的按钮没放回")
        app.activate()
        expect(board, "9 份，¥189")
    }

    /// 角上的按钮也只退刚花的（12-25 Feong）：前一份的按钮已经收起来了，再花一份，手快连点两下，退的还是这一份。
    func testTheCornerOnlyTakesBackWhatWasJustSpent() throws {
        app.launchArguments = ["-ledger", "shared", "-seed", "1", "-AppleLanguages", "(zh-Hans)", "-AppleLocale", "zh_CN"]
        app.launch()
        expect(board, "9 份，¥189")
        XCUIDevice.shared.press(.home)
        if smallWidget() == nil { addSmallWidget() }
        let widget = try XCTUnwrap(smallWidget(), "桌面上没加上小组件")
        show(widget)
        let spend = widget.buttons["花一份"], back = widget.buttons["回退一份"]
        expect(spend, "9 份，¥189")
        spend.tap()
        expect(spend, "8 份，¥168")
        XCTAssertTrue(back.waitForExistence(timeout: 5))
        XCTAssertTrue(back.waitForNonExistence(timeout: 20), "过了十秒收起来")
        spend.tap()
        expect(spend, "7 份，¥147")
        XCTAssertTrue(back.waitForExistence(timeout: 5), "又花了一份，按钮又出来")
        back.tap(withNumberOfTaps: 2, numberOfTouches: 1)
        expect(spend, "8 份，¥168")
        XCTAssertTrue(back.waitForNonExistence(timeout: 3), "刚花的退完了就收起来")
        Thread.sleep(forTimeInterval: 2)
        expect(spend, "8 份，¥168", "第二下没有退到前面那份")
        app.activate()
        expect(board, "8 份，¥168")
    }

    /// 点板子以外的地方打开 App，总是到今天那一页：上次停在设置里也一样（12-25）。
    func testTappingBesideTheBoardOpensToday() throws {
        app.launchArguments = ["-ledger", "shared", "-seed", "1", "-AppleLanguages", "(zh-Hans)", "-AppleLocale", "zh_CN"]
        app.launch()
        expect(board, "9 份，¥189")
        app.buttons["store"].tap()
        XCTAssertTrue(app.buttons["settings"].comesUp())
        app.buttons["settings"].tap()
        XCTAssertTrue(app.buttons["settings-count"].comesUp())
        XCUIDevice.shared.press(.home)
        if smallWidget() == nil { addSmallWidget() }
        let widget = try XCTUnwrap(smallWidget(), "桌面上没加上小组件")
        show(widget)
        expect(widget.buttons["花一份"], "9 份，¥189")
        // 板子底下那个数。
        widget.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.65)).tap()
        XCTAssertTrue(app.wait(for: .runningForeground, timeout: 5))
        XCTAssertTrue(board.comesUp(), "从设置退回了今天")
        XCTAssertFalse(app.buttons["settings-count"].isHittable)
        expect(board, "9 份，¥189", "只是打开，没花")
    }
}
