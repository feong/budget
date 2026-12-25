import Foundation

/// 两次发薪之间的日子，含头不含尾。
public struct Period: Hashable, Sendable {
    public let start: Day
    public let end: Day

    public var dayCount: Int { end - start }
    public var days: [Day] { (start.number..<end.number).map(Day.init(number:)) }
    public func contains(_ day: Day) -> Bool { day >= start && day < end }

    /// `payday` 是 1–31；没有那一天的短月取月末。
    public init(containing day: Day, payday: Int) {
        func payDate(_ year: Int, _ month: Int) -> Day {
            let (y, m) = month < 1 ? (year - 1, 12) : month > 12 ? (year + 1, 1) : (year, month)
            return Day(y, m, min(max(payday, 1), Day.daysInMonth(year: y, month: m)))
        }
        let p = day.parts
        let here = payDate(p.year, p.month)
        if day >= here {
            start = here
            end = payDate(p.year, p.month + 1)
        } else {
            start = payDate(p.year, p.month - 1)
            end = here
        }
    }
}

/// 一种分法，从 `from` 那天起生效。
public struct Plan: Hashable, Codable, Sendable {
    /// 每天怎么拆成几份。
    public enum Split: Hashable, Sendable {
        /// 每天固定分成几份，一份多少钱由当天的日额算出来。
        case count(Int)
        /// 以前的分法：固定一份多少钱，一天几份跟着日额变。不再新建，只为了让旧账照原来的算。
        case amount(Decimal)
    }

    public var from: Day
    public var income: Decimal
    /// 先留出来的：房租等固定支出。现在设置只填一个能花的数，新的分法这里都是 0；以前的账可能有。
    public var reserved: Decimal
    /// 设置里不再问几号发工资，新的分法都是 1。以前的账可能是别的日子，照原来的算。
    public var payday: Int
    public var split: Split
    public var currency: String

    public static let portionRange = 3...10

    public init(from: Day, income: Decimal, reserved: Decimal, payday: Int, split: Split, currency: String) {
        self.from = from
        self.income = income
        self.reserved = reserved
        self.payday = payday
        self.split = split
        self.currency = currency
    }

    public var spendable: Decimal { max(0, income - reserved) }

    public func period(containing day: Day) -> Period {
        Period(containing: day, payday: payday)
    }

    public func dailyAmount(on day: Day) -> Decimal {
        spendable / Decimal(period(containing: day).dayCount)
    }

    public func portions(on day: Day) -> Int {
        switch split {
        case .count(let count): portion(on: day) > 0 ? count : 0
        case .amount(let amount): amount > 0 ? min((dailyAmount(on: day) / amount).floored, Self.portionRange.upperBound) : 0
        }
    }

    /// 那天一份多少钱。按份数分时往下取到好数的整数：十块以上到元，一块以上到角，再小到分。
    public func portion(on day: Day) -> Decimal {
        switch split {
        case .amount(let amount): return amount
        case .count(let count):
            guard count > 0 else { return 0 }
            let exact = dailyAmount(on: day) / Decimal(count)
            return exact.roundedDown(to: exact >= 10 ? 0 : exact >= 1 ? 1 : 2)
        }
    }

    /// 那天日额除不尽的零头。不当天存下，攒到这个月的最后一天，并进那天的最后一份（12-21 Feong），
    /// 平时每份都是整数。账上哪天带着多少零头见 `Ledger.change(on:)`。
    public func change(on day: Day) -> Decimal {
        dailyAmount(on: day) - Decimal(portions(on: day)) * portion(on: day)
    }

    /// 每天的钱、几份、一份多少都和 `other` 一样。从哪天起、分开记的收入和先留出来的各是多少，不管。
    func splits(like other: Plan) -> Bool {
        spendable == other.spendable && payday == other.payday && split == other.split
    }

    /// 这些钱够不够分：哪怕是 31 天的月份、分得最细，一份也不会是零。
    public static func canSplit(spendable: Decimal) -> Bool {
        (spendable / 31 / Decimal(portionRange.upperBound)).roundedDown(to: 2) > 0
    }
}

extension Plan {
    private enum CodingKeys: String, CodingKey { case from, income, reserved, payday, count, portion, currency }

    public init(from decoder: any Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        from = try values.decode(Day.self, forKey: .from)
        income = try values.decode(Decimal.self, forKey: .income)
        reserved = try values.decode(Decimal.self, forKey: .reserved)
        payday = try values.decode(Int.self, forKey: .payday)
        currency = try values.decode(String.self, forKey: .currency)
        // 第 1 版的账本里只有 `portion`（一份多少钱）。
        if let count = try values.decodeIfPresent(Int.self, forKey: .count) {
            split = .count(count)
        } else {
            split = .amount(try values.decode(Decimal.self, forKey: .portion))
        }
    }

    public func encode(to encoder: any Encoder) throws {
        var values = encoder.container(keyedBy: CodingKeys.self)
        try values.encode(from, forKey: .from)
        try values.encode(income, forKey: .income)
        try values.encode(reserved, forKey: .reserved)
        try values.encode(payday, forKey: .payday)
        try values.encode(currency, forKey: .currency)
        switch split {
        case .count(let count): try values.encode(count, forKey: .count)
        case .amount(let amount): try values.encode(amount, forKey: .portion)
        }
    }
}

extension Decimal {
    /// 小数点后留几位，多的舍去。
    func roundedDown(to places: Int) -> Decimal {
        var source = self, result = Decimal()
        NSDecimalRound(&result, &source, places, .down)
        return result
    }

    var floored: Int {
        NSDecimalNumber(decimal: roundedDown(to: 0)).intValue
    }
}
