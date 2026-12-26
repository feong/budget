import Foundation
import Testing
@testable import BiteCore

func makePlan(_ spendable: Decimal = 6000, payday: Int = 1, count: Int = 9) -> Plan {
    makePlan(spendable, payday: payday, split: .count(count))
}

func makePlan(_ spendable: Decimal = 6000, payday: Int = 1, split: Plan.Split) -> Plan {
    Plan(from: Day(2026, 1, 1), income: spendable + 2000, reserved: 2000, payday: payday, split: split, currency: "CNY")
}

func makeLedger(_ plan: Plan = makePlan(), today: Day = Day(2026, 12, 16)) -> Ledger {
    var ledger = Ledger()
    ledger.adopt(plan, today: today)
    return ledger
}

let now = Date(timeIntervalSince1970: 1_797_000_000)

@Suite struct DayTests {
    @Test func roundTripsThroughText() {
        for text in ["2026-12-16", "2028-02-29", "1999-01-01"] {
            #expect(Day(text)?.description == text)
        }
        for text in ["2027-02-29", "2026-13-01", "2026-1", "x", "2026-04-31", "-1-01-01"] {
            #expect(Day(text) == nil, "\(text)")
        }
    }

    @Test func agreesWithTheSystemCalendar() {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(secondsFromGMT: 0)!
        for number in stride(from: -40_000, to: 60_000, by: 7) {
            let day = Day(number: number)
            let c = calendar.dateComponents([.year, .month, .day, .weekday], from: day.utcDate)
            #expect(day.parts == (c.year!, c.month!, c.day!))
            #expect(day.weekday == c.weekday)
            #expect(Day(c.year!, c.month!, c.day!) == day)
        }
    }

    @Test func dependsOnTimeZone() {
        let instant = Date(timeIntervalSince1970: 1_797_436_800) // 2026-12-16 16:00 UTC
        #expect(Day(instant, in: TimeZone(identifier: "UTC")!) == Day(2026, 12, 16))
        #expect(Day(instant, in: TimeZone(identifier: "Asia/Shanghai")!) == Day(2026, 12, 17))
    }

    @Test(arguments: ["Asia/Shanghai", "America/Los_Angeles", "America/Santiago", "Africa/Cairo", "Pacific/Apia"])
    func midnightStartsTheDayEvenAcrossDaylightSaving(zone: String) {
        let zone = TimeZone(identifier: zone)!
        for offset in 0..<730 {
            let day = Day(2026, 1, 1) + offset
            let start = day.start(in: zone)
            #expect(Day(start, in: zone) == day)
            #expect(Day(start.addingTimeInterval(-1), in: zone) == day - 1)
        }
    }
}

@Suite struct PlanTests {
    @Test func paydayOnThe31stUsesMonthEndInShortMonths() {
        #expect(Period(containing: Day(2027, 2, 10), payday: 31) == Period(containing: Day(2027, 1, 31), payday: 31))
        #expect(Period(containing: Day(2027, 2, 10), payday: 31).end == Day(2027, 2, 28))
        #expect(Period(containing: Day(2027, 2, 28), payday: 31).end == Day(2027, 3, 31))
        #expect(Period(containing: Day(2028, 2, 29), payday: 30).start == Day(2028, 2, 29))
    }

    @Test func periodsTileTheCalendar() {
        for payday in 1...31 {
            var day = Day(2026, 1, 1)
            while day < Day(2029, 1, 1) {
                let period = Period(containing: day, payday: payday)
                #expect(period.contains(day))
                #expect((28...31).contains(period.dayCount), "\(payday) \(day)")
                #expect(Period(containing: period.end, payday: payday).start == period.end)
                day = period.end
            }
        }
    }

    @Test func theExampleFromThePlan() {
        // 6000 分到 31 天是每天 193.5，分成 9 份，一份 21；30 天的月份每天 200，一份 22。份数不变。
        let plan = makePlan()
        #expect(plan.portions(on: Day(2026, 12, 16)) == 9)
        #expect(plan.portion(on: Day(2026, 12, 16)) == 21)
        #expect(abs(NSDecimalNumber(decimal: plan.change(on: Day(2026, 12, 16))).doubleValue - 4.548) < 0.001)
        #expect(plan.portions(on: Day(2026, 11, 16)) == 9)
        #expect(plan.portion(on: Day(2026, 11, 16)) == 22)
        #expect(plan.change(on: Day(2026, 11, 16)) == 2)
    }

    /// 以前按"一份多少钱"分的旧账，还是照原来的算。
    @Test func plansWithAFixedAmountStillCountAsTheyDid() {
        let plan = makePlan(split: .amount(20))
        #expect(plan.portions(on: Day(2026, 12, 16)) == 9)
        #expect(plan.portion(on: Day(2026, 12, 16)) == 20)
        #expect(plan.portions(on: Day(2026, 11, 16)) == 10)
        #expect(plan.change(on: Day(2026, 11, 16)) == 0)
    }

    /// 选了几份，每个月就都是几份，不论这个月有几天；一份取整舍掉的只是零头。
    @Test func theChosenCountHoldsInEveryMonth() {
        #expect(!Plan.canSplit(spendable: 0))
        var amount: Decimal = 4
        while amount < 100_000_000 {
            #expect(Plan.canSplit(spendable: amount), "\(amount)")
            for count in Plan.portionRange {
                let plan = makePlan(amount, count: count)
                for day in [Day(2027, 2, 5), Day(2028, 2, 5), Day(2026, 11, 5), Day(2026, 12, 5)] {
                    let each = plan.portion(on: day)
                    #expect(plan.portions(on: day) == count, "\(amount) \(count) \(day)")
                    #expect(each > 0)
                    #expect(plan.change(on: day) >= 0)
                    let step: Decimal = each >= 10 ? 1 : each >= 1 ? Decimal(string: "0.1")! : Decimal(string: "0.01")!
                    #expect(plan.change(on: day) < step * Decimal(count), "\(amount) \(count) \(day)")
                }
            }
            amount = amount * 1.07
        }
    }
}

@Suite struct LedgerTests {
    let today = Day(2026, 12, 16)

    @Test func spendThenPutBack() {
        var ledger = makeLedger()
        #expect(ledger.spend(Slot(today, 4), today: today, at: now) == true)
        #expect(ledger.spend(Slot(today, 4), today: today, at: now) == false)
        #expect(ledger.spend(Slot(today, 9), today: today, at: now) == false)
        #expect(ledger.left(on: today) == 8)
        #expect(ledger.leftAmount(on: today) == 168)
        #expect(ledger.putBack(Slot(today, 4), today: today) == true)
        #expect(ledger.putBack(Slot(today, 4), today: today) == false)
        #expect(ledger.left(on: today) == 9)
        #expect(ledger.spent.isEmpty)
    }

    @Test func tomorrowOpensOnlyAfterTodayIsGone() {
        var ledger = makeLedger()
        #expect(ledger.spend(Slot(today + 1, 0), today: today, at: now) == false)
        ledger.spend(9, today: today, at: now)
        #expect(ledger.spend(Slot(today + 2, 0), today: today, at: now) == false)
        #expect(ledger.spend(Slot(today + 1, 3), today: today, at: now) == true)
        #expect(ledger.borrowed(today: today) == 1)
    }

    @Test func daysUsedAheadAreKnown() {
        var ledger = makeLedger()
        #expect(ledger.usedAhead(on: today + 1, today: today) == nil)
        #expect(ledger.lastBorrowedDay(today: today) == nil)
        // 今天花掉的不算提前。
        ledger.spend(9, today: today, at: now)
        #expect(ledger.usedAhead(on: today, today: today) == nil)
        #expect(ledger.lastBorrowedDay(today: today) == nil)
        // 明天花完，后天花两份。
        ledger.spend(11, today: today, at: now)
        #expect(ledger.usedAhead(on: today + 1, today: today) == 9)
        #expect(ledger.usedAhead(on: today + 2, today: today) == 2)
        #expect(ledger.usedAhead(on: today + 3, today: today) == nil)
        #expect(ledger.lastBorrowedDay(today: today) == today + 2)
        #expect(ledger.daysAhead(today: today) == 2, "后天只用了两份也算一天")
        #expect(ledger.borrowedAmount(today: today) == 231, "明天 9 份加后天 2 份，每份 21")
        // 放回后天那两份，最远就回到明天。
        ledger.putBack(Slot(today + 2, 1), today: today)
        ledger.putBack(Slot(today + 2, 0), today: today)
        #expect(ledger.usedAhead(on: today + 2, today: today) == nil)
        #expect(ledger.lastBorrowedDay(today: today) == today + 1)
        #expect(ledger.daysAhead(today: today) == 1)
        // 到了明天，那天就不再是“提前”，而是今天。
        #expect(ledger.usedAhead(on: today + 1, today: today + 1) == nil)
        #expect(ledger.lastBorrowedDay(today: today + 1) == nil)
        #expect(ledger.daysAhead(today: today + 1) == 0)
    }

    @Test func calendarRingShowsWhatIsLeft() {
        var ledger = makeLedger()
        // 分法从今天开始：今天之前没有圈，今天是整圈，以后没动过的也没有圈。
        #expect(ledger.ringParts(today - 1, today) == nil)
        #expect(ledger.ringParts(today, today) == [9, 9])
        #expect(ledger.ringParts(today + 1, today) == nil)
        // 今天花完再提前用明天 3 份。
        ledger.spend(12, today: today, at: now)
        #expect(ledger.ringParts(today, today) == [0, 9])
        #expect(ledger.ringParts(today + 1, today) == [6, 9])
        #expect(ledger.ringParts(today + 2, today) == nil)
        // 过了一天，昨天的圈留着，今天（原来的明天）照常有圈。
        #expect(ledger.ringParts(today, today + 1) == [0, 9])
        #expect(ledger.ringParts(today + 1, today + 1) == [6, 9])
        // 以后还没动过的，照旧没有圈。
        #expect(ledger.ringParts(today + 2, today + 1) == nil)
    }

    @Test func pastDaysKeepTheSkinTheyHad() {
        var ledger = makeLedger()
        #expect(ledger.skin(on: today - 30) == .orange)
        // 今天换成羊：今天和以后是羊，昨天还是橘子。
        ledger.choose(.fixed(.sheep), today: today)
        #expect(ledger.skin(on: today - 1) == .orange)
        #expect(ledger.skin(on: today) == .sheep)
        #expect(ledger.skin(on: today + 5) == .sheep)
        // 同一天又换成钞票，再撤回羊：昨天仍是橘子，只记一笔。
        ledger.choose(.fixed(.cash), today: today)
        ledger.choose(.fixed(.sheep), today: today)
        #expect(ledger.pastSkins?.count == 1)
        #expect(ledger.skin(on: today - 1) == .orange)
        // 选一样的不记。
        ledger.choose(.fixed(.sheep), today: today + 2)
        #expect(ledger.pastSkins?.count == 1)
        // 三天后改成每天随机：中间这几天是羊，以后每天按日期定。
        ledger.choose(.daily, today: today + 3)
        #expect(ledger.skin(on: today + 2) == .sheep)
        #expect(ledger.skinChoice(on: today + 3) == .daily)
        for offset in 3..<20 {
            #expect(ledger.skin(on: today + offset) == SkinChoice.daily.skin(on: today + offset))
        }
        #expect(ledger.skin(on: today - 1) == .orange)
        #expect(ledger.pastSkins == [PastSkin(until: today, choice: .fixed(.orange)),
                                     PastSkin(until: today + 3, choice: .fixed(.sheep))])
    }

    @Test func overspendingRunsThroughLaterDaysAndPastPayday() {
        let eve = Day(2026, 12, 30)
        var ledger = makeLedger(today: eve)
        let taken = ledger.spend(30, today: eve, at: now)
        #expect(taken.count == 30)
        #expect(ledger.left(on: eve) == 0)
        #expect(ledger.left(on: Day(2026, 12, 31)) == 0)
        #expect(ledger.left(on: Day(2027, 1, 1)) == 0)
        #expect(ledger.left(on: Day(2027, 1, 2)) == 6)
        // 到了第二天，那天已经没有了，接着动后面的。
        #expect(ledger.openDay(today: Day(2026, 12, 31)) == Day(2027, 1, 2))
    }

    @Test func pastDaysAreLocked() {
        var ledger = makeLedger()
        ledger.spend(2, today: today, at: now)
        #expect(ledger.putBack(Slot(today, 0), today: today + 1) == false)
        #expect(ledger.spend(Slot(today, 5), today: today + 1, at: now) == false)
        #expect(ledger.savedPortions(on: today, today: today) == nil)
        #expect(ledger.savedPortions(on: today, today: today + 1) == 7)
        #expect(ledger.savedPortions(on: today - 1, today: today) == nil)
        #expect(ledger.lastSpent(today: today + 1) == nil)
    }

    @Test func lastSpentIsTheNewestOne() {
        var ledger = makeLedger()
        ledger.spend(Slot(today, 7), today: today, at: now)
        ledger.spend(Slot(today, 2), today: today, at: now.addingTimeInterval(5))
        #expect(ledger.lastSpent(today: today) == Slot(today, 2))
    }

    /// 回退是倒着来的：同一刻连着花掉几份、一直花到明天，也按花的先后一份一份退回来。
    @Test func undoWalksBackInTheOrderThingsWereSpent() {
        var ledger = makeLedger(makePlan(count: 4))
        let order = [Slot(today, 3), Slot(today, 0), Slot(today, 2), Slot(today, 1), Slot(today + 1, 2), Slot(today + 1, 0)]
        #expect(order.count { ledger.spend($0, today: today, at: now) } == order.count)
        let returned = order.map { _ in ledger.undo(today: today) }
        #expect(returned == order.reversed().map(Ledger.Step.spend))
        let more = ledger.undo(today: today)
        #expect(more == nil)
        #expect(ledger.spent.isEmpty)
        // 过去的日子锁定，退不回去。
        ledger.spend(2, today: today, at: now)
        let locked = ledger.undo(today: today + 1)
        #expect(locked == nil)
        #expect(ledger.left(on: today) == 2)
    }

    @Test func newPlanStartsAfterTheLastTouchedDay() {
        var ledger = makeLedger()
        ledger.adopt(makePlan(count: 3), today: today)
        #expect(ledger.plans.count == 1)
        #expect(ledger.portions(on: today) == 3)

        ledger.spend(4, today: today, at: now) // 今天 3 份加明天 1 份
        ledger.adopt(makePlan(count: 9), today: today)
        #expect(ledger.plans.last?.from == today + 2)
        #expect(ledger.portions(on: today) == 3)
        #expect(ledger.left(on: today + 1) == 2)
        #expect(ledger.portions(on: today + 2) == 9)
        // 再改一次，替换掉还没生效的那个。
        ledger.adopt(makePlan(count: 4), today: today)
        #expect(ledger.plans.count == 2)
        #expect(ledger.portions(on: today + 2) == 4)
    }

    @Test func nothingWorksBeforeSetup() {
        var ledger = Ledger()
        #expect(ledger.spend(3, today: today, at: now).isEmpty)
        #expect(ledger.openDay(today: today) == nil)
        #expect(ledger == Ledger())
        #expect(ledger.saved(before: today).amount == 0)
    }

    /// 存下多少是一段一段算的，从哪天算到哪天，都要和一天一天加起来一样。中间换过几次分法，也有旧的「一份多少钱」。
    @Test func savedMatchesAddingUpDayByDay() {
        let first = Day(2026, 1, 20)
        var ledger = Ledger(), random = SplitMix(state: 3)
        for offset in 0..<150 {
            let today = first + offset
            switch offset {
            case 0: ledger.adopt(makePlan(payday: 31, count: 7), today: today)
            case 40: ledger.adopt(makePlan(4500, payday: 10, split: .amount(23)), today: today)
            case 97: ledger.adopt(makePlan(8000, payday: 10, count: 4), today: today)
            default: break
            }
            ledger.spend(Int.random(in: 0...9, using: &random), today: today, at: now)
        }
        for start in [nil, first - 5, first, first + 39, first + 40, first + 41, first + 100] {
            for end in [first - 1, first, first + 1, first + 12, first + 40, first + 45, first + 98, first + 150] {
                var portions = 0, amount: Decimal = 0, day = max(first, start ?? first)
                while day < end {
                    portions += ledger.left(on: day)
                    // 零头攒到月底（那种分法这个月管的最后一天），跟着那天剩下的份走；分不出份的日子只能算存下。
                    amount += ledger.leftAmount(on: day) + (ledger.portions(on: day) == 0 ? ledger.change(on: day) : 0)
                    day = day + 1
                }
                let saved = ledger.saved(since: start, before: end)
                #expect(saved.portions == portions)
                #expect(abs(NSDecimalNumber(decimal: saved.amount - amount).doubleValue) < 0.000001)
            }
        }
    }

    /// 随便操作一年，花掉 + 存下 + 剩余始终等于总额。
    @Test(arguments: 1...12) func moneyIsConserved(seed: Int) {
        var random = SplitMix(state: UInt64(seed))
        let first = Day(2026, 12, 1)
        var ledger = makeLedger(makePlan(payday: seed * 2 + 5), today: first)
        for offset in 0..<400 {
            let today = first + offset
            for _ in 0..<Int.random(in: 0...6, using: &random) {
                switch Int.random(in: 0...9, using: &random) {
                case 0...6: ledger.spend(Int.random(in: 1...6, using: &random), today: today, at: now)
                case 7...8: if let slot = ledger.lastSpent(today: today) { ledger.putBack(slot, today: today) }
                default:
                    let amount = Decimal(Int.random(in: 1000...20000, using: &random))
                    let count = Int.random(in: Plan.portionRange, using: &random)
                    ledger.adopt(makePlan(amount, payday: seed * 2 + 5, count: count), today: today)
                }
            }
        }
        let end = first + 400
        var given: Decimal = 0, used: Decimal = 0
        for offset in 0..<400 {
            let day = first + offset, plan = ledger.plan(on: day)!
            // 每天给的是几份乘一份的钱，零头攒到月底那天给（最后一段的月底还没到，那几天的零头也还没给）。
            given += Decimal(plan.portions(on: day)) * plan.portion(on: day) + ledger.change(on: day)
            used += ledger.amount(of: ledger.spentIndexes(on: day).map { Slot(day, $0) })
            // 每天的份数一旦动过就不变，花掉的序号不会超出当天份数。
            #expect(ledger.spentIndexes(on: day).count == ledger.spent[day]?.count ?? 0)
        }
        let gap = given - used - ledger.saved(before: end).amount
        #expect(abs(NSDecimalNumber(decimal: gap).doubleValue) < 0.000001)
    }
}

@Suite struct SkinTests {
    @Test func dailySkinNeverRepeatsTwoDaysInARow() {
        var seen: [SkinID: Int] = [:]
        for offset in -50..<2000 {
            let day = Day(2026, 12, 16) + offset
            let skin = SkinChoice.daily.skin(on: day)
            #expect(skin != SkinChoice.daily.skin(on: day + 1), "\(day)")
            seen[skin, default: 0] += 1
        }
        // 加了新皮肤却没让它一起轮（`SkinChoice.eras`），这里会少一种。
        #expect(seen.count == SkinID.allCases.count)
        #expect(seen.values.min()! > 120)
    }

    /// 换版本后同一天的皮肤不能变，否则 App 和还没刷新的小组件会对不上。
    @Test func dailySkinIsStable() {
        let week = (0..<6).map { SkinChoice.daily.skin(on: Day(2026, 12, 16) + $0).rawValue }
        #expect(week == ["pomegranate", "blueberry", "orange", "strawberry", "cash", "strawberry"])
        // 12 月 24 日起三天里每天多三种，30 日起再多一种，最后是十六天一轮。之前的日子不变。
        #expect(SkinChoice.daily.skin(on: Day(2026, 12, 24)) == .koi && SkinChoice.daily.skin(on: Day(2026, 12, 25)) == .penguin)
        #expect(SkinChoice.daily.skin(on: Day(2026, 12, 26)) == .capybara && SkinChoice.daily.skin(on: Day(2026, 12, 27)) == .koi)
        #expect(SkinChoice.daily.skin(on: Day(2026, 12, 28)) == .strawberry && SkinChoice.daily.skin(on: Day(2026, 12, 29)) == .hedgehog)
        let later = (0..<16).map { SkinChoice.daily.skin(on: Day(2026, 12, 30) + $0).rawValue }
        #expect(later == ["koi", "hedgehog", "strawberry", "piggy", "cash", "chocolate", "blueberry", "capybara", "balloon", "pomegranate", "crab", "orange", "jellyfish", "penguin", "sheep", "flower"])
        #expect(Set(later).count == 16)
        for day in [Day(2026, 12, 24), Day(2026, 12, 25), Day(2026, 12, 26), Day(2026, 12, 30)] { #expect(SkinChoice.daily.skin(on: day - 1) != SkinChoice.daily.skin(on: day)) }
        #expect(SkinChoice.fixed(.cash).skin(on: Day(2026, 12, 16)) == .cash)
    }
}

private extension Ledger {
    /// 圆圈拆成 [还剩, 一共]，方便比较。
    func ringParts(_ day: Day, _ today: Day) -> [Int]? {
        ring(on: day, today: today).map { [$0.left, $0.whole] }
    }
}

@Suite struct CurrencyTests {
    let today = Day(2026, 12, 16)

    @Test func changingTheCurrencyRelabelsEveryPlanWithoutConverting() {
        var ledger = makeLedger(today: today)
        ledger.spend(2, today: today, at: now)
        ledger.adopt(makePlan(count: 3), today: today)
        #expect(ledger.plans.count == 2)
        let before = ledger.leftAmount(on: today)

        ledger.use(currency: "USD")
        #expect(ledger.currency == "USD")
        #expect(ledger.plans.allSatisfy { $0.currency == "USD" })
        #expect(ledger.leftAmount(on: today) == before)
        #expect(ledger.left(on: today) == 7)
    }

    @Test func aNewPlanKeepsTheChosenCurrency() {
        var ledger = makeLedger(today: today)
        ledger.use(currency: "HKD")
        ledger.adopt(makePlan(count: 5), today: today) // makePlan 写的是 CNY
        #expect(ledger.currency == "HKD")
        #expect(ledger.plans.allSatisfy { $0.currency == "HKD" })
    }

    @Test func noCurrencyBeforeSetup() {
        var ledger = Ledger()
        #expect(ledger.currency == nil)
        ledger.use(currency: "USD")
        #expect(ledger == Ledger())
    }
}

/// 一次花钱常常要连着点好几份：离上一份不到一分钟就算同一次。
@Suite struct PurchaseTests {
    let today = Day(2026, 12, 16)

    @Test func tapsCloseTogetherAreOnePurchase() {
        var ledger = makeLedger(today: today)
        for (index, second) in [0, 5, 40, 200].enumerated() {
            ledger.spend(Slot(today, index), today: today, at: now.addingTimeInterval(Double(second)))
        }
        let purchases = ledger.purchases(on: today)
        #expect(purchases.map(\.slots) == [[Slot(today, 0), Slot(today, 1), Slot(today, 2)], [Slot(today, 3)]])
        #expect(purchases.first?.start == now)
        #expect(purchases.map { ledger.amount(of: $0.slots) } == [63, 21])
        #expect(ledger.purchases(on: today + 1).isEmpty)

        #expect(ledger.currentPurchase(today: today, now: now.addingTimeInterval(210))?.slots == [Slot(today, 3)])
        // 最后一份过了一分钟，这一次就算完了。
        #expect(ledger.currentPurchase(today: today, now: now.addingTimeInterval(260)) == nil)
    }

    @Test func undoTakesPortionsOutOfThisPurchase() {
        var ledger = makeLedger(today: today)
        ledger.spend(1, today: today, at: now)
        ledger.spend(3, today: today, at: now.addingTimeInterval(300))
        let later = now.addingTimeInterval(310)
        #expect(ledger.currentPurchase(today: today, now: later).map { ledger.amount(of: $0.slots) } == 63)
        ledger.undo(today: today)
        #expect(ledger.currentPurchase(today: today, now: later).map { ledger.amount(of: $0.slots) } == 42)
        ledger.undo(today: today)
        ledger.undo(today: today)
        // 这一次全退完了；更早的那一次早就过了，不会冒出来。
        #expect(ledger.currentPurchase(today: today, now: later) == nil)
        #expect(ledger.purchases(on: today).count == 1)
    }

    /// 连着点到了明天：这一次一直算到明天的份，每份按它那天的钱算。
    @Test func aPurchaseCanRunIntoTheNextPeriod() {
        let today = Day(2026, 11, 30)
        var ledger = makeLedger(makePlan(count: 4), today: today)
        ledger.spend(6, today: today, at: now)
        let purchase = ledger.currentPurchase(today: today, now: now.addingTimeInterval(1))
        #expect(purchase?.slots.count == 6)
        // 11 月 30 天，一份 ¥50；12 月 31 天，一份 ¥48。
        // 期望值先算成 Decimal：直接写 `== 4 * 50 + 2 * 48`，#expect 拆开算式显示每一步时推断错了类型，296 和 296 比不出相等（12-19 查过，钱是对的）。
        #expect(purchase.map { ledger.amount(of: $0.slots) } == Decimal(4 * 50 + 2 * 48))
        #expect(ledger.purchases(on: today + 1).map(\.slots) == [[Slot(today + 1, 0), Slot(today + 1, 1)]])
    }
}

/// 不等零点，提前把今天剩下的存下。
@Suite struct CloseEarlyTests {
    let today = Day(2026, 12, 16)

    @Test func closingSavesTheRestAndLocksToday() {
        var ledger = makeLedger(today: today)
        ledger.spend(2, today: today, at: now)
        let each = ledger.plan(on: today)!.portion(on: today)
        #expect(ledger.canCloseEarly(today: today))
        #expect(ledger.closeEarly(today: today, at: now) == 7)
        #expect(ledger.isClosedEarly(today))
        // 剩下的还在账上，只是不能再花：算存下，今天能花的是 0。
        #expect(ledger.left(on: today) == 7)
        #expect(ledger.usable(on: today) == 0)
        #expect(ledger.leftAmount(on: today) == 0)
        #expect(ledger.savedPortions(on: today, today: today) == 7)
        #expect(ledger.savedEnd(today: today) == today + 1)
        #expect(ledger.saved(before: ledger.savedEnd(today: today)).portions == 7)
        #expect(ledger.saved(before: today).portions == 0)
        // 今天不能再花，也不能再存一次；放回也不行，要用回退。
        #expect(ledger.spend(Slot(today, 5), today: today, at: now) == false)
        #expect(ledger.closeEarly(today: today, at: now) == 0)
        #expect(ledger.putBack(Slot(today, 0), today: today) == false)
        // 接着轮到明天。
        #expect(ledger.openDay(today: today) == today + 1)
        #expect(ledger.spend(1, today: today, at: now) == [Slot(today + 1, 0)])
        #expect(ledger.borrowed(today: today) == 1)
        // 到了第二天，那天照样是存下的 7 份，和零点结算的一样。
        #expect(ledger.savedPortions(on: today, today: today + 1) == 7)
        #expect(ledger.saved(before: today + 1).amount == each * 7, "不是月底，没有零头")
    }

    /// 晚上提醒照这个排：还剩钱的日子和剩多少。提前存下的今天、被提前用光的明天不提醒。
    @Test func leftoversAreTheDaysWithMoneyStillToSpend() {
        var ledger = makeLedger(today: today)
        let each = ledger.plan(on: today)!.portion(on: today)
        ledger.spend(2, today: today, at: now)
        #expect(ledger.leftovers(from: today, count: 3).map(\.day) == [today, today + 1, today + 2])
        #expect(ledger.leftovers(from: today, count: 1).first?.amount == each * 7)
        ledger.closeEarly(today: today, at: now)
        ledger.spend(9, today: today, at: now)
        ledger.spend(3, today: today, at: now)
        let left = ledger.leftovers(from: today, count: 3)
        #expect(left.map(\.day) == [today + 2])
        #expect(left.first?.amount == ledger.plan(on: today + 2)!.portion(on: today + 2) * 6)
        #expect(ledger.leftovers(from: today, count: 0).isEmpty)
    }

    @Test func nothingLeftMeansNothingToClose() {
        var ledger = makeLedger(today: today)
        ledger.spend(9, today: today, at: now)
        #expect(!ledger.canCloseEarly(today: today))
        #expect(ledger.closeEarly(today: today, at: now) == 0)
        #expect(!ledger.isClosedEarly(today))
        // 还没有分法时也不行。
        var empty = Ledger()
        #expect(empty.closeEarly(today: today, at: now) == 0)
    }

    /// 刚存下的取得回来，取回来以后不接着退存下之前花的：那是更早的一件事（12-25 Feong）。
    @Test func undoTakesTheSavingBackAndStopsThere() {
        var ledger = makeLedger(today: today)
        ledger.spend(Slot(today, 3), today: today, at: now)
        ledger.closeEarly(today: today, at: now)
        #expect(ledger.lastStep(today: today) == .close(today))
        #expect(ledger.undo(today: today, at: now.addingTimeInterval(2)) == .close(today))
        #expect(!ledger.isClosedEarly(today))
        #expect(ledger.closedEarly == nil)
        #expect(ledger.openDay(today: today) == today)
        #expect(ledger.usable(on: today) == 8)
        #expect(!ledger.canUndo(today: today, now: now.addingTimeInterval(3)))
        #expect(ledger.undo(today: today, at: now.addingTimeInterval(3)) == nil)
        #expect(ledger.usable(on: today) == 8)
    }

    /// 存下以后又用了明天的：退的是明天的，今天存下的就定了。
    @Test func spendingAfterwardsSettlesTheSaving() {
        var ledger = makeLedger(today: today)
        ledger.closeEarly(today: today, at: now)
        ledger.spend(2, today: today, at: now)
        #expect(ledger.undo(today: today, at: now.addingTimeInterval(2)) == .spend(Slot(today + 1, 1)))
        #expect(ledger.undo(today: today, at: now.addingTimeInterval(3)) == .spend(Slot(today + 1, 0)))
        #expect(ledger.lastStep(today: today) == nil)
        #expect(ledger.undo(today: today, at: now.addingTimeInterval(4)) == nil)
        #expect(ledger.isClosedEarly(today))
    }

    /// 提前用了明天的还没退回时，不能直接把今天取回来：今天又能花了，明天的就成了跳着花的。
    @Test func reopeningWaitsForLaterDays() {
        var ledger = makeLedger(today: today)
        ledger.closeEarly(today: today, at: now)
        ledger.spend(1, today: today, at: now)
        #expect(ledger.reopen(today: today) == false)
        #expect(ledger.isClosedEarly(today))
        // 过去的日子锁定：到了第二天就取不回来了。
        #expect(ledger.undo(today: today + 1) == .spend(Slot(today + 1, 0)))
        #expect(ledger.undo(today: today + 1) == nil)
        #expect(ledger.isClosedEarly(today))
    }

    /// 零点结算的动画不再播提前存下的那几天。
    @Test func earlyDaysAreKnownToTheMidnightSettle() {
        var ledger = makeLedger(today: today - 2)
        ledger.spend(4, today: today - 2, at: now)
        ledger.closeEarly(today: today - 1, at: now)
        let plan = ledger.plan(on: today)!
        let early = ledger.closedEarlySaving(since: today - 2, before: today)
        #expect(early.portions == 9)
        #expect(early.amount == plan.portion(on: today - 1) * 9)
        #expect(ledger.saved(since: today - 2, before: today).portions - early.portions == 5)
        #expect(ledger.closedEarlySaving(since: today, before: today + 1).portions == 0)
    }

    /// 提前存下也算动过今天，改分法从明天起。
    @Test func aNewPlanStartsAfterAClosedDay() {
        var ledger = makeLedger(today: today)
        ledger.closeEarly(today: today, at: now)
        #expect(ledger.nextPlanStart(today: today) == today + 1)
        ledger.adopt(makePlan(count: 3), today: today)
        #expect(ledger.portions(on: today) == 9)
        #expect(ledger.savedPortions(on: today, today: today) == 9)
    }
}

/// 每份都是整数，每天除不尽的零头攒到这个月的最后一天，并进那天的最后一份（12-21 Feong）。
/// 没有单独的零头，存下的钱和罐子里的份数总对得上。
@Suite struct ChangeTests {
    /// 12 月 6000 块 31 天，9 份每份 21，一天剩约 4.548，一个月攒下约 141。
    let first = Day(2026, 12, 1), last = Day(2026, 12, 31)

    private func near(_ a: Decimal, _ b: Decimal) -> Bool {
        abs(NSDecimalNumber(decimal: a - b).doubleValue) < 0.0001
    }

    @Test func onlyTheLastDayOfTheMonthCarriesTheChange() {
        let ledger = makeLedger(today: first)
        #expect(ledger.change(on: Day(2026, 12, 16)) == 0)
        #expect(ledger.leftAmount(on: Day(2026, 12, 16)) == 189)
        #expect(ledger.nextPortion(on: Day(2026, 12, 16)) == 21)
        #expect(near(ledger.change(on: last), 141))
        #expect(near(ledger.leftAmount(on: last), 189 + 141))
        // 一个月给的加起来正好是这个月的钱。
        let month = ledger.month(of: first, today: first)
        #expect(near(month.reduce(0) { $0 + $1.allowance }, 6000))
    }

    @Test func theLastPortionOfTheMonthIsTheBigOne() {
        var ledger = makeLedger(today: first)
        ledger.spend(8, today: last, at: now)
        #expect(near(ledger.nextPortion(on: last), 21 + 141))
        // 先点的哪一格都一样：把那天花完的那一份含零头。
        let closing = ledger.spend(1, today: last, at: now.addingTimeInterval(5))
        #expect(near(ledger.amount(of: closing), 21 + 141))
        #expect(ledger.amount(of: Slot(last, 0)) == 21)
        #expect(ledger.nextPortion(on: last) == 0)
        // 放回最后那份，零头回到剩下的里面。
        ledger.undo(today: last)
        #expect(ledger.amount(of: Slot(last, 0)) == 21)
        #expect(near(ledger.leftAmount(on: last), 21 + 141))
    }

    /// 原来零头每天直接算存下：份全花完了，存放处还写着几块钱，罐子却是空的。
    @Test func daysThatWereAllSpentSaveNothing() {
        var ledger = makeLedger(today: first)
        for day in 0..<31 { ledger.spend(9, today: first + day, at: now) }
        #expect(ledger.saved(before: last + 1).portions == 0)
        #expect(ledger.saved(before: last + 1).amount == 0)
        // 月底留一份：存下的就是这一份，含这个月的零头。
        var kept = makeLedger(today: first)
        kept.spend(8, today: last, at: now)
        #expect(kept.saved(since: last, before: last + 1).portions == 1)
        #expect(near(kept.saved(since: last, before: last + 1).amount, 21 + 141))
        #expect(near(kept.saved(before: last).amount, 189 * 30))
    }

    /// 月中改了分法：旧分法那几天的零头放在它管的最后一天，新分法的攒到月底。
    @Test func aNewPlanMidMonthSplitsTheChange() {
        var ledger = makeLedger(today: first)
        let today = Day(2026, 12, 16)
        ledger.adopt(makePlan(count: 4), today: today)
        let old = makePlan().change(on: today), new = makePlan(count: 4).change(on: today)
        #expect(near(ledger.change(on: today - 1), Decimal(15) * old))
        #expect(near(ledger.change(on: last), Decimal(16) * new))
        #expect(ledger.change(on: today) == 0)
    }

    /// 点进去什么都没改就点「改好了」，或者改了又改回来：接着用原来的分法，今天的钱、存下的钱都不变。
    /// 原来会另起一段，这个月攒的零头提前落在它管的最后一天，今天平白多出几十块（12-25）。
    @Test(arguments: [false, true]) func savingTheSamePlanChangesNothing(touched: Bool) {
        var ledger = makeLedger(today: first)
        let today = Day(2026, 12, 16)
        ledger.spend(4, today: today - 1, at: (today - 1).start().addingTimeInterval(3600 * 12))
        if touched { ledger.spend(2, today: today, at: today.start().addingTimeInterval(3600 * 12)) }
        let before = ledger
        // 设置页存的都是一个数：先留出来的已经减掉了。
        let same = Plan(from: today, income: 6000, reserved: 0, payday: 1, split: .count(9), currency: "CNY")
        ledger.adopt(same, today: today)
        #expect(ledger == before)

        ledger.adopt(makePlan(count: 4), today: today)
        #expect(ledger.plans.count == 2)
        ledger.adopt(same, today: today)
        #expect(ledger == before)
        #expect(ledger.leftAmount(on: today) == Decimal(touched ? 7 : 9) * 21)
        #expect(ledger.saved(before: today).amount == before.saved(before: today).amount)
    }
}

/// 设置不再问几号发工资，新分法都从 1 号算。以前按别的发薪日分的旧账，过去的日子照旧，改过以后从生效那天起按自然月算。
@Suite struct MonthStartTests {
    @Test func anOldPaydayGivesWayToTheFirstOfTheMonth() {
        let today = Day(2026, 12, 18)
        var ledger = makeLedger(makePlan(6200, payday: 15), today: Day(2026, 12, 1))
        // 发薪日 15 号：11-15 到 12-14 是 30 天。
        #expect(ledger.plan(on: Day(2026, 12, 10))?.dailyAmount(on: Day(2026, 12, 10)) == Decimal(6200) / 30)

        let plan = Plan(from: today, income: 6200, reserved: 0, payday: 1, split: .count(9), currency: "CNY")
        ledger.adopt(plan, today: today)
        // 过去的日子还按 15 号算。
        #expect(ledger.plan(on: Day(2026, 12, 10))?.payday == 15)
        // 从今天起按 12 月 31 天算。
        #expect(ledger.plan(on: today)?.dailyAmount(on: today) == 200)
        #expect(ledger.plan(on: Day(2027, 2, 3))?.dailyAmount(on: Day(2027, 2, 3)) == Decimal(6200) / 28)
    }
}

/// 回退按钮只在刚动过账的十秒里出现，过了很久再点到多半是误触（12-21 Feong）。
@Suite struct UndoWindowTests {
    let today = Day(2026, 12, 16)
    let window = Ledger.undoWindow

    @Test func theButtonStaysOnlyForAMomentAfterSpending() {
        var ledger = makeLedger(today: today)
        #expect(ledger.undoEnds(today: today) == nil, "还没花过，没有可退的")
        #expect(!ledger.canUndo(today: today, now: now))
        ledger.spend(1, today: today, at: now)
        #expect(ledger.canUndo(today: today, now: now))
        #expect(ledger.canUndo(today: today, now: now.addingTimeInterval(window - 1)))
        #expect(!ledger.canUndo(today: today, now: now.addingTimeInterval(window + 1)), "过了十秒收起来")
        // 过了很久又花一份，从这一份重新算。
        let later = now.addingTimeInterval(3600)
        ledger.spend(1, today: today, at: later)
        #expect(ledger.canUndo(today: today, now: later.addingTimeInterval(1)))
    }

    /// 退过一步以后再留十秒，连着点能把刚花的这几份退完；哪怕前面那几份已经是十几秒以前花的。
    @Test func undoingKeepsTheButtonForTheNextOne() {
        var ledger = makeLedger(today: today)
        ledger.spend(2, today: today, at: now)
        let later = now.addingTimeInterval(5)
        ledger.spend(1, today: today, at: later)
        let undoAt = later.addingTimeInterval(8)
        #expect(ledger.undo(today: today, at: undoAt) == .spend(Slot(today, 2)))
        #expect(ledger.lastUndo == undoAt)
        #expect(ledger.canUndo(today: today, now: undoAt.addingTimeInterval(window - 1)), "前面两份是 13 秒前花的，刚退过还在")
        #expect(!ledger.canUndo(today: today, now: undoAt.addingTimeInterval(window + 1)))
        // 没有可退的了，退不成也不记时刻。
        ledger.undo(today: today, at: undoAt.addingTimeInterval(1))
        ledger.undo(today: today, at: undoAt.addingTimeInterval(2))
        let last = ledger.lastUndo
        #expect(ledger.undo(today: today, at: undoAt.addingTimeInterval(3)) == nil)
        #expect(ledger.lastUndo == last)
        #expect(ledger.undoEnds(today: today) == nil)
    }

    /// App 里离开过今天这一页，按钮提早收起来了：前面的马上就定，不用等到十秒。同一刻接着花，也只退得到后来这几份。
    @Test func lettingGoEarlySettlesWhatCameBefore() {
        var ledger = makeLedger(today: today)
        ledger.spend(2, today: today, at: now)
        let back = now.addingTimeInterval(3)
        ledger.settle(today: today, at: back)
        #expect(ledger.undoEnds(today: today) == nil)
        #expect(!ledger.canUndo(today: today, now: back))
        #expect(ledger.undo(today: today, at: back) == nil)
        ledger.spend(2, today: today, at: back)
        #expect(ledger.undo(today: today, at: back) == .spend(Slot(today, 3)))
        #expect(ledger.undo(today: today, at: back) == .spend(Slot(today, 2)))
        #expect(ledger.undo(today: today, at: back) == nil)
        #expect(ledger.left(on: today) == 7, "离开之前花的两份还花着")
    }

    /// 只退刚花的这几份，退完按钮就收起来，更早的一次碰不到（12-25 Feong：「这个按钮能一直点，把之前的消费也撤销」）。
    @Test func undoNeverReachesThePurchaseBefore() {
        var ledger = makeLedger(today: today)
        ledger.spend(2, today: today, at: now)
        let later = now.addingTimeInterval(3600)
        ledger.spend(3, today: today, at: later)
        for left in 5...7 {
            #expect(ledger.canUndo(today: today, now: later.addingTimeInterval(5)))
            ledger.undo(today: today, at: later.addingTimeInterval(5))
            #expect(ledger.left(on: today) == left)
        }
        #expect(ledger.lastStep(today: today) == nil)
        #expect(ledger.undoEnds(today: today) == nil)
        #expect(!ledger.canUndo(today: today, now: later.addingTimeInterval(6)))
        // 小组件上的按钮还没收起来时也点得下去：什么都不做。
        let before = ledger
        #expect(ledger.undo(today: today, at: later.addingTimeInterval(6)) == nil)
        #expect(ledger == before)
        #expect(ledger.spentIndexes(on: today) == [0, 1])
        // 再花一份，按钮又出来，还是只退得到这一份。
        ledger.spend(1, today: today, at: later.addingTimeInterval(8))
        #expect(ledger.undo(today: today, at: later.addingTimeInterval(9)) == .spend(Slot(today, 2)))
        #expect(ledger.undo(today: today, at: later.addingTimeInterval(10)) == nil)
        #expect(ledger.left(on: today) == 7)
    }

    /// 按钮收起来过，前面的就定了：十几秒以后又花一份，虽然还算同一次（不到一分钟），也退不到前面那份。
    @Test func whatTheButtonLetGoOfStaysSpent() {
        var ledger = makeLedger(today: today)
        ledger.spend(1, today: today, at: now)
        let later = now.addingTimeInterval(window + 2)
        ledger.spend(1, today: today, at: later)
        #expect(ledger.currentPurchase(today: today, now: later)?.slots.count == 2)
        #expect(ledger.undo(today: today, at: later.addingTimeInterval(1)) == .spend(Slot(today, 1)))
        #expect(ledger.undo(today: today, at: later.addingTimeInterval(2)) == nil)
        #expect(ledger.left(on: today) == 8)
    }

    /// 按钮一直在，就一直是同一件：退掉一份又花一份，照样能退到头。
    @Test func aButtonThatNeverLeftCoversEverythingSinceItCame() {
        var ledger = makeLedger(today: today)
        ledger.spend(1, today: today, at: now)
        ledger.spend(1, today: today, at: now.addingTimeInterval(8))
        ledger.undo(today: today, at: now.addingTimeInterval(16))
        ledger.spend(1, today: today, at: now.addingTimeInterval(24))
        #expect(ledger.undo(today: today, at: now.addingTimeInterval(26)) == .spend(Slot(today, 1)))
        #expect(ledger.undo(today: today, at: now.addingTimeInterval(28)) == .spend(Slot(today, 0)))
        #expect(ledger.undo(today: today, at: now.addingTimeInterval(30)) == nil)
    }

    /// 靠一份一份地退，按钮能留很久：隔了一分钟再花的已经是下一次了，按钮还在也只退这一次。
    @Test func aNewPurchaseStartsOverEvenWhileTheButtonStays() {
        var ledger = makeLedger(today: today)
        ledger.spend(9, today: today, at: now)
        for turn in 1...7 { ledger.undo(today: today, at: now.addingTimeInterval(Double(turn) * 9)) }
        let later = now.addingTimeInterval(66)
        #expect(ledger.canUndo(today: today, now: later))
        ledger.spend(1, today: today, at: later)
        #expect(ledger.currentPurchase(today: today, now: later)?.slots.count == 1)
        #expect(ledger.undo(today: today, at: later.addingTimeInterval(1)) == .spend(Slot(today, 2)))
        #expect(ledger.undo(today: today, at: later.addingTimeInterval(2)) == nil)
        #expect(ledger.left(on: today) == 7)
    }

    /// 记了标签这一次就算记完，马上接着花的是下一次，只退得到下一次。没有接着花，记过标签的这一次照样能退完。
    @Test func aTagSettlesWhatCameBefore() {
        var ledger = makeLedger(today: today)
        ledger.spend(2, today: today, at: now)
        ledger.mark(ledger.currentPurchase(today: today, now: now.addingTimeInterval(1))!, as: "meal")
        var next = ledger
        next.spend(1, today: today, at: now.addingTimeInterval(3))
        #expect(next.undo(today: today, at: now.addingTimeInterval(4)) == .spend(Slot(today, 2)))
        #expect(next.undo(today: today, at: now.addingTimeInterval(5)) == nil)
        #expect(next.left(on: today) == 7)

        #expect(ledger.undo(today: today, at: now.addingTimeInterval(4)) == .spend(Slot(today, 1)))
        #expect(ledger.undo(today: today, at: now.addingTimeInterval(5)) == .spend(Slot(today, 0)))
        #expect(ledger.spent.isEmpty)
        #expect(ledger.marks == nil, "一份都不剩，标签也没了")
    }

    /// 退了一份，剩下的从板子上点空位放回去：这一次没有了，按钮跟着收起来，不轮到更早的那一次。
    @Test func puttingTheRestBackByHandEndsItToo() {
        var ledger = makeLedger(today: today)
        ledger.spend(2, today: today, at: now)
        let later = now.addingTimeInterval(600)
        ledger.spend(2, today: today, at: later)
        ledger.undo(today: today, at: later.addingTimeInterval(3))
        #expect(ledger.canUndo(today: today, now: later.addingTimeInterval(4)))
        ledger.putBack(Slot(today, 2), today: today)
        #expect(ledger.left(on: today) == 7)
        #expect(!ledger.canUndo(today: today, now: later.addingTimeInterval(4)))
        #expect(ledger.undo(today: today, at: later.addingTimeInterval(4)) == nil)
        #expect(ledger.left(on: today) == 7)
    }

    /// 提前存下也一样：刚存下的十秒里能取回来，过了就收起来。
    @Test func savingEarlyCountsAsAStep() {
        var ledger = makeLedger(today: today)
        ledger.closeEarly(today: today, at: now)
        #expect(ledger.lastStep(today: today) == .close(today))
        #expect(ledger.canUndo(today: today, now: now.addingTimeInterval(window - 1)))
        #expect(!ledger.canUndo(today: today, now: now.addingTimeInterval(window + 1)))
    }

    /// 旧账本里没有最近一次回退的时刻，也没有按钮管到哪一刻，照样读得进来。
    @Test func oldLedgersStillDecode() throws {
        var ledger = makeLedger(today: today)
        ledger.spend(1, today: today, at: now)
        let data = try JSONEncoder().encode(ledger)
        #expect(!String(decoding: data, as: UTF8.self).contains("lastUndo"))
        ledger.undo(today: today, at: now)
        let back = try JSONDecoder().decode(Ledger.self, from: JSONEncoder().encode(ledger))
        #expect(back.lastUndo == now)
        var fields = try #require(JSONSerialization.jsonObject(with: data) as? [String: Any])
        #expect(fields.removeValue(forKey: "undoFrom") != nil)
        var old = try JSONDecoder().decode(Ledger.self, from: JSONSerialization.data(withJSONObject: fields))
        #expect(old.undoFrom == nil)
        #expect(old.undo(today: today, at: now) == .spend(Slot(today, 0)))
    }
}
