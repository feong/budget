import Foundation

/// 退款退回来的几份去了哪里。`later`、`today`、`saved` 加起来就是 `portions`。
public struct Refund: Hashable, Sendable {
    /// 退了几份，一共多少钱。
    public var portions: Int
    public var amount: Decimal
    /// 还给以后几天的：它们提前用掉的又回来了。
    public var later: Int
    /// 今天多出来能花的。
    public var today: Int
    /// 存进存放处的。
    public var saved: Int
}

extension Ledger {
    /// 退款：`purchase` 这一次退掉 `count` 份（不写就是全退），从最后点下去的退起，这几份就当没点过。以前哪天花的都能退，不受过去锁定的限制。
    ///
    /// 退回来的份去哪里（12-23 Feong）：
    /// - 今天已经不能花了（花超了，在等后面的日子）：先还以后几天提前用掉的，从最远的还起，能花的那天跟着提前；还清了补今天的，
    ///   最多补满。能花的那天不能比今天还早，再多的就进罐子。
    /// - 今天还能花：就当那一次没花过。它占了地方、把后来花的挤到后面日子去的，挪回来；剩下的进罐子。
    ///
    /// 做法是给后来花的换格子：占着后面日子的挪到退款空出来的格子里，后面的日子就空出来了。每一份点下去的时刻不变，
    /// 所以除了退掉的，消费历史和曲线都和原来一样。
    ///
    /// 账上已经没有这一次了，返回 nil。
    @discardableResult
    public mutating func refund(_ purchase: Purchase, count: Int? = nil, today: Day, in timeZone: TimeZone = .current) -> Refund? {
        // 小组件上可能刚动过账，以现在账上的为准。
        let taps = taps { $1 >= purchase.start && $1 <= purchase.end }.sorted(by: Self.earlier)
        let gone = taps.suffix(max(count ?? taps.count, 0))
        guard let first = gone.first else { return nil }
        let before = self, closed = isClosedEarly(today)
        // 今天提前存下了是自己说不再花的，不算花超；存下以后又用了后面的才算，那也只还后面的，不动今天。
        let stuck = closed ? borrowed(today: today) > 0 : openDay(today: today) != today

        var gaps: [Slot] = [], prices = Prices(self)
        /// 空出一格。月底那天带着零头，原来花光了的话，空出来的第一格不给别的填：又填满了，几十块零头就会算到填上去的那一次头上，
        /// 没退的一次凭空变多。空着，零头就跟着它。
        func vacate(_ slot: Slot) {
            let carries = left(on: slot.day) == 0 && change(on: slot.day) != 0
            spent[slot.day]?[slot.index] = nil
            if spent[slot.day]?.isEmpty == true { spent[slot.day] = nil }
            if !carries { gaps.append(slot) }
        }
        /// 把占着 `slot` 的那一份挪到空出来的格子里，`rank` 小的先用。没有合适的就不挪。
        func move(_ tap: (slot: Slot, at: Date), to fits: (Slot) -> Bool, rank: (Slot) -> (Int, Int)) {
            let each = prices.each(on: tap.slot.day)
            // 一份差不多大才能换（同一种分法，大月小月差不到四分之一）。改过分法的话，退 12 份 19 块的，不能换回 12 份 64 块的。
            let chosen = gaps.filter { gap in
                let other = prices.each(on: gap.day)
                return gap.day < tap.slot.day && min(each, other) * 5 > max(each, other) * 4 && fits(gap)
            }.min { rank($0) < rank($1) }
            guard let gap = chosen else { return }
            gaps.removeAll { $0 == gap }
            vacate(tap.slot)
            spent[gap.day, default: [:]][gap.index] = tap.at
        }

        for tap in gone { vacate(tap.slot) }
        // 当那一次没花过：后来花的，一份份看点的那天（或者之后几天）有没有空出来的，有就挪过去，最早的先用。
        for tap in self.taps(where: { $1 > first.at }).sorted(by: Self.earlier) {
            // 点得越晚，用得上的空格越靠后；空格都在点的那天以前了，后面的更用不上。
            guard let last = gaps.map(\.day).max() else { break }
            let made = Day(tap.at, in: timeZone)
            guard made <= last else { break }
            // 提前存下以后才花的，不能再算到那天头上。
            move(tap) { gap in gap.day >= made && closedEarly?[gap.day].map { $0 > tap.at } ?? true } rank: { ($0.day.number, $0.index) }
        }
        if stuck {
            // 还是花超的：不管是哪次花的，从最远的那天往回，一份份挪到空出来的格子里。先填过去的（离今天近的先），再填今天的。
            let own = closed ? today + 1 : today
            let ahead = self.taps(where: { day, _ in day >= own }).sorted { ($1.slot.day, $0.at) < ($0.slot.day, $1.at) }
            for tap in ahead {
                move(tap) { !closed || $0.day != today } rank: { ($0.day < today ? today - $0.day : 1_000_000 + $0.day.number, $0.index) }
            }
        }
        for tap in gone { dropMark(at: tap.at) }

        let later = before.borrowed(today: today) - borrowed(today: today)
        let more = usable(on: today) - before.usable(on: today)
        return Refund(portions: gone.count, amount: before.amount(of: gone.map(\.slot)), later: later, today: more, saved: gone.count - later - more)
    }
}
