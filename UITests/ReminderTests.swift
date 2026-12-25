import XCTest

/// 晚上提醒那条通知：点它本身回到今天，点上面的「存下」在后台存下，App 都好好的。
/// `-remind` 让它过几秒就来，和到点推的一模一样。12-25 之前这两样都会闪退，因为从来没有测试点过它。
/// 「存下」只认 App Group 里那本真的账，所以这里从示例数据开始，会清掉这台模拟器上原来记的账。
/// 系统界面的字按简体中文找；头一次跑会问能不能发通知，点「允许」。
@MainActor
final class ReminderTests: XCTestCase {
    private let app = XCUIApplication()
    private let springboard = XCUIApplication(bundleIdentifier: "com.apple.springboard")

    override func setUp() async throws {
        continueAfterFailure = false
        guard Locale.preferredLanguages.first?.hasPrefix("zh-Hans") == true else {
            throw XCTSkip("系统界面的字按简体中文找，这台模拟器的语言是 \(Locale.preferredLanguages.first ?? "?")")
        }
    }

    private var board: XCUIElement { app.descendants(matching: .any)["board"] }
    /// 新一天收昨天剩下的那一段正播着（或者等着播）。
    private var settlement: XCUIElement { app.descendants(matching: .any)["settlement"] }

    private func launch(_ more: [String] = [], until shown: XCUIElement? = nil) {
        app.launchArguments = ["-ledger", "shared", "-seed", "1", "-remind", "14", "-AppleLanguages", "(zh-Hans)", "-AppleLocale", "zh_CN"] + more
        app.launch()
        let allow = springboard.buttons["允许"]
        if allow.waitForExistence(timeout: 3) { allow.tap() }
        XCTAssertTrue((shown ?? board).waitForExistence(timeout: 10))
    }

    /// 等通知从顶上出来。它只待五秒，等到了马上就要碰它，所以自己一遍遍看，不用一秒才看一次的 `waitForExistence`。
    private func reminder() -> XCUICoordinate {
        let banner = springboard.descendants(matching: .any)["NotificationShortLookView"].firstMatch, started = Date()
        while !banner.exists, Date().timeIntervalSince(started) < 30 {}
        XCTAssertTrue(banner.exists, "通知没来，是不是这台模拟器不让留一口发通知")
        return banner.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
    }

    /// 上次停在设置里：点通知，退回今天。
    func testTappingTheReminderOpensToday() {
        launch()
        XCTAssertEqual(board.value as? String, "9 份，¥189")
        app.buttons["store"].tap()
        XCTAssertTrue(app.buttons["settings"].comesUp())
        app.buttons["settings"].tap()
        XCTAssertTrue(app.buttons["settings-count"].comesUp())
        XCUIDevice.shared.press(.home)
        reminder().tap()
        XCTAssertTrue(app.wait(for: .runningForeground, timeout: 5), "没有闪退")
        XCTAssertTrue(board.comesUp(), "从设置退回了今天")
        XCTAssertEqual(board.label, "今天还剩")
        XCTAssertEqual(board.value as? String, "9 份，¥189", "只是打开，没存")
    }

    /// 按住通知，点「存下」：不打开 App，今天剩下的存下了。再打开停在能花的明天。
    func testSavingFromTheReminder() {
        launch()
        XCUIDevice.shared.press(.home)
        saveFromTheReminder()
        openedOnTomorrow()
    }

    /// 晚上九点 App 多半没开着：系统在后台把它叫起来存，存完也好好的，再打开照样停在明天。用锦鲤：在后台不许画水。
    func testSavingFromTheReminderWhenTheAppIsNotRunning() {
        launch(["-skin", "koi"])
        app.terminate()
        saveFromTheReminder()
        openedOnTomorrow()
    }

    /// 那天还没打开过 App 就在提醒上点了「存下」：在后台没人看着，昨天剩下的存进去那一段等真的打开再播。
    func testTheNewDayWaitsUntilTheAppIsReallyOpened() {
        launch(["-unsettled", "1", "-hold", "60"], until: settlement)
        app.terminate()
        saveFromTheReminder()
        // 在后台的那几秒里要是播了，早就播完了。
        Thread.sleep(forTimeInterval: 4)
        app.activate()
        XCTAssertTrue(settlement.waitForExistence(timeout: 5), "昨天剩下的现在才存进去")
        let tomorrow = expectation(for: NSPredicate(format: "label == '明天还剩'"), evaluatedWith: board)
        XCTAssertEqual(XCTWaiter().wait(for: [tomorrow], timeout: 12), .completed, "播完停在能花的明天")
    }

    /// 昨天推出来、没理它的那条，今天打开 App 就从通知中心里收掉。
    func testYesterdaysReminderIsClearedAway() {
        func open(_ now: String, _ more: [String] = []) {
            app.launchArguments = ["-ledger", "reminder", "-seed", "1", "-now", now, "-AppleLanguages", "(zh-Hans)", "-AppleLocale", "zh_CN"] + more
            app.launch()
            let allow = springboard.buttons["允许"]
            if !more.isEmpty, allow.waitForExistence(timeout: 3) { allow.tap() }
            XCTAssertTrue(board.waitForExistence(timeout: 10))
        }
        /// 从顶上拉下通知中心，看那条在不在，再收回去。先回桌面：头一回问过能不能发通知，马上从 App 里往下拉，拉不开。
        func listed() -> Bool {
            XCUIDevice.shared.press(.home)
            Thread.sleep(forTimeInterval: 1)
            springboard.coordinate(withNormalizedOffset: CGVector(dx: 0.3, dy: 0))
                .press(forDuration: 0.05, thenDragTo: springboard.coordinate(withNormalizedOffset: CGVector(dx: 0.3, dy: 0.8)))
            Thread.sleep(forTimeInterval: 1.5)
            let found = springboard.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS '今天还剩 ¥189，存下来吗'")).firstMatch.exists
            XCUIDevice.shared.press(.home)
            return found
        }
        open("2026-12-16T21:00:00+08:00", ["-remind", "2"])
        _ = reminder()
        Thread.sleep(forTimeInterval: 7)
        XCTAssertTrue(listed(), "没理它，留在通知中心里")
        open("2026-12-17T09:00:00+08:00")
        Thread.sleep(forTimeInterval: 1)
        XCTAssertFalse(listed(), "到了第二天就收掉")
    }

    private func saveFromTheReminder() {
        reminder().press(forDuration: 1.2)
        let save = springboard.buttons["存下"].firstMatch
        XCTAssertTrue(save.waitForExistence(timeout: 5))
        save.tap()
        Thread.sleep(forTimeInterval: 2)
        XCTAssertNotEqual(app.state, .notRunning, "没有闪退")
        XCTAssertNotEqual(app.state, .runningForeground, "没有打开 App")
    }

    private func openedOnTomorrow() {
        app.activate()
        XCTAssertTrue(board.waitForExistence(timeout: 10))
        XCTAssertEqual(board.label, "明天还剩")
        app.buttons["today"].tap()
        let saved = expectation(for: NSPredicate(format: "value == %@", "0 份，¥0"), evaluatedWith: board)
        XCTAssertEqual(XCTWaiter().wait(for: [saved], timeout: 4), .completed, "今天剩下的存下了")
    }
}
