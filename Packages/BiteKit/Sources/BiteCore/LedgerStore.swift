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
        func check(_ version: Int) throws {
            if version > Ledger.currentVersion { throw Failure.newerVersion(version) }
        }
        guard var ledger = try? decoder.decode(Ledger.self, from: data) else {
            // 整本读不懂时再单看版本号：更新的版本写的就不碰，否则就是坏了。
            struct Header: Decodable { var version: Int }
            try check((try? decoder.decode(Header.self, from: data))?.version ?? 0)
            return (Ledger(), true)
        }
        try check(ledger.version)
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

    // 每花一份就有一个时刻，每次改账都要把它们全部读一遍、写一遍。系统的日期格式一个要好几微秒，
    // 记上一年，点一下就要多等好几毫秒，所以自己拼、自己拆。

    /// 时刻写成 "2026-12-16T04:00:00.123Z"。
    static func text(_ date: Date) -> String {
        let moment = Int((date.timeIntervalSince1970 * 1000).rounded())
        let day = Day(number: Int((Double(moment) / 86_400_000).rounded(.down)))
        let rest = moment - day.number * 86_400_000, parts = day.parts
        // 直接往字节里填。一段段拼字符串的话，一个时刻要一微秒多，一年的账就是好几毫秒。
        return String(unsafeUninitializedCapacity: 24) { bytes in
            func put(_ value: Int, at start: Int, _ width: Int = 2, then mark: Unicode.Scalar) {
                var value = value
                for place in (start..<start + width).reversed() {
                    bytes[place] = UInt8(48 + value % 10)
                    value /= 10
                }
                bytes[start + width] = UInt8(ascii: mark)
            }
            put(parts.year, at: 0, 4, then: "-")
            put(parts.month, at: 5, then: "-")
            put(parts.day, at: 8, then: "T")
            put(rest / 3_600_000, at: 11, then: ":")
            put(rest / 60_000 % 60, at: 14, then: ":")
            put(rest / 1000 % 60, at: 17, then: ".")
            put(rest % 1000, at: 20, 3, then: "Z")
            return 24
        }
    }

    /// 拆开上面写的样子。第 1 版的时刻只到秒，没有小数。别的写法返回 nil。
    static func moment(_ text: String) -> Date? {
        var text = text
        return text.withUTF8 { moment($0[...]) }
    }

    /// 同上，直接看字节。
    static func moment(_ bytes: Slice<UnsafeBufferPointer<UInt8>>) -> Date? {
        let first = bytes.startIndex, size = bytes.count
        func number(_ start: Int, _ count: Int) -> Int? {
            var value = 0
            for index in start..<start + count {
                guard case 48...57 = bytes[first + index] else { return nil }
                value = value * 10 + Int(bytes[first + index]) - 48
            }
            return value
        }
        func mark(_ index: Int, _ character: Unicode.Scalar) -> Bool { bytes[first + index] == UInt8(ascii: character) }

        guard size == 20 || size == 24 && mark(19, "."), mark(size - 1, "Z"),
              mark(4, "-"), mark(7, "-"), mark(10, "T"), mark(13, ":"), mark(16, ":"),
              let year = number(0, 4), let month = number(5, 2), let day = number(8, 2),
              let hour = number(11, 2), let minute = number(14, 2), let second = number(17, 2),
              let milliseconds = size == 24 ? number(20, 3) : 0,
              1...12 ~= month, 1...Day.daysInMonth(year: year, month: month) ~= day, hour < 24, minute < 60, second < 60
        else { return nil }
        let seconds = ((Day(year, month, day).number * 24 + hour) * 60 + minute) * 60 + second
        return Date(timeIntervalSince1970: Double(seconds * 1000 + milliseconds) / 1000)
    }

    private static func date(from decoder: any Decoder) throws -> Date {
        let container = try decoder.singleValueContainer()
        let text = try container.decode(String.self)
        guard let date = moment(text) ?? (try? Date(text, strategy: .iso8601)) else {
            throw DecodingError.dataCorruptedError(in: container, debugDescription: "Not a date")
        }
        return date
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
