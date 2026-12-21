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
