import Foundation

/// 存放处曲线图上的一天：能花多少、那天花了多少、存下多少。
public struct DayMoney: Hashable, Sendable {
    public var day: Day
    /// 那天能花的钱（日额）。
    public var allowance: Decimal
    /// 那天点下去花掉了多少钱。一次连着用掉以后几天的份，也整笔算在点下去的这天（12-18 Feong），所以可能比日额多。
    /// 还没到的日子是 nil，曲线只画到今天。
    public var spent: Decimal?
    /// 那天存下多少，含零头。还没过完的今天（没提前存下）和以后的日子是 nil。
    /// 那天的份被前面的日子提前用掉了，就存得少，哪怕那天自己一分没花。
    public var saved: Decimal?
    /// 还没过完的今天还剩多少能花，不含零头。过完了、存下了或者还没到是 nil。
    public var left: Decimal?
    /// 以后的日子已经被提前用掉多少。今天和以前、或者那天还没被提前动过是 nil。
    public var ahead: Decimal?
}

extension Ledger {
    /// `day` 所在那个月每一天的钱，从 1 号到月底。第一个分法开始以前的日子没有账，不在里面。
    /// 哪天花的按点下去的时刻在 `timeZone` 里是哪天算。
    public func month(of day: Day, today: Day, in timeZone: TimeZone = .current) -> [DayMoney] {
        let parts = day.parts, first = Day(parts.year, parts.month, 1)
        let next = Day(parts.year, parts.month, Day.daysInMonth(year: parts.year, month: parts.month)) + 1
        let made = spentByDay(from: first, before: min(next, today + 1), in: timeZone)
        return (first.number..<next.number).compactMap { number in
            let day = Day(number: number)
            guard let plan = plan(on: day) else { return nil }
            let portion = plan.portion(on: day)
            let saved = savedPortions(on: day, today: today).map { Decimal($0) * portion + plan.change(on: day) }
            return DayMoney(day: day, allowance: plan.dailyAmount(on: day),
                            spent: day <= today ? made[day] ?? 0 : nil,
                            saved: saved,
                            left: day <= today && saved == nil ? leftAmount(on: day) : nil,
                            ahead: usedAhead(on: day, today: today).map { Decimal($0) * portion })
        }
    }

    /// 在 `day` 这天（按 `timeZone`）点下去的每一次花钱，从早到晚。一次连着用掉了以后几天的份，也是这天的一整次。
    public func purchases(madeOn day: Day, in timeZone: TimeZone = .current) -> [Purchase] {
        Self.group(moments(from: day, before: day + 1, in: timeZone))
    }

    /// `start` 到 `end`（不含）之间每天点下去一共花了多少钱。每份按它那天一份的钱算。
    private func spentByDay(from start: Day, before end: Day, in timeZone: TimeZone) -> [Day: Decimal] {
        moments(from: start, before: end, in: timeZone).reduce(into: [:]) { total, moment in
            total[Day(moment.at, in: timeZone), default: 0] += amount(of: [moment.slot])
        }
    }

    /// 点下去的时刻落在 `start` 到 `end`（不含）之间的每一份。
    /// 只能花今天和以后的，所以一份点下去的那天不会比它自己那天晚；时区换过时可能差一天，往前多看一天。
    private func moments(from start: Day, before end: Day, in timeZone: TimeZone) -> [(slot: Slot, at: Date)] {
        spent.keys.filter { $0 >= start - 1 }.flatMap { day in
            spentIndexes(on: day).compactMap { index -> (slot: Slot, at: Date)? in
                guard let at = spent[day]?[index] else { return nil }
                let made = Day(at, in: timeZone)
                return made >= start && made < end ? (slot: Slot(day, index), at: at) : nil
            }
        }
    }
}
