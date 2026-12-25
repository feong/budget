import Foundation
import Testing
@testable import BiteCore

@Suite struct StoreTests {
    let today = Day(2026, 12, 16)
    let store: LedgerStore

    init() throws {
        let folder = FileManager.default.temporaryDirectory.appending(path: "bite-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        store = LedgerStore(url: folder.appending(path: "ledger.json"))
    }

    private var files: [String] {
        get throws { try FileManager.default.contentsOfDirectory(atPath: store.url.deletingLastPathComponent().path) }
    }

    @Test func missingFileIsAnEmptyLedger() throws {
        #expect(try store.read() == Ledger())
        try store.update { _ in }
        #expect(try files.isEmpty)
    }

    @Test func savesAndReadsBack() throws {
        let saved = try store.update {
            $0.adopt(makePlan(), today: today)
            $0.spend(11, today: today, at: now)
            $0.choose(.daily, today: today - 1)
            $0.choose(.fixed(.sheep), today: today)
        }.ledger
        #expect(try store.read() == saved)
        let text = try String(contentsOf: store.url, encoding: .utf8)
        #expect(text.contains("\"2026-12-17\""))
    }

    /// 一次滑过几份，先后只差一毫秒，存下再读出来也不能乱。
    @Test func theOrderOfSpendingSurvivesSaving() throws {
        let order = [Slot(today, 8), Slot(today, 2), Slot(today, 5), Slot(today, 0)]
        try store.update { ledger in
            ledger.adopt(makePlan(), today: today)
            for slot in order { ledger.spend(slot, today: today, at: now) }
        }
        for slot in order.reversed() {
            #expect(try store.update { $0.undo(today: today) }.result == .spend(slot))
        }
    }

    /// 只退刚花的这几份，存下再读出来也一样：App 和小组件是两个进程，每点一下都是从文件里重新读的。
    @Test func undoStopsAtTheSamePlaceAfterSaving() throws {
        try store.update { ledger in
            ledger.adopt(makePlan(), today: today)
            ledger.spend(2, today: today, at: now)
        }
        let later = now.addingTimeInterval(3600.4567)
        for second in 0..<2 { try store.update { $0.spend(1, today: today, at: later.addingTimeInterval(Double(second))) } }
        for index in [3, 2] {
            #expect(try store.update { $0.undo(today: today, at: later.addingTimeInterval(3)) }.result == .spend(Slot(today, index)))
        }
        #expect(try store.update { $0.undo(today: today, at: later.addingTimeInterval(4)) }.result == nil)
        #expect(try store.read().left(on: today) == 7)
    }

    /// 退一步的时刻存下再读出来还是同一刻：App 靠它认出回退按钮是不是已经提早收起来了（`Budget.putUndoAway`）。
    @Test func theTimeOfAnUndoSurvivesSaving() throws {
        let saved = try store.update { ledger in
            ledger.adopt(makePlan(), today: today)
            ledger.spend(2, today: today, at: now.addingTimeInterval(0.1234567))
            ledger.undo(today: today, at: now.addingTimeInterval(1.7654321))
        }.ledger
        #expect(try store.read() == saved)
        #expect(try store.read().undoEnds(today: today) == saved.undoEnds(today: today))
    }

    /// 提前存下的那天存下再读出来还是存下的；没有这一项的旧账本照样读。
    @Test func closingEarlySurvivesSaving() throws {
        let saved = try store.update { ledger in
            ledger.adopt(makePlan(), today: today)
            ledger.spend(2, today: today, at: now)
            ledger.closeEarly(today: today, at: now.addingTimeInterval(5))
        }.ledger
        let read = try store.read()
        #expect(read == saved)
        #expect(read.isClosedEarly(today))
        #expect(read.lastStep(today: today) == .close(today))
        let text = try String(contentsOf: store.url, encoding: .utf8)
        #expect(text.contains("closedEarly"))
    }

    /// 时刻是自己拼、自己拆的，写出来和系统的格式一样，读回来一毫秒不差。
    @Test func momentsAreWrittenTheWayTheSystemDoes() throws {
        let style = Date.ISO8601FormatStyle(includingFractionalSeconds: true)
        var random = SplitMix(state: 7)
        for _ in 0..<5000 {
            let moment = Int.random(in: -2_000_000_000_000...8_000_000_000_000, using: &random)
            let date = Date(timeIntervalSince1970: Double(moment) / 1000), text = LedgerStore.text(date)
            #expect(LedgerStore.moment(text) == date, "\(text)")
            // 系统的格式会把 .001 这样的小数舍成 .000，差不到一毫秒就算一样。
            #expect(try abs(Date(text, strategy: style).timeIntervalSince(date)) < 0.0011, "\(text)")
        }
        #expect(LedgerStore.moment("2026-12-16T04:00:00Z") == Date(timeIntervalSince1970: 1_797_393_600))
        #expect(LedgerStore.text(Date(timeIntervalSince1970: 1_797_393_600.007)) == "2026-12-16T04:00:00.007Z")
        for text in ["", "2026-12-16", "2026-02-30T04:00:00Z", "2026-12-16T24:00:00Z", "2026-12-16 04:00:00Z", "2026-12-16T04:00:00.12Z",
                     "2026-12-16T04:00:00+08", "2026-12-1６T04:00Z"] {
            #expect(LedgerStore.moment(text) == nil, "\(text)")
        }
    }

    /// 第 1 版的账本：分法记的是一份多少钱，时刻只到秒。读进来数字不变，改过以后按新版写，旧的分法还在。
    @Test func firstVersionIsReadAndUpgraded() throws {
        let old = """
        {"version": 1, "skin": "cash", "settledBefore": "2026-12-16",
         "plans": [{"from": "2026-12-01", "income": 8000, "reserved": 2000, "payday": 1, "portion": 20, "currency": "CNY"}],
         "spent": {"2026-12-15": {"0": "2026-12-15T04:00:00Z"}, "2026-12-16": {"3": "2026-12-16T04:00:00Z", "1": "2026-12-16T05:00:00Z"}}}
        """
        try Data(old.utf8).write(to: store.url)
        let ledger = try store.read()
        #expect(ledger.skin == .fixed(.cash))
        #expect(ledger.portions(on: today) == 9)
        #expect(ledger.leftAmount(on: today) == 140)
        #expect(ledger.savedPortions(on: today - 1, today: today) == 8)
        #expect(ledger.lastSpent(today: today) == Slot(today, 1))
        // 只是看看，不重写。
        try store.update { _ in }
        #expect(try String(contentsOf: store.url, encoding: .utf8) == old)

        let saved = try store.update { $0.adopt(makePlan(count: 5), today: today) }.ledger
        #expect(try store.read() == saved)
        #expect(saved.portions(on: today) == 9)
        #expect(saved.portions(on: today + 1) == 5)
        #expect(saved.savedPortions(on: today - 1, today: today) == 8)
        // 旧的 App 看到新版号会停下来，不会把它当成坏文件重写。
        #expect(try String(contentsOf: store.url, encoding: .utf8).contains("\"version\" : 2"))
    }

    @Test func damagedFileIsBackedUpBeforeRewriting() throws {
        try Data("{ not json".utf8).write(to: store.url)
        #expect(try store.read() == Ledger())
        // 小组件在空账本上点一下不会改动文件。
        try store.update { $0.spend(today: today, at: now) }
        #expect(try files == ["ledger.json"])
        try store.update { $0.adopt(makePlan(), today: today) }
        #expect(try files.count == 2)
        let backup = try #require(files.first { $0.contains("unreadable") })
        let kept = try Data(contentsOf: store.url.deletingLastPathComponent().appending(path: backup))
        #expect(kept == Data("{ not json".utf8))
        #expect(try store.read().portions(on: today) == 9)
    }

    @Test func fileFromANewerVersionIsLeftAlone() throws {
        let data = Data(#"{"version": 99}"#.utf8)
        try data.write(to: store.url)
        #expect(throws: LedgerStore.Failure.self) { try store.read() }
        #expect(throws: LedgerStore.Failure.self) { try store.update { $0.adopt(makePlan(), today: today) } }
        #expect(try Data(contentsOf: store.url) == data)
    }

    /// 更新的版本写的账本，就算内容碰巧都读得懂，也不碰。
    @Test func readableFileFromANewerVersionIsLeftAlone() throws {
        try store.update { $0.adopt(makePlan(), today: today) }
        let data = Data(try String(contentsOf: store.url, encoding: .utf8).replacingOccurrences(of: "\"version\" : 2", with: "\"version\" : 99").utf8)
        try data.write(to: store.url)
        #expect(throws: LedgerStore.Failure.self) { try store.read() }
        #expect(throws: LedgerStore.Failure.self) { try store.update { $0.spend(today: today, at: now) } }
        #expect(try Data(contentsOf: store.url) == data)
    }

    @Test func unknownSkinDoesNotLoseTheLedger() throws {
        try store.update { $0.adopt(makePlan(), today: today) }
        let text = try String(contentsOf: store.url, encoding: .utf8).replacingOccurrences(of: "\"orange\"", with: "\"durian\"")
        try Data(text.utf8).write(to: store.url)
        let ledger = try store.read()
        #expect(ledger.skin == .fixed(.orange))
        #expect(ledger.plans.count == 1)
    }

    @Test func simultaneousWritersDoNotLoseAnything() async throws {
        try store.update { $0.adopt(makePlan(), today: today) }
        let store = store, today = today
        await withTaskGroup(of: Void.self) { group in
            for _ in 0..<40 {
                group.addTask { _ = try? LedgerStore(url: store.url).update { $0.spend(today: today, at: now) } }
            }
        }
        let ledger = try store.read()
        #expect(ledger.spent.values.reduce(0) { $0 + $1.count } == 40)
    }
}
