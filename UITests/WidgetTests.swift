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
        // 库里按拼音排，只找得到露出来的几行，往下翻到它为止。
        let row = springboard.cells["小预算"]
        XCTAssertTrue(springboard.cells.firstMatch.waitForExistence(timeout: 8))
        for _ in 0..<8 where !(row.exists && row.isHittable) { springboard.swipeUp() }
        tap(row)
        // 库里那一页底下的按钮，字前面有个空格。
        tap(springboard.buttons[" 添加小组件"])
        tap(springboard.buttons["完成"])
    }

    /// 按住小组件，从弹出的菜单里拿掉。
    private func remove(_ widget: XCUIElement) {
        show(widget)
        widget.press(forDuration: 1.2)
        tap(springboard.buttons["移除小组件"])
        tap(springboard.alerts.buttons["移除"])
        XCTAssertTrue(widget.waitForNonExistence(timeout: 5))
    }

    /// 小组件上写着钱数的那一块，现在画成什么样。
    private func words(on widget: XCUIElement) throws -> [UInt8] {
        let image = try XCTUnwrap(XCUIScreen.main.screenshot().image.cgImage), scale = CGFloat(image.width) / springboard.frame.width, frame = widget.frame
        let part = CGRect(x: frame.minX + frame.width * 0.1, y: frame.minY + frame.height * 0.55, width: frame.width * 0.8, height: frame.height * 0.27)
        let cut = try XCTUnwrap(image.cropping(to: part.applying(CGAffineTransform(scaleX: scale, y: scale))))
        var pixels = [UInt8](repeating: 0, count: 200 * 80)
        pixels.withUnsafeMutableBytes { bytes in
            let canvas = CGContext(data: bytes.baseAddress, width: 200, height: 80, bitsPerComponent: 8, bytesPerRow: 200,
                                   space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.none.rawValue)
            canvas?.draw(cut, in: CGRect(x: 0, y: 0, width: 200, height: 80))
        }
        return pixels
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

    /// 花掉一份，画出来的钱数也要跟着变（12-26）。金币原来用了立体的旋转，刚加到桌面上的小组件重画时，金币少了，钱数还是上一次的；
    /// 旁白念的一直是对的，所以要看画面。十秒后按钮收起来，小组件整个再画一遍，那时一定是对的，拿它来比。
    func testTheAmountOnScreenKeepsUpWithTheCoins() throws {
        app.launchArguments = ["-ledger", "shared", "-seed", "1", "-skin", "piggy", "-AppleLanguages", "(zh-Hans)", "-AppleLocale", "zh_CN"]
        app.launch()
        expect(board, "9 份，¥189")
        XCUIDevice.shared.press(.home)
        // 只有刚加上的才容易这样，已经有的先拿掉。
        if let old = smallWidget() { remove(old) }
        addSmallWidget()
        let widget = try XCTUnwrap(smallWidget(), "桌面上没加上小组件")
        show(widget)
        let spend = widget.buttons["花一份"], back = widget.buttons["回退一份"]
        for value in ["9 份，¥189", "8 份，¥168", "7 份，¥147", "6 份，¥126"] {
            expect(spend, value)
            if value != "6 份，¥126" { spend.tap() }
        }
        Thread.sleep(forTimeInterval: 1.5)
        let soon = try words(on: widget)
        XCTAssertTrue(back.waitForNonExistence(timeout: 20))
        Thread.sleep(forTimeInterval: 1)
        let settled = try words(on: widget)
        XCTAssertGreaterThan(settled.max()! - settled.min()!, 100, "没拍到字")
        XCTAssertLessThan(zip(soon, settled).count { abs(Int($0) - Int($1)) > 40 }, 40, "金币少了，钱数还是上一次的")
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
