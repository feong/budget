import XCTest

/// 新用户的引导：第一次设置好，接着在真的今天上练三步——点掉一份、放回去、看着剩下的存进去。练的都不记账。
/// 设置右上角的问号能再走一遍。`-guide 1`：示例数据一打开就是引导的第一步。
@MainActor
final class GuideTests: XCTestCase {
    private let app = XCUIApplication()

    override func setUp() async throws {
        continueAfterFailure = false
    }

    private func launch(_ ledger: String, _ extra: [String], now: String = "2026-12-16T12:00:00+08:00") {
        app.launchArguments = ["-ledger", "uitest-guide-" + ledger, "-now", now, "-AppleLanguages", "(zh-Hans)", "-AppleLocale", "zh_CN"] + extra
        app.launch()
    }

    private var board: XCUIElement { app.descendants(matching: .any)["board"] }
    private var title: XCUIElement { app.descendants(matching: .any)["guide-title"] }
    private var undo: XCUIElement { app.buttons["undo"] }
    private var skip: XCUIElement { app.buttons["guide-skip"] }
    private var start: XCUIElement { app.buttons["guide-start"] }
    private var total: XCUIElement { app.descendants(matching: .any)["saved-total"] }

    private let spend = "花了钱，就点掉一份", putBack = "点错了，放回去", save = "没花完的，零点自动存下"

    /// 橘子第 `index` 瓣的中心，共 9 瓣，从正上方顺时针数。
    private func wedge(_ index: Int) -> XCUICoordinate {
        let angle = -Double.pi / 2 + (Double(index) + 0.5) * 2 * .pi / 9
        return board.coordinate(withNormalizedOffset: CGVector(dx: 0.5 + cos(angle) * 0.25, dy: 0.5 + sin(angle) * 0.25))
    }

    private func expect(_ value: String, _ message: String = "", line: UInt = #line) {
        let match = expectation(for: NSPredicate(format: "value == %@", value), evaluatedWith: board)
        XCTAssertEqual(XCTWaiter().wait(for: [match], timeout: 5), .completed, "\(message) \(board.value ?? "")", line: line)
    }

    /// 到了哪一步。换步的时候旧的那句还在往左走，等它走掉。
    private func expect(step: String, within seconds: TimeInterval = 6, line: UInt = #line) {
        let there = app.descendants(matching: .any).matching(NSPredicate(format: "identifier == 'guide-title' AND label == %@", step)).firstMatch
        XCTAssertTrue(there.waitForExistence(timeout: seconds), "没到「\(step)」", line: line)
    }

    private func pullUp() {
        app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.93))
            .press(forDuration: 0.05, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.4)))
    }

    func testTheFirstRunTeachesThreeStepsAndRecordsNothing() {
        launch("first", ["-reset", "1"])
        let amount = app.textFields["amount"]
        XCTAssertTrue(amount.waitForExistence(timeout: 10))
        amount.tap()
        amount.typeText("6000")
        app.buttons["next"].tap()
        XCTAssertTrue(app.buttons["count-9"].waitForExistence(timeout: 5))
        app.buttons["count-9"].tap()
        app.buttons["next"].tap()
        XCTAssertTrue(app.buttons["skin-orange"].waitForExistence(timeout: 5))
        app.buttons["next"].tap()

        expect(step: spend)
        expect("9 份，¥189")
        XCTAssertTrue(app.staticTexts["先试试，不记账"].exists)
        XCTAssertTrue(skip.comesUp())
        // 这时候只能点份：右上角的按钮、明天、存放处、换皮肤都先收着。
        XCTAssertFalse(app.buttons["close-early"].exists)
        XCTAssertFalse(app.buttons["next-day"].exists)
        XCTAssertFalse(app.buttons["store"].isHittable)
        pullUp()
        // 从数字那一行拖：在橘子上横着划是连着花几份。
        app.coordinate(withNormalizedOffset: CGVector(dx: 0.85, dy: 0.74))
            .press(forDuration: 0.05, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.15, dy: 0.74)))
        Thread.sleep(forTimeInterval: 0.8)
        XCTAssertFalse(total.isHittable, "往上拖不走")
        XCTAssertFalse(app.buttons["today"].exists, "往左拖也不走")
        expect("9 份，¥189")

        // 按久了一点也算点了一份，不去换皮肤。
        wedge(2).press(forDuration: 1)
        expect("8 份，¥168")
        XCTAssertFalse(app.buttons["skin-orange"].exists)
        expect(step: putBack)
        XCTAssertTrue(app.staticTexts["点一下空出来的地方"].exists)
        wedge(2).tap()
        expect(step: save)
        // 剩下的自己一份接一份存进去，数字写着存下多少，然后才有「开始用」。
        XCTAssertFalse(start.exists)
        XCTAssertTrue(start.waitForExistence(timeout: 10))
        XCTAssertTrue(app.staticTexts["存下 9 份"].exists)
        start.tap()
        expect("9 份，¥189", "回到真的今天，一份都没花")
        XCTAssertTrue(title.waitForNonExistence(timeout: 3))
        XCTAssertTrue(app.buttons["close-early"].waitForExistence(timeout: 3))
        app.buttons["store"].tap()
        XCTAssertTrue(total.comesUp(), "存放处又能点了")
        XCTAssertTrue(total.label.hasSuffix("，0 份"), "练着存下的不算：\(total.label)")

        launch("first", [])
        XCTAssertTrue(board.waitForExistence(timeout: 10))
        expect("9 份，¥189")
        XCTAssertFalse(title.waitForExistence(timeout: 2), "走过一遍就不再出来")
    }

    /// 已经在用的人从设置里再走一遍：练的是一整天，跳过以后还是原来剩的那些。
    func testTheQuestionMarkInSettingsPlaysItAgain() {
        launch("again", ["-seed", "1"])
        XCTAssertTrue(board.waitForExistence(timeout: 10))
        XCTAssertFalse(title.exists, "早就在用的人不会自己碰到")
        wedge(0).tap()
        wedge(1).tap()
        expect("7 份，¥147")
        app.buttons["store"].tap()
        XCTAssertTrue(app.buttons["settings"].comesUp())
        app.buttons["settings"].tap()
        XCTAssertTrue(app.buttons["settings-guide"].comesUp())
        app.buttons["settings-guide"].tap()
        expect(step: spend)
        XCTAssertTrue(skip.comesUp())
        expect("9 份，¥189", "练的是一整天")
        wedge(4).tap()
        expect(step: putBack)
        skip.tap()
        expect("7 份，¥147", "练的不算，真的还在")
        XCTAssertTrue(title.waitForNonExistence(timeout: 3))
    }

    /// 没走到最后就关掉，下次打开从头再来；看到最后一步就算走过了。
    func testLeavingHalfwayStartsOver() {
        launch("halfway", ["-seed", "1", "-guide", "1"])
        expect(step: spend, within: 10)
        wedge(4).tap()
        expect(step: putBack)

        launch("halfway", [])
        expect(step: spend, within: 10)
        expect("9 份，¥189")
        wedge(4).tap()
        expect(step: putBack)
        wedge(4).tap()
        expect(step: save)

        launch("halfway", [])
        XCTAssertTrue(board.waitForExistence(timeout: 10))
        XCTAssertFalse(title.waitForExistence(timeout: 2))
        expect("9 份，¥189", "存下的也只是练习")
    }

    /// 钞票和没有容器的几种没有空位可点，教的是数字右边的按钮。它平时十秒就收起来，教的时候一直等着。
    func testLooksWithoutGapsTeachTheUndoButton() { teachesTheUndoButton(["cash", "koi", "sheep"]) }
    /// 热气球、企鹅、水母也一样。
    func testBalloonsPenguinsAndJellyfishTeachTheUndoButton() { teachesTheUndoButton(["balloon", "penguin", "jellyfish"]) }
    /// 螃蟹、水豚、刺猬也一样。
    func testCrabsCapybarasAndHedgehogsTeachTheUndoButton() { teachesTheUndoButton(["crab", "capybara", "hedgehog"]) }

    private func teachesTheUndoButton(_ skins: [String]) {
        for skin in skins {
            launch(skin, ["-seed", "1", "-guide", "1", "-calm", "1", "-skin", skin])
            expect(step: spend, within: 10)
            XCTAssertFalse(undo.exists)
            if skin == "cash" {
                board.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.42)).tap()
            } else {
                let one = app.descendants(matching: .any)["animal-3"]
                XCTAssertTrue(one.waitForExistence(timeout: 5))
                app.coordinate(withNormalizedOffset: .zero).withOffset(CGVector(dx: one.frame.midX, dy: one.frame.midY)).tap()
            }
            expect(step: putBack)
            expect("8 份，¥168", skin)
            XCTAssertTrue(undo.comesUp())
            if skin == "cash" {
                Thread.sleep(forTimeInterval: 11)
                XCTAssertTrue(undo.isHittable, "十秒过了还在")
            }
            undo.tap()
            expect(step: save)
            XCTAssertTrue(undo.waitForNonExistence(timeout: 3))
            XCTAssertTrue(start.waitForExistence(timeout: 10), skin)
            start.tap()
            expect("9 份，¥189", skin)
            app.descendants(matching: .any)["store"].tap()
            XCTAssertTrue(total.comesUp(), skin)
        }
    }

    /// 最后一步照那句话往上拖：存放处里连练的一起算；从那里再往设置走，练习就到此为止，都换回真的。
    func testTheStoreShowsWhatPracticeSaved() {
        launch("store", ["-seed", "1", "-guide", "1"])
        expect(step: spend, within: 10)
        wedge(4).tap()
        expect(step: putBack)
        wedge(4).tap()
        XCTAssertTrue(start.waitForExistence(timeout: 12))
        pullUp()
        XCTAssertTrue(total.comesUp())
        XCTAssertTrue(total.label.hasSuffix("65 份"), "以前存下的 56 份加上练的 9 份：\(total.label)")
        app.buttons["store-close"].tap()
        XCTAssertTrue(start.comesUp(), "回来还在最后一步")
        pullUp()
        XCTAssertTrue(app.buttons["settings"].comesUp())
        app.buttons["settings"].tap()
        XCTAssertTrue(app.buttons["settings-close"].comesUp())
        app.buttons["settings-close"].tap()
        XCTAssertTrue(total.comesUp())
        XCTAssertTrue(total.label.hasSuffix("56 份"), total.label)
        app.buttons["store-close"].tap()
        XCTAssertTrue(board.comesUp())
        expect("9 份，¥189")
        XCTAssertFalse(title.exists)
    }

    /// 从最后一步去消费历史也一样：看到的都是真的，今天一笔都没有。
    func testTheHistoryNeverShowsPractice() {
        launch("history", ["-seed", "1", "-guide", "1"])
        expect(step: spend, within: 10)
        wedge(4).tap()
        expect(step: putBack)
        wedge(4).tap()
        XCTAssertTrue(start.waitForExistence(timeout: 12))
        pullUp()
        XCTAssertTrue(app.buttons["history"].comesUp())
        app.buttons["history"].tap()
        XCTAssertTrue(app.buttons["history-close"].comesUp())
        app.buttons["history-close"].tap()
        XCTAssertTrue(total.comesUp())
        XCTAssertTrue(total.label.hasSuffix("56 份"), total.label)
        app.buttons["store-close"].tap()
        XCTAssertTrue(board.comesUp())
        expect("9 份，¥189")
        XCTAssertFalse(title.exists)
    }

    /// 练着练着过了零点：昨天按真的账存下，新一天那一段播完，引导在新的今天上从头来。
    func testMidnightStartsOverOnTheNewDay() {
        // 新一天那一段只有两秒多，`-hold` 让它停一停再播，不然一眨眼就看漏了。
        launch("midnight", ["-seed", "1", "-guide", "1", "-hold", "5"], now: "2026-12-16T23:59:45+08:00")
        expect(step: spend, within: 10)
        wedge(4).tap()
        expect("8 份，¥168")
        XCTAssertTrue(title.waitForNonExistence(timeout: 25), "过了零点，先看昨天剩下的存进去")
        let settlement = app.buttons["settlement"]
        XCTAssertTrue(settlement.waitForExistence(timeout: 6))
        XCTAssertEqual(settlement.label, "昨天存下 9 份", "练着点掉的那份不算")
        expect(step: spend, within: 20)
        expect("9 份，¥189")
        XCTAssertTrue(skip.comesUp())
        skip.tap()
        XCTAssertTrue(app.buttons["store"].comesUp())
        app.buttons["store"].tap()
        XCTAssertTrue(total.comesUp())
        XCTAssertTrue(total.label.hasSuffix("65 份"), total.label)
    }
}
