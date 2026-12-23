import BiteCore
import BiteSkins
import SwiftUI

/// 消费历史：每一次花钱，近的在前（12-23 Feong 要的单独一页）。从存放处右上角进来，或者点曲线上面那天的明细，直接停在那天。
///
/// 一天一块，一次一行：几点、标签、几份、多少钱。点一行展开，能换标签、退款。以前哪天花的都能退，退回来的去哪里见 `Ledger.refund`；
/// 退完底下写一句去了哪里，十秒里能撤销。标签只用来认出是哪一次，不做统计。
struct HistoryView: View, Equatable {
    var skin: any Skin
    /// 打开时停在哪天。nil 是从最近的看起。
    var start: Day?
    /// 退了款、或者撤销了：能花的那天可能变了。
    var refunded: () -> Void
    var close: () -> Void

    @Environment(Budget.self) private var budget
    @Environment(\.colorScheme) private var scheme
    /// 展开的是哪一次，一次只开一条。
    @State private var open: Date?
    @State private var naming: TagNaming.Request?
    @State private var pages = Pages()
    /// 退了几次、撤销了几次，只用来触发手感。
    @State private var done = 0

    /// 画布每次重算都会给一套新的回调，样子没变就不用跟着重算。账本变了它自己会知道。
    nonisolated static func == (a: HistoryView, b: HistoryView) -> Bool { a.skin.id == b.skin.id && a.start == b.start }

    var body: some View {
        let ledger = budget.ledger, book = pages.book(of: ledger), currency = ledger.currency ?? "CNY"
        VStack(spacing: 0) {
            HStack {
                Button(action: close) {
                    Image(systemName: "chevron.left")
                        .font(.system(size: 18, weight: .semibold))
                        .frame(width: 48, height: 48)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.steady)
                .accessibilityLabel("settings.close")
                .accessibilityIdentifier("history-close")
                Spacer()
            }
            .padding(.horizontal, 8)
            VStack(spacing: 6) {
                Text("history.title")
                    .font(.title2.weight(.semibold))
                    .accessibilityAddTraits(.isHeader)
                // 每一行看着只是一行字，得说一声点了能做什么。
                if !book.days.isEmpty {
                    Text("history.edit").font(.footnote.weight(.medium)).opacity(0.45)
                }
            }
            .padding(.bottom, 4)
            if book.days.isEmpty {
                Text("history.empty")
                    .font(.subheadline.weight(.medium))
                    .opacity(0.6)
                    .multilineTextAlignment(.center)
                    .padding(.horizontal, 32)
                    .padding(.top, 48)
                    .accessibilityIdentifier("history-empty")
                Spacer()
            } else {
                ScrollViewReader { proxy in
                    ScrollView {
                        LazyVStack(spacing: 0) {
                            ForEach(book.days) { day in
                                VStack(spacing: 0) {
                                    if let month = book.months[day.day] { monthLine(day.day, month, currency) }
                                    DayCard(day: day, today: budget.today, ledger: ledger, currency: currency, skin: skin, open: $open,
                                            mark: mark, name: { naming = .new(mark: $0) }, refund: refund)
                                }
                                .id(day.day)
                            }
                        }
                        .padding(.horizontal, 20)
                        // 退款以后底下那一条不挡住最后一行。
                        .padding(.bottom, 110)
                    }
                    .onAppear { if let start { proxy.scrollTo(start, anchor: .top) } }
                    // 展开的在最底下时，往上挪到整个看得见。
                    .onChange(of: open) { _, open in
                        if let open { withAnimation(Motion.portion) { proxy.scrollTo(open) } }
                    }
                }
            }
        }
        .foregroundStyle(skin.palette.ink(scheme))
        .overlay(alignment: .bottom) {
            RefundNote(skin: skin) {
                withAnimation(Motion.portion) { budget.undoRefund() }
                done += 1
                refunded()
            }
        }
        .fontDesign(.rounded)
        .dynamicTypeSize(...DynamicTypeSize.xxLarge)
        .modifier(TagNaming(request: $naming))
        .sensoryFeedback(.impact(flexibility: .soft), trigger: done)
    }

    /// 一个月开头的一行：几月、这个月一共花了多少。
    private func monthLine(_ day: Day, _ amount: Decimal, _ currency: String) -> some View {
        HStack(alignment: .firstTextBaseline) {
            Text(day.utcDate, format: Date.FormatStyle(timeZone: .gmt).year().month(.wide))
                .font(.title3.weight(.semibold))
            Spacer()
            Text("history.month \(amount.money(currency))")
                .font(.subheadline.weight(.medium))
                .monospacedDigit()
                .opacity(0.6)
        }
        .padding(.horizontal, 6)
        .padding(.top, 16)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isHeader)
        .accessibilityIdentifier("history-month-\(day.parts.year)-\(day.parts.month)")
    }

    private func mark(_ purchase: Purchase, _ tag: String) {
        withAnimation(Motion.touch) { budget.mark(purchase, as: purchase.tag == tag ? nil : tag) }
    }

    private func refund(_ purchase: Purchase, _ count: Int) {
        withAnimation(Motion.portion) {
            guard budget.refund(purchase, count: count) != nil else { return }
            // 全退了，这一行就没了；只退了几份，收起来看得见还剩多少。
            open = nil
        }
        done += 1
        refunded()
    }
}

/// 历史整页的数据。一年的账要算好几毫秒，账没变就用上次的：展开一行、改退几份都不用重算。
@MainActor
private final class Pages {
    struct Book {
        var days: [SpendingDay] = []
        /// 每个月排在最前面的那天，和那个月一共花了多少。
        var months: [Day: Decimal] = [:]
    }

    private var ledger: Ledger?
    private var book = Book()

    func book(of ledger: Ledger) -> Book {
        guard ledger != self.ledger else { return book }
        self.ledger = ledger
        book = Book(days: ledger.history())
        var head: Day?
        for day in book.days {
            if head.map({ ($0.parts.year, $0.parts.month) != (day.day.parts.year, day.day.parts.month) }) ?? true { head = day.day }
            if let head { book.months[head, default: 0] += day.amount }
        }
        return book
    }
}

/// 一天的一块：日期和那天用的皮肤，这天一共花了多少，下面一次一行。
private struct DayCard: View {
    var day: SpendingDay
    var today: Day
    var ledger: Ledger
    var currency: String
    var skin: any Skin
    @Binding var open: Date?
    var mark: (Purchase, String) -> Void
    var name: (Purchase) -> Void
    var refund: (Purchase, Int) -> Void

    @Environment(\.colorScheme) private var scheme

    var body: some View {
        let ink = skin.palette.ink(scheme), worn = Skins.skin(ledger.skin(on: day.day))
        VStack(spacing: 8) {
            HStack(spacing: 7) {
                TokenView(skin: worn, size: 20)
                    .colorMultiply(worn.palette.light(scheme))
                    .accessibilityHidden(true)
                title
                Spacer()
                Text(verbatim: day.amount.money(currency)).monospacedDigit()
            }
            .font(.subheadline.weight(.semibold))
            .opacity(0.7)
            .padding(.horizontal, 6)
            .accessibilityElement(children: .combine)
            .accessibilityIdentifier("history-day-\(day.day)")
            VStack(spacing: 0) {
                ForEach(Array(day.list.enumerated()), id: \.element.id) { index, spending in
                    if index > 0 { Rectangle().fill(ink.opacity(0.07)).frame(height: 1).padding(.leading, 18) }
                    SpendingRow(spending: spending, ledger: ledger, currency: currency, skin: skin, id: "spending-\(day.day)-\(index)",
                                open: open == spending.id) {
                        withAnimation(Motion.portion) { open = open == spending.id ? nil : spending.id }
                    } mark: { mark(spending.purchase, $0) } name: { name(spending.purchase) } refund: { refund(spending.purchase, $0) }
                        .id(spending.id)
                }
            }
            .background { RoundedRectangle(cornerRadius: 18, style: .continuous).fill(ink.opacity(0.06)) }
            .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
        }
        .padding(.top, 16)
    }

    private var title: Text {
        let date = Text(day.day.utcDate, format: Date.FormatStyle(timeZone: .gmt).month().day().weekday())
        return switch today - day.day {
        case 0: Text("history.today")
        case 1: Text("history.yesterday")
        default: date
        }
    }
}

/// 一次花钱。平时一行，展开了下面是标签和退款。
private struct SpendingRow: View {
    var spending: Spending
    var ledger: Ledger
    var currency: String
    var skin: any Skin
    var id: String
    var open: Bool
    var toggle: () -> Void
    var mark: (String) -> Void
    var name: () -> Void
    var refund: (Int) -> Void

    @Environment(\.colorScheme) private var scheme
    /// 退几份。nil 是全退。
    @State private var chosen: Int?

    private var whole: Int { spending.purchase.slots.count }
    private var count: Int { min(chosen ?? whole, whole) }

    var body: some View {
        let tag = ledger.title(ofTag: spending.purchase.tag), time = Text(spending.purchase.start, format: Self.clock)
        VStack(spacing: 0) {
            // 字大、屏幕窄的时候放不下，先省掉几份，再省略标签。
            ViewThatFits(in: .horizontal) {
                line(time, tag, portions: true)
                line(time, tag, portions: false)
            }
            .monospacedDigit()
            .contentTransition(.numericText())
            .padding(.horizontal, 18)
            .frame(minHeight: 50)
            .contentShape(Rectangle())
            .onTapGesture(perform: toggle)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(time + Text(verbatim: ", ") + (tag.map { Text(verbatim: $0) } ?? Text("tag.none")) + Text(verbatim: ", ")
                + Text("history.portions \(whole)") + Text(verbatim: ", \(spending.amount.money(currency))"))
            .accessibilityHint("history.edit")
            .accessibilityAddTraits(open ? [.isButton, .isSelected] : .isButton)
            .accessibilityAction(.default, toggle)
            .accessibilityIdentifier(id)
            if open {
                VStack(alignment: .leading, spacing: 14) {
                    Flow {
                        ForEach(tags) { tag in
                            TagChip(title: tag.title, chosen: tag.id == spending.purchase.tag, skin: skin, height: 32, id: "mark-\(tag.id)") { mark(tag.id) }
                        }
                        TagChip(skin: skin, height: 32, id: "mark-new", tap: name)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    refunding
                }
                .padding(.horizontal, 18)
                .padding(.top, 2)
                .padding(.bottom, 16)
                .transition(.opacity)
            }
        }
        // 收起来以后，下次展开又是全退。
        .onChange(of: open) { chosen = nil }
    }

    private static let clock = Date.FormatStyle.dateTime.hour().minute()
    /// 写出来最宽的时刻（10:58 PM）。每一行的时刻都占这么宽，后面的标签才上下对齐。
    private static let widest = Day(2026, 1, 1).start().addingTimeInterval(22 * 3600 + 58 * 60)

    private func line(_ time: Text, _ tag: String?, portions: Bool) -> some View {
        HStack(spacing: 12) {
            ZStack(alignment: .leading) {
                Text(Self.widest, format: Self.clock).hidden()
                time
            }
            .font(.subheadline.weight(.medium))
            .opacity(0.6)
            .fixedSize()
            if let tag { Text(verbatim: tag).font(.headline).lineLimit(1) }
            Spacer(minLength: 4)
            if portions { Text("history.portions \(whole)").font(.subheadline.weight(.medium)).opacity(0.5).fixedSize() }
            Text(verbatim: spending.amount.money(currency)).font(.headline).fixedSize()
        }
    }

    /// 能选的标签。这一次记的那个要是删掉了，也摆出来，看得出选着什么。
    private var tags: [SpendTag] {
        ledger.allTags.filter { $0.removed != true || $0.id == spending.purchase.tag }
    }

    /// 退几份：一开始是全退，只有一份的不用选。
    private var refunding: some View {
        let ink = skin.palette.ink(scheme)
        // 从最后点下去的退起，和 `Ledger.refund` 一样。
        let amount = ledger.amount(of: Array(spending.purchase.slots.suffix(count)))
        return HStack(spacing: 0) {
            if whole > 1 {
                step("minus", "refund.fewer", "refund-fewer", enabled: count > 1) { chosen = count - 1 }
                // 写不下就只写数字。
                ViewThatFits(in: .horizontal) {
                    Text("history.portions \(count)")
                    Text(verbatim: "\(count)")
                }
                .font(.headline)
                .monospacedDigit()
                .contentTransition(.numericText(value: Double(count)))
                .lineLimit(1)
                .frame(minWidth: 52)
                .accessibilityIdentifier("refund-count")
                step("plus", "refund.more", "refund-more", enabled: count < whole) { chosen = count + 1 }
            } else {
                Text("refund.title").font(.headline)
            }
            Spacer(minLength: 8)
            Text("refund.do \(amount.money(currency))")
                .font(.subheadline.weight(.semibold))
                .monospacedDigit()
                .contentTransition(.numericText(value: NSDecimalNumber(decimal: amount).doubleValue))
                .fixedSize()
                .foregroundStyle(skin.palette.backdrop(scheme))
                .padding(.horizontal, 18)
                .frame(height: 38)
                .background { Capsule().fill(ink) }
                .contentShape(Capsule())
                .onTapGesture { refund(count) }
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(Text("refund.do \(amount.money(currency))"))
                .accessibilityAddTraits(.isButton)
                .accessibilityAction { refund(count) }
                .accessibilityIdentifier("refund")
        }
        .animation(Motion.touch, value: count)
        .sensoryFeedback(.selection, trigger: chosen) { _, now in now != nil }
    }

    private func step(_ symbol: String, _ label: LocalizedStringKey, _ id: String, enabled: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 14, weight: .bold))
                .frame(width: 34, height: 34)
                .background { Circle().fill(skin.palette.ink(scheme).opacity(0.07)) }
                .frame(width: 42, height: 42)
                .contentShape(Rectangle())
        }
        .buttonStyle(.steady)
        .disabled(!enabled)
        .opacity(enabled ? 1 : 0.3)
        .padding(.horizontal, -4)
        .accessibilityLabel(label)
        .accessibilityIdentifier(id)
    }
}

/// 退款以后底下的一条：退了多少、去了哪里，右边撤销。十秒后收起来。
private struct RefundNote: View {
    var skin: any Skin
    var undo: () -> Void

    @Environment(Budget.self) private var budget
    @Environment(\.colorScheme) private var scheme
    /// 到点了再看一次。账没变，画面不会自己重算。
    @State private var check = 0

    var body: some View {
        let _ = check
        // 反过来的颜色：底下的行从它后面滑过去，一眼分得开。
        let ink = skin.palette.ink(scheme), paper = skin.palette.backdrop(scheme), now = budget.refunded, ends = now?.ends
        ZStack {
            if let refund = now?.refund {
                HStack(spacing: 12) {
                    VStack(alignment: .leading, spacing: 3) {
                        Text(verbatim: title(refund)).font(.headline)
                        Text(verbatim: Self.places(refund)).font(.subheadline.weight(.medium)).opacity(0.65)
                    }
                    .lineLimit(2)
                    .minimumScaleFactor(0.8)
                    .accessibilityElement(children: .combine)
                    .accessibilityIdentifier("refund-note")
                    Spacer(minLength: 0)
                    Button(action: undo) {
                        Text("picker.undo")
                            .font(.subheadline.weight(.semibold))
                            .padding(.horizontal, 16)
                            .frame(height: 38)
                            .background { Capsule().fill(paper.opacity(0.18)) }
                            .contentShape(Capsule())
                    }
                    .buttonStyle(.steady)
                    .accessibilityIdentifier("refund-undo")
                }
                .padding(.leading, 20)
                .padding(.trailing, 14)
                .padding(.vertical, 14)
                .foregroundStyle(paper)
                .background {
                    RoundedRectangle(cornerRadius: 24, style: .continuous)
                        .fill(ink)
                        .shadow(color: .black.opacity(0.18), radius: 16, y: 6)
                }
                .padding(.horizontal, 16)
                .padding(.bottom, 12)
                .transition(.opacity.combined(with: .move(edge: .bottom)))
            }
        }
        .animation(Motion.portion, value: ends)
        // 十秒就收起来，旁白不会自己走到这里，念一遍。
        .onChange(of: ends) {
            if let refund = now?.refund { AccessibilityNotification.Announcement(title(refund) + String(localized: "refund.join") + Self.places(refund)).post() }
        }
        .task(id: ends) {
            guard let ends else { return }
            try? await Task.sleep(for: .seconds(max(0, budget.seconds(until: ends)) + 0.05))
            if !Task.isCancelled { withAnimation(Motion.portion) { check += 1 } }
        }
    }

    /// 「还回提前用的 5 份，今天多出 9 份，存下 6 份」，没有的不写。
    private static func places(_ refund: Refund) -> String {
        var parts: [String] = []
        if refund.later > 0 { parts.append(String(localized: "refund.later \(refund.later)")) }
        if refund.today > 0 { parts.append(String(localized: "refund.today \(refund.today)")) }
        if refund.saved > 0 { parts.append(String(localized: "refund.saved \(refund.saved)")) }
        return parts.joined(separator: String(localized: "refund.join"))
    }

    private func title(_ refund: Refund) -> String {
        String(localized: "refund.done \(refund.portions) \(refund.amount.money(budget.ledger.currency ?? "CNY"))")
    }
}
