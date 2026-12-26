import XCTest

/// 今天的画面：花、放回、连花、用明天的。
@MainActor
final class TodayTests: XCTestCase {
    private let app = XCUIApplication()

    override func setUp() async throws {
        continueAfterFailure = false
    }

    private func launch(now: String = "2026-12-16T12:00:00+08:00", seed: Bool = true, skin: String = "orange") {
        app.launchArguments = ["-ledger", "uitest", "-seed", seed ? "1" : "0", "-now", now, "-skin", skin,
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
        expect("9 份，¥189")
        wedge(2).tap()
        expect("8 份，¥168")
        wedge(2).tap()
        expect("9 份，¥189")
    }

    private var undo: XCUIElement { app.buttons["undo"] }

    /// 数字旁边的按钮：没花过时没有；点一下退一份，从最近花掉的那份退起。
    func testTheButtonBesideTheNumberTakesBackTheLastOne() {
        launch()
        XCTAssertFalse(undo.exists, "还没花过，没有可回退的")
        wedge(2).tap()
        wedge(5).tap()
        wedge(0).press(forDuration: 0.1, thenDragTo: wedge(1), withVelocity: .slow, thenHoldForDuration: 0.2)
        expect("5 份，¥105")
        XCTAssertTrue(undo.waitForExistence(timeout: 3))
        snapshot("undo")
        undo.tap()
        expect("6 份，¥126", "一次滑掉两份，也是一份一份退")
        undo.tap()
        expect("7 份，¥147")
        undo.tap()
        expect("8 份，¥168")
        // 退回来的是后花的第 5 瓣，第 2 瓣还空着：点它是放回。
        wedge(5).tap()
        expect("7 份，¥147", "第 5 瓣回来了，再点是花掉")
        wedge(2).tap()
        expect("8 份，¥168", "第 2 瓣还空着，点它是放回")
        undo.tap()
        expect("9 份，¥189")
        XCTAssertFalse(undo.waitForExistence(timeout: 1), "退完了按钮就收起来")
    }

    /// 回退按钮只在刚花完的十秒里出现：过了时间、去过存放处，都收起来，免得很久以后误点（12-21 Feong）。
    /// 收起来过，前面的就定了：再花一份，只退得到这一份，退完按钮就没了（12-25 Feong：原来能一直点，把之前的消费也退掉）。
    func testTheButtonOnlyStaysForAMomentAfterSpending() {
        launch()
        wedge(2).tap()
        expect("8 份，¥168")
        XCTAssertTrue(undo.waitForExistence(timeout: 3), "刚花完能退")
        let gone = expectation(for: NSPredicate(format: "exists == false"), evaluatedWith: undo)
        XCTAssertEqual(XCTWaiter().wait(for: [gone], timeout: 15), .completed, "过了十秒收起来")
        expect("8 份，¥168", "收起来不是退回去")
        wedge(5).tap()
        expect("7 份，¥147")
        XCTAssertTrue(undo.waitForExistence(timeout: 3), "又花了一份，按钮又出来")
        let place = onScreen(CGPoint(x: undo.frame.midX, y: undo.frame.midY))
        undo.tap()
        expect("8 份，¥168")
        XCTAssertTrue(undo.waitForNonExistence(timeout: 2), "刚花的退完了，按钮就收起来")
        for _ in 0..<3 { place.tap() }
        Thread.sleep(forTimeInterval: 0.6)
        expect("8 份，¥168", "接着点，也退不到前面那一份")
        wedge(5).tap()
        expect("7 份，¥147")
        XCTAssertTrue(undo.waitForExistence(timeout: 3))
        app.buttons["store"].tap()
        XCTAssertTrue(app.buttons["store-close"].comesUp())
        app.buttons["store-close"].tap()
        XCTAssertTrue(board.waitForExistence(timeout: 3))
        XCTAssertFalse(undo.waitForExistence(timeout: 1), "离开过今天这一页，回来就收起来了")
        expect("7 份，¥147")
        // 收起来过，就算还没到十秒，前面的也定了。
        wedge(6).tap()
        expect("6 份，¥126")
        XCTAssertTrue(undo.waitForExistence(timeout: 3))
        undo.tap()
        expect("7 份，¥147")
        XCTAssertTrue(undo.waitForNonExistence(timeout: 2), "离开之前花的那份，不会因为又花了一份又变得能退")
    }

    /// 数字下面写着一份多少钱。连着点的几份算一次，写着这一次花了多少；回退一份就少一份的钱，全退完就收起来。
    func testShowsWhatOnePortionCostsAndWhatThisTimeCost() {
        launch()
        let portion = app.descendants(matching: .any)["portion"]
        let purchase = app.descendants(matching: .any)["purchase"]
        XCTAssertTrue(portion.waitForExistence(timeout: 3))
        XCTAssertEqual(portion.label, "每份 ¥21")
        XCTAssertFalse(purchase.exists, "还没花")
        wedge(2).tap()
        wedge(5).tap()
        expect("7 份，¥147")
        XCTAssertTrue(purchase.waitForExistence(timeout: 3))
        XCTAssertEqual(purchase.label, "这一次花了 ¥42")
        snapshot("purchase")
        undo.tap()
        expect("8 份，¥168")
        XCTAssertEqual(purchase.label, "这一次花了 ¥21")
        undo.tap()
        expect("9 份，¥189")
        XCTAssertFalse(purchase.waitForExistence(timeout: 1), "全退完了就没有这一次")
    }

    /// 今天花完接着用明天的：镜头在明天时，这一次也接着算，不写“明天”。
    func testThisTimeKeepsCountingIntoTomorrow() {
        launch()
        let purchase = app.descendants(matching: .any)["purchase"]
        for index in 0..<9 { wedge(index).tap() }
        app.buttons["next-day"].tap()
        expect("9 份，¥189", "到了明天")
        wedge(4).tap()
        expect("8 份，¥168")
        XCTAssertEqual(purchase.label, "这一次花了 ¥210", "今天 9 份加明天 1 份")
        app.buttons["today"].tap()
        expect("0 份，¥0", "回到今天")
        XCTAssertEqual(purchase.label, "这一次花了 ¥210")
    }

    /// 最近花的是明天的：镜头过去看着它回来，再回到今天。接着退就是今天的。
    func testTakingBackTomorrowsGoesThereAndComesBack() {
        launch()
        for index in 0..<9 { wedge(index).tap() }
        app.buttons["next-day"].tap()
        expect("9 份，¥189", "到了明天")
        wedge(4).tap()
        expect("8 份，¥168")
        app.buttons["today"].tap()
        expect("0 份，¥0", "回到今天")
        undo.tap()
        expect("9 份，¥189", "明天的那份回来了")
        expect("0 份，¥0", "又回到今天")
        undo.tap()
        expect("1 份，¥21", "接着退今天的")
    }

    /// 从按钮上开始往上拖是去存放处，不是回退。
    func testDraggingFromTheButtonDoesNotTakeAnythingBack() {
        launch()
        wedge(2).tap()
        expect("8 份，¥168")
        undo.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).press(forDuration: 0.05, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.7, dy: 0.1)))
        XCTAssertTrue(app.buttons["store-close"].comesUp())
        app.buttons["store-close"].tap()
        expect("8 份，¥168")
    }

    /// 钞票：点和往上抽都是花一张，抽的时候不带走上面经过的；往下、往旁边拨不花。放回只靠回退按钮。
    func testNotesAreOnlySpentAndComeBackWithTheButton() {
        launch(skin: "cash")
        let place = board.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.53))
        func drag(dx: CGFloat, dy: CGFloat) {
            place.press(forDuration: 0.05, thenDragTo: place.withOffset(CGVector(dx: dx, dy: dy)), withVelocity: .fast, thenHoldForDuration: 0)
        }
        place.tap()
        expect("8 份，¥168")
        place.tap()
        expect("7 份，¥147", "同一个地方再点，是再花一张")
        drag(dx: 0, dy: -160)
        expect("6 份，¥126", "从中间往上抽，只花一张")
        snapshot("cash-drawn")
        drag(dx: 0, dy: 80)
        drag(dx: 90, dy: 0)
        Thread.sleep(forTimeInterval: 1)
        expect("6 份，¥126", "往下、往旁边不花")
        for left in 7...9 {
            undo.tap()
            expect("\(left) 份，¥\(left * 21)")
        }
        XCTAssertFalse(undo.waitForExistence(timeout: 1))
    }

    /// 除了钞票和没有容器的几种（见 `KoiTests`、`SheepTests`、`WildTests`），每种皮肤：同一个地方点一下花掉，再点一下放回，点得偏一点也一样。
    func testTappingTheSamePlaceTwicePutsItBack() {
        // 都是第 2 份上偏离中心的一点，板子上的比例。
        for (skin, dx, dy) in [("blueberry", 0.73, 0.33),
                               ("strawberry", 0.45, 0.30), ("pomegranate", 0.40, 0.36), ("orange", 0.80, 0.22),
                               ("flower", 0.73, 0.25), ("chocolate", 0.42, 0.13), ("piggy", 0.56, 0.16)] {
            launch(skin: skin)
            let place = board.coordinate(withNormalizedOffset: CGVector(dx: dx, dy: dy))
            place.tap()
            expect("8 份，¥168", skin)
            snapshot("gap-\(skin)")
            place.tap()
            expect("9 份，¥189", "\(skin) 再点一下要放回")
        }
    }

    /// 今天花完了，从板子上靠近中间的空位开始拖去明天：是翻页，不能当成点了空位放回一份。
    func testPagingFromAnEmptyPlaceNearTheMiddlePutsNothingBack() {
        launch()
        for index in 0..<9 { wedge(index).tap() }
        expect("0 份，¥0")
        for _ in 0..<2 {
            board.coordinate(withNormalizedOffset: CGVector(dx: 0.62, dy: 0.5))
                .press(forDuration: 0.05, thenDragTo: board.coordinate(withNormalizedOffset: CGVector(dx: 0.05, dy: 0.5)))
            expect("9 份，¥189", "到了明天")
            app.buttons["previous-day"].tap()
            expect("0 份，¥0", "今天什么都没放回")
        }
    }

    private func snapshot(_ name: String) {
        Thread.sleep(forTimeInterval: 0.8)
        let shot = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        shot.name = name
        shot.lifetime = .keepAlways
        add(shot)
    }

    /// 点在橘子外面的空白处什么都不花。
    func testTappingOutsideTheOrangeSpendsNothing() {
        launch()
        for corner in [CGVector(dx: 0.04, dy: 0.04), CGVector(dx: 0.96, dy: 0.04), CGVector(dx: 0.04, dy: 0.96), CGVector(dx: 0.96, dy: 0.96)] {
            board.coordinate(withNormalizedOffset: corner).tap()
        }
        Thread.sleep(forTimeInterval: 1)
        expect("9 份，¥189", "点空白不该花")
        wedge(3).tap()
        expect("8 份，¥168")
    }

    func testSlidingAcrossSpendsSeveralAtOnce() {
        launch()
        wedge(0).press(forDuration: 0.1, thenDragTo: wedge(2), withVelocity: .slow, thenHoldForDuration: 0.2)
        expect("6 份，¥126")
    }

    /// 往任何方向甩出去都算花掉，滑出橘子也一样。
    func testFlickingAPortionOutInAnyDirectionSpendsIt() {
        launch()
        func flick(_ index: Int, dx: CGFloat, dy: CGFloat) {
            let start = wedge(index)
            start.press(forDuration: 0.02, thenDragTo: start.withOffset(CGVector(dx: dx, dy: dy)), withVelocity: .fast, thenHoldForDuration: 0)
        }
        flick(0, dx: 0, dy: -200)
        expect("8 份，¥168", "往上")
        flick(4, dx: 0, dy: 220)
        expect("7 份，¥147", "往下")
        flick(2, dx: 80, dy: 0)
        expect("6 份，¥126", "往右")
        flick(6, dx: -80, dy: 0)
        expect("5 份，¥105", "往左")
    }

    /// 往中心推不算花，哪怕一下甩穿整个橘子。
    func testPushingAPortionTowardsTheMiddleKeepsIt() {
        launch()
        for (index, dx, dy) in [(0, -15.0, 45.0), (4, 0, -45), (2, -45, 5), (6, 45, -20), (0, -55, 420)] {
            let start = wedge(index)
            start.press(forDuration: 0.05, thenDragTo: start.withOffset(CGVector(dx: dx, dy: dy)), withVelocity: .fast, thenHoldForDuration: 0)
        }
        Thread.sleep(forTimeInterval: 1)
        expect("9 份，¥189")
        wedge(0).tap()
        expect("8 份，¥168", "之后还能正常花")
    }

    private var todayButton: XCUIElement { app.buttons["today"] }

    private var closeEarly: XCUIElement { app.buttons["close-early"] }

    /// 右上角的“提前存下”：今天剩下的马上存下，今天不能再花，接着轮到明天。
    /// 回退按钮能取回来，也只管刚做的这一件：取回来以后不接着退前面花的；存下以后又用了明天的，只退明天的（12-25 Feong）。
    func testSavingTheRestEarlyLocksTodayAndUndoTakesItBack() {
        launch()
        XCTAssertTrue(closeEarly.waitForExistence(timeout: 3), "看着今天、还有剩，中午也能提前存下")
        wedge(2).tap()
        expect("8 份，¥168")
        closeEarly.tap()
        expect("0 份，¥0", "剩下的都存下了")
        let gone = expectation(for: NSPredicate(format: "exists == false"), evaluatedWith: closeEarly)
        XCTAssertEqual(XCTWaiter().wait(for: [gone], timeout: 2), .completed, "存过了按钮收起来")
        snapshot("close-early")
        wedge(5).tap()
        expect("0 份，¥0", "今天已经存下了，点哪瓣都不花")
        XCTAssertEqual(undo.label, "取回今天提前存下的")
        undo.tap()
        expect("8 份，¥168", "存下的取回来了")
        XCTAssertTrue(closeEarly.waitForExistence(timeout: 2), "又能提前存下")
        XCTAssertTrue(undo.waitForNonExistence(timeout: 2), "取回来就收起来，不接着退存下之前花的")
        // 再存一次，去明天看一眼就取回来：取回的是今天的，镜头回到今天。
        closeEarly.tap()
        expect("0 份，¥0")
        app.buttons["next-day"].tap()
        expect("9 份，¥189", "到了明天")
        undo.tap()
        expect("8 份，¥168")
        XCTAssertEqual(board.label, "今天还剩")
        wedge(5).tap()
        expect("7 份，¥147", "今天又能花了")
        // 存下以后用了明天的。
        closeEarly.tap()
        expect("0 份，¥0")
        app.buttons["next-day"].tap()
        expect("9 份，¥189", "接着轮到明天")
        wedge(4).tap()
        expect("8 份，¥168")
        XCTAssertEqual(undo.label, "回退一份")
        undo.tap()
        expect("9 份，¥189", "退的是明天的那份")
        XCTAssertTrue(undo.waitForNonExistence(timeout: 2), "存下是更早的一件事，不接着取回来")
        // 本来就看着明天点的，停在明天，不自己回今天（12-25）：今天已经不能花了，接着要花的就是明天的。
        Thread.sleep(forTimeInterval: 2.5)
        XCTAssertEqual(board.label, "明天还剩", "还停在明天")
        todayButton.tap()
        expect("0 份，¥0", "今天剩下的还是存下了")
    }

    func testTomorrowOpensOnceTodayIsGone() {
        launch()
        XCTAssertFalse(todayButton.exists, "看着今天时没有回到今天的按钮")
        app.buttons["next-day"].tap()
        XCTAssertTrue(todayButton.waitForExistence(timeout: 2), "今天没花完也能去看明天")
        XCTAssertEqual(board.label, "明天还剩")
        // 明天还没轮到，点了也不花，底下写两三秒为什么。
        let wait = app.staticTexts["wait"]
        XCTAssertFalse(wait.exists)
        wedge(4).tap()
        XCTAssertTrue(wait.waitForExistence(timeout: 2))
        XCTAssertEqual(wait.label, "先花完前面的，才轮到这天")
        XCTAssertTrue(wait.waitForNonExistence(timeout: 5), "说一会儿就收起来")
        expect("9 份，¥189", "明天还没轮到，点了也不花")
        todayButton.tap()
        let gone = expectation(for: NSPredicate(format: "exists == false"), evaluatedWith: todayButton)
        XCTAssertEqual(XCTWaiter().wait(for: [gone], timeout: 2), .completed, "回到了今天，按钮收起来")
        expect("9 份，¥189", "今天一份都没少")
        for index in 0..<9 { wedge(index).tap() }
        expect("0 份，¥0")
        app.buttons["next-day"].tap()
        expect("9 份，¥189")
        wedge(4).tap()
        expect("8 份，¥168")
        // 用了明天的，镜头停在明天，不自己回今天。
        Thread.sleep(forTimeInterval: 2.5)
        expect("8 份，¥168", "还停在明天")
        todayButton.tap()
        expect("0 份，¥0")
        // 过了零点，明天变成今天，缺口还在。
        launch(now: "2026-12-17T09:00:00+08:00", seed: false)
        expect("8 份，¥168")
    }

    /// 屏幕上的一点。先算好再点，两下之间不用等测试去找东西。
    private func onScreen(_ point: CGPoint) -> XCUICoordinate {
        app.coordinate(withNormalizedOffset: .zero).withOffset(CGVector(dx: point.x, dy: point.y))
    }

    /// 刚点到明天，镜头还没停稳就点一份，照样算数。原来盖在露出的明天上的那颗按钮跟着镜头淡出，大半秒里点哪都被它接走（12-22）。
    func testTomorrowCanBeSpentTheMomentYouGetThere() {
        launch()
        for index in 0..<9 { wedge(index).tap() }
        expect("0 份，¥0")
        let edge = onScreen(CGPoint(x: app.frame.width - 12, y: board.frame.midY)), place = onScreen(wedge(4).screenPoint)
        edge.tap()
        place.tap()
        expect("8 份，¥168")
        XCTAssertTrue(todayButton.exists, "花的是明天的")
    }

    /// 在露出的明天上连着点，只是过去看：第二下起按下时，明天的板子正从手指底下过去，不花它的（12-22）。
    func testTappingTheNextDayAgainAndAgainDoesNotSpendIt() {
        launch()
        for index in 0..<9 { wedge(index).tap() }
        expect("0 份，¥0")
        app.buttons["next-day"].tap(withNumberOfTaps: 4, numberOfTouches: 1)
        XCTAssertTrue(todayButton.waitForExistence(timeout: 2), "过去了")
        Thread.sleep(forTimeInterval: 1)
        expect("9 份，¥189", "一份都没花")
    }

    private var openDayButton: XCUIElement { app.buttons["open-day"] }

    /// 今天和明天都提前用光了：打开时镜头直接停在后天（最近还能花的那天）。
    /// 左上角回今天，右上角回能花的那天，翻过头了也能回来。从后台回来也算打开。
    func testOpeningLandsOnTheDayThatCanStillBeSpent() {
        launch()
        XCTAssertFalse(openDayButton.exists, "今天还能花，没有去能花的那天的按钮")
        // 今天还能花，翻到后天看一眼就走开了：再打开停在今天，不停在盖着的后天（12-25）。
        app.buttons["next-day"].tap()
        XCTAssertTrue(todayButton.waitForExistence(timeout: 2))
        app.buttons["next-day"].tap()
        let after = expectation(for: NSPredicate(format: "label == %@", "12月18日还剩"), evaluatedWith: board)
        XCTAssertEqual(XCTWaiter().wait(for: [after], timeout: 4), .completed, board.label)
        XCUIDevice.shared.press(.home)
        app.activate()
        XCTAssertTrue(todayButton.waitForNonExistence(timeout: 4), "停在今天")
        XCTAssertEqual(board.label, "今天还剩")
        for index in 0..<9 { wedge(index).tap() }
        expect("0 份，¥0")
        app.buttons["next-day"].tap()
        expect("9 份，¥189", "到了明天")
        for index in 0..<9 { wedge(index).tap() }
        expect("0 份，¥0", "明天也用光了")
        app.buttons["next-day"].tap()
        expect("9 份，¥189", "到了后天")
        Thread.sleep(forTimeInterval: 0.6)
        wedge(0).tap()
        wedge(1).tap()
        expect("7 份，¥147")
        Thread.sleep(forTimeInterval: 2.5)
        expect("7 份，¥147", "花完停在后天，不自己回今天")
        todayButton.tap()
        expect("0 份，¥0", "回到今天")
        XCTAssertTrue(openDayButton.waitForExistence(timeout: 2), "今天不能花了，右上角能去能花的那天")
        // 过一会儿再打开（这一次花了多少已经收起来了）。
        launch(now: "2026-12-16T18:00:00+08:00", seed: false)
        expect("7 份，¥147", "打开就停在后天")
        XCTAssertFalse(openDayButton.exists, "已经在能花的那天")
        todayButton.tap()
        expect("0 份，¥0", "回到今天")
        openDayButton.tap()
        expect("7 份，¥147", "一下回到后天")
        app.buttons["next-day"].tap()
        expect("9 份，¥189", "翻过了头")
        XCTAssertTrue(openDayButton.waitForExistence(timeout: 2), "翻过头了也能回去")
        openDayButton.tap()
        expect("7 份，¥147", "往回到了后天")
        // 回到今天以后退到后台，再回来也停在后天。
        todayButton.tap()
        expect("0 份，¥0")
        XCUIDevice.shared.press(.home)
        app.activate()
        expect("7 份，¥147", "从后台回来也算打开")
    }

    /// 左右拖，只要没按在还能花的一份上就翻页：跟点两边露出的几天一样。往后哪天都能看，往回最多到今天。
    func testDraggingSidewaysOutsideTheBoardChangesTheDay() {
        launch()
        func drag(from: CGFloat, to: CGFloat) {
            let start = app.coordinate(withNormalizedOffset: CGVector(dx: from, dy: 0.12))
            start.press(forDuration: 0.05, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: to, dy: 0.12)))
        }
        // 今天没花完也能往后翻着看，没轮到的日子盖着、不能花；左上角的“今天”一下回来。
        drag(from: 0.85, to: 0.15)
        XCTAssertTrue(todayButton.waitForExistence(timeout: 2), "到了明天")
        board.coordinate(withNormalizedOffset: CGVector(dx: 0.62, dy: 0.5))
            .press(forDuration: 0.05, thenDragTo: board.coordinate(withNormalizedOffset: CGVector(dx: 0.05, dy: 0.5)))
        expect("9 份，¥189", "明天还不能花，整块板子都能拿来翻页，到了后天")
        drag(from: 0.85, to: 0.15)
        todayButton.tap()
        expect("9 份，¥189", "从大后天一下回到今天，今天一份都没少")
        for index in 0..<9 { wedge(index).tap() }
        expect("0 份，¥0")
        drag(from: 0.85, to: 0.15)
        expect("9 份，¥189", "到了明天")
        // 明天能花了，从板子角上的空白往右拖：没按在哪一瓣上，是翻页，一份都不花。
        let corner = board.coordinate(withNormalizedOffset: CGVector(dx: 0.04, dy: 0.04))
        corner.press(forDuration: 0.05, thenDragTo: board.coordinate(withNormalizedOffset: CGVector(dx: 0.9, dy: 0.04)))
        expect("0 份，¥0", "从板子空白处拖回了今天")
        drag(from: 0.85, to: 0.15)
        expect("9 份，¥189", "明天一份都没少")
        drag(from: 0.15, to: 0.85)
        expect("0 份，¥0", "回到今天")
        drag(from: 0.15, to: 0.85)
        expect("0 份，¥0", "过去的日子不显示")
        // 今天花完了，在板子上左右拖也换日子，不会放回一份。
        let onBoard = board.coordinate(withNormalizedOffset: CGVector(dx: 0.8, dy: 0.5))
        onBoard.press(forDuration: 0.05, thenDragTo: board.coordinate(withNormalizedOffset: CGVector(dx: 0.1, dy: 0.5)))
        expect("9 份，¥189", "从花完的板子上拖到了明天")
        drag(from: 0.15, to: 0.85)
        expect("0 份，¥0", "回到今天，什么都没放回")
    }
}
