import Foundation
import Testing
@testable import BiteCore

/// 消费标签（12-23 Feong）。
@Suite struct TagTests {
    let today = Day(2026, 12, 23)
    let utc = TimeZone(identifier: "UTC")!
    private var noon: Date { today.start(in: utc).addingTimeInterval(12 * 3600) }
    private func after(_ seconds: Double) -> Date { noon.addingTimeInterval(seconds) }
    private func made(_ ledger: Ledger) -> [String] {
        ledger.purchases(madeOn: today, in: utc).map { "\($0.slots.count) \($0.tag ?? "-")" }
    }

    @Test func startsWithTheFivePresets() {
        let ledger = makeLedger(today: today)
        #expect(ledger.tagChoices.map(\.id) == ["meal", "grocery", "shopping", "transport", "fun"])
        #expect(ledger.tags == nil, "没动过就不往账本里写")
    }

    /// 选了标签这一次就记完了：接着点的是下一次，隔得再近也不并进来。
    @Test func aTagClosesThePurchase() {
        var ledger = makeLedger(today: today)
        ledger.spend(3, today: today, at: noon)
        ledger.mark(ledger.currentPurchase(today: today, now: after(2), in: utc)!, as: "meal")
        #expect(ledger.currentPurchase(today: today, now: after(3), in: utc)?.tag == "meal")
        ledger.spend(2, today: today, at: after(5))
        #expect(made(ledger) == ["3 meal", "2 -"])
        #expect(ledger.currentPurchase(today: today, now: after(6), in: utc)?.slots.count == 2)
        // 同一个标签连着记两次，也是两次。
        ledger.mark(ledger.currentPurchase(today: today, now: after(6), in: utc)!, as: "meal")
        #expect(made(ledger) == ["3 meal", "2 meal"])
        // 换一个，再拿掉：还是单独一次，不会和前面的并起来。
        ledger.mark(ledger.purchases(madeOn: today, in: utc)[1], as: "fun")
        #expect(made(ledger) == ["3 meal", "2 fun"])
        ledger.mark(ledger.purchases(madeOn: today, in: utc)[1], as: nil)
        #expect(made(ledger) == ["3 meal", "2 -"])
    }

    /// 放回、回退、退款少了几份，标签跟着剩下的；全没了标签也没了，再花的是新的一次。
    @Test func theTagFollowsWhatIsLeft() {
        var ledger = makeLedger(today: today)
        ledger.spend(3, today: today, at: noon)
        ledger.mark(ledger.purchases(madeOn: today, in: utc)[0], as: "meal")
        ledger.undo(today: today)
        #expect(made(ledger) == ["2 meal"])
        ledger.spend(1, today: today, at: after(1))
        #expect(made(ledger) == ["2 meal", "1 -"])
        // 点的是前一次的空位，记录上取消的是最后点的那一份。
        ledger.putBack(Slot(today, 0), today: today)
        #expect(made(ledger) == ["2 meal"])
        ledger.refund(ledger.purchases(madeOn: today, in: utc)[0], count: 1, today: today, in: utc)
        #expect(made(ledger) == ["1 meal"])
        // 后来又花过一份，回退按钮就退不到这一次了，剩下的点空位放回。
        #expect(ledger.undo(today: today) == nil)
        ledger.putBack(Slot(today, 2), today: today)
        #expect(ledger.marks == nil)
        ledger.spend(1, today: today, at: noon)
        #expect(made(ledger) == ["1 -"])
    }

    /// 跨过零点的一次，历史里是两天的两次。改一天的，另一天的照旧。
    @Test func eachSideOfMidnightHasItsOwnTag() {
        var ledger = makeLedger(today: today)
        let late = (today + 1).start(in: utc).addingTimeInterval(-5)
        ledger.spend(2, today: today, at: late)
        ledger.spend(3, today: today + 1, at: late.addingTimeInterval(10))
        let whole = ledger.group(ledger.taps { _, _ in true })
        #expect(whole.count == 1)
        ledger.mark(whole[0], as: "fun")
        #expect(ledger.history(in: utc).map { $0.list.map(\.purchase.tag) } == [["fun"], ["fun"]])
        ledger.mark(ledger.purchases(madeOn: today + 1, in: utc)[0], as: "meal")
        #expect(ledger.history(in: utc).map { $0.list.map(\.purchase.tag) } == [["meal"], ["fun"]])
        #expect(ledger.marks?.list.count == 2)
    }

    @Test func tagsCanBeAddedRenamedMovedAndRemoved() {
        var ledger = makeLedger(today: today)
        ledger.addTag(SpendTag(id: "a", name: "看病"))
        ledger.addTag(SpendTag(id: "a", name: "重了"))
        #expect(ledger.tagChoices.map(\.id) == ["meal", "grocery", "shopping", "transport", "fun", "a"])
        ledger.renameTag("a", to: "医药")
        ledger.renameTag("meal", to: "吃喝")
        #expect(ledger.allTags.first?.name == "吃喝" && ledger.allTags.last?.name == "医药")
        ledger.moveTag("a", to: 0)
        #expect(ledger.tagChoices.map(\.id) == ["a", "meal", "grocery", "shopping", "transport", "fun"])
        ledger.moveTag("a", to: 99)
        #expect(ledger.tagChoices.last?.id == "a")

        // 没用过的删了就没了；用过的不再拿来选，记过的那几次还认得出来。
        ledger.spend(1, today: today, at: noon)
        ledger.mark(ledger.purchases(madeOn: today, in: utc)[0], as: "a")
        ledger.removeTag("fun")
        ledger.removeTag("a")
        #expect(ledger.tagChoices.map(\.id) == ["meal", "grocery", "shopping", "transport"])
        #expect(ledger.allTags.map(\.id) == ["meal", "grocery", "shopping", "transport", "a"])
        #expect(ledger.allTags.first { $0.id == "a" }?.name == "医药")
        #expect(made(ledger) == ["1 a"])
        ledger.moveTag("transport", to: 0)
        #expect(ledger.allTags.map(\.id) == ["transport", "meal", "grocery", "shopping", "a"], "挪别的，删掉的还留着")
        ledger.restoreTag("a")
        #expect(ledger.tagChoices.last?.id == "a")
    }

    /// 标签存下再读出来一样；没有标签的旧账本照样读；哪条坏了只丢哪条。
    @Test func tagsSurviveSaving() throws {
        let folder = FileManager.default.temporaryDirectory.appending(path: "bite-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let store = LedgerStore(url: folder.appending(path: "ledger.json"))
        try store.update { $0.adopt(makePlan(), today: today); $0.spend(3, today: today, at: noon) }
        #expect(try !String(contentsOf: store.url, encoding: .utf8).contains("marks"))
        let saved = try store.update { ledger in
            ledger.addTag(SpendTag(id: "a", name: "看病"))
            ledger.mark(ledger.purchases(madeOn: today, in: utc)[0], as: "a")
            ledger.spend(2, today: today, at: after(100))
            ledger.mark(ledger.purchases(madeOn: today, in: utc)[1], as: "meal")
            ledger.mark(ledger.purchases(madeOn: today, in: utc)[1], as: nil)
        }.ledger
        #expect(try store.read() == saved)
        var text = try String(contentsOf: store.url, encoding: .utf8)
        #expect(text.contains("\"2026-12-23T12:00:00.000Z\\/2026-12-23T12:00:00.002Z a\""), "\(text)")
        text = text.replacingOccurrences(of: "2026-12-23T12:00:00.000Z\\/2026-12-23T12:00:00.002Z", with: "哪天")
        try text.write(to: store.url, atomically: true, encoding: .utf8)
        #expect(try made(store.read()) == ["3 -", "2 -"])
        #expect(try store.read().plans == saved.plans)
    }
}

/// 消费历史那一页（12-23 Feong）。
@Suite struct HistoryTests {
    let utc = TimeZone(identifier: "UTC")!

    @Test func newestFirstWithADayTotal() {
        let today = Day(2026, 12, 23)
        var ledger = makeLedger(today: today - 3)
        func at(_ day: Day, _ hour: Int) -> Date { day.start(in: utc).addingTimeInterval(Double(hour) * 3600) }
        #expect(ledger.history(in: utc).isEmpty)
        ledger.spend(2, today: today - 3, at: at(today - 3, 9))
        ledger.spend(12, today: today - 3, at: at(today - 3, 20))
        ledger.spend(1, today: today, at: at(today, 8))
        let history = ledger.history(in: utc)
        #expect(history.map(\.day) == [today, today - 3])
        #expect(history.map(\.amount) == [21, 294])
        #expect(history[1].list.map(\.amount) == [252, 42], "晚的在前，提前用了后面的也整笔算在这天")
        #expect(history[1].list.map(\.id) == [at(today - 3, 20), at(today - 3, 9)])
    }

    /// 按月归到一起（12-24 Feong）：先后不变，一天不多一天不少，没花过钱的月份不出现。
    @Test func groupsByMonth() {
        let first = Day(2026, 10, 30), today = Day(2027, 1, 5)
        var ledger = makeLedger(today: first)
        #expect(ledger.history(in: utc).byMonth().isEmpty)
        for (day, count) in [(first, 1), (first + 1, 2), (Day(2026, 11, 1), 3), (Day(2027, 1, 1), 1), (today, 2)] {
            ledger.spend(count, today: day, at: day.start(in: utc).addingTimeInterval(12 * 3600))
        }
        let history = ledger.history(in: utc), months = history.byMonth()
        #expect(months.map(\.first) == [Day(2027, 1, 1), Day(2026, 11, 1), Day(2026, 10, 1)], "12 月一笔都没有")
        #expect(months.map(\.days.count) == [2, 1, 2])
        #expect(months.flatMap(\.days) == history)
        #expect(months.map(\.amount) == [63, 66, 63], "11 月只有 30 天，一份贵一块")
    }

    /// 刚打开时展开着哪几个月（12-24 Feong）。
    @Test func unfoldsWhatWasSpentLately() {
        let january = Day(2027, 1, 1), december = Day(2026, 12, 1), november = Day(2026, 11, 1)
        func months(_ firsts: Day...) -> [SpendingMonth] { firsts.map { SpendingMonth(first: $0, amount: 0, days: []) } }
        let all = months(january, december, november)
        #expect(all.unfolded(today: Day(2027, 1, 31)) == [january])
        #expect(all.unfolded(today: Day(2027, 1, 7)) == [january])
        #expect(all.unfolded(today: Day(2027, 1, 6)) == [january, december], "月初，前几天花的还在上个月")
        #expect(all.unfolded(today: january) == [january, december])
        #expect(months(december, november).unfolded(today: january) == [december], "这个月还没花过")
        #expect(months(december, november).unfolded(today: Day(2027, 1, 20)) == [december])
        #expect(months(november).unfolded(today: Day(2027, 3, 3)) == [november], "很久没花了，展开最近的那个月")
        #expect(months().unfolded(today: january).isEmpty)
        // 从曲线上点进来的，只展开那天所在的月份。
        #expect(all.unfolded(today: january, start: Day(2026, 11, 5)) == [november])
        #expect(all.unfolded(today: january, start: Day(2027, 1, 1)) == [january])
        #expect(all.unfolded(today: Day(2027, 1, 20), start: Day(2026, 8, 5)) == [january], "那个月一笔都没有，和平常一样")
    }

    /// 每一天、每一次都和存放处明细算的一样，月底带零头的也一样。
    @Test(arguments: 1...6) func agreesWithTheDayDetail(seed: Int) {
        var random = SplitMix(state: UInt64(seed))
        let first = Day(2026, 11, 20), today = Day(2027, 1, 12)
        var ledger = makeLedger(today: first)
        for number in first.number...today.number {
            let day = Day(number: number)
            for hour in 8...20 where Int.random(in: 0..<4, using: &random) == 0 {
                ledger.spend(Int.random(in: 1...6, using: &random), today: day, at: day.start(in: utc).addingTimeInterval(Double(hour) * 3600))
                if Bool.random(using: &random), let last = ledger.purchases(madeOn: day, in: utc).last { ledger.mark(last, as: "meal") }
            }
        }
        for _ in 0..<5 {
            let all = ledger.history(in: utc).flatMap(\.list)
            ledger.refund(all.randomElement(using: &random)!.purchase, count: Int.random(in: 1...6, using: &random), today: today, in: utc)
        }
        let history = ledger.history(in: utc)
        #expect(history.count > 20)
        #expect(history.map(\.day) == history.map(\.day).sorted(by: >))
        for number in first.number...today.number {
            let day = Day(number: number), entry = history.first { $0.day == day }
            let made = ledger.purchases(madeOn: day, in: utc)
            #expect(entry?.list.map(\.purchase).reversed() ?? [] == made)
            #expect(entry?.list.map(\.amount).reversed() ?? [] == made.map { ledger.amount(of: $0.slots) })
        }
        let month = ledger.month(of: today, today: today, in: utc)
        for day in month where day.spent != nil { #expect(history.first { $0.day == day.day }?.amount ?? 0 == day.spent, "\(day.day)") }
    }
}
