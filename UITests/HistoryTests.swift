import XCTest

/// 标签、消费历史、退款（12-23）。
/// 示例数据：12 月 1 日到 15 日每天中午各花一次，13 日 9 份 ¥189，15 日 2 份 ¥42，一共存下 56 份；每天 9 份，一份 ¥21。
@MainActor
final class HistoryTests: XCTestCase {
    private let app = XCUIApplication()

    override func setUp() async throws {
        continueAfterFailure = false
    }

    private func launch(now: String = "2026-12-16T12:00:00+08:00") {
        app.launchArguments = ["-ledger", "uitest-history", "-seed", "1", "-now", now,
                               "-AppleLanguages", "(zh-Hans)", "-AppleLocale", "zh_CN"]
        app.launch()
        XCTAssertTrue(board.waitForExistence(timeout: 10))
    }

    private func any(_ id: String) -> XCUIElement { app.descendants(matching: .any)[id].firstMatch }
    private var board: XCUIElement { any("board") }
    private var total: XCUIElement { any("saved-total") }

    /// 橘子第 `index` 瓣的中心，共 9 瓣，从正上方顺时针数。
    private func wedge(_ index: Int) -> XCUICoordinate {
        let angle = -Double.pi / 2 + (Double(index) + 0.5) * 2 * .pi / 9
        return board.coordinate(withNormalizedOffset: CGVector(dx: 0.5 + cos(angle) * 0.25, dy: 0.5 + sin(angle) * 0.25))
    }

    private func expect(_ element: XCUIElement, _ format: String, _ text: String, line: UInt = #line) {
        let match = XCTNSPredicateExpectation(predicate: NSPredicate(format: format, text), object: element)
        XCTAssertEqual(XCTWaiter().wait(for: [match], timeout: 5), .completed, "\(element.exists ? element.label : "没有") \(element.exists ? "\(element.value ?? "")" : "")",
                       line: line)
    }

    private func openHistory() {
        app.buttons["store"].tap()
        XCTAssertTrue(app.buttons["history"].comesUp())
        app.buttons["history"].tap()
        XCTAssertTrue(app.buttons["history-close"].comesUp())
    }

    /// 从消费历史一路回到今天。
    private func backToToday() {
        app.buttons["history-close"].tap()
        XCTAssertTrue(app.buttons["store-close"].comesUp())
        app.buttons["store-close"].tap()
        XCTAssertTrue(board.comesUp())
    }

    private func snapshot(_ name: String) {
        Thread.sleep(forTimeInterval: 1)
        let shot = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        shot.name = name
        shot.lifetime = .keepAlways
        add(shot)
    }

    /// 花完底下出来一排标签，点一个就记上，过一会儿收起来。记上了这一次就算完，马上再花是新的一次。
    /// 曲线上面的明细写着标签，点它打开消费历史；漏了的在那里补，再点一下拿掉。
    func testTaggingWhatWasJustSpent() {
        launch()
        XCTAssertFalse(any("tag-shopping").exists, "没花钱时没有标签")
        wedge(0).tap()
        wedge(1).tap()
        XCTAssertEqual(app.staticTexts["purchase"].label, "这一次花了 ¥42")
        XCTAssertTrue(any("tag-shopping").comesUp())
        snapshot("tags")
        any("tag-shopping").tap()
        expect(app.staticTexts["purchase"], "label == %@", "网购花了 ¥42")
        XCTAssertTrue(any("tag-shopping").isSelected)
        XCTAssertTrue(any("tag-shopping").waitForNonExistence(timeout: 5), "选好了过一会儿收起来")
        XCTAssertEqual(app.staticTexts["purchase"].label, "网购花了 ¥42", "那行字还在")

        wedge(2).tap()
        expect(app.staticTexts["purchase"], "label == %@", "这一次花了 ¥21")
        XCTAssertTrue(any("tag-meal").comesUp(), "新的一次，标签又出来")
        XCTAssertFalse(any("tag-shopping").isSelected)

        app.buttons["store"].tap()
        XCTAssertTrue(any("day-history").comesUp())
        XCTAssertTrue(any("day-history").label.contains("网购 ¥42"), any("day-history").label)
        any("day-history").tap()
        XCTAssertTrue(app.buttons["history-close"].comesUp())
        let latest = any("spending-2026-12-16-0"), earlier = any("spending-2026-12-16-1")
        XCTAssertTrue(latest.label.contains("没有标签") && latest.label.contains("¥21"), latest.label)
        XCTAssertTrue(earlier.label.contains("网购") && earlier.label.contains("¥42"), earlier.label)
        latest.tap()
        XCTAssertTrue(any("mark-meal").comesUp())
        any("mark-meal").tap()
        expect(latest, "label CONTAINS %@", "吃饭")
        snapshot("history")
        any("mark-meal").tap()
        expect(latest, "label CONTAINS %@", "没有标签")
        latest.tap()
        XCTAssertTrue(any("mark-meal").waitForNonExistence(timeout: 3), "再点一下那行就收起来")
    }

    /// 花超了（今天花完，明天也用了几份）的时候，退掉前几天的一次：先还回提前用的，再补今天，能花的那天从明天回到今天（12-23 Feong）。
    /// 十秒里能撤销，账回到退之前的样子。
    func testARefundBringsTodayBackWhenOverspent() {
        launch()
        for index in 0..<9 { wedge(index).tap() }
        expect(board, "value == %@", "0 份，¥0")
        app.buttons["next-day"].tap()
        expect(board, "value == %@", "9 份，¥189")
        for index in 0..<4 { wedge(index).tap() }
        expect(board, "value == %@", "5 份，¥105")

        openHistory()
        let bought = any("spending-2026-12-13-0")
        for _ in 0..<5 where !bought.isHittable { app.swipeUp(velocity: .slow) }
        XCTAssertTrue(bought.label.contains("9 份"), bought.label)
        bought.tap()
        XCTAssertTrue(any("refund").comesUp(), "展开的那行要整个看得见")
        XCTAssertEqual(any("refund").label, "退 ¥189")
        any("refund").tap()
        let note = any("refund-note")
        XCTAssertTrue(note.waitForExistence(timeout: 3))
        XCTAssertTrue(note.label.contains("退了 9\u{a0}份，¥189"), note.label)
        XCTAssertTrue(note.label.contains("还回提前用的 4\u{a0}份，今天多出 5\u{a0}份"), note.label)
        XCTAssertFalse(note.label.contains("存下"), note.label)
        XCTAssertFalse(bought.exists, "全退了，这一次就没了")
        snapshot("refunded")

        app.buttons["refund-undo"].tap()
        XCTAssertTrue(note.waitForNonExistence(timeout: 3))
        XCTAssertTrue(bought.waitForExistence(timeout: 3))
        backToToday()
        expect(board, "value == %@", "5 份，¥105")
        XCTAssertTrue(app.buttons["today"].exists, "撤销了，能花的还是明天")

        openHistory()
        for _ in 0..<5 where !bought.isHittable { app.swipeUp(velocity: .slow) }
        bought.tap()
        XCTAssertTrue(any("refund").comesUp())
        any("refund").tap()
        XCTAssertTrue(note.waitForExistence(timeout: 3))
        backToToday()
        // 今天花了 9 份，退回来 5 份；明天的 4 份还回去了。
        expect(board, "value == %@", "5 份，¥105")
        XCTAssertFalse(app.buttons["today"].exists, "看着的是今天")
        app.buttons["next-day"].tap()
        expect(board, "value == %@", "9 份，¥189")
    }

    /// 没花超的时候退回来的存下。只退几份时那一次还在，剩几份写几份；十秒以后不能再撤销。
    func testARefundIsSavedWhenTodayIsUntouched() {
        launch()
        openHistory()
        let bought = any("spending-2026-12-13-0")
        for _ in 0..<5 where !bought.isHittable { app.swipeUp(velocity: .slow) }
        bought.tap()
        XCTAssertTrue(any("refund").comesUp())
        XCTAssertFalse(app.buttons["refund-more"].isEnabled, "一开始是全退")
        for _ in 0..<4 { app.buttons["refund-fewer"].tap() }
        expect(any("refund"), "label == %@", "退 ¥105")
        any("refund").tap()
        let note = any("refund-note")
        XCTAssertTrue(note.waitForExistence(timeout: 3))
        XCTAssertTrue(note.label.contains("退了 5\u{a0}份，¥105") && note.label.contains("存下 5\u{a0}份"), note.label)
        expect(bought, "label CONTAINS %@", "4 份")
        XCTAssertTrue(note.waitForNonExistence(timeout: 14), "十秒以后收起来")
        app.buttons["history-close"].tap()
        XCTAssertTrue(total.comesUp())
        XCTAssertTrue(total.label.hasSuffix("61 份"), total.label)
        // 落完、盖好以后的样子留一张。
        Thread.sleep(forTimeInterval: 2)
        snapshot("refund-saved")
        app.buttons["store-close"].tap()
        expect(board, "value == %@", "9 份，¥189")
    }

    /// 标签能自己定：在今天的画面上加一个新的，马上记给这一次；设置里能改名、删掉、换先后。
    func testTagsCanBeCustomized() {
        launch()
        wedge(0).tap()
        XCTAssertTrue(any("tag-new").comesUp())
        any("tag-new").tap()
        type("看病", then: "加上")
        expect(app.staticTexts["purchase"], "label == %@", "看病花了 ¥21")

        app.buttons["store"].tap()
        XCTAssertTrue(app.buttons["settings"].comesUp())
        app.buttons["settings"].tap()
        XCTAssertTrue(app.buttons["settings-tags"].comesUp())
        XCTAssertTrue(app.buttons["settings-tags"].label.contains("玩乐和看病"), app.buttons["settings-tags"].label)
        app.buttons["settings-tags"].tap()
        XCTAssertTrue(app.buttons["tags-close"].comesUp())
        // 新加的在最后，拖到最前面。
        let handle = app.descendants(matching: .any).matching(NSPredicate(format: "label == %@", "挪动「看病」")).firstMatch
        handle.press(forDuration: 0.1, thenDragTo: any("tags-move-meal"), withVelocity: .slow, thenHoldForDuration: 0.3)
        // 叉就在三道杠旁边，碰错了能撤销，还在原来的位置。
        app.buttons["tags-delete-shopping"].tap()
        XCTAssertTrue(any("tags-shopping").waitForNonExistence(timeout: 3))
        XCTAssertEqual(any("tag-note").label, "删掉了「网购」")
        snapshot("tags-undo")
        app.buttons["tag-undo"].tap()
        XCTAssertTrue(any("tags-shopping").comesUp())
        XCTAssertTrue(any("tag-note").waitForNonExistence(timeout: 3))
        XCTAssertGreaterThan(any("tags-shopping").frame.minY, any("tags-grocery").frame.minY)
        XCTAssertLessThan(any("tags-shopping").frame.minY, any("tags-transport").frame.minY)
        app.buttons["tags-delete-fun"].tap()
        XCTAssertTrue(any("tags-fun").waitForNonExistence(timeout: 3))
        // 和已有的重名，点不了「加上」。
        any("tags-new").tap()
        let field = app.alerts.textFields.firstMatch
        XCTAssertTrue(field.waitForExistence(timeout: 5))
        XCTAssertFalse(app.alerts.buttons["加上"].isEnabled, "还没写")
        field.typeText("买菜")
        XCTAssertFalse(app.alerts.buttons["加上"].isEnabled, "已经有「买菜」了")
        let cancel = app.alerts.buttons["取消"]
        waitToStop(cancel)
        cancel.tap()
        XCTAssertTrue(app.alerts.firstMatch.waitForNonExistence(timeout: 5))
        any("tags-shopping").tap()
        type("淘宝", then: "改好了", clearing: 2)
        expect(any("tags-shopping"), "label == %@", "淘宝")
        snapshot("tags-page")
        app.buttons["tags-close"].tap()
        XCTAssertTrue(app.buttons["settings-tags"].comesUp())
        XCTAssertTrue(app.buttons["settings-tags"].label.contains("看病、吃饭、买菜、淘宝和交通"), app.buttons["settings-tags"].label)
        XCTAssertFalse(app.buttons["settings-tags"].label.contains("玩乐"))

        // 今天的画面上照新的先后摆。
        app.buttons["settings-close"].tap()
        XCTAssertTrue(app.buttons["store-close"].comesUp())
        app.buttons["store-close"].tap()
        XCTAssertTrue(board.comesUp())
        wedge(1).tap()
        XCTAssertTrue(any("tag-meal").comesUp())
        XCTAssertFalse(any("tag-fun").exists)
        XCTAssertEqual(any("tag-shopping").label, "淘宝")
        XCTAssertGreaterThan(any("tag-meal").frame.minX, app.descendants(matching: .any).matching(NSPredicate(format: "label == %@", "看病")).firstMatch.frame.minX)
    }

    /// 标签多得一排放不下：在那一排上左右拖是滑标签，不翻页；往上拖照常去存放处。放得下的时候，从那里左右拖照常翻页。
    func testDraggingAlongTheTags() {
        launch()
        wedge(0).tap()
        XCTAssertTrue(any("tag-meal").comesUp())
        let row = any("tag-shopping").coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
        row.press(forDuration: 0.05, thenDragTo: row.withOffset(CGVector(dx: -150, dy: 0)))
        XCTAssertTrue(app.buttons["today"].comesUp(), "放得下，拖的是画面")
        app.buttons["today"].tap()
        XCTAssertTrue(app.buttons["today"].waitForNonExistence(timeout: 5))

        any("tag-new").tap()
        type("一二三四五六七八九十甲乙丙", then: "加上")
        expect(app.staticTexts["purchase"], "label == %@", "一二三四五六七八九十甲乙花了 ¥21")
        wedge(1).tap()
        expect(app.staticTexts["purchase"], "label == %@", "这一次花了 ¥21")
        XCTAssertTrue(any("tag-meal").comesUp())
        XCTAssertGreaterThan(any("tag-new").frame.minX, app.frame.width, "加号排到画面外面去了")
        row.press(forDuration: 0.05, thenDragTo: row.withOffset(CGVector(dx: -170, dy: 0)))
        XCTAssertTrue(any("tag-new").comesUp(), "滑出来了")
        XCTAssertFalse(app.buttons["today"].exists, "没有翻页")
        row.press(forDuration: 0.05, thenDragTo: row.withOffset(CGVector(dx: 0, dy: -330)))
        XCTAssertTrue(total.comesUp())
    }

    private func type(_ text: String, then button: String, clearing count: Int = 0) {
        let field = app.alerts.textFields.firstMatch
        XCTAssertTrue(field.waitForExistence(timeout: 5))
        if count > 0 { field.typeText(String(repeating: XCUIKeyboardKey.delete.rawValue, count: count)) }
        field.typeText(text)
        let confirm = app.alerts.buttons[button]
        waitToStop(confirm)
        confirm.tap()
        XCTAssertTrue(app.alerts.firstMatch.waitForNonExistence(timeout: 5))
    }

    /// 敲完字软键盘有时先收起、不到一秒又弹回来，弹窗跟着上下挪，马上点会点在按钮旁边。
    /// 收起时 `app.keyboards` 照样数得到，只能看按钮自己：停在一个地方够久了才算停稳。
    private func waitToStop(_ element: XCUIElement) {
        var frame = element.frame, since = Date()
        while Date().timeIntervalSince(since) < 1.5 {
            let now = element.frame
            if now != frame { (frame, since) = (now, Date()) }
        }
    }

    /// 和设置一样，往右拖回到存放处；从一行上开始拖不会把它展开。设置照常进得去，两页不混。
    func testSwipingRightGoesBackToTheStore() {
        launch()
        openHistory()
        let row = any("spending-2026-12-15-0")
        XCTAssertTrue(row.comesUp())
        let start = row.coordinate(withNormalizedOffset: CGVector(dx: 0.1, dy: 0.5))
        start.press(forDuration: 0.05, thenDragTo: start.withOffset(CGVector(dx: 60, dy: 0)), withVelocity: .slow, thenHoldForDuration: 0.3)
        Thread.sleep(forTimeInterval: 1)
        XCTAssertTrue(row.isHittable, "拖得不够远，弹回来")
        XCTAssertFalse(any("refund").exists, "拖不算点")
        start.press(forDuration: 0.05, thenDragTo: start.withOffset(CGVector(dx: 280, dy: 0)))
        XCTAssertTrue(total.comesUp())
        XCTAssertTrue(app.buttons["history-close"].waitForNonExistence(timeout: 3), "滑回去就收掉")

        app.buttons["settings"].tap()
        XCTAssertTrue(app.buttons["settings-count"].comesUp())
        app.buttons["settings-close"].tap()
        XCTAssertTrue(app.buttons["history"].comesUp())
        app.buttons["history"].tap()
        XCTAssertTrue(app.buttons["history-close"].comesUp())
        XCTAssertFalse(app.buttons["settings-count"].isHittable)
        app.buttons["history-close"].tap()
        XCTAssertTrue(total.comesUp())
    }

    /// 历史多了按月折叠（12-24 Feong）：一打开只展开这个月，更早的一个月一行，写着一共花了多少；点一下展开，再点一下折起来。
    /// 靠下的月份展开时往上挪，里面的日子看得见；在旧的月份里照样能退款。
    func testOlderMonthsAreFolded() {
        // 示例数据：12 月 26 日到 1 月 9 日，12 月一共 29 份 ¥609，1 月 50 份 ¥1,050。
        launch(now: "2027-01-10T12:00:00+08:00")
        openHistory()
        let january = any("history-month-2027-1"), december = any("history-month-2026-12"), bought = any("spending-2026-12-31-0")
        XCTAssertEqual(january.value as? String, "已展开")
        XCTAssertTrue(january.label.contains("花了 ¥1,050"), january.label)
        XCTAssertTrue(any("spending-2027-01-09-0").isHittable)
        reveal(december)
        XCTAssertEqual(december.value as? String, "已折叠")
        XCTAssertTrue(december.label.contains("花了 ¥609"), december.label)
        XCTAssertFalse(bought.exists, "折着的不摆出来")
        snapshot("folded")

        december.tap()
        XCTAssertTrue(bought.comesUp(), "展开的几天要看得见")
        expect(december, "value == %@", "已展开")
        XCTAssertLessThan(december.frame.midY, app.frame.height * 0.45, "靠下的月份往上挪")
        snapshot("unfolded")
        bought.tap()
        XCTAssertTrue(any("refund").comesUp())
        XCTAssertEqual(any("refund").label, "退 ¥105")
        any("refund").tap()
        expect(december, "label CONTAINS %@", "花了 ¥504")
        XCTAssertFalse(bought.exists)
        XCTAssertEqual(december.value as? String, "已展开", "退了款不会自己折起来")
        app.buttons["refund-undo"].tap()
        expect(december, "label CONTAINS %@", "花了 ¥609")
        XCTAssertTrue(bought.waitForExistence(timeout: 3))

        december.tap()
        XCTAssertTrue(bought.waitForNonExistence(timeout: 3))
        expect(december, "value == %@", "已折叠")
        // 从月份那一行往右拖也是返回，不算点。
        let start = december.coordinate(withNormalizedOffset: CGVector(dx: 0.1, dy: 0.5))
        start.press(forDuration: 0.05, thenDragTo: start.withOffset(CGVector(dx: 60, dy: 0)), withVelocity: .slow, thenHoldForDuration: 0.3)
        Thread.sleep(forTimeInterval: 1)
        XCTAssertEqual(december.value as? String, "已折叠", "拖不算点")
        start.press(forDuration: 0.05, thenDragTo: start.withOffset(CGVector(dx: 280, dy: 0)))
        XCTAssertTrue(total.comesUp())
    }

    /// 1 号到 6 号，上个月的也展开着：昨天花的还在上个月，不用多点一下才找得到。
    func testLastMonthStaysUnfoldedInTheFirstWeek() {
        launch(now: "2027-01-03T12:00:00+08:00")
        openHistory()
        XCTAssertEqual(any("history-month-2027-1").value as? String, "已展开")
        XCTAssertEqual(any("history-month-2026-12").value as? String, "已展开")
        XCTAssertTrue(any("spending-2026-12-31-0").isHittable)
    }

    /// 从上个月的曲线点一天进来：只展开那个月，停在那天，这个月折着，在它上面。
    func testOpeningAnOlderDayUnfoldsItsMonth() {
        launch(now: "2027-01-10T12:00:00+08:00")
        app.buttons["store"].tap()
        XCTAssertTrue(app.buttons["shelf-2026-12-01"].comesUp())
        app.buttons["shelf-2026-12-01"].tap()
        any("month-chart").coordinate(withNormalizedOffset: CGVector(dx: 29.0 / 31, dy: 0.75)).tap() // 29 日
        XCTAssertTrue(any("day-history").waitForExistence(timeout: 3))
        any("day-history").tap()
        XCTAssertTrue(app.buttons["history-close"].comesUp())
        XCTAssertTrue(any("spending-2026-12-29-0").comesUp(), "停在 29 日")
        let january = any("history-month-2027-1")
        for _ in 0..<3 where !january.isHittable { app.swipeDown() }
        XCTAssertEqual(january.value as? String, "已折叠")
        XCTAssertEqual(any("history-month-2026-12").value as? String, "已展开")
        january.tap()
        XCTAssertTrue(any("spending-2027-01-09-0").comesUp())
        XCTAssertEqual(any("history-month-2026-12").value as? String, "已展开", "展开一个，别的不动")
    }

    /// 往上滑到整个看得见、停稳。
    private func reveal(_ element: XCUIElement) {
        for _ in 0..<8 where !(element.exists && element.frame.maxY < app.frame.height - 40) { app.swipeUp(velocity: .slow) }
        waitToStop(element)
    }

    /// 从曲线上点一个早先的日子进来，直接停在那天。
    func testOpeningOneDayFromTheChart() {
        launch()
        app.buttons["store"].tap()
        let chart = any("month-chart")
        XCTAssertTrue(chart.comesUp())
        chart.coordinate(withNormalizedOffset: CGVector(dx: 3.0 / 31, dy: 0.75)).tap() // 3 日
        XCTAssertTrue(any("day-history").waitForExistence(timeout: 3))
        any("day-history").tap()
        XCTAssertTrue(app.buttons["history-close"].comesUp())
        XCTAssertTrue(any("spending-2026-12-03-0").isHittable, "停在 3 日")
        XCTAssertFalse(any("spending-2026-12-15-0").isHittable)
    }
}
