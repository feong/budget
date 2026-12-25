import BiteCore
import Foundation

extension LedgerStore {
    /// App 和小组件共用的账本：App Group 里的 ledger.json。App Group 的名字写在各自的 Info.plist 里（`AppGroup`）。
    static var shared: LedgerStore? {
        guard let group = Bundle.main.object(forInfoDictionaryKey: "AppGroup") as? String else { return nil }
        return try? LedgerStore(appGroup: group)
    }
}

/// 小组件上的按钮改账本时出的错。按钮只是没反应，小组件照样重画。
enum IntentTrouble: Error {
    /// 找不到 App Group，比如签名时没带上权限。
    case noLedger
}

extension LedgerStore {
    /// 小组件上的按钮改账本。和 App 一样经过 `update`：读出、改、写回，中间插不进别的改动。
    static func change(_ body: (inout Ledger, _ today: Day, _ now: Date) -> Void) throws {
        guard let store = shared else { throw IntentTrouble.noLedger }
        let now = Date.now
        let fresh = try store.update { body(&$0, Day(now), now) }.ledger
        // 晚上提醒的「今天还剩 ¥30」跟着账变（见 `Evening`）。
        Evening.plan(fresh, now: now)
    }
}

/// 从桌面小组件点进 App 时去哪一页：今天（最近还能花的那天），还是存放处。`CanvasView.enter` 收。
/// 小组件的链接系统只会交给自己的 App，不用在 Info.plist 里登记。
enum Doorway: String {
    case today, store

    var url: URL { URL(string: "leaveabite://\(rawValue)")! }

    init?(_ url: URL) {
        guard url.scheme == "leaveabite", let page = url.host() else { return nil }
        self.init(rawValue: page)
    }
}
