import Foundation

/// 存放处曲线图上的一天：能花多少、花了多少、存下多少。
public struct DayMoney: Hashable, Sendable {
    public var day: Day
    /// 那天能花的钱（日额）。
    public var allowance: Decimal
    /// 那天的份花掉了多少钱，提前用掉的也算。还没到的日子是 nil，曲线只画到今天。
    public var spent: Decimal?
    /// 那天存下多少，含零头。还没过完的今天（没提前存下）和以后的日子是 nil。
    public var saved: Decimal?
    /// 还没过完的今天还剩多少能花，和月历上点开今天写的一样，不含零头。过完了、存下了或者还没到是 nil。
    public var left: Decimal?
    /// 以后的日子已经提前用掉多少。今天和以前、或者那天还没被提前动过是 nil。
    public var ahead: Decimal?
}

extension Ledger {
    /// `day` 所在那个月每一天的钱，从 1 号到月底。第一个分法开始以前的日子没有账，不在里面。
    public func month(of day: Day, today: Day) -> [DayMoney] {
        let parts = day.parts, first = Day(parts.year, parts.month, 1)
        let next = Day(parts.year, parts.month, Day.daysInMonth(year: parts.year, month: parts.month)) + 1
        return (first.number..<next.number).compactMap { number in
            let day = Day(number: number)
            guard let plan = plan(on: day) else { return nil }
            let portion = plan.portion(on: day)
            let spent = day <= today ? Decimal(spentIndexes(on: day).count) * portion : nil
            let saved = savedPortions(on: day, today: today).map { Decimal($0) * portion + plan.change(on: day) }
            let left = day <= today && saved == nil ? leftAmount(on: day) : nil
            let ahead = usedAhead(on: day, today: today).map { Decimal($0) * portion }
            return DayMoney(day: day, allowance: plan.dailyAmount(on: day), spent: spent, saved: saved, left: left, ahead: ahead)
        }
    }
}
