import Foundation

/// 存放处曲线图上的一天：能花多少、那天花了多少、这个月到那天一共存下多少。
public struct DayMoney: Hashable, Sendable {
    public var day: Day
    /// 那天能花的钱：几份乘一份的钱，月底那天再加上这个月攒的零头（12-21 Feong）。一个月加起来就是这个月的钱。
    public var allowance: Decimal
    /// 那天点下去花掉了多少钱。一次连着用掉以后几天的份，也整笔算在点下去的这天（12-18 Feong），所以可能比日额多。
    /// 还没到的日子是 nil，曲线只画到今天。
    public var spent: Decimal?
    /// 那天自己存下多少：日额减去那天点下去花的。一次用掉以后几天的那天是负的，被提前用掉的那天自己没花就是整个日额。
    /// 还没过完的今天按现在为止算（今天不再花的话，今晚存下多少）。以后的日子是 nil。
    public var net: Decimal?
    /// 这个月从 1 号（或者第一个分法开始那天）到这天一共存下多少，就是 `net` 一天天加起来。以后的日子是 nil。
    /// 过完的日子加起来，和存放处「这一期」写的数一样；只有一次用掉了以后几天的份时，这里先少了，那几天到了再补回来。
    public var total: Decimal?
    /// 还没过完的今天还剩多少能花（月底那天含零头）。过完了、存下了或者还没到是 nil。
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
        var total: Decimal = 0
        return (first.number..<next.number).compactMap { number in
            let day = Day(number: number)
            guard let plan = plan(on: day) else { return nil }
            let allowance = Decimal(plan.portions(on: day)) * plan.portion(on: day) + change(on: day)
            let spent = day <= today ? made[day] ?? 0 : nil
            let net = spent.map { allowance - $0 }
            if let net { total += net }
            return DayMoney(day: day, allowance: allowance, spent: spent, net: net, total: net.map { _ in total },
                            left: day <= today && savedPortions(on: day, today: today) == nil ? leftAmount(on: day) : nil,
                            ahead: usedAhead(on: day, today: today).map { _ in amount(of: spentIndexes(on: day).map { Slot(day, $0) }) })
        }
    }

    /// 在 `day` 这天（按 `timeZone`）点下去的每一次花钱，从早到晚。一次连着用掉了以后几天的份，也是这天的一整次。
    public func purchases(madeOn day: Day, in timeZone: TimeZone = .current) -> [Purchase] {
        Self.group(moments(from: day, before: day + 1, in: timeZone))
    }

    /// `start` 到 `end`（不含）之间每天点下去一共花了多少钱。每份按它那天一份的钱算，月底把那天花完的那份含零头。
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

/// 存放处顶上那一行：这个月到月底能存下多少。
public enum MonthEnd: Hashable, Sendable {
    /// 照这样花的预估。负的就是到月底会超出多少，要用到下个月的。
    case forecast(Decimal)
    /// 这个月剩下的日子已经全提前用完了，不会再变：月底存下的就是这个月已经存下的（12-21 Feong）。
    case settled(Decimal)
}

extension Ledger {
    /// 这个月到月底能存下多少（12-21 Feong，存放处顶上那一行）。
    /// 这个月剩下的日子都提前用完了，就是确定的数（`.settled`）：以后几天的份都没了，月底存下的就是这个月已经存下的。
    /// 不然是照这样花的预估（`.forecast`），见 `monthEndForecast`；预估算不出来是 nil。
    public func monthEnd(today: Day, in timeZone: TimeZone = .current) -> MonthEnd? {
        let days = month(of: today, today: today, in: timeZone)
        guard let first = days.first?.day, let last = days.last?.day, days.contains(where: { $0.day == today }) else { return nil }
        if let open = openDay(today: today), open <= last {
            return monthEndForecast(today: today, in: timeZone).map(MonthEnd.forecast)
        }
        return .settled(saved(since: first, before: last + 1).amount)
    }

    /// 照这样花，这个月过完一共能存下多少（12-21 Feong，存放处顶上那一行）。负的就是到月底会超出多少，要用到下个月的。
    /// 「照这样花」是按这个月过完的日子平均一天点下去花多少钱算：以后每天都花这么多，今天至少也花这么多（今天已经花得更多就按实际的，
    /// 今天提前存下了就按已经花的）。一次连着用掉以后几天的，也整笔算在点下去的那天，所以提前用得多，平均就高，预估就少。
    /// 这个月还没有过完的日子（1 号或者今天才开始记账）就拿今天花的当平均；今天也还没花，就是 nil，不写这一行。
    /// 这个月剩下的日子已经全提前用完了，也是 nil：不用估算，`monthEnd` 写确定的数（12-21 Feong）。
    public func monthEndForecast(today: Day, in timeZone: TimeZone = .current) -> Decimal? {
        let days = month(of: today, today: today, in: timeZone)
        guard let now = days.first(where: { $0.day == today }), let spentToday = now.spent,
              let last = days.last?.day, let open = openDay(today: today), open <= last
        else { return nil }
        let past = days.filter { $0.day < today }
        let spentBefore = past.reduce(Decimal(0)) { $0 + ($1.spent ?? 0) }
        if past.isEmpty && spentToday == 0 { return nil }
        let pace = past.isEmpty ? spentToday : spentBefore / Decimal(past.count)
        let later = Decimal(days.filter { $0.day > today }.count)
        let todayGuess = now.left == nil ? spentToday : max(spentToday, pace)
        let allowance = days.reduce(Decimal(0)) { $0 + $1.allowance }
        return allowance - spentBefore - todayGuess - pace * later
    }
}
