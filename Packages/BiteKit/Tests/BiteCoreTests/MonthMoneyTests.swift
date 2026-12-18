import Foundation
import Testing
@testable import BiteCore

/// 存放处的曲线图：本月每天能花多少、花了多少、存下多少。
@Suite struct MonthMoneyTests {
    /// 12 月 6000 块分 31 天，一天约 193.55，9 份每份 21 块，零头约 4.55。
    let today = Day(2026, 12, 16)

    /// 从 12 月 1 日起记账。
    private func fromFirst() -> Ledger {
        makeLedger(today: Day(2026, 12, 1))
    }

    /// 金额的除法除不尽，加回去可能差最后一位。
    private func same(_ a: Decimal?, _ b: Decimal?) -> Bool {
        guard let a, let b else { return false }
        return abs(NSDecimalNumber(decimal: a - b).doubleValue) < 0.0001
    }

    @Test func coversTheWholeMonth() {
        let days = fromFirst().month(of: today, today: today)
        #expect(days.count == 31)
        #expect(days.first?.day == Day(2026, 12, 1))
        #expect(days.last?.day == Day(2026, 12, 31))
    }

    @Test func pastDaysAddUp() {
        var ledger = fromFirst()
        for _ in 0..<3 { ledger.spend(1, today: Day(2026, 12, 1), at: now) }
        let first = ledger.month(of: today, today: today)[0]
        #expect(first.spent == 63)
        #expect(same(first.saved.map { $0 + 63 }, first.allowance))
        #expect(first.allowance == Decimal(6000) / 31)
    }

    @Test func todayHasNoSavingUntilItEnds() {
        var ledger = makeLedger()
        ledger.spend(2, today: today, at: now)
        let day = ledger.month(of: today, today: today).first { $0.day == today }
        #expect(day?.spent == 42)
        #expect(day?.saved == nil)
        #expect(day?.left == 147)

        ledger.closeEarly(today: today, at: now.addingTimeInterval(120))
        let closed = ledger.month(of: today, today: today).first { $0.day == today }
        #expect(same(closed?.saved.map { $0 + 42 }, closed?.allowance))
        #expect(closed?.left == nil)
    }

    @Test func laterDaysHaveOnlyTheAllowance() {
        var ledger = makeLedger()
        // 今天花完再花一份，用的是明天的。
        ledger.spend(10, today: today, at: now)
        let tomorrow = ledger.month(of: today, today: today).first { $0.day == today + 1 }
        #expect(tomorrow?.spent == nil)
        #expect(tomorrow?.ahead == 21)
        #expect(ledger.month(of: today, today: today).first { $0.day == today + 2 }?.ahead == nil)
        #expect(ledger.month(of: today, today: today).first { $0.day == today }?.ahead == nil)
        #expect(tomorrow?.saved == nil)
        #expect(tomorrow?.allowance == Decimal(6000) / 31)
    }

    @Test func daysBeforeTheFirstPlanAreLeftOut() {
        let ledger = makeLedger(today: Day(2026, 12, 10))
        let days = ledger.month(of: today, today: today)
        #expect(days.first?.day == Day(2026, 12, 10))
        #expect(days.count == 22)
    }
}
