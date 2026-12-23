import Foundation

/// 消费历史里的一次花钱。
public struct Spending: Hashable, Sendable, Identifiable {
    public var purchase: Purchase
    public var amount: Decimal
    /// 同一刻只有一份，所以第一份点下去的时刻就认得出是哪一次；退掉几份、换了标签也还是它。
    public var id: Date { purchase.start }
}

/// 消费历史里的一天：一共花了多少，分几次花的。
public struct SpendingDay: Hashable, Sendable, Identifiable {
    public var day: Day
    public var amount: Decimal
    /// 晚的在前。
    public var list: [Spending]
    public var id: Day { day }
}

extension Ledger {
    /// 消费历史：花过钱的每一天，近的在前（12-23 Feong 要的单独一页）。
    /// 哪天花的按点下去的时刻在 `timeZone` 里是哪天算，和曲线一样；提前用了以后几天的也整笔在点下去的那天。跨过零点的算两天的两次。
    public func history(in timeZone: TimeZone = .current) -> [SpendingDay] {
        var days: [SpendingDay] = [], prices = Prices(self)
        let taps = taps { _, _ in true }.sorted(by: Self.earlier)
        var from = 0
        while from < taps.count {
            // 时刻换成哪天要问系统的日历，很慢，一天只问一次。
            let day = Day(taps[from].at, in: timeZone), midnight = (day + 1).start(in: timeZone)
            let to = taps[(from + 1)...].firstIndex { $0.at >= midnight } ?? taps.count
            let list = group(Array(taps[from..<to])).map { purchase in
                Spending(purchase: purchase, amount: purchase.slots.reduce(0) { $0 + prices.amount(of: $1) })
            }
            days.append(SpendingDay(day: day, amount: list.reduce(0) { $0 + $1.amount }, list: list.reversed()))
            from = to
        }
        return days.reversed()
    }
}

/// 一份多少钱，一段一段记着：同一种分法、同一个月里都一样。金额的除法很慢，一份份都算的话，一年的账要算几十毫秒（见 `Ledger.saved`）。
struct Prices {
    private struct Span {
        var start, end: Day
        var each: Decimal
        /// 这一段最后一天带着的零头，见 `Ledger.change(on:)`。
        var change: Decimal
    }

    private let ledger: Ledger
    private var spans: [Span] = []

    init(_ ledger: Ledger) {
        self.ledger = ledger
    }

    /// 那天一份多少钱，不含零头。
    mutating func each(on day: Day) -> Decimal { span(on: day)?.each ?? 0 }

    /// 和 `Ledger.amount(of:)` 一样。
    mutating func amount(of slot: Slot) -> Decimal {
        guard let span = span(on: slot.day) else { return 0 }
        return span.each + (slot.day + 1 == span.end && span.change != 0 && ledger.finishesDay(slot) ? span.change : 0)
    }

    private mutating func span(on day: Day) -> Span? {
        if let known = spans.last(where: { $0.start <= day && day < $0.end }) { return known }
        guard let (plan, start, end) = ledger.stretch(containing: day) else { return nil }
        let span = Span(start: start, end: end, each: plan.portion(on: day), change: ledger.change(on: end - 1))
        spans.append(span)
        return span
    }
}
