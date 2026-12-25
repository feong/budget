import AppIntents
import BiteCore
import WidgetKit

/// 放回一份：和 App 里数字旁边的回退按钮一样，退最近的一步——放回最近花掉的那份，
/// 或者把今天提前存下的取回来（`Ledger.undo`）。小组件角上的按钮用它。
/// 刚花的几份退完了，小组件还没来得及重画时又点了一下：什么都不做，不会退到更早的那一次去（12-25）。
struct PutBack: AppIntent {
    static let title: LocalizedStringResource = "intent.putBack"
    /// 还不给 Siri 和快捷指令用，等那一步再放出来。
    static let isDiscoverable = false

    func perform() async throws -> some IntentResult {
        try LedgerStore.change { ledger, today, now in ledger.undo(today: today, at: now) }
        // 今天的小组件和月视图都摆在桌面上时，点了一个，另一个也要跟着换。
        WidgetCenter.shared.reloadAllTimelines()
        return .result()
    }
}
