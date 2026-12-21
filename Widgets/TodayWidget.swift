import BiteCore
import SwiftUI
import WidgetKit

/// 桌面上的今天：小号点一下花一份、角上放回；中号再加上明天。
struct TodayWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "today", provider: Days()) { entry in
            TodayView(entry: entry)
        }
        .configurationDisplayName("widget.today.name")
        .description("widget.today.description")
        .supportedFamilies([.systemSmall, .systemMedium])
        // 板子的照片四周本来就留着白，用小组件自己的边距会显得太小。边距在 `TodayView` 里自己留。
        .contentMarginsDisabled()
    }
}

/// 某一刻的账本。账本打不开时（比如来自更新的版本）是 nil。
struct DayEntry: TimelineEntry {
    let date: Date
    let ledger: Ledger?
}

/// 时间线：现在一条；这一次花钱的一分钟过了再一条（「这一次花了」收起来）；回退按钮的十秒过了再一条；后面三个零点各一条，
/// 不打开 App 也会换日。排到头了再来要新的。账本改了（App 里，或者小组件上的按钮）会马上重排。
struct Days: TimelineProvider {
    /// 还没设置时给人看的示例：今天的小组件看一天，月视图看一整个月。
    var sample: @Sendable (Date) -> Ledger = { Glance.sample(at: $0) }

    func placeholder(in context: Context) -> DayEntry {
        DayEntry(date: .now, ledger: sample(.now))
    }

    func getSnapshot(in context: Context, completion: @escaping (DayEntry) -> Void) {
        let now = Date.now, ledger = try? Self.read()
        // 添加小组件那一页上，还没设置的人看示例。
        if context.isPreview, ledger?.plans.isEmpty != false {
            return completion(DayEntry(date: now, ledger: sample(now)))
        }
        completion(DayEntry(date: now, ledger: ledger))
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<DayEntry>) -> Void) {
        let now = Date.now
        guard let ledger = try? Self.read() else {
            // 账本暂时打不开（开机后还没解锁过，或者来自更新的版本），过一会儿再试。
            return completion(Timeline(entries: [DayEntry(date: now, ledger: nil)], policy: .after(now.addingTimeInterval(15 * 60))))
        }
        let today = Day(now)
        var dates = [now] + (1...3).map { (today + $0).start() }
        let glance = Glance(ledger, at: now)
        if let ends = glance.purchaseEnds { dates.append(ends) }
        // 回退按钮过了十秒收起来。
        if let ends = glance.undoEnds { dates.append(ends) }
        completion(Timeline(entries: dates.sorted().map { DayEntry(date: $0, ledger: ledger) }, policy: .atEnd))
    }

    private static func read() throws -> Ledger {
        guard let store = LedgerStore.shared else { throw IntentTrouble.noLedger }
        return try store.read()
    }
}
