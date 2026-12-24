import Foundation

/// 日历上的一天，不带时区，存成 "2026-12-16"。
public struct Day: Hashable, Comparable, Sendable {
    /// 距 1970-01-01 的天数。
    public let number: Int

    public init(number: Int) {
        self.number = number
    }

    // 日期和天数互换用纯整数算法（公历，以 3 月为一年的开始，闰日落在年末）。
    // 统计几年的存款要算成千上万次，走 Calendar 会慢几百倍。
    public init(_ year: Int, _ month: Int, _ day: Int) {
        let y = month <= 2 ? year - 1 : year
        let era = (y >= 0 ? y : y - 399) / 400
        let yearOfEra = y - era * 400
        let dayOfYear = (153 * (month > 2 ? month - 3 : month + 9) + 2) / 5 + day - 1
        number = era * 146_097 + yearOfEra * 365 + yearOfEra / 4 - yearOfEra / 100 + dayOfYear - 719_468
    }

    /// `date` 在 `timeZone` 里是哪一天。
    public init(_ date: Date, in timeZone: TimeZone = .current) {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = timeZone
        let parts = calendar.dateComponents([.year, .month, .day], from: date)
        self.init(parts.year!, parts.month!, parts.day!)
    }

    public var parts: (year: Int, month: Int, day: Int) {
        let z = number + 719_468
        let era = (z >= 0 ? z : z - 146_096) / 146_097
        let dayOfEra = z - era * 146_097
        let yearOfEra = (dayOfEra - dayOfEra / 1460 + dayOfEra / 36_524 - dayOfEra / 146_096) / 365
        let dayOfYear = dayOfEra - (365 * yearOfEra + yearOfEra / 4 - yearOfEra / 100)
        let shifted = (5 * dayOfYear + 2) / 153
        let month = shifted < 10 ? shifted + 3 : shifted - 9
        return (yearOfEra + era * 400 + (month <= 2 ? 1 : 0), month, dayOfYear - (153 * shifted + 2) / 5 + 1)
    }

    /// 这一天所在月份的 1 号。
    public var firstOfMonth: Day { self - (parts.day - 1) }

    /// 1 = 星期日 … 7 = 星期六，与 `Calendar` 一致。
    public var weekday: Int {
        ((number + 4) % 7 + 7) % 7 + 1
    }

    /// 这一天在 UTC 的零点。只用于格式化（配合 UTC 时区）。
    public var utcDate: Date {
        Date(timeIntervalSince1970: Double(number) * 86_400)
    }

    /// 这一天在 `timeZone` 里开始的时刻。
    public func start(in timeZone: TimeZone = .current) -> Date {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = timeZone
        let p = parts
        // 有些地区夏令时从零点开始，那天没有 00:00；用中午再取当天开头最稳。
        let noon = calendar.date(from: DateComponents(year: p.year, month: p.month, day: p.day, hour: 12))!
        return calendar.startOfDay(for: noon)
    }

    public static func < (a: Day, b: Day) -> Bool { a.number < b.number }
    public static func + (a: Day, n: Int) -> Day { Day(number: a.number + n) }
    public static func - (a: Day, n: Int) -> Day { Day(number: a.number - n) }
    public static func - (a: Day, b: Day) -> Int { a.number - b.number }

    public static func daysInMonth(year: Int, month: Int) -> Int {
        let next = month == 12 ? Day(year + 1, 1, 1) : Day(year, month + 1, 1)
        return next - Day(year, month, 1)
    }
}

extension Day: CustomStringConvertible {
    public var description: String {
        let p = parts
        return String(format: "%04d-%02d-%02d", p.year, p.month, p.day)
    }

    public init?(_ string: String) {
        let n = string.split(separator: "-", omittingEmptySubsequences: false).map { Int($0) }
        guard n.count == 3, let y = n[0], let m = n[1], let d = n[2],
              (1...9999).contains(y), (1...12).contains(m), (1...Self.daysInMonth(year: y, month: m)).contains(d)
        else { return nil }
        self.init(y, m, d)
    }
}

extension Day: Codable, CodingKeyRepresentable {
    public init(from decoder: any Decoder) throws {
        let container = try decoder.singleValueContainer()
        guard let day = Day(try container.decode(String.self)) else {
            throw DecodingError.dataCorruptedError(in: container, debugDescription: "Not a day")
        }
        self = day
    }

    public func encode(to encoder: any Encoder) throws {
        var container = encoder.singleValueContainer()
        try container.encode(description)
    }

    private struct Key: CodingKey {
        var stringValue: String
        var intValue: Int? { nil }
        init(stringValue: String) { self.stringValue = stringValue }
        init?(intValue: Int) { nil }
    }

    public var codingKey: any CodingKey { Key(stringValue: description) }
    public init?(codingKey: some CodingKey) { self.init(codingKey.stringValue) }
}
