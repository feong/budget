import XCTest

/// 设置里换主屏上的图标：每种皮肤一款，点哪款就换成哪款，页面不关。用着哪款由系统记着，重开 App 还在。
/// 每换一次系统自己弹一条提示，点掉才算换完。
@MainActor
final class IconTests: XCTestCase {
    private let app = XCUIApplication()
    private let springboard = XCUIApplication(bundleIdentifier: "com.apple.springboard")

    override func setUp() async throws {
        continueAfterFailure = false
    }

    private func icon(_ id: String) -> XCUIElement { app.buttons["icon-\(id)"] }

    private func openSettings() {
        app.launchArguments = ["-ledger", "uitest-icon", "-seed", "1", "-now", "2026-12-16T12:00:00+08:00",
                               "-AppleLanguages", "(zh-Hans)", "-AppleLocale", "zh_CN"]
        app.launch()
        XCTAssertTrue(app.buttons["store"].waitForExistence(timeout: 10))
        app.buttons["store"].tap()
        XCTAssertTrue(app.buttons["settings"].comesUp())
        app.buttons["settings"].tap()
        XCTAssertTrue(app.buttons["settings-icon"].comesUp())
    }

    /// 点一款，把系统的提示点掉。
    private func pick(_ id: String, file: StaticString = #filePath, line: UInt = #line) {
        icon(id).tap()
        let done = springboard.alerts.buttons.firstMatch
        XCTAssertTrue(done.waitForExistence(timeout: 10), "系统没提示图标换了", file: file, line: line)
        done.tap()
        XCTAssertTrue(springboard.alerts.firstMatch.waitForNonExistence(timeout: 5), file: file, line: line)
        XCTAssertTrue(icon(id).isSelected, file: file, line: line)
        XCTAssertFalse(app.alerts.firstMatch.exists, "没换成", file: file, line: line)
    }

    func testTheIconCanBeChangedAndIsRemembered() {
        openSettings()
        let row = app.buttons["settings-icon"]
        row.tap()
        XCTAssertTrue(app.buttons["icon-close"].comesUp())
        // 上一次断在半路的话，先换回橘子。
        if !icon("orange").isSelected { pick("orange") }
        // 十六款一屏全看得到，不用滚。
        for id in ["orange", "koi", "flower", "balloon", "chocolate", "capybara", "strawberry", "sheep",
                   "blueberry", "crab", "cash", "penguin", "pomegranate", "jellyfish", "piggy", "hedgehog"] {
            XCTAssertTrue(icon(id).isHittable, id)
        }

        // 点正用着的那款什么都不发生。
        icon("orange").tap()
        XCTAssertFalse(springboard.alerts.firstMatch.waitForExistence(timeout: 1))
        // 换了以后页面不关，圈跟着走，可以接着换。
        pick("koi")
        XCTAssertFalse(icon("orange").isSelected)
        pick("hedgehog")
        XCTAssertFalse(icon("koi").isSelected)
        app.buttons["icon-close"].tap()
        XCTAssertTrue(row.comesUp())
        XCTAssertTrue(row.label.contains("刺猬"), row.label)
        // 只换图标，App 里的样子不变。
        XCTAssertTrue(app.buttons["settings-skin"].label.contains("橘子"), app.buttons["settings-skin"].label)

        // 重开以后还是它。按在一款上往右拖是返回，不会换成那款。从最左边那列拖：靠右的拖不了多远，不算返回。
        openSettings()
        XCTAssertTrue(row.label.contains("刺猬"), row.label)
        row.tap()
        XCTAssertTrue(app.buttons["icon-close"].comesUp())
        XCTAssertTrue(icon("hedgehog").isSelected)
        icon("chocolate").coordinate(withNormalizedOffset: CGVector(dx: 0.2, dy: 0.4))
            .press(forDuration: 0.05, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.95, dy: 0.5)))
        XCTAssertTrue(row.comesUp())
        XCTAssertTrue(row.label.contains("刺猬"), row.label)

        row.tap()
        XCTAssertTrue(app.buttons["icon-close"].comesUp())
        pick("orange")
    }
}
