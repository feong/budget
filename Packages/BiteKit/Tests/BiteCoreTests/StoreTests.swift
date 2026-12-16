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
            $0.skin = .daily
        }.ledger
        #expect(try store.read() == saved)
        let text = try String(contentsOf: store.url, encoding: .utf8)
        #expect(text.contains("\"2026-12-17\""))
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
