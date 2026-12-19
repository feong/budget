import AppIntents
import BiteCore

/// 花一份：今天的；今天花完了或者提前存下了，就接着用明天的，和 App 里一样（`Ledger.spend`）。
/// 小组件上点板子用它。
struct SpendOne: AppIntent {
    static let title: LocalizedStringResource = "intent.spend"
    /// 还不给 Siri 和快捷指令用，等那一步再放出来。
    static let isDiscoverable = false

    func perform() async throws -> some IntentResult {
        try LedgerStore.change { ledger, today, now in ledger.spend(1, today: today, at: now) }
        return .result()
    }
}
