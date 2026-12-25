import Foundation
import Testing
@testable import BiteCore

/// 存放处的曲线图：这个月从 1 号起一共存下多少，一次花的钱整笔算在点下去的那天。
@Suite struct MonthMoneyTests {
    /// 12 月 6000 块分 31 天，一天约 193.55，9 份每份 21 块，每天剩的约 4.55 攒到 31 日。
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

    /// 点错了马上回退：这一份连同点下去的时刻一起没了，明细、曲线里都看不到，就像没花过（12-21 Feong）。
    /// 今天花完以后点到的是以后的日子，也一样。
    @Test func aSpendThatWasUndoneLeavesNoRecord() {
        var ledger = fromFirst()
        let before = month(ledger)
        ledger.spend(9, today: today, at: noon(today))
        let later = noon(today).addingTimeInterval(3600)
        ledger.spend(1, today: today, at: later)
        #expect(ledger.undo(today: today, at: later.addingTimeInterval(2)) == .spend(Slot(today + 1, 0)))
        ledger.spend(1, today: today, at: later.addingTimeInterval(60))
        #expect(ledger.undo(today: today, at: later.addingTimeInterval(61)) == .spend(Slot(today + 1, 0)))
        let made = ledger.purchases(madeOn: today, in: utc)
        #expect(made.count == 1, "只剩中午那一次")
        #expect(made.first?.slots.count == 9)
        #expect(ledger.purchases(on: today + 1).isEmpty)
        #expect(ledger.spent[today + 1] == nil)
        var spentAll = fromFirst()
        spentAll.spend(9, today: today, at: noon(today))
        #expect(month(ledger) == month(spentAll))
        #expect(month(ledger) != before)
    }

    /// 点错了一份，随手点一个别的空位放回：回来的是点的那格，记录上取消的是刚点错的那次，像没花过。
    /// 前几天提前用掉的那几份照旧记在它们点下去的那天（12-21 Feong 看到的「23:01 ¥12」）。
    @Test func puttingBackAnyGapCancelsTheLatestTap() {
        var ledger = fromFirst()
        let earlier = Day(2026, 12, 14)
        // 14 日一下用掉了 14 到 16 日的份，和 17 日的前 3 份。
        ledger.spend(30, today: earlier, at: noon(earlier))
        let before = ledger.purchases(madeOn: earlier, in: utc)
        let old = ledger.spent[today + 1]?[0]
        // 16 日点错了 17 日的第 4 份，随手点了第 1 格那个空位（14 日用掉的）放回。
        let tap = noon(today).addingTimeInterval(3600)
        #expect(ledger.spend(1, today: today, at: tap) == [Slot(today + 1, 3)])
        let returned = ledger.putBack(Slot(today + 1, 0), today: today)
        #expect(returned)
        #expect(ledger.spentIndexes(on: today + 1) == [1, 2, 3], "回来的是点的那格")
        #expect(ledger.spent[today + 1]?[3] == old, "点错的那格接过 14 日的时刻")
        #expect(ledger.purchases(madeOn: today, in: utc).isEmpty, "16 日像没花过")
        let after = ledger.purchases(madeOn: earlier, in: utc)
        #expect(after.map(\.slots.count) == before.map(\.slots.count), "14 日那一次照旧是 30 份")
        #expect(after.map(\.end) == before.map(\.end))
        #expect(ledger.left(on: today + 1) == 6)
    }

    /// 一天的份在前面的日子就被提前点光了：知道是哪天点的，存放处不再给它写「存下」（12-21 Feong）。
    @Test func daysSpentAheadKnowWhenTheyWereUsed() {
        var ledger = fromFirst()
        let earlier = Day(2026, 12, 14)
        // 14 日一下用掉了 14 到 16 日的份，和 17 日的前 3 份。
        ledger.spend(30, today: earlier, at: noon(earlier))
        #expect(ledger.usedUpEarlier(earlier, in: utc) == nil, "14 日的份是当天点的")
        #expect(ledger.usedUpEarlier(earlier + 1, in: utc) == earlier)
        #expect(ledger.usedUpEarlier(today, in: utc) == earlier)
        #expect(ledger.usedUpEarlier(today + 1, in: utc) == nil, "17 日还剩着份")
        // 16 日又点光了 17 日剩下的：17 日最近一次是 16 日点的。
        ledger.spend(6, today: today, at: noon(today))
        #expect(ledger.usedUpEarlier(today + 1, in: utc) == today)
        #expect(ledger.usedUpEarlier(today + 2, in: utc) == nil, "18 日还没动")
    }

    @Test func coversTheWholeMonth() {
        let days = month(fromFirst())
        #expect(days.count == 31)
        #expect(days.first?.day == Day(2026, 12, 1))
        #expect(days.last?.day == Day(2026, 12, 31))
        #expect(days.allSatisfy { $0.day > today || $0.spent == 0 })
        // 一分没花：每天存下整个日额，累计就是日额一天天加起来。
        var sum: Decimal = 0
        for day in days where day.day <= today {
            sum += day.allowance
            #expect(same(day.total, sum))
        }
        #expect(days.allSatisfy { $0.day <= today || $0.total == nil })
        #expect(same(days.reduce(0) { $0 + $1.allowance }, 6000))
    }

    /// 过完的日子加起来，和存放处「这一期」写的一样。
    @Test func finishedDaysMatchThisPeriod() {
        var ledger = fromFirst()
        for day in 0..<15 {
            let date = Day(2026, 12, 1) + day
            ledger.spend(day % 4, today: date, at: noon(date))
        }
        let yesterday = month(ledger).first { $0.day == today - 1 }
        #expect(same(yesterday?.total, ledger.saved(since: Day(2026, 12, 1), before: today).amount))
    }

    @Test func pastDaysAddUp() {
        var ledger = fromFirst()
        ledger.spend(3, today: Day(2026, 12, 1), at: noon(Day(2026, 12, 1)))
        let first = month(ledger)[0]
        #expect(first.spent == 63)
        #expect(same(first.net.map { $0 + 63 }, first.allowance))
        #expect(first.total == first.net)
        #expect(first.allowance == 189, "9 份每份 21，零头攒到月底")
    }

    @Test func todayHasNoSavingUntilItEnds() {
        var ledger = makeLedger()
        ledger.spend(2, today: today, at: noon(today))
        let day = month(ledger).first { $0.day == today }
        #expect(day?.spent == 42)
        #expect(day?.left == 147)
        // 今天不再花的话今晚存下多少：日额减去花了的。
        #expect(same(day?.net.map { $0 + 42 }, day?.allowance))

        ledger.closeEarly(today: today, at: noon(today).addingTimeInterval(120))
        let closed = month(ledger).first { $0.day == today }
        #expect(closed?.net == day?.net)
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
        // 今天一次花得比日额多，这一天存下的是负的，累计也跟着少。
        #expect(same(now?.net, now.map { $0.allowance - 252 }))
        #expect(now.flatMap(\.net).map { $0 < 0 } == true)
        #expect(tomorrow?.spent == nil)
        #expect(tomorrow?.ahead == 63)
        #expect(days.first { $0.day == today + 2 }?.ahead == nil)
        #expect(now?.ahead == nil)

        let purchases = ledger.purchases(madeOn: today, in: utc)
        #expect(purchases.count == 1)
        #expect(purchases.first?.slots.count == 12)
        #expect(ledger.purchases(madeOn: today + 1, in: utc).isEmpty)

        // 过了明天：明天自己一分没花，这一天存下整个日额，累计补回来，和「这一期」又对得上。
        let later = month(ledger, today: today + 2)
        let next = later.first { $0.day == today + 1 }
        #expect(next?.spent == 0)
        #expect(same(next?.net, next?.allowance))
        #expect(same(next?.total, ledger.saved(since: Day(2026, 12, 1), before: today + 2).amount))
    }

    /// 第一天就花超、天天都是负的：零线还在图里，在最上面，第一天的点在它下面，深多少就是多花了多少（12-24 Feong）。
    /// 原来零被挤到图外，第一天的点正好画在零线上。
    @Test func zeroStaysOnTheChartWhenEveryDayIsBelowIt() {
        let first = Day(2026, 12, 19), today = Day(2026, 12, 24)
        var ledger = makeLedger(makePlan(4000, count: 10), today: first)
        // 一天 10 份每份 12。19 日花了 1500，20 日花了 669.42（31 日最后一份带着零头），22 日 60，23 日 120。
        for (day, count) in [(first, 125), (first + 1, 46), (first + 3, 5), (first + 4, 10)] {
            ledger.spend(count, today: day, at: noon(day))
        }
        let curve = MonthCurve(month(ledger, today: today))
        #expect(curve.values.map { ($0 * 100).rounded() / 100 } == [0, -1380, -1929.42, -1809.42, -1749.42, -1749.42, -1629.42])
        #expect(curve.start == 18, "从开始前一天的 0 画起")
        #expect(curve.high == 0)
        #expect(curve.height(of: 0) == 1, "零线在最上面")
        #expect(curve.height(of: curve.values.min() ?? 0) == 0, "最低的那天在最下面")
        #expect(abs(curve.height(of: -1380) - (1 - 1380 / 1929.42)) < 0.0001, "第一天在零线下面")
        #expect(curve.slopes[0] == 0, "顺着零线离开")
        #expect(curve.slopes[2] == 0, "最低的那天就是最低处")
        #expect(curve.slopes[4] == 0 && curve.slopes[5] == 0, "一样多的两天之间是平的")
    }

    /// 天天有剩的月份，零线在最下面；有正有负的在中间；一分不差的也算得出来。
    @Test func zeroIsAtTheBottomWhenNothingIsOverspent() {
        var ledger = fromFirst()
        #expect(MonthCurve(month(ledger)).low == 0)
        #expect(MonthCurve(month(ledger)).height(of: 0) == 0)
        #expect(MonthCurve(month(ledger)).start == 0)
        ledger.spend(200, today: today, at: noon(today))
        let mixed = MonthCurve(month(ledger))
        #expect(mixed.low < 0 && mixed.high > 0)
        #expect(mixed.height(of: 0) > 0 && mixed.height(of: 0) < 1)
        var even = makeLedger()
        even.spend(9, today: today, at: noon(today))
        #expect(MonthCurve(month(even)).height(of: 0) == 0)
        // 还没到的月份没有线，只有零线。
        let later = MonthCurve(ledger.month(of: Day(2027, 1, 1), today: today, in: utc))
        #expect(later.values.isEmpty && later.slopes.isEmpty && later.height(of: 0) == 0)
    }

    /// 刚开始用的头一天、每个月的头两天：线不再从底直冲到顶。从上到下至少有四天能花的钱那么高（12-25）。
    @Test func aDayOrTwoDoesNotFillTheChart() {
        let fresh = MonthCurve(month(makeLedger()))
        #expect(fresh.values == [0, 189])
        #expect(fresh.height(of: 0) == 0, "零线在最下面")
        #expect(abs(fresh.height(of: 189) - 189 / (4 * 6000.0 / 31)) < 0.0001)
        // 头一天就多花了一点：零线在最上面，线只往下探一点。
        var over = makeLedger()
        over.spend(11, today: today, at: noon(today))
        let dip = MonthCurve(month(over))
        #expect(dip.values == [0, -42])
        #expect(dip.height(of: 0) == 1)
        #expect(dip.height(of: -42) > 0.9 && dip.height(of: -42) < 1)
        // 存够了四天的，照旧撑满。
        let full = MonthCurve(month(fromFirst()))
        #expect(full.height(of: full.values.max() ?? 0) == 1)
    }

    /// 曲线圆滑但不冲过头：两天之间的控制点都在这两天的数之间，曲线就出不去，不会画出账上没有的数。
    @Test(arguments: 1...12) func theCurveNeverGoesPastTheDays(seed: UInt64) {
        var state = seed &* 0x9E37_79B9_7F4A_7C15
        var ledger = makeLedger(today: Day(2026, 12, Int(seed)))
        for day in (Int(seed)...31).map({ Day(2026, 12, $0) }) {
            state = state &* 6_364_136_223_846_793_005 &+ 1_442_695_040_888_963_407
            let dice = Int((state >> 33) % 60)
            ledger.spend(dice > 56 ? dice : dice % 13, today: day, at: noon(day))
            let curve = MonthCurve(month(ledger, today: day)), values = curve.values, slopes = curve.slopes
            #expect(values.count == day.parts.day - curve.start + 1 && slopes.count == values.count)
            for index in values.indices.dropLast() {
                let range = min(values[index], values[index + 1]) - 0.0001...max(values[index], values[index + 1]) + 0.0001
                #expect(range.contains(values[index] + slopes[index] / 3), "\(day) \(index)")
                #expect(range.contains(values[index + 1] - slopes[index + 1] / 3), "\(day) \(index)")
            }
        }
    }

    /// 12 月提前用到了 1 月：1 月从欠着的数画起，过一天补回一天，补到零那天正好又能花。
    /// 原来 1 月从 0 往上涨，头几天一分都没有，却写着累计存下好几百（12-24）。
    @Test func aMonthStartsBelowZeroWhenItsDaysWereUsedAhead() {
        let last = Day(2026, 12, 31), first = Day(2027, 1, 1)
        var ledger = fromFirst()
        // 31 日花了 31 日的 9 份，又用了 1 月 1 日到 3 日的 27 份。
        ledger.spend(36, today: last, at: noon(last))
        let december = ledger.month(of: last, today: last, in: utc).last
        let january = ledger.month(of: first, today: first + 4, in: utc)
        #expect(january.first?.opening == Decimal(-27 * 21))
        let expected: [Decimal] = [-378, -189, 0, 189, 378]
        #expect(january.compactMap(\.total) == expected)
        #expect(ledger.openDay(today: first) == first + 3)
        // 12 月底停在哪，1 月就接着从哪走：差的是已经放进 12 月罐子的。
        let saved = ledger.saved(since: Day(2026, 12, 1), before: first).amount
        #expect(same(december?.total.map { $0 - saved }, january.first?.opening))
        // 照这样花：1 月已经少了 3 天的钱。
        #expect(same(ledger.monthEndForecast(today: first + 1, in: utc), Decimal(6000 - 27 * 21)))
    }

    /// 随便怎么花、怎么退、怎么提前存下，隔着月也一样：曲线上今天的数，总等于这个月罐子里存下的减去提前用掉的。
    @Test(arguments: 1...12) func theLineAlwaysAgreesWithTheJar(seed: UInt64) {
        var state = seed &* 0x9E37_79B9_7F4A_7C15
        func roll(_ limit: Int) -> Int {
            state = state &* 6_364_136_223_846_793_005 &+ 1_442_695_040_888_963_407
            return Int((state >> 33) % UInt64(limit))
        }
        let start = Day(2026, 11, 19)
        var ledger = makeLedger(makePlan(4000, count: 3 + Int(seed) % 8), today: start), refunds = 0
        for today in (0..<100).map({ start + $0 }) {
            if roll(3) > 0 { ledger.spend(roll(roll(6) == 0 ? 160 : 14), today: today, at: noon(today)) }
            if roll(9) == 0 { ledger.closeEarly(today: today, at: noon(today).addingTimeInterval(600)) }
            if roll(12) == 0, let old = ledger.history(in: utc).flatMap(\.list).dropFirst(roll(8)).first {
                if ledger.refund(old.purchase, today: today, in: utc) != nil { refunds += 1 }
            }
            let parts = today.parts, days = ledger.month(of: today, today: today, in: utc)
            let jar = ledger.saved(since: Day(parts.year, parts.month, 1), before: today + 1).amount
            #expect(same(days.last { $0.total != nil }?.total, jar - ledger.borrowedAmount(today: today)), "\(today)")
        }
        #expect(refunds > 0)
    }

    @Test func daysBeforeTheFirstPlanAreLeftOut() {
        let ledger = makeLedger(today: Day(2026, 12, 10))
        let days = month(ledger)
        #expect(days.first?.day == Day(2026, 12, 10))
        #expect(days.count == 22)
    }

    /// 照这样花，月底还能剩多少：按过完的日子平均一天花多少往后算。
    @Test func forecastFollowsThePaceOfFinishedDays() {
        var ledger = fromFirst()
        for day in 0..<15 {
            let date = Day(2026, 12, 1) + day
            ledger.spend(5, today: date, at: noon(date))
        }
        // 每天 5 份 105 块，今天还没花也按 105 算，这个月一共 31 天。
        #expect(same(ledger.monthEndForecast(today: today, in: utc), Decimal(6000 - 105 * 31)))

        // 今天花得比平均多，今天按实际的算。
        ledger.spend(8, today: today, at: noon(today))
        #expect(same(ledger.monthEndForecast(today: today, in: utc), Decimal(6000 - 105 * 30 - 168)))
    }

    /// 今天提前存下了，今天就不会再花，只算已经花了的。
    @Test func forecastKnowsTodayIsClosed() {
        var ledger = fromFirst()
        for day in 0..<15 {
            let date = Day(2026, 12, 1) + day
            ledger.spend(5, today: date, at: noon(date))
        }
        ledger.closeEarly(today: today, at: noon(today))
        #expect(same(ledger.monthEndForecast(today: today, in: utc), Decimal(6000 - 105 * 30)))
    }

    /// 每天都用掉以后的，照这样花月底不够，是负的。
    @Test func forecastGoesBelowZeroWhenSpendingAhead() {
        var ledger = fromFirst()
        for day in 0..<15 {
            let date = Day(2026, 12, 1) + day
            ledger.spend(12, today: date, at: noon(date))
        }
        #expect(same(ledger.monthEndForecast(today: today, in: utc), Decimal(6000 - 252 * 31)))
    }

    /// 这个月第一天：还没花就不写；花了就拿今天花的当平均。
    @Test func forecastOnTheFirstDayUsesToday() {
        let first = Day(2026, 12, 1)
        var ledger = fromFirst()
        #expect(ledger.monthEndForecast(today: first, in: utc) == nil)
        ledger.spend(3, today: first, at: noon(first))
        #expect(same(ledger.monthEndForecast(today: first, in: utc), Decimal(6000 - 63 * 31)))
    }

    /// 这个月剩下的日子都提前用完了，不用估算，月底存下多少是确定的。
    @Test func noForecastOnceTheMonthIsUsedUp() {
        var ledger = fromFirst()
        for day in 0..<15 {
            let date = Day(2026, 12, 1) + day
            ledger.spend(5, today: date, at: noon(date))
        }
        // 今天起到 31 日一共 16 天，每天 9 份。少花一份还要估算，全用完就不写。
        ledger.spend(16 * 9 - 1, today: today, at: noon(today))
        #expect(ledger.monthEndForecast(today: today, in: utc) != nil)
        #expect(ledger.monthEnd(today: today, in: utc).map { if case .forecast = $0 { return true }; return false } == true)
        ledger.spend(1, today: today, at: noon(today).addingTimeInterval(1))
        #expect(ledger.openDay(today: today).map { $0 > Day(2026, 12, 31) } != false)
        #expect(ledger.monthEndForecast(today: today, in: utc) == nil)
        // 月底存下多少已经定了：1 到 15 号每天留下 4 份，每份 21 块，以后的都用完了，零头也跟着 31 日最后一份花掉。
        #expect(ledger.monthEnd(today: today, in: utc) == .settled(Decimal(15 * 4 * 21)))
    }
}
