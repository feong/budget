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
    public var from: Day
    public var income: Decimal
    /// 先留出来的：房租等固定支出。
    public var reserved: Decimal
    public var payday: Int
    /// 一份多少钱。
    public var portion: Decimal
    public var currency: String

    public static let portionRange = 3...10

    public init(from: Day, income: Decimal, reserved: Decimal, payday: Int, portion: Decimal, currency: String) {
        self.from = from
        self.income = income
        self.reserved = reserved
        self.payday = payday
        self.portion = portion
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
        guard portion > 0 else { return 0 }
        return min((dailyAmount(on: day) / portion).floored, Self.portionRange.upperBound)
    }

    /// 除不尽的零头，当天直接存下。
    public func change(on day: Day) -> Decimal {
        dailyAmount(on: day) - Decimal(portions(on: day)) * portion
    }

    /// 可选的面额：1、2、5 乘以 10 的幂，并且不论这个周期是 28 天还是 31 天，每天都落在 3–10 份。
    public static func portionChoices(spendable: Decimal) -> [Decimal] {
        (-2...9).flatMap { power in
            [1, 2, 5].map { Decimal(sign: .plus, exponent: power, significand: $0) }
        }
        .filter { value in
            (spendable / 31 / value).floored >= portionRange.lowerBound
                && (spendable / 28 / value).floored <= portionRange.upperBound
        }
    }
}

extension Decimal {
    var floored: Int {
        var source = self, result = Decimal()
        NSDecimalRound(&result, &source, 0, .down)
        return NSDecimalNumber(decimal: result).intValue
    }
}
