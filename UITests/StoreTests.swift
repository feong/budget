import XCTest

/// 存放处：往上滑或点罐口进来，往下滑或点按钮回去。设置只从这里的齿轮进。
/// 示例数据：12 月 1 日到 15 日一共存下 56 份，15 日存下 7 份。
@MainActor
final class StoreTests: XCTestCase {
    private let app = XCUIApplication()

    override func setUp() async throws {
        continueAfterFailure = false
    }

    private func launch(now: String = "2026-12-16T12:00:00+08:00") {
        app.launchArguments = ["-ledger", "uitest-store", "-seed", "1", "-now", now,
                               "-AppleLanguages", "(zh-Hans)", "-AppleLocale", "zh_CN"]
        app.launch()
        XCTAssertTrue(board.waitForExistence(timeout: 10))
    }

    private var board: XCUIElement { app.descendants(matching: .any)["board"] }
    private var total: XCUIElement { app.descendants(matching: .any)["saved-total"] }

    /// 橘子第 `index` 瓣的中心，共 9 瓣，从正上方顺时针数。
    private func wedge(_ index: Int) -> XCUICoordinate {
        let angle = -Double.pi / 2 + (Double(index) + 0.5) * 2 * .pi / 9
        return board.coordinate(withNormalizedOffset: CGVector(dx: 0.5 + cos(angle) * 0.25, dy: 0.5 + sin(angle) * 0.25))
    }

    private func expect(_ value: String, line: UInt = #line) {
        let match = expectation(for: NSPredicate(format: "value == %@", value), evaluatedWith: board)
        XCTAssertEqual(XCTWaiter().wait(for: [match], timeout: 4), .completed, "\(board.value ?? "")", line: line)
    }

    func testSwipingUpShowsWhatWasSavedAndSwipingDownGoesBack() {
        launch()
        let bottom = app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.93))
        bottom.press(forDuration: 0.05, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)))
        XCTAssertTrue(total.comesUp())
        XCTAssertTrue(total.label.hasSuffix("56 份"), total.label)
        // 只有这个月：罐子里的就是上面一共存下的，不再写一遍；曲线上面也不写「这个月存下」，写的是今天的明细（默认停在今天）。
        XCTAssertFalse(app.staticTexts["saved-month"].exists)
        XCTAssertFalse(app.descendants(matching: .any)["shelf-2026-11-01"].exists, "以前没有月份，没有架子")
        XCTAssertTrue(app.descendants(matching: .any)["day-purchases"].staticTexts["还剩 ¥189"].exists)
        XCTAssertFalse(app.staticTexts["按住曲线看每一天"].exists)
        XCTAssertFalse(app.staticTexts["month-saved"].exists)
        XCTAssertEqual(app.staticTexts["month"].label, "2026年12月")
        XCTAssertFalse(app.buttons["month-previous"].isEnabled, "12 月以前没有账")
        XCTAssertFalse(app.buttons["month-next"].isEnabled)
        let shot = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        shot.name = "store"
        shot.lifetime = .keepAlways
        add(shot)

        app.swipeDown()
        XCTAssertTrue(board.comesUp())
        XCTAssertFalse(total.isHittable)

        // 拖一小段慢慢松手：画面跟着走一点，再弹回今天。
        bottom.press(forDuration: 0.05, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.85)),
                     withVelocity: .slow, thenHoldForDuration: 0.3)
        Thread.sleep(forTimeInterval: 1.5)
        XCTAssertFalse(total.isHittable, "拖得不够远，应该回到今天")
        XCTAssertTrue(board.isHittable)

        // 不滑也能进出。
        app.buttons["store"].tap()
        XCTAssertTrue(total.comesUp())
        app.buttons["store-close"].tap()
        XCTAssertTrue(board.comesUp())
        XCTAssertFalse(total.isHittable)
        expect("9 份，¥189")

        // 看着明天进存放处，滑回来还是明天，不换回今天。
        for index in 0..<9 { wedge(index).tap() }
        expect("0 份，¥0")
        app.buttons["next-day"].tap()
        expect("9 份，¥189")
        wedge(4).tap()
        expect("8 份，¥168")
        bottom.press(forDuration: 0.05, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)))
        XCTAssertTrue(total.comesUp())
        app.swipeDown()
        XCTAssertTrue(board.comesUp())
        expect("8 份，¥168")
    }

    /// 曲线上点一天，曲线上面那块写那天的明细：大字是那天存下多少（还没过完的今天是还剩多少），下面小字是几点花了多少，
    /// 连着点的几份合成一次，只写金额。松手还停着，再点一下那天就收起来，点别的日子直接换过去。
    func testTappingADayShowsWhatWasSavedAndWhenMoneyWasSpent() {
        launch()
        wedge(0).tap()
        wedge(1).tap()
        expect("7 份，¥147")
        app.buttons["store"].tap()
        XCTAssertTrue(total.comesUp())

        // 示例数据里 15 日中午连着花了 2 份，存下 7 份 ¥147（零头攒到月底最后一份）。曲线上 12 月 31 天从左到右一天一格，15 日在 15/31 处。
        let chart = app.descendants(matching: .any)["month-chart"]
        XCTAssertTrue(chart.waitForExistence(timeout: 3))
        chart.coordinate(withNormalizedOffset: CGVector(dx: 15.0 / 31, dy: 0.75)).tap()
        let list = app.descendants(matching: .any)["day-purchases"]
        XCTAssertTrue(list.waitForExistence(timeout: 3))
        XCTAssertTrue(list.staticTexts["存下 ¥147"].waitForExistence(timeout: 3))
        XCTAssertTrue(list.descendants(matching: .any).matching(NSPredicate(format: "label BEGINSWITH '12:00' AND label CONTAINS '¥42'")).firstMatch.exists)
        XCTAssertTrue(app.buttons["month-previous"].isHittable, "明细不挡着上面的月份")
        snapshot("day-purchases")
        Thread.sleep(forTimeInterval: 1)
        XCTAssertTrue(list.exists, "松手还停着")
        chart.coordinate(withNormalizedOffset: CGVector(dx: 15.0 / 31, dy: 0.75)).tap() // 再点一下那天，收起来
        XCTAssertFalse(list.waitForExistence(timeout: 1.5))
        XCTAssertTrue(app.staticTexts["按住曲线看每一天"].exists)

        // 今天刚才连着点的两份也是一次。点别的日子直接换过去，不用先收起来。
        chart.coordinate(withNormalizedOffset: CGVector(dx: 15.0 / 31, dy: 0.75)).tap()
        XCTAssertTrue(list.waitForExistence(timeout: 3))
        chart.coordinate(withNormalizedOffset: CGVector(dx: 16.0 / 31, dy: 0.75)).tap()
        XCTAssertTrue(list.staticTexts["还剩 ¥147"].waitForExistence(timeout: 3), "今天还没过完")
        // 每一次是一行，读出来是时刻和金额。
        XCTAssertEqual(list.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS '¥42'")).count, 1, "两份合成一次")
    }

    func testTheChartShowsEachDayOfThisMonth() {
        launch()
        wedge(0).tap()
        wedge(1).tap()
        expect("7 份，¥147")
        app.buttons["store"].tap()
        XCTAssertTrue(total.comesUp())

        let chart = app.descendants(matching: .any)["month-chart"]
        XCTAssertTrue(chart.waitForExistence(timeout: 3))
        XCTAssertFalse(app.descendants(matching: .any)["day-2026-12-15"].exists, "月历去掉了")
        // 一进来就停在今天，上面那块是今天的明细（12-21 Feong）。
        let list = app.descendants(matching: .any)["day-purchases"]
        XCTAssertTrue(list.staticTexts["还剩 ¥147"].waitForExistence(timeout: 3), "默认停在今天")
        XCTAssertFalse(app.staticTexts["按住曲线看每一天"].exists)
        // 账从 12 月 1 日开始：过完的日子累计存下的，和最上面一共存下的一样。
        let saved = total.label.components(separatedBy: "，").first?.replacingOccurrences(of: "一共存下 ", with: "") ?? ""
        chart.coordinate(withNormalizedOffset: CGVector(dx: 15.0 / 31, dy: 0.75)).tap()
        XCTAssertTrue(list.staticTexts["累计 " + saved].waitForExistence(timeout: 3), saved)

        // 还没到的 20 日只有能花多少（9 份每份 21，零头攒到 31 日）。
        chart.coordinate(withNormalizedOffset: CGVector(dx: 20.0 / 31, dy: 0.75)).tap()
        let later = chart.value as? String ?? ""
        XCTAssertTrue(later.contains("12月20日") && later.contains("能花 ¥189"), later)
        XCTAssertTrue(list.staticTexts["能花 ¥189"].waitForExistence(timeout: 3))
        snapshot("month-chart")
    }

    /// 一次用掉了明天的，累计掉到零下面：写「累计多花」，不写负号（12-24）。
    /// 示例数据 1 月 1 日花了 2 份，存下 ¥147；2 日用掉 2 日、3 日两天的 ¥378，比日额多 ¥189，累计多花 ¥42。
    func testSpendingAheadReadsAsOverspentInTotal() {
        launch(now: "2027-01-02T12:00:00+08:00")
        for index in 0..<9 { wedge(index).tap() }
        expect("0 份，¥0")
        app.buttons["next-day"].tap()
        expect("9 份，¥189")
        for index in 0..<9 { wedge(index).tap() }
        expect("0 份，¥0")
        app.buttons["store"].tap()
        XCTAssertTrue(total.comesUp())
        let chart = app.descendants(matching: .any)["month-chart"], list = app.descendants(matching: .any)["day-purchases"]
        XCTAssertTrue(list.staticTexts["到今晚累计多花 ¥42"].waitForExistence(timeout: 3), chart.value as? String ?? "")
        XCTAssertTrue(list.staticTexts["还剩 ¥0"].exists)
        snapshot("month-chart-overspent")
        chart.coordinate(withNormalizedOffset: CGVector(dx: 1.0 / 31, dy: 0.75)).tap()
        XCTAssertTrue(list.staticTexts["累计 ¥147"].waitForExistence(timeout: 3), chart.value as? String ?? "")
        chart.coordinate(withNormalizedOffset: CGVector(dx: 3.0 / 31, dy: 0.75)).tap()
        XCTAssertTrue(list.staticTexts["提前用了 ¥189"].waitForExistence(timeout: 3), chart.value as? String ?? "")
    }

    /// 每个月一个罐子：以前的月份排在大罐子底下的架子上，写着几月、存下多少；罐子底下写这个月存下多少。
    /// 点架子上的一个，曲线翻到那个月，曲线上面写那个月存下多少；再点一下翻回这个月。
    /// 示例数据换成从 12 月 21 日开始，今天是 1 月 5 日。
    func testEarlierMonthsSitOnTheShelf() {
        launch(now: "2027-01-05T12:00:00+08:00")
        app.buttons["store"].tap()
        XCTAssertTrue(total.comesUp())
        let december = app.buttons["shelf-2026-12-01"]
        XCTAssertTrue(december.exists)
        let shelf = december.label.components(separatedBy: "，存下 ").last ?? ""
        XCTAssertTrue(december.label.hasPrefix("12月，存下 ¥"), december.label)
        XCTAssertTrue(app.staticTexts["saved-month"].label.hasPrefix("1月存下 ¥"), app.staticTexts["saved-month"].label)
        snapshot("shelf")

        december.tap()
        let month = app.staticTexts["month"]
        let paged = XCTNSPredicateExpectation(predicate: NSPredicate(format: "label == %@", "2026年12月"), object: month)
        XCTAssertEqual(XCTWaiter().wait(for: [paged], timeout: 3), .completed, month.label)
        XCTAssertEqual(app.staticTexts["month-saved"].label, "12月存下 " + shelf, "曲线上面写的是那个月，和小罐子上的一样")
        XCTAssertTrue(december.isSelected)

        december.tap()
        let back = XCTNSPredicateExpectation(predicate: NSPredicate(format: "label == %@", "2027年1月"), object: month)
        XCTAssertEqual(XCTWaiter().wait(for: [back], timeout: 3), .completed, month.label)
        XCTAssertFalse(app.staticTexts["month-saved"].exists)
    }

    private func openSettings() {
        app.buttons["store"].tap()
        XCTAssertTrue(app.buttons["settings"].comesUp())
        app.buttons["settings"].tap()
        XCTAssertTrue(app.buttons["settings-count"].comesUp())
    }

    private func snapshot(_ name: String) {
        Thread.sleep(forTimeInterval: 1)
        let shot = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        shot.name = name
        shot.lifetime = .keepAlways
        add(shot)
    }

    /// 今天已经花了一份，所以新的分法从明天起用，今天照旧。只改份数，一步就到。
    func testChangingTheCountOnlyAffectsUntouchedDays() {
        launch()
        wedge(0).tap()
        expect("8 份，¥168")

        openSettings()
        snapshot("settings")
        app.buttons["settings-count"].tap()
        XCTAssertTrue(app.buttons["count-9"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["count-9"].isSelected, "先选好现在的份数")
        app.buttons["count-3"].tap()
        XCTAssertTrue(app.staticTexts["effective"].label.contains("12月17日"), app.staticTexts["effective"].label)
        snapshot("edit-count")
        app.buttons["next"].tap()

        XCTAssertTrue(app.buttons["settings-count"].comesUp())
        XCTAssertTrue(app.buttons["settings-count"].label.contains("每天 3 份 · 一份 ¥64"), app.buttons["settings-count"].label)
        app.buttons["settings-close"].tap()
        app.buttons["store-close"].tap()
        // 份数、一份多少钱照旧。今天成了旧分法管的最后一天，1 到 16 日每天除不尽的 ¥4.55 都放在今天，多出 ¥72.77（12-21）。
        expect("8 份，¥240.77")

        // 花完今天，看明天：按新的分。
        for index in 1..<9 { wedge(index).tap() }
        expect("0 份，¥0")
        app.buttons["next-day"].tap()
        expect("3 份，¥192")
    }

    /// 改工资时份数不变，变的是一份多少钱。中途返回什么都不改。
    func testChangingTheMoneyKeepsTheCount() {
        launch()
        openSettings()
        app.buttons["settings-money"].tap()
        let amount = app.textFields["amount"]
        XCTAssertTrue(amount.waitForExistence(timeout: 5))
        // 示例账本是以前的样子：收入 8000，先留出来 2000。现在只有一个数，填的是相减以后能花的。
        XCTAssertEqual(amount.value as? String, "6000", "先填好现在的")
        XCTAssertEqual(app.textFields.count, 1)
        amount.tap()
        amount.typeText("0")
        // 只有这一页：填完数，每天多少、一份多少就写在下面，不再问几号发工资。
        XCTAssertEqual(app.staticTexts["summary"].label, "每天约 ¥1,935，分成 9 份，一份 ¥215")
        XCTAssertFalse(app.buttons["payday-1"].exists)
        snapshot("edit-money")

        app.buttons["setup-back"].tap()
        XCTAssertTrue(app.buttons["settings-count"].comesUp())
        XCTAssertTrue(app.buttons["settings-count"].label.contains("每天 9 份 · 一份 ¥21"), "没存就不改")

        app.buttons["settings-money"].tap()
        XCTAssertTrue(amount.waitForExistence(timeout: 5))
        amount.tap()
        amount.typeText("0")
        app.buttons["next"].tap()
        XCTAssertTrue(app.buttons["settings-count"].comesUp())
        XCTAssertTrue(app.buttons["settings-count"].label.contains("每天 9 份 · 一份 ¥215"), app.buttons["settings-count"].label)
        app.buttons["settings-close"].tap()
        app.buttons["store-close"].tap()
        expect("9 份，¥1,935")
    }

    /// 点进去看一眼，什么都没改就点「改好了」：什么都不变（12-25）。原来会从明天起另起一段一样的分法，
    /// 前半个月除不尽的零头都落到今天，今天平白多出几十块。
    func testSavingWithoutChangingAnythingChangesNothing() {
        launch()
        openSettings()
        for row in ["settings-count", "settings-money"] {
            app.buttons[row].tap()
            let save = app.buttons["next"]
            XCTAssertTrue(save.comesUp())
            save.tap()
            XCTAssertTrue(app.buttons[row].comesUp())
        }
        app.buttons["settings-close"].tap()
        XCTAssertTrue(app.buttons["store-close"].comesUp())
        app.buttons["store-close"].tap()
        XCTAssertTrue(board.comesUp())
        for index in 0..<8 { wedge(index).tap() }
        expect("1 份，¥21")
        app.buttons["next-day"].tap()
        expect("9 份，¥189")
    }

    /// 设置最后一行是晚上提醒：默认关着，关着时不显示几点。打开要系统同意发通知，测试里不去点。
    func testTheEveningReminderStartsOff() {
        launch()
        openSettings()
        let toggle = app.switches["settings-evening"]
        XCTAssertTrue(toggle.waitForExistence(timeout: 5))
        XCTAssertEqual(toggle.value as? String, "0")
        XCTAssertFalse(app.datePickers["settings-evening-time"].exists)
    }

    /// 设置里换货币：从右边推进来一页，点一种就换上回到设置。只换符号，数目不变，今天的板子也跟着换。
    func testTheCurrencyCanBeChangedFromSettings() {
        launch()
        openSettings()
        let row = app.buttons["settings-currency"]
        XCTAssertTrue(row.label.contains("人民币 · ¥"), row.label)
        row.tap()
        XCTAssertTrue(app.buttons["currency-USD"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["currency-CNY"].isSelected)
        snapshot("currency")
        app.buttons["currency-USD"].tap()
        XCTAssertTrue(row.comesUp())
        XCTAssertTrue(row.label.contains("美元"), row.label)
        XCTAssertTrue(app.buttons["settings-count"].label.contains("一份 $21"), app.buttons["settings-count"].label)

        // 和其他点进去的页一样，往右拖就回到设置，什么都不改。手指按在港元上开始拖，也不会换成港元：
        // 整页跟着手指走，手指一直在那一行上，系统按钮松手时会当成点了一下（12-19 修的，见 `Steady`）。
        row.tap()
        XCTAssertTrue(app.buttons["currency-close"].comesUp())
        XCTAssertTrue(app.buttons["currency-USD"].isSelected)
        // 搜不到的说一声，不是一片空白。
        app.textFields["currency-search"].tap()
        app.textFields["currency-search"].typeText("zzz")
        XCTAssertEqual(app.staticTexts["currency-none"].label, "没有找到「zzz」")
        app.buttons["清除"].tap()
        XCTAssertFalse(app.staticTexts["currency-none"].exists)
        app.swipeUp(velocity: .slow)
        app.swipeDown(velocity: .fast)
        let hongKong = app.buttons["currency-HKD"]
        XCTAssertTrue(hongKong.isHittable)
        hongKong.coordinate(withNormalizedOffset: CGVector(dx: 0.05, dy: 0.5))
            .press(forDuration: 0.05, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.9, dy: 0.5)))
        XCTAssertTrue(row.comesUp())
        XCTAssertTrue(row.label.contains("美元"), row.label)
        app.buttons["settings-close"].tap()
        app.buttons["store-close"].tap()
        expect("9 份，$189")
    }

    func testTheSkinCanBeChangedFromSettings() {
        launch()
        app.buttons["store"].tap()
        XCTAssertTrue(app.buttons["settings"].comesUp())
        app.buttons["settings"].tap()
        app.buttons["settings-skin"].tap()
        let sheep = app.buttons["skin-sheep"]
        XCTAssertTrue(app.buttons["picker-back"].waitForExistence(timeout: 5))
        app.bring(sheep)
        sheep.tap()
        XCTAssertTrue(sheep.isSelected)
        // 返回回到打开它的设置页，不是今天。
        app.buttons["picker-back"].tap()
        XCTAssertTrue(app.buttons["settings-skin"].comesUp())
        XCTAssertTrue(app.buttons["settings-skin"].label.contains("数羊"), app.buttons["settings-skin"].label)
    }

    func testSwipingRightFromThePickerGoesBackToSettings() {
        launch()
        app.buttons["store"].tap()
        XCTAssertTrue(app.buttons["settings"].comesUp())
        app.buttons["settings"].tap()
        app.buttons["settings-skin"].tap()
        XCTAssertTrue(app.buttons["picker-back"].comesUp())
        // 和改钱数那一页一样：从卡片那一排以外往右拖，设置从左边跟出来，松手回到设置。
        let start = app.staticTexts["换个样子"].coordinate(withNormalizedOffset: CGVector(dx: 0, dy: 0.5))
        start.press(forDuration: 0.05, thenDragTo: start.withOffset(CGVector(dx: 260, dy: 0)))
        XCTAssertTrue(app.buttons["settings-skin"].comesUp())
    }

    /// 从按钮上开始拖：整页跟着手指走，手指一直在按钮上，松手不算点（12-19 修的，见 `Steady`）。
    /// 每次只拖一小段，不够翻页，页面弹回原处，看按钮有没有被按下去。
    func testDraggingFromAButtonDoesNotPressIt() {
        launch(now: "2027-01-05T12:00:00+08:00")
        app.buttons["store"].tap()
        let shelf = app.buttons["shelf-2026-12-01"], month = app.descendants(matching: .any)["month"]
        XCTAssertTrue(shelf.comesUp())
        XCTAssertEqual(month.label, "2027年1月")

        // 存放处往下拖（回今天的方向）：架子上的小罐子、齿轮都不算点。
        nudge(shelf, dx: 0, dy: 90)
        XCTAssertEqual(month.label, "2027年1月", "曲线没翻到 12 月")
        nudge(app.buttons["settings"], dx: 0, dy: 90)
        XCTAssertTrue(app.buttons["store-close"].comesUp(), "还在存放处")
        XCTAssertFalse(app.buttons["settings-count"].isHittable, "没开设置")

        // 设置往右拖（回存放处的方向）：一行不算点。
        app.buttons["settings"].tap()
        let count = app.buttons["settings-count"]
        XCTAssertTrue(count.comesUp())
        nudge(count, dx: 90, dy: 0)
        XCTAssertTrue(count.comesUp(), "还在设置")
        XCTAssertFalse(app.buttons["count-7"].exists, "没进改份数那一页")

        // 改份数那一页往右拖（回设置的方向）：份数不算点。
        count.tap()
        let seven = app.buttons["count-7"]
        XCTAssertTrue(seven.comesUp())
        XCTAssertFalse(seven.isSelected)
        nudge(seven, dx: 90, dy: 0)
        XCTAssertTrue(seven.comesUp(), "还在改份数那一页")
        XCTAssertFalse(seven.isSelected, "没选上 7 份")
    }

    /// 在按钮中间按住，慢慢拖一小段再松手。
    private func nudge(_ element: XCUIElement, dx: CGFloat, dy: CGFloat) {
        let start = element.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
        start.press(forDuration: 0.05, thenDragTo: start.withOffset(CGVector(dx: dx, dy: dy)), withVelocity: 150, thenHoldForDuration: 0.1)
        sleep(1)
    }
}

extension XCUIElement {
    /// 等到它真的在屏幕上、点得到。存放处和设置一直留着，平时等在画面外，只看在不在分不出镜头到没到那里。
    func comesUp(within seconds: TimeInterval = 5) -> Bool {
        let up = XCTNSPredicateExpectation(predicate: NSPredicate(format: "exists == true AND hittable == true"), object: self)
        return XCTWaiter().wait(for: [up], timeout: seconds) == .completed
    }
}
