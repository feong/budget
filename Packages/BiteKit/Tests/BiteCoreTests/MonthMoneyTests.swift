import Foundation
import Testing
@testable import BiteCore

/// 存放处的曲线图：一个月每天能花多少、那天花了多少、存下多少。
@Suite struct MonthMoneyTests {
    /// 12 月 6000 块分 31 天，一天约 193.55，9 份每份 21 块，零头约 4.55。
    let today = Day(2026, 12, 16)
    let utc = TimeZone(identifier: "UTC")!

    /// 从 12 月 1 日起记账。
    private func fromFirst() -> Ledger {
        makeLedger(today: Day(2026, 12, 1))
    }

    /// 那天中午。
    private func noon(_ day: Day) -> Date {
        day.start(in: utc).addingTimeInterval(12 * 3600)
    }

    private func month(_ ledger: Ledger, today: Day? = nil) -> [DayMoney] {
        ledger.month(of: self.today, today: today ?? self.today, in: utc)
    }

    /// 金额的除法除不尽，加回去可能差最后一位。
    private func same(_ a: Decimal?, _ b: Decimal?) -> Bool {
        guard let a, let b else { return false }
        return abs(NSDecimalNumber(decimal: a - b).doubleValue) < 0.0001
    }

    @Test func coversTheWholeMonth() {
        let days = month(fromFirst())
        #expect(days.count == 31)
        #expect(days.first?.day == Day(2026, 12, 1))
        #expect(days.last?.day == Day(2026, 12, 31))
        #expect(days.allSatisfy { $0.day > today || $0.spent == 0 })
    }

    @Test func pastDaysAddUp() {
        var ledger = fromFirst()
        ledger.spend(3, today: Day(2026, 12, 1), at: noon(Day(2026, 12, 1)))
        let first = month(ledger)[0]
        #expect(first.spent == 63)
        #expect(same(first.saved.map { $0 + 63 }, first.allowance))
        #expect(first.allowance == Decimal(6000) / 31)
    }

    @Test func todayHasNoSavingUntilItEnds() {
        var ledger = makeLedger()
        ledger.spend(2, today: today, at: noon(today))
        let day = month(ledger).first { $0.day == today }
        #expect(day?.spent == 42)
        #expect(day?.saved == nil)
        #expect(day?.left == 147)

        ledger.closeEarly(today: today, at: noon(today).addingTimeInterval(120))
        let closed = month(ledger).first { $0.day == today }
        #expect(same(closed?.saved.map { $0 + 42 }, closed?.allowance))
        #expect(closed?.left == nil)
    }

    /// 今天一次连着花了 12 份，有 3 份是明天的：12 份都算今天花的，明天自己没花，只是已经被用掉了 3 份。
    @Test func oneSpendingCountsWholeOnTheDayItWasMade() {
        var ledger = makeLedger()
        ledger.spend(12, today: today, at: noon(today))
        let days = month(ledger)
        let now = days.first { $0.day == today }, tomorrow = days.first { $0.day == today + 1 }
        #expect(now?.spent == 252)
        #expect(now?.left == 0)
        #expect(tomorrow?.spent == nil)
        #expect(tomorrow?.ahead == 63)
        #expect(days.first { $0.day == today + 2 }?.ahead == nil)
        #expect(now?.ahead == nil)

        let purchases = ledger.purchases(madeOn: today, in: utc)
        #expect(purchases.count == 1)
        #expect(purchases.first?.slots.count == 12)
        #expect(ledger.purchases(madeOn: today + 1, in: utc).isEmpty)

        // 到了明天：明天自己一分没花，存下的只有剩下的 6 份和零头。
        let next = month(ledger, today: today + 2).first { $0.day == today + 1 }
        #expect(next?.spent == 0)
        #expect(same(next?.saved, next.map { $0.allowance - 63 }))
    }

    @Test func daysBeforeTheFirstPlanAreLeftOut() {
        let ledger = makeLedger(today: Day(2026, 12, 10))
        let days = month(ledger)
        #expect(days.first?.day == Day(2026, 12, 10))
        #expect(days.count == 22)
    }
}
