import BiteCore
import BiteSkins
import Foundation
import SwiftUI

/// 小组件上看到的：哪几天、每块板怎么画、写什么字。只由账本和这一刻算出来，和 App 里今天的画面同一套说法。
struct Glance {
    let ledger: Ledger
    let now: Date
    let today: Day

    init(_ ledger: Ledger, at now: Date) {
        self.ledger = ledger
        self.now = now
        today = Day(now)
    }

    /// 还没设好每月能花多少。
    var needsSetup: Bool { ledger.plans.isEmpty }
    var currency: String { ledger.currency ?? "CNY" }
    /// 现在花的是哪一天的：今天，今天花完了（或者提前存下了）就是后面最近一个还有剩的日子。
    var open: Day? { ledger.openDay(today: today) }

    /// 花到哪一天了：今天，或者提前用到的最远那天。小号看着这一天，中号右边那块至少是明天。
    /// 今天花完了还没动明天的，看的还是今天（空的）：再点一下用了明天的，才换到明天。
    /// 一花完就换的话，刚点掉最后一份，眼前又是满满的一天，像是没花出去。
    var front: Day { max(today, ledger.lastBorrowedDay(today: today) ?? today) }

    /// 中号右边那块：明天，或者已经提前用到的更远的一天。
    var next: Day { max(today + 1, front) }

    // MARK: 板子

    /// 一块板子画什么。
    struct Plate: Equatable {
        var day: Day
        var skin: SkinID
        var count: Int
        var spent: Set<Int>
        /// 还没轮到，盖着：整个的橘子、合上的皮夹、夜里的羊……和 App 里一样。
        var covered: Bool
        /// 提前存下了，剩下的已经收进存放处，板子上空着。
        var stowed: Bool
    }

    func plate(_ day: Day) -> Plate {
        Plate(day: day, skin: ledger.skin(on: day), count: ledger.portions(on: day), spent: ledger.spentIndexes(on: day),
              covered: open.map { day > $0 } ?? false, stowed: ledger.isClosedEarly(day))
    }

    /// 点一下能花掉一份（`SpendOne` 花的是 `open` 那天的）。小号点哪天都行：今天花完了，点空的今天就用明天的。
    /// 中号两块都在眼前，只有正在花的那块能点，花掉的总在点的那块上。
    var canSpend: Bool { open != nil }

    // MARK: 字

    /// 那天还能花多少钱。提前存下了是 0。
    func amount(_ day: Day) -> String { ledger.leftAmount(on: day).money(currency) }

    /// 大字底下：还剩几份、一份多少钱；一份都不剩只写份数。
    func count(_ day: Day) -> Text {
        let left = ledger.usable(on: day)
        let each = ledger.nextPortion(on: day) // 月底只剩最后一份时含这个月的零头，和大字一样
        return left > 0 && each > 0 ? Text("reading.count \(left) \(each.money(currency))") : Text("reading.portions \(left)")
    }

    /// 刚才这一次连着点掉的一共多少钱：最后一份过一分钟就收起来，时间线到点换一条（见 `Timeline`）。
    var purchase: String? {
        guard let current = ledger.currentPurchase(today: today, now: now) else { return nil }
        // 花完以后才提前存下的，这一次到此为止。
        if let closed = ledger.closedEarly?[today], closed > current.end { return nil }
        return ledger.amount(of: current.slots).money(currency)
    }

    /// 什么时候这一次就不算了，那时候要重画。
    var purchaseEnds: Date? {
        ledger.currentPurchase(today: today, now: now).map { $0.end.addingTimeInterval(Ledger.purchaseGap) }
    }

    /// 大字下面再一行提示，和 App 里一样排先后：这一次花了多少、提前用了几天、看的是哪天、已提前存下、
    /// 再点就用明天的、花了钱就点掉一份。`small`：小号只有一行，不说「点右边」，提前用了几天不带钱数。没有提示是 nil。
    func caption(_ day: Day, small: Bool) -> Text? {
        let ahead = ledger.daysAhead(today: today)
        if let purchase, day <= (open ?? today) {
            return Text("purchase.now \(purchase)")
        } else if ahead > 0, day >= today {
            // 小号看着提前用到的那天，中号左边是今天：都写提前用了几天、哪天起能花，和 App 里一样。
            // 小号只有一行，写短的：「提前 3 天 · 12月25日能花」。
            let from: Text? = open.flatMap { $0 > today ? dayName($0) : nil }
            if small {
                let short = Text("ahead.short \(ahead)")
                return from.map { short + Text("open.short \($0)") } ?? short
            }
            let long = Text("ahead.days \(ahead)") + Text("ahead.money \(ledger.borrowedAmount(today: today).money(currency))")
            return from.map { long + Text("open.from \($0)") } ?? long
        } else if day == today + 1 {
            return Text("day.tomorrow")
        } else if day > today {
            return Text(day.utcDate, format: Date.FormatStyle(timeZone: .gmt).month().day().weekday())
        } else if ledger.isClosedEarly(today) {
            return small ? Text("widget.closed") : Text("closed.early \(ledger.left(on: today))")
        } else if ledger.left(on: today) == 0, ledger.portions(on: today) > 0 {
            return small ? Text("widget.hint.next") : Text("hint.next")
        } else if !ledger.hasSpent {
            return Text("hint.first")
        }
        return nil
    }

    /// 一天怎么叫：明天，或者「12月25日」。
    private func dayName(_ day: Day) -> Text {
        day == today + 1 ? Text("day.tomorrow.inline") : Text(day.utcDate, format: Date.FormatStyle(timeZone: .gmt).month().day())
    }

    /// 回退按钮在不在：和 App 里一样，只在刚花掉一份、刚提前存下或刚退过一步的十秒里（`Ledger.undoWindow`）。
    var canUndo: Bool { ledger.canUndo(today: today, now: now) }

    /// 回退按钮什么时候收起来，那时候要重画。
    var undoEnds: Date? { ledger.undoEnds(today: today).flatMap { $0 > now ? $0 : nil } }
    /// 回退按钮的旁白：退一份，还是取回今天提前存下的。
    var undoLabel: LocalizedStringKey {
        if case .close? = ledger.lastStep(today: today) { "undo.reopen" } else { "undo" }
    }

    /// 旁白读一块板子：还剩几份、多少钱。
    func reading(_ day: Day) -> Text {
        Text("board.value \(ledger.usable(on: day)) \(amount(day))")
    }

    // MARK: 示例

    /// 还没设置时，添加小组件的那一页上给人看的样子：一个橘子，花了两瓣。钱按手机地区的货币写。
    static func sample(at now: Date) -> Ledger {
        var ledger = Ledger()
        let today = Day(now)
        let currency = Locale.current.currency?.identifier ?? "CNY"
        ledger.adopt(Plan(from: today, income: 6000, reserved: 0, payday: 1, split: .count(6), currency: currency), today: today)
        ledger.spend(2, today: today, at: now.addingTimeInterval(-3 * 3600))
        return ledger
    }
}
