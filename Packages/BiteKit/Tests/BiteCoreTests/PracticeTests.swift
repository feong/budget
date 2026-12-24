import Foundation
import Testing
@testable import BiteCore

/// 新用户的引导用到的两样：练手用的那本账，和「等着走一遍」的记号。
@Suite struct PracticeTests {
    let today = Day(2026, 12, 16)

    /// 早就在用的人在设置里重看引导：今天花过、存下过、还用了明天的，练手的那本从没动过的今天开始，以前的日子一点不变。
    @Test func practiceStartsFromAnUntouchedToday() {
        var ledger = makeLedger(today: today - 3)
        ledger.spend(4, today: today - 1, at: now.addingTimeInterval(-86_400))
        ledger.spend(5, today: today, at: now)
        ledger.closeEarly(today: today, at: now.addingTimeInterval(1))
        ledger.spend(2, today: today, at: now.addingTimeInterval(2))
        #expect(ledger.openDay(today: today) == today + 1)
        #expect(ledger.borrowed(today: today) == 2)
        let real = ledger

        var practice = ledger.practice(today: today)
        #expect(practice.usable(on: today) == 9)
        #expect(practice.openDay(today: today) == today)
        #expect(practice.borrowed(today: today) == 0)
        #expect(practice.lastStep(today: today) == nil)
        #expect(!practice.canUndo(today: today, now: now.addingTimeInterval(3)))
        #expect(practice.saved(before: today) == real.saved(before: today))

        // 引导的三步都走得通：点掉、放回、剩下的存进去。
        practice.spend(Slot(today, 6), today: today, at: now.addingTimeInterval(4))
        #expect(practice.lastStep(today: today) == .spend(Slot(today, 6)))
        practice.putBack(Slot(today, 6), today: today)
        #expect(practice.usable(on: today) == 9)
        practice.closeEarly(today: today, at: now.addingTimeInterval(6))
        #expect(practice.closedEarlySaving(since: today, before: today + 1) == (9, 189))
        #expect(ledger == real, "真的那本没动")
    }

    /// 没走完的引导存得下来，走过了不留痕迹；以前的账本里没有这一项，更新以后不会突然看到引导。
    @Test func theMarkIsSavedAndOldLedgersHaveNone() throws {
        let folder = FileManager.default.temporaryDirectory.appending(path: "bite-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let store = LedgerStore(url: folder.appending(path: "ledger.json"))
        let old = try store.update { $0.adopt(makePlan(), today: today) }.ledger
        #expect(old.guideDue == nil)
        let before = try Data(contentsOf: store.url)
        #expect(!String(decoding: before, as: UTF8.self).contains("guideDue"))
        try store.update { $0.guideDue = true }
        #expect(try store.read().guideDue == true)
        try store.update { $0.guideDue = nil }
        #expect(try Data(contentsOf: store.url) == before)
    }
}
