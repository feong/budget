import XCTest

/// 换皮肤：长按今天的画面打开，左右滑，停在中间的那张就换上（点旁边那张也行），页面不关，左上角返回或往右拖返回。
/// 卡片底下两排小圆按钮是全部的样子，点哪个卡片就挪到哪张。换过以后能撤销回进来时的样子。
/// 只换样子，份数和金额不变；长按本身什么都不花。
@MainActor
final class SkinTests: XCTestCase {
    private let app = XCUIApplication()

    override func setUp() async throws {
        continueAfterFailure = false
    }

    private func launch(seed: Bool) {
        app.launchArguments = ["-ledger", "uitest-skin", "-seed", seed ? "1" : "0", "-now", "2026-12-16T12:00:00+08:00",
                               "-AppleLanguages", "(zh-Hans)", "-AppleLocale", "zh_CN"]
        app.launch()
        XCTAssertTrue(board.waitForExistence(timeout: 10))
    }

    private var board: XCUIElement { app.descendants(matching: .any)["board"] }

    func testHoldingTodayOpensThePickerWithoutSpending() {
        launch(seed: true)
        XCTAssertEqual(board.value as? String, "9 份，¥189")
        // 按在一瓣上不动：抬起来的那瓣落回去，不花。
        board.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.25)).press(forDuration: 1)
        XCTAssertTrue(app.buttons["skin-orange"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["skin-orange"].isSelected)
        // 没换过，撤销不出现。
        XCTAssertFalse(app.buttons["picker-undo"].exists)
        app.buttons["picker-back"].tap()
        XCTAssertTrue(board.comesUp())
        XCTAssertEqual(board.value as? String, "9 份，¥189")
    }

    func testChoosingACardKeepsPortionsAndIsRemembered() {
        launch(seed: true)
        board.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).press(forDuration: 1)
        let cash = app.buttons["skin-cash"]
        XCTAssertTrue(app.buttons["picker-back"].waitForExistence(timeout: 5))
        app.bring(cash)
        cash.tap()
        // 点了马上换上，页面还在，可以接着比。
        XCTAssertTrue(cash.isSelected)
        XCTAssertTrue(app.buttons["picker-back"].isHittable)
        XCTAssertTrue(app.buttons["picker-undo"].comesUp())
        app.buttons["picker-back"].tap()
        XCTAssertTrue(board.comesUp())
        XCTAssertEqual(board.value as? String, "9 份，¥189")
        let shot = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        shot.name = "skin-cash"
        shot.lifetime = .keepAlways
        add(shot)

        launch(seed: false)
        XCTAssertEqual(board.value as? String, "9 份，¥189")
        board.press(forDuration: 1)
        XCTAssertTrue(app.buttons["skin-cash"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["skin-cash"].isSelected)
    }

    func testUndoGoesBackToTheLookYouCameInWith() {
        launch(seed: true)
        board.press(forDuration: 1)
        let orange = app.buttons["skin-orange"], cash = app.buttons["skin-cash"], sheep = app.buttons["skin-sheep"]
        XCTAssertTrue(orange.waitForExistence(timeout: 5))
        // 照卡片的先后换，一路往右：滑远了的卡片不在画面里，`bring` 找不回左边的。
        app.bring(sheep)
        sheep.tap()
        app.bring(cash)
        cash.tap()
        XCTAssertTrue(cash.isSelected)
        app.buttons["picker-undo"].tap()
        // 回到进来时的橘子，不是上一次点的小羊，橘子也挪回中间。回去了撤销就收起来，页面还开着。
        let back = XCTNSPredicateExpectation(predicate: NSPredicate(format: "selected == true"), object: orange)
        XCTAssertEqual(XCTWaiter().wait(for: [back], timeout: 3), .completed)
        XCTAssertTrue(app.buttons["picker-undo"].waitForNonExistence(timeout: 3))
        XCTAssertTrue(app.buttons["picker-back"].isHittable)
    }

    func testTheCardThatStopsInTheMiddleIsChosen() {
        launch(seed: true)
        board.press(forDuration: 1)
        let orange = app.buttons["skin-orange"], koi = app.buttons["skin-koi"]
        XCTAssertTrue(orange.waitForExistence(timeout: 5))
        XCTAssertFalse(app.buttons["picker-undo"].exists)
        // 往左滑一张，不点：停在中间的锦鲤就换上了。
        app.swipeLeft(velocity: .slow)
        let chosen = XCTNSPredicateExpectation(predicate: NSPredicate(format: "selected == true"), object: koi)
        XCTAssertEqual(XCTWaiter().wait(for: [chosen], timeout: 5), .completed)
        XCTAssertFalse(orange.isSelected)
        XCTAssertTrue(app.buttons["picker-undo"].comesUp())
        app.buttons["picker-back"].tap()
        XCTAssertTrue(board.comesUp())
        XCTAssertEqual(board.value as? String, "9 份，¥189")
    }

    /// 卡片底下的小圆按钮（12-25）：点一个，离得再远卡片也挪到那张、换上；滑卡片，圈跟着走。
    func testTheChipsReachEveryLookInOneTap() {
        launch(seed: true)
        board.press(forDuration: 1)
        let orange = app.buttons["chip-orange"], penguin = app.buttons["chip-penguin"], daily = app.buttons["chip-daily"]
        XCTAssertTrue(orange.waitForExistence(timeout: 5))
        XCTAssertTrue(orange.isSelected)
        penguin.tap()
        XCTAssertTrue(app.buttons["skin-penguin"].comesUp())
        XCTAssertTrue(app.buttons["skin-penguin"].isSelected)
        XCTAssertEqual(app.buttons["skin-penguin"].frame.midX, app.frame.midX, accuracy: 40, "卡片在正中间")
        XCTAssertTrue(penguin.isSelected)
        XCTAssertFalse(orange.isSelected)
        // 企鹅后面一张是石榴。
        app.swipeLeft(velocity: .slow)
        let ringed = XCTNSPredicateExpectation(predicate: NSPredicate(format: "selected == true"), object: app.buttons["chip-pomegranate"])
        XCTAssertEqual(XCTWaiter().wait(for: [ringed], timeout: 5), .completed, "圈跟着卡片走")
        daily.tap()
        XCTAssertTrue(app.buttons["skin-daily"].comesUp())
        app.buttons["picker-undo"].tap()
        XCTAssertTrue(app.buttons["skin-orange"].comesUp())
        XCTAssertTrue(orange.isSelected)
    }

    /// 正看着明天，按住也能换样子，回来还是明天（12-25：原来只有今天能按，一打开还先换回今天）。
    func testThePickerOpensFromAnyDayAndComesBackToIt() {
        launch(seed: true)
        app.buttons["next-day"].tap()
        XCTAssertTrue(app.buttons["today"].waitForExistence(timeout: 3))
        board.press(forDuration: 1)
        XCTAssertTrue(app.buttons["picker-back"].comesUp())
        app.buttons["chip-koi"].tap()
        XCTAssertTrue(app.buttons["skin-koi"].comesUp())
        app.buttons["picker-back"].tap()
        XCTAssertTrue(app.buttons["today"].comesUp(), "还在明天")
        XCTAssertEqual(board.label, "明天还剩")
        XCTAssertEqual(board.value as? String, "9 份，¥189", "按住什么都不花")
    }

    func testSwipingRightGoesBack() {
        launch(seed: true)
        board.press(forDuration: 1)
        XCTAssertTrue(app.buttons["picker-back"].waitForExistence(timeout: 5))
        // 卡片那一排里左右滑是挑卡片，从标题那里往右拖才是返回。
        let start = app.staticTexts["换个样子"].coordinate(withNormalizedOffset: CGVector(dx: 0, dy: 0.5))
        start.press(forDuration: 0.05, thenDragTo: start.withOffset(CGVector(dx: 260, dy: 0)))
        XCTAssertTrue(board.comesUp())
        XCTAssertEqual(board.value as? String, "9 份，¥189")
    }
}

extension XCUIApplication {
    /// 卡片排成一行，快滑到跟前才会有。一张一张滑，直到这张的中心进了屏幕。
    func bring(_ card: XCUIElement) {
        for _ in 0..<14 {
            let middle = card.exists ? card.frame.midX : .infinity
            if middle > frame.maxX { swipeLeft(velocity: .slow) } else if middle < 0 { swipeRight(velocity: .slow) } else { return }
        }
    }
}
