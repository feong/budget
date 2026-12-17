import Foundation

/// 账本文件。App 和小组件是两个进程，读写都经过 `NSFileCoordinator`。
public struct LedgerStore: Sendable {
    public enum Failure: Error {
        case noContainer
        /// 文件来自更新的版本，不能改动它。
        case newerVersion(Int)
    }

    public let url: URL

    public init(url: URL) {
        self.url = url
    }

    public init(appGroup: String) throws {
        guard let folder = FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: appGroup) else {
            throw Failure.noContainer
        }
        url = folder.appending(path: "ledger.json")
    }

    /// 没有文件或内容读不懂时返回空账本。文件暂时打不开（比如开机后还没解锁）则抛错。
    public func read() throws -> Ledger {
        try coordinate(writing: false) { try load($0).ledger }
    }

    /// 读出、修改、写回，中间不会插进别的进程的写入。没有变化就不写。
    @discardableResult
    public func update<Result>(_ change: (inout Ledger) throws -> Result) throws -> (ledger: Ledger, result: Result) {
        try coordinate(writing: true) { url in
            let (before, damaged) = try load(url)
            var after = before
            let result = try change(&after)
            if after != before {
                if damaged {
                    // 读不懂的旧文件留一份备份再重写。
                    let backup = url.deletingLastPathComponent()
                        .appending(path: "ledger-unreadable-\(UUID().uuidString).json")
                    try FileManager.default.copyItem(at: url, to: backup)
                }
                try write(after, to: url)
            }
            return (after, result)
        }
    }

    private func load(_ url: URL) throws -> (ledger: Ledger, damaged: Bool) {
        let data: Data
        do {
            data = try Data(contentsOf: url)
        } catch CocoaError.fileReadNoSuchFile {
            return (Ledger(), false)
        }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .custom(Self.date)
        struct Header: Decodable { var version: Int }
        if let header = try? decoder.decode(Header.self, from: data), header.version > Ledger.currentVersion {
            throw Failure.newerVersion(header.version)
        }
        guard var ledger = try? decoder.decode(Ledger.self, from: data) else { return (Ledger(), true) }
        // 旧版的内容照样读得懂。下次有改动时才按新版写回去。
        ledger.version = Ledger.currentVersion
        return (ledger, false)
    }

    private func write(_ ledger: Ledger, to url: URL) throws {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .custom { date, encoder in
            var container = encoder.singleValueContainer()
            try container.encode(Self.text(date))
        }
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        // 锁屏小组件在锁屏时也要能读。
        try encoder.encode(ledger).write(to: url, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
    }

    /// 时刻写成 "2026-12-16T04:00:00.123Z"。毫秒自己拼：系统的格式会把 .001 这样的小数舍成 .000，先后就乱了。
    private static func text(_ date: Date) -> String {
        let milliseconds = Int((date.timeIntervalSince1970 * 1000).rounded())
        let seconds = Int((Double(milliseconds) / 1000).rounded(.down))
        let whole = Date(timeIntervalSince1970: Double(seconds)).formatted(.iso8601)
        return whole.dropLast() + String(format: ".%03dZ", milliseconds - seconds * 1000)
    }

    /// 第 1 版的时刻只到秒，没有小数。
    private static func date(from decoder: any Decoder) throws -> Date {
        let container = try decoder.singleValueContainer()
        let text = try container.decode(String.self)
        let parts = text.split(separator: ".")
        guard let seconds = try? Date(parts.count == 2 ? parts[0] + "Z" : text, strategy: .iso8601) else {
            throw DecodingError.dataCorruptedError(in: container, debugDescription: "Not a date")
        }
        let milliseconds = parts.count == 2 ? Double(parts[1].dropLast()) ?? 0 : 0
        return Date(timeIntervalSince1970: (seconds.timeIntervalSince1970 * 1000 + milliseconds) / 1000)
    }

    private func coordinate<T>(writing: Bool, _ body: (URL) throws -> T) throws -> T {
        var coordinationError: NSError?
        var result: Result<T, any Error>?
        let coordinator = NSFileCoordinator()
        if writing {
            coordinator.coordinate(writingItemAt: url, options: .forMerging, error: &coordinationError) { url in
                result = Result { try body(url) }
            }
        } else {
            coordinator.coordinate(readingItemAt: url, options: .withoutChanges, error: &coordinationError) { url in
                result = Result { try body(url) }
            }
        }
        guard let result else { throw coordinationError ?? CocoaError(.fileReadUnknown) }
        return try result.get()
    }
}
