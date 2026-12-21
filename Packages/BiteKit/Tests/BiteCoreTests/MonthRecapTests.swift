import Foundation
import Testing
@testable import BiteCore

/// 新的一个月第一次打开时的那张卡片：上个月存下多少、有几天是提前用过的，点掉了这个月就不再出现。
@Suite struct MonthRecapTests {
    let utc = TimeZone(identifier: "UTC")!

    private func noon(_ day: Day) -> Date {
        day.start(in: utc).addingTimeInterval(12 * 3600)
    }

    /// 从 11 月 20 日起记账，9 份一天。
    private func fromNovember() -> Ledger {
        makeLedger(today: Day(2026, 11, 20))
    }

    @Test func nothingBeforeTheFirstMonthEnds() {
        let ledger = makeLedger(today: Day(2026, 12, 1))
        #expect(ledger.recap(today: Day(2026, 12, 16), in: utc) == nil)
        // 到了 1 月才有 12 月的。
        #expect(ledger.recap(today: Day(2027, 1, 1), in: utc)?.month == Day(2026, 12, 1))
    }

    @Test func savedIsWhatWentIntoLastMonthsJar() {
        var ledger = fromNovember()
        for day in 0..<11 {
            let date = Day(2026, 11, 20) + day
            ledger.spend(day % 5, today: date, at: noon(date))
        }
        let recap = ledger.recap(today: Day(2026, 12, 3), in: utc)
        #expect(recap?.month == Day(2026, 11, 1))
        #expect(recap?.saved == ledger.saved(since: Day(2026, 11, 1), before: Day(2026, 12, 1)).amount)
        #expect(recap?.daysAhead == 0)
    }

    /// 11 月 25 日连着用掉了 26 日的 3 份：26 日算提前用过一天。30 日用掉的是 12 月 1 日的，算在 12 月。
    @Test func countsDaysThatWereUsedBeforeTheyCame() {
        var ledger = fromNovember()
        ledger.spend(12, today: Day(2026, 11, 25), at: noon(Day(2026, 11, 25)))
        ledger.spend(11, today: Day(2026, 11, 30), at: noon(Day(2026, 11, 30)))
        #expect(ledger.recap(today: Day(2026, 12, 3), in: utc)?.daysAhead == 1)
        #expect(ledger.recap(today: Day(2027, 1, 2), in: utc)?.daysAhead == 1)
    }

    @Test func dismissedStaysAwayForTheRestOfTheMonth() {
        var ledger = fromNovember()
        #expect(ledger.recap(today: Day(2026, 12, 1), in: utc) != nil)
        ledger.dismissRecap(today: Day(2026, 12, 1))
        #expect(ledger.recap(today: Day(2026, 12, 1), in: utc) == nil)
        #expect(ledger.recap(today: Day(2026, 12, 31), in: utc) == nil)
        #expect(ledger.recap(today: Day(2027, 1, 1), in: utc)?.month == Day(2026, 12, 1))
    }

    @Test func oldLedgersWithoutTheMarkStillRead() throws {
        var ledger = fromNovember()
        let plain = try JSONEncoder().encode(ledger)
        #expect(!String(decoding: plain, as: UTF8.self).contains("recapSeen"))
        ledger.dismissRecap(today: Day(2026, 12, 1))
        let back = try JSONDecoder().decode(Ledger.self, from: JSONEncoder().encode(ledger))
        #expect(back.recapSeen == Day(2026, 12, 1))
    }
}
