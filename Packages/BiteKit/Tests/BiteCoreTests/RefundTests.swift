import Foundation
import Testing
@testable import BiteCore

/// 过去哪天花的退款了：退回来的份去哪里（12-23 Feong）。12 月 6000 块，一天 9 份，一份 21 块。
@Suite struct RefundTests {
    let utc = TimeZone(identifier: "UTC")!
    let today = Day(2026, 12, 23)

    private func d(_ number: Int) -> Day { Day(2026, 12, number) }
    private func at(_ day: Day, _ hour: Int, _ minute: Int = 0) -> Date {
        day.start(in: utc).addingTimeInterval(Double(hour * 3600 + minute * 60))
    }

    /// 从 12 月 1 日起记账，`buys` 按先后花：哪天、几点、几份。
    private func ledger(_ buys: [(day: Day, hour: Int, count: Int)]) -> Ledger {
        var ledger = makeLedger(today: d(1))
        for buy in buys { ledger.spend(buy.count, today: buy.day, at: at(buy.day, buy.hour)) }
        return ledger
    }

    private func purchase(_ ledger: Ledger, on day: Day, hour: Int) -> Purchase {
        ledger.purchases(madeOn: day, in: utc).first { abs($0.start.timeIntervalSince(at(day, hour))) < 60 }!
    }

    /// 消费历史里除了 `gone` 以外的每一次：什么时候、几份、多少钱。
    private func others(_ ledger: Ledger, than gone: Purchase) -> [String] {
        ledger.history(in: utc).flatMap(\.list).filter { $0.id != gone.start }.map { "\($0.id.timeIntervalSince1970) \($0.purchase.slots.count) \($0.amount)" }
    }

    private func jar(_ ledger: Ledger, today: Day) -> Int { ledger.saved(before: ledger.savedEnd(today: today)).portions }

    /// 20 日网购 12 份，之后照常花，今天还能花：就当没买过。占了后面几天的挪回来，今天多出 2 份，10 份进罐子。
    @Test func aRefundIsAsIfItWasNeverBought() {
        var ledger = ledger([(d(20), 12, 2), (d(20), 20, 12), (d(21), 12, 3), (d(21), 19, 4), (d(22), 12, 3), (d(22), 19, 5), (d(23), 9, 2)])
        #expect(ledger.left(on: today) == 5)
        let bought = purchase(ledger, on: d(20), hour: 20), before = ledger
        let refund = ledger.refund(bought, today: today, in: utc)
        #expect(refund == Refund(portions: 12, amount: 252, later: 0, today: 2, saved: 10))
        #expect(ledger.left(on: today) == 7)
        #expect(jar(ledger, today: today) == jar(before, today: today) + 10)
        // 历史里那一次没了，别的一次都没变；20 日就剩中午那两份。
        #expect(others(ledger, than: bought) == others(before, than: bought))
        #expect(ledger.purchases(madeOn: d(20), in: utc).map(\.slots.count) == [2])
        // 已经没有这一次了，再退一遍什么都不发生。
        let after = ledger
        #expect(ledger.refund(bought, today: today, in: utc) == nil)
        #expect(ledger == after)
    }

    /// 只退几份：从最后点下去的退起，剩下的还是那一次。
    @Test func partOfAPurchaseCanBeRefunded() {
        var ledger = ledger([(d(20), 20, 12), (d(21), 12, 3), (d(23), 9, 2)])
        let bought = purchase(ledger, on: d(20), hour: 20)
        let refund = ledger.refund(bought, count: 5, today: today, in: utc)
        #expect(refund?.portions == 5)
        #expect(refund?.amount == 105)
        let left = purchase(ledger, on: d(20), hour: 20)
        #expect(left.slots.count == 7)
        #expect(left.start == bought.start)
        #expect(ledger.refund(left, count: 0, today: today, in: utc) == nil)
        #expect(ledger.refund(left, count: 99, today: today, in: utc)?.portions == 7)
        #expect(ledger.purchases(madeOn: d(20), in: utc).isEmpty)
    }

    /// 花超了（今天没了，后面的也用了）：先还后面几天的，再补满今天，再多的才进罐子。
    @Test func anOverspentRefundPullsTheOpenDayBack() {
        // 20 日一次花了 20 份，之后每天 7 份：今天 0 份，24 日用掉了 5 份。
        var ledger = ledger([(d(20), 20, 20), (d(21), 19, 7), (d(22), 19, 7), (d(23), 10, 7)])
        #expect(ledger.openDay(today: today) == d(24))
        #expect(ledger.borrowed(today: today) == 5)
        let bought = purchase(ledger, on: d(20), hour: 20), before = ledger
        let refund = ledger.refund(bought, today: today, in: utc)
        #expect(refund == Refund(portions: 20, amount: 420, later: 5, today: 9, saved: 6))
        #expect(ledger.openDay(today: today) == today)
        #expect(ledger.left(on: today) == 9)
        #expect(ledger.borrowed(today: today) == 0)
        #expect(others(ledger, than: bought) == others(before, than: bought))
    }

    /// 花超是后来花的，和退的那一次不相干：照样先拿退回来的把能花的那天提前，不会一边花超一边往罐子里存。
    @Test func theRefundPaysBackLaterDaysEvenIfTheyWereNotItsFault() {
        // 20 日只花了 3 份，占的是当天的；今天一口气花了 9 + 9 + 5 份，能花的是 25 日。
        let start = ledger([(d(20), 12, 3), (d(23), 10, 23)])
        #expect(start.openDay(today: today) == d(25))
        let bought = purchase(start, on: d(20), hour: 12)
        var one = start
        #expect(one.refund(bought, count: 2, today: today, in: utc) == Refund(portions: 2, amount: 42, later: 2, today: 0, saved: 0))
        #expect(one.left(on: d(25)) == 6)

        // 前几天花得多的：18 日的 9 份、19 日的 9 份都退，先还 25 日的 5 份、24 日的 9 份，能花的那天回到今天。
        var more = ledger([(d(18), 12, 9), (d(19), 12, 9), (d(23), 10, 23)])
        #expect(more.refund(purchase(more, on: d(18), hour: 12), today: today, in: utc) == Refund(portions: 9, amount: 189, later: 9, today: 0, saved: 0))
        #expect(more.openDay(today: today) == d(24))
        #expect(more.left(on: d(24)) == 4)
        #expect(more.refund(purchase(more, on: d(19), hour: 12), today: today, in: utc) == Refund(portions: 9, amount: 189, later: 5, today: 4, saved: 0))
        #expect(more.openDay(today: today) == today)
        #expect(more.purchases(madeOn: today, in: utc).map(\.slots.count) == [23], "今天花的还是一次 23 份")
    }

    /// 今天刚好花完，后面的一份没动：能花的是明天。退款把它提前到今天，补满了再进罐子。
    @Test func aDayThatRanOutGetsTheRefundFirst() {
        var ledger = ledger([(d(20), 12, 9), (d(21), 12, 4), (d(23), 10, 9)])
        #expect(ledger.openDay(today: today) == d(24))
        #expect(ledger.refund(purchase(ledger, on: d(21), hour: 12), today: today, in: utc) == Refund(portions: 4, amount: 84, later: 0, today: 4, saved: 0))
        #expect(ledger.refund(purchase(ledger, on: d(20), hour: 12), today: today, in: utc)?.saved == 9, "今天又能花了，这回就进罐子")
        #expect(ledger.left(on: today) == 4)
    }

    /// 今天还能花、那一次又没占后面的：全进罐子，今天一份不多。
    @Test func aRefundWhileTodayIsStillOpenGoesToTheJar() {
        var ledger = ledger([(d(20), 12, 6), (d(23), 10, 8)])
        #expect(ledger.refund(purchase(ledger, on: d(20), hour: 12), today: today, in: utc) == Refund(portions: 6, amount: 126, later: 0, today: 0, saved: 6))
        #expect(ledger.left(on: today) == 1)
    }

    /// 今天花的也能在历史里退：占着今天的还给今天。
    @Test func todaysPurchaseComesBackToToday() {
        var ledger = ledger([(d(23), 9, 2), (d(23), 12, 4)])
        #expect(ledger.refund(purchase(ledger, on: today, hour: 9), today: today, in: utc) == Refund(portions: 2, amount: 42, later: 0, today: 2, saved: 0))
        #expect(ledger.left(on: today) == 5)
        // 一口气点多了，连明天的都用了：退几份，先还明天的。
        ledger.spend(8, today: today, at: at(today, 15))
        #expect(ledger.borrowed(today: today) == 3)
        #expect(ledger.refund(purchase(ledger, on: today, hour: 15), count: 5, today: today, in: utc) == Refund(portions: 5, amount: 105, later: 3, today: 2, saved: 0))
    }

    /// 今天提前存下了是自己说不再花的：退款进罐子，今天不会又打开。存下以后用了明天的，就先还明天的。
    @Test func aDaySavedEarlyStaysClosed() {
        let start = ledger([(d(20), 12, 6), (d(23), 10, 4)])
        var closed = start
        closed.closeEarly(today: today, at: at(today, 18))
        var idle = closed
        let bought = purchase(start, on: d(20), hour: 12)
        #expect(idle.refund(bought, today: today, in: utc) == Refund(portions: 6, amount: 126, later: 0, today: 0, saved: 6))
        #expect(idle.openDay(today: today) == d(24))
        closed.spend(2, today: today, at: at(today, 20))
        #expect(closed.refund(bought, today: today, in: utc) == Refund(portions: 6, amount: 126, later: 2, today: 0, saved: 4))
        #expect(closed.isClosedEarly(today))
        #expect(closed.usable(on: today) == 0)
        // 存下以前花的退了，也是进罐子；存下以后花的还占着明天的，不会算到今天头上。
        var early = start
        early.closeEarly(today: today, at: at(today, 18))
        early.spend(2, today: today, at: at(today, 20))
        #expect(early.refund(purchase(early, on: today, hour: 10), today: today, in: utc) == Refund(portions: 4, amount: 84, later: 0, today: 0, saved: 4))
        #expect(early.borrowed(today: today) == 2)
    }

    /// 上个月最后一天花光的那一次带着一个月的零头。退了它，后来花的挪过去填，也不能把几十块零头算到自己头上：零头跟着存下。
    @Test func theChangeAtTheEndOfAMonthIsNotHandedToAnotherPurchase() {
        let now = Day(2027, 1, 2)
        var ledger = makeLedger(today: d(1))
        ledger.spend(9, today: d(31), at: at(d(31), 12))
        ledger.spend(9, today: now - 1, at: at(now - 1, 12))
        ledger.spend(14, today: now, at: at(now, 12))
        let bought = purchase(ledger, on: d(31), hour: 12), before = ledger
        #expect(ledger.amount(of: bought.slots) > 189 + 100, "带着 31 天的零头")
        let refund = ledger.refund(bought, today: now, in: utc)
        #expect(refund?.later == 5)
        #expect(refund?.today == 3)
        #expect(refund?.saved == 1)
        #expect(others(ledger, than: bought) == others(before, than: bought))
        #expect(ledger.savedPortions(on: d(31), today: now) == 1)
    }

    /// 改过分法，一份的钱差得很远：退 9 份 19 块的，不能换回 9 份 100 块的，进罐子。
    @Test func portionsOfAVeryDifferentSizeAreNotSwapped() {
        var ledger = makeLedger(makePlan(6000, count: 10), today: d(1))
        ledger.spend(9, today: d(20), at: at(d(20), 12))
        ledger.adopt(makePlan(12_000, count: 3), today: d(22))
        ledger.spend(5, today: today, at: at(today, 12))
        #expect(ledger.openDay(today: today) == d(24))
        #expect(ledger.refund(purchase(ledger, on: d(20), hour: 12), today: today, in: utc) == Refund(portions: 9, amount: 171, later: 0, today: 0, saved: 9))
        #expect(ledger.borrowed(today: today) == 2)
    }

    /// 跨月的一份差一两块，照样换得了：月初花超了，上个月的退款也能把能花的那天提前。
    @Test func aRefundFromLastMonthStillHelps() {
        let now = Day(2027, 2, 2)
        var ledger = makeLedger(today: d(1))
        ledger.spend(6, today: Day(2027, 1, 30), at: at(Day(2027, 1, 30), 12))
        ledger.spend(13, today: now, at: at(now, 12))
        #expect(ledger.openDay(today: now) == now + 1)
        let refund = ledger.refund(purchase(ledger, on: Day(2027, 1, 30), hour: 12), today: now, in: utc)
        #expect(refund?.later == 4)
        #expect(refund?.today == 2)
        #expect(ledger.openDay(today: now) == now)
    }

    /// 随便花、随便退：
    /// 今天还能花的，和从来没花过那一次一模一样；花超了的，先还后面、再补今天、剩下的进罐子，一份不多一份不少。
    /// 两种都不动别的任何一次花钱。
    @Test(arguments: 0..<8) func randomHistoriesFollowTheRule(seed: Int) {
        var random = SplitMix(state: UInt64(seed) &* 977 + 5)
        var stuckRuns = 0, openRuns = 0
        for _ in 0..<60 {
            var buys: [(day: Day, hour: Int, count: Int)] = []
            let heavy = Int.random(in: 4...12, using: &random)
            for number in 10...23 {
                for hour in [9, 12, 19] where Bool.random(using: &random) { buys.append((d(number), hour, Int.random(in: 1...heavy, using: &random))) }
            }
            guard let index = buys.indices.randomElement(using: &random) else { continue }
            let buy = buys[index], before = ledger(buys)
            // 30 日以后带零头，花到那么远的不比。
            guard before.lastBorrowedDay(today: today).map({ $0 < d(31) }) ?? true else { continue }
            let bought = purchase(before, on: buy.day, hour: buy.hour)
            var after = before
            let refund = after.refund(bought, today: today, in: utc)!
            #expect(refund.portions == buy.count)
            #expect(refund.later + refund.today + refund.saved == buy.count)
            #expect(jar(after, today: today) == jar(before, today: today) + refund.saved)
            #expect(others(after, than: bought) == others(before, than: bought))
            if before.openDay(today: today) == today {
                openRuns += 1
                var rest = buys
                rest.remove(at: index)
                let never = ledger(rest)
                #expect((1...31).allSatisfy { after.left(on: d($0)) == never.left(on: d($0)) }, "\(buys) 退 \(buy)")
            } else {
                stuckRuns += 1
                let later = min(buy.count, before.borrowed(today: today))
                #expect(refund.later == later)
                #expect(refund.today == min(buy.count - later, 9))
                #expect(refund.saved == 0 || after.left(on: today) == 9)
            }
            // 还能接着花，接着的一份落在最近能花的那天。
            let open = after.openDay(today: today)
            #expect(after.spend(1, today: today, at: at(today, 22)).first?.day == open)
        }
        #expect(stuckRuns > 3 && openRuns > 3)
    }

    /// 退过一次再退别的（有的已经挪到前面的日子里去了），到了第二天再退，份数一直对得上。
    @Test func refundsCanFollowEachOther() {
        var ledger = ledger([(d(20), 20, 20), (d(21), 19, 7), (d(22), 19, 7), (d(23), 10, 7)])
        ledger.refund(purchase(ledger, on: d(20), hour: 20), today: today, in: utc)
        // 今天花的 7 份挪到前面去了。历史里还在，退了它是存下，今天已经是满的。
        let mine = purchase(ledger, on: today, hour: 10)
        #expect(mine.slots.count == 7 && mine.slots.allSatisfy { $0.day < today })
        #expect(ledger.refund(mine, today: today, in: utc) == Refund(portions: 7, amount: 147, later: 0, today: 0, saved: 7))
        #expect(ledger.refund(purchase(ledger, on: d(21), hour: 19), today: today + 1, in: utc)?.saved == 7)
        #expect(ledger.history(in: utc).map(\.day) == [d(22)])
        #expect(ledger.spent.values.reduce(0) { $0 + $1.count } == 7)
    }

    /// 刚点的几份因为退款挪到前面的日子里去了，「这一次花了多少」照样是它们。
    @Test func theCurrentPurchaseSurvivesARefund() {
        var ledger = ledger([(d(20), 20, 12), (d(23), 10, 14)])
        let bought = purchase(ledger, on: d(20), hour: 20), moment = at(today, 10).addingTimeInterval(30)
        #expect(ledger.currentPurchase(today: today, now: moment, in: utc)?.slots.count == 14)
        ledger.refund(bought, today: today, in: utc)
        let now = ledger.currentPurchase(today: today, now: moment, in: utc)
        #expect(now?.slots.count == 14)
        #expect(now?.slots.contains { $0.day < today } == true)
        // 同一刻再花一份，时刻也不会和挪走的重。
        ledger.spend(1, today: today, at: at(today, 10))
        #expect(Set(ledger.spent.values.flatMap(\.values)).count == ledger.spent.values.reduce(0) { $0 + $1.count })
    }

    /// 曲线：退掉的那天少花了，别的日子点下去花了多少都不变；一天天加起来还是和罐子对得上。
    @Test func theCurveFollowsTheRefund() {
        var ledger = ledger([(d(20), 20, 20), (d(21), 19, 7), (d(22), 19, 7), (d(23), 10, 7)])
        let before = ledger.month(of: today, today: today, in: utc)
        ledger.refund(purchase(ledger, on: d(20), hour: 20), today: today, in: utc)
        let after = ledger.month(of: today, today: today, in: utc)
        for (old, new) in zip(before, after) { #expect(new.spent == (old.day == d(20) ? 0 : old.spent), "\(old.day)") }
        let saved = ledger.saved(since: d(1), before: today).amount + ledger.leftAmount(on: today)
        #expect(abs(NSDecimalNumber(decimal: after[22].total! - saved).doubleValue) < 0.001 + 23 * 4.55, "差的只有每天攒到月底的零头")
    }
}
