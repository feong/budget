import Foundation

/// 一个消费标签：吃饭、买菜……自己也能加、改名、删掉、换先后（12-23 Feong）。只用来认出是哪一次花的，不做统计。
public struct SpendTag: Hashable, Codable, Sendable, Identifiable {
    public var id: String
    /// 自己起的名字。一开始就有的几个没改过名是 nil，名字写在 App 的文字里，跟着手机的语言走。
    public var name: String?
    /// 删掉了：不再拿来选。记过它的那几次还写着它，所以名字得留着。
    public var removed: Bool?

    public init(id: String, name: String? = nil) {
        self.id = id
        self.name = name
    }

    /// 一开始就有的几个：吃饭、买菜、网购、交通、玩乐（12-23 Feong）。
    public static let presets = ["meal", "grocery", "shopping", "transport", "fun"].map { SpendTag(id: $0) }
}

/// 一次记过标签的花钱：从 `start` 到 `end` 点下去的几份。
///
/// 没记标签的几份按隔了多久来分（`Ledger.purchaseGap`）；记了标签这一次就算记完，接着点的是下一次，隔得再近也不并进来。
public struct Mark: Hashable, Sendable {
    public var start: Date
    public var end: Date
    /// 标签拿掉了是 nil，这一次还是单独一次。
    public var tag: String?
}

/// 记过标签的几次，按先后排，互相不重叠。
///
/// 存成一次一行字：`"2026-12-20T12:11:03.120Z/2026-12-20T12:11:09.480Z shopping"`，标签拿掉的后面空着。
/// 每花一份都要把整本账读一遍、写一遍，一行字比一个个对象快好几倍。
public struct Marks: Equatable, Codable, Sendable {
    var list: [Mark] = []

    init(_ list: [Mark] = []) {
        self.list = list.sorted { $0.start < $1.start }
    }

    /// 从 `date` 起的：在它之前就结束了的不要。
    func from(_ date: Date?) -> ArraySlice<Mark> {
        guard let date else { return [] }
        var low = 0, high = list.count
        while low < high {
            let middle = (low + high) / 2
            if list[middle].end < date { low = middle + 1 } else { high = middle }
        }
        return list[low...]
    }

    public init(from decoder: any Decoder) throws {
        let lines = try decoder.singleValueContainer().decode([String].self)
        // 哪一行读不懂就不要哪一行，不能因为一个标签把整本账当成坏的。
        self.init(lines.compactMap(Self.mark))
    }

    public func encode(to encoder: any Encoder) throws {
        var container = encoder.singleValueContainer()
        try container.encode(list.map { "\(LedgerStore.text($0.start))/\(LedgerStore.text($0.end)) \($0.tag ?? "")" })
    }

    /// 两个时刻都是 24 个字节，中间一个斜杠，后面一个空格，再后面是标签。
    private static func mark(_ line: String) -> Mark? {
        var line = line
        return line.withUTF8 { bytes in
            guard bytes.count >= 50, bytes[24] == UInt8(ascii: "/"), bytes[49] == UInt8(ascii: " "),
                  let start = LedgerStore.moment(bytes[0..<24]), let end = LedgerStore.moment(bytes[25..<49]), start <= end
            else { return nil }
            return Mark(start: start, end: end, tag: bytes.count == 50 ? nil : String(decoding: bytes[50...], as: UTF8.self))
        }
    }
}

extension Ledger {
    /// 能选的标签，按显示的先后。
    public var tagChoices: [SpendTag] {
        allTags.filter { $0.removed != true }
    }

    /// 全部标签，删掉的也在。
    public var allTags: [SpendTag] { tags ?? SpendTag.presets }

    /// 加一个标签，排在最后。
    public mutating func addTag(_ tag: SpendTag) {
        guard !allTags.contains(where: { $0.id == tag.id }) else { return }
        tags = allTags + [tag]
    }

    /// 改名。记过它的那几次也跟着换。
    public mutating func renameTag(_ id: String, to name: String) {
        change(id) { $0.name = name }
    }

    /// 删掉一个标签。记过它的那几次照样写着它。
    public mutating func removeTag(_ id: String) {
        if marks?.list.contains(where: { $0.tag == id }) == true {
            change(id) { $0.removed = true }
        } else {
            tags = allTags.filter { $0.id != id }
        }
    }

    /// 删掉的标签又要用了。
    public mutating func restoreTag(_ id: String) {
        change(id) { $0.removed = nil }
    }

    /// 挪到能选的标签里的第几个。
    public mutating func moveTag(_ id: String, to place: Int) {
        var choices = tagChoices
        guard let from = choices.firstIndex(where: { $0.id == id }) else { return }
        let tag = choices.remove(at: from)
        choices.insert(tag, at: min(max(place, 0), choices.count))
        guard choices != tagChoices else { return }
        tags = choices + allTags.filter { $0.removed == true }
    }

    private mutating func change(_ id: String, _ edit: (inout SpendTag) -> Void) {
        var all = allTags
        guard let index = all.firstIndex(where: { $0.id == id }) else { return }
        edit(&all[index])
        if all != allTags { tags = all }
    }

    // MARK: 给一次花钱记标签

    /// 给一次花钱记上标签，nil 是把标签拿掉。记过的这一次就单独算一次，不再和前后的并在一起。
    /// 账上已经没有这一次了，返回 false。
    @discardableResult
    public mutating func mark(_ purchase: Purchase, as tag: String?) -> Bool {
        guard let (start, end) = ends(where: { $0 >= purchase.start && $0 <= purchase.end }) else { return false }
        // 没记过、又没有标签可拿，什么都不用记。
        if tag == nil, marks?.from(start).first.map({ $0.start > end }) ?? true { return true }
        // 跨过零点的一次在历史里是两天的两次，只改其中一天的：原来记的那条剩下的另一截照旧。
        let rest = (marks?.list ?? []).flatMap { old -> [Mark] in
            guard old.end >= start, old.start <= end else { return [old] }
            return [trimmed(old) { $0 < start }, trimmed(old) { $0 > end }].compactMap { $0 }
        }
        marks = Marks(rest + [Mark(start: start, end: end, tag: tag)])
        return true
    }

    /// 有一份从账上取消了，它是 `at` 点下去的：记着它的那条收到还在的几份上，一份都不剩就不要了。
    mutating func dropMark(at: Date) {
        guard let marks, let old = marks.from(at).first, old.start <= at else { return }
        let rest = marks.list.filter { $0 != old } + [trimmed(old) { _ in true }].compactMap { $0 }
        self.marks = rest.isEmpty ? nil : Marks(rest)
    }

    /// 一条标签收到它现在还在的、`wanted` 的那几份上。一份都没有是 nil。
    private func trimmed(_ mark: Mark, where wanted: (Date) -> Bool) -> Mark? {
        ends { $0 >= mark.start && $0 <= mark.end && wanted($0) }.map { Mark(start: $0.start, end: $0.end, tag: mark.tag) }
    }

    /// 账上 `wanted` 的点按，最早和最晚的时刻。一份都没有是 nil。
    private func ends(where wanted: (Date) -> Bool) -> (start: Date, end: Date)? {
        var found: (start: Date, end: Date)?
        for slots in spent.values {
            for at in slots.values where wanted(at) {
                found = found.map { (min($0.start, at), max($0.end, at)) } ?? (at, at)
            }
        }
        return found
    }
}
