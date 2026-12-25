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
    /// 这个月从 1 号（或者第一个分法开始那天）到这天一共存下多少，就是从 `opening` 起把 `net` 一天天加起来。以后的日子是 nil。
    /// 等于这个月到那天罐子里存下的，减去那时已经提前用掉的以后几天的：用掉以后几天的份时先少了，那几天到了再补回来。
    /// 负的就是到那天一共多花了多少。
    public var total: Decimal?
    /// 还没过完的今天还剩多少能花（月底那天含零头）。过完了、存下了或者还没到是 nil。
    public var left: Decimal?
    /// 以后的日子已经被提前用掉多少。今天和以前、或者那天还没被提前动过是 nil。
    public var ahead: Decimal?

    /// 这天刚开始时的 `total`，也就是前一天的。这个月第一天的这个数是曲线的起点：平时是 0，
    /// 上个月就提前用掉了这个月的份时是负的（见 `Ledger.month(of:today:in:)`）。以后的日子是 nil。
    public var opening: Decimal? { total.flatMap { total in net.map { total - $0 } } }
}

/// 曲线怎么画：从这个月开始时的数起，到今天为止一天一个，连成圆滑的一条（12-24 Feong：要真的曲线，不要折线）。
///
/// 每天的数都准准地在曲线上，两天之间只往一个方向走：最低的那天就是最低处，一样多的两天之间是平的。
/// 一般的圆滑曲线（Catmull–Rom）会冲过头：猛地掉下去以前先往上拱，掉到底又比最低的那天还低，画出账上没有的数。
///
/// 竖着看，零总在里面：曲线在零线上面多高就是累计存下多少，在下面多深就是累计多花了多少。原来最上面只取累计最多的那天，
/// 第一天就花超、天天都是负的时候，零落在图外面，被夹到顶边上画，第一天也正好在顶边上，看着像那天一分没多花（12-24 Feong）。
/// 从上到下至少有四天能花的钱那么高（`least`，12-25）：原来总是撑满，刚开始用的头一天、每个月的头两天，
/// 线从底直冲到顶，像根针；一个月只剩下几块钱，也画得像存了很多。
public struct MonthCurve: Hashable, Sendable {
    /// 第一个数是几号过完时的：0 是这个月刚开始；月中才开始记账的，是开始的前一天。
    public let start: Int
    /// 从 `DayMoney.opening` 起，一天一个 `DayMoney.total`。以后的月份没有。
    public let values: [Double]
    /// 曲线在每个数那里有多陡：照那样走一天变多少。两天之间用三次曲线接上，两头照这个陡度，过每一天都不拐角。
    public let slopes: [Double]
    /// 竖着从多少画到多少。
    public let low: Double
    public let high: Double

    public init(_ days: [DayMoney]) {
        let totals = (days.first?.opening).map { [$0] + days.compactMap(\.total) } ?? []
        values = totals.map { NSDecimalNumber(decimal: $0).doubleValue }
        start = (days.first?.day.parts.day ?? 1) - 1
        // 月中才开始记账的，开始以前一直是零：前面垫一个零，曲线就顺着零线离开。
        slopes = start > 0 ? Array(Self.slopes(values.prefix(1) + values).dropFirst()) : Self.slopes(values)
        let bottom = min(values.min() ?? 0, 0), top = max(values.max() ?? 0, 0)
        let daily = NSDecimalNumber(decimal: days.reduce(0) { $0 + $1.allowance }).doubleValue / Double(max(days.count, 1))
        let room = max(top - bottom, daily * Self.least, 0.01)
        // 多出来的地方留在上面；天天都是负的，零在最上面，就留在下面。
        (low, high) = bottom < 0 && top == 0 ? (-room, 0) : (bottom, bottom + room)
    }

    /// 从上到下至少画几天能花的钱。
    private static let least = 4.0

    /// 从下往上在几成高：最低的是 0，最高的是 1。
    public func height(of value: Double) -> Double {
        (value - low) / (high - low)
    }

    /// Steffen 的取法：中间的不比两边哪一段陡过一倍，拐头的、挨着平的那段的是平的，这样就不会冲过头。两头的顺着旁边那段弯。
    private static func slopes(_ values: [Double]) -> [Double] {
        let steps = zip(values.dropFirst(), values).map { $0 - $1 }
        guard let first = steps.first, let last = steps.last, steps.count > 1 else { return values.map { _ in steps.first ?? 0 } }
        let inner = zip(steps, steps.dropFirst()).map { a, b in
            a * b > 0 ? (a > 0 ? 2 : -2) * min(abs(a), abs(b), abs(a + b) / 4) : 0
        }
        return [(3 * first - inner[0]) / 2] + inner + [(3 * last - inner[inner.count - 1]) / 2]
    }
}

extension Ledger {
    /// `day` 所在那个月每一天的钱，从 1 号到月底。第一个分法开始以前的日子没有账，不在里面。
    /// 哪天花的按点下去的时刻在 `timeZone` 里是哪天算。
    public func month(of day: Day, today: Day, in timeZone: TimeZone = .current) -> [DayMoney] {
        let parts = day.parts, first = Day(parts.year, parts.month, 1)
        let next = Day(parts.year, parts.month, Day.daysInMonth(year: parts.year, month: parts.month)) + 1
        let made = spentByDay(from: first, before: min(next, today + 1), in: timeZone)
        var total = carried(into: first, in: timeZone)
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

    /// `day` 刚开始时已经欠着多少：在那以前就点掉的、那天和以后的份，是负的。每过一天补回一天，补到零那天才又有钱花。
    /// 曲线从这个数画起，不然提前用到了下个月的话，下个月头几天一分都没有，累计却从 0 一路往上涨（12-24）。
    /// 退过款以后反过来也有：那天以后点的，占着前面空出来的格子（见 `refund`），花的是前面的钱，加回来。
    private func carried(into day: Day, in timeZone: TimeZone) -> Decimal {
        let midnight = day.start(in: timeZone)
        var prices = Prices(self)
        let early = taps { $0 >= day && $1 < midnight }, late = taps { $0 < day && $1 >= midnight }
        return late.reduce(0) { $0 + prices.amount(of: $1.slot) } - early.reduce(0) { $0 + prices.amount(of: $1.slot) }
    }

    /// 在 `day` 这天（按 `timeZone`）点下去的每一次花钱，从早到晚。一次连着用掉了以后几天的份，也是这天的一整次。
    public func purchases(madeOn day: Day, in timeZone: TimeZone = .current) -> [Purchase] {
        group(moments(from: day, before: day + 1, in: timeZone))
    }

    /// `start` 到 `end`（不含）之间每天点下去一共花了多少钱。每份按它那天一份的钱算，月底把那天花完的那份含零头。
    private func spentByDay(from start: Day, before end: Day, in timeZone: TimeZone) -> [Day: Decimal] {
        moments(from: start, before: end, in: timeZone).reduce(into: [:]) { total, moment in
            total[Day(moment.at, in: timeZone), default: 0] += amount(of: [moment.slot])
        }
    }

    /// 点下去的时刻落在 `start` 到 `end`（不含）之间的每一份。占的是哪天不管：退过款以后，后来花的可能挪到了前面的日子里（见 `refund`）。
    private func moments(from start: Day, before end: Day, in timeZone: TimeZone) -> [(slot: Slot, at: Date)] {
        let from = start.start(in: timeZone), to = end.start(in: timeZone)
        return taps { $1 >= from && $1 < to }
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
    /// 上个月就提前用掉的那些，这个月没有了，也减掉（12-24）。
    public func monthEndForecast(today: Day, in timeZone: TimeZone = .current) -> Decimal? {
        let days = month(of: today, today: today, in: timeZone)
        guard let opening = days.first?.opening, let now = days.first(where: { $0.day == today }), let spentToday = now.spent,
              let last = days.last?.day, let open = openDay(today: today), open <= last
        else { return nil }
        let past = days.filter { $0.day < today }
        let spentBefore = past.reduce(Decimal(0)) { $0 + ($1.spent ?? 0) }
        if past.isEmpty && spentToday == 0 { return nil }
        let pace = past.isEmpty ? spentToday : spentBefore / Decimal(past.count)
        let later = Decimal(days.filter { $0.day > today }.count)
        let todayGuess = now.left == nil ? spentToday : max(spentToday, pace)
        let allowance = days.reduce(Decimal(0)) { $0 + $1.allowance }
        return opening + allowance - spentBefore - todayGuess - pace * later
    }
}
