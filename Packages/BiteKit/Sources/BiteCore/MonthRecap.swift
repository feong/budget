import Foundation

/// 新的一个月第一次打开时那张卡片：上个月一共存下多少、有几天是提前用过的（12-21 Feong）。
public struct MonthRecap: Hashable, Sendable {
    /// 上个月的 1 号。
    public var month: Day
    /// 上个月存进罐子的钱（零头攒到月底并进最后一份），和换月时那一行「12月一共存下」是同一个数。
    public var saved: Decimal
    /// 上个月有几天还没到就被提前用过：那天的份里，至少有一份是在前面的日子点掉的。
    public var daysAhead: Int
}

extension Ledger {
    /// `today` 所在那个月的 1 号。
    static func monthStart(of day: Day) -> Day {
        let parts = day.parts
        return Day(parts.year, parts.month, 1)
    }

    /// 上个月的回顾。这个月已经看过（点掉了），或者上个月还没开始记账，是 nil。
    /// 哪一份是不是提前用的，按点下去的时刻在 `timeZone` 里是哪天算，和存放处的曲线一样。
    public func recap(today: Day, in timeZone: TimeZone = .current) -> MonthRecap? {
        let start = Self.monthStart(of: today)
        guard recapSeen.map({ $0 < start }) ?? true, let first = plans.first?.from, first < start else { return nil }
        let month = Self.monthStart(of: start - 1)
        let ahead = (max(first, month).number..<start.number).count { number in
            let day = Day(number: number)
            return spentIndexes(on: day).contains { index in
                spent[day]?[index].map { Day($0, in: timeZone) < day } ?? false
            }
        }
        return MonthRecap(month: month, saved: saved(since: month, before: start).amount, daysAhead: ahead)
    }

    /// 点掉了这个月的回顾卡片，这个月不再出现。只影响画面，不影响账。
    public mutating func dismissRecap(today: Day) {
        recapSeen = Self.monthStart(of: today)
    }
}
