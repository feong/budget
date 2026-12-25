import BiteCore
import BiteSkins
import SwiftUI

/// 消费历史：每一次花钱，近的在前（12-23 Feong 要的单独一页）。从存放处右上角进来，或者点曲线上面那天的明细，直接停在那天。
///
/// 一天一块，一次一行：几点、标签、几份、多少钱。点一行展开，能换标签、退款。以前哪天花的都能退，退回来的去哪里见 `Ledger.refund`；
/// 退完底下写一句去了哪里，十秒里能撤销。标签只用来认出是哪一次，不做统计。
///
/// 历史多了按月折叠（12-24 Feong）：一打开只展开这个月（见 `[SpendingMonth].unfolded`），更早的一个月一行，写着一共花了多少，点一下展开，再点一下折起来。
struct HistoryView: View, Equatable {
    var skin: any Skin
    /// 打开时停在哪天。nil 是从最近的看起。
    var start: Day?
    /// 退了款、或者撤销了：能花的那天可能变了。
    var refunded: () -> Void
    var close: () -> Void

    /// 画布每次重算都会给一套新的回调，样子没变就不用跟着重算。账本变了它自己会知道。
    nonisolated static func == (a: HistoryView, b: HistoryView) -> Bool { a.skin.id == b.skin.id && a.start == b.start }

    var body: some View { HistoryPage(skin: skin, start: start, refunded: refunded, close: close) }
}

/// 历史那一页，状态都在这一层，不和上面那层并在一起：那层的 `==` 不看状态，并在一起时撞上过点开了一次、画面却不动的
/// （12-24，去掉 `==` 就好；看来 SwiftUI 比新旧闭包时也用它，当成没变）。
private struct HistoryPage: View {
    var skin: any Skin
    var start: Day?
    var refunded: () -> Void
    var close: () -> Void

    @Environment(Budget.self) private var budget
    @Environment(\.colorScheme) private var scheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    /// 展开的是哪一次，一次只开一条。
    @State private var open: Date?
    /// 展开着哪几个月（那个月的 1 号）。打开这一页时定下来，以后只有点了才变：退了款、过了零点都不会自己折起来。
    @State private var unfolded: Set<Day>?
    /// 点每个月的时候，屏幕上从它那一行到底边还有多高（见 `Drawer`）。
    @State private var rooms: [Int: CGFloat] = [:]
    @State private var naming: TagNaming.Request?
    @State private var pages = Pages()
    /// 退了几次、撤销了几次，只用来触发手感。
    @State private var done = 0

    var body: some View {
        let ledger = budget.ledger, months = pages.months(of: ledger), currency = ledger.currency ?? "CNY"
        let unfolded = unfolded ?? months.unfolded(today: budget.today, start: start)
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
                if !months.isEmpty {
                    Text("history.edit").font(.footnote.weight(.medium)).opacity(0.45)
                }
            }
            .padding(.bottom, 4)
            if months.isEmpty {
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
                        // 月份一共就几十行，都摆出来；一天一块的多，滚到哪摆到哪。
                        VStack(spacing: 0) {
                            ForEach(MonthPlace.all(months, unfolded: unfolded)) { place in
                                MonthLine(place: place, currency: currency, skin: skin) { fold(months, place.at, unfolded, y: $0) }
                                Drawer(open: place.open ? 1 : 0, room: rooms[place.id] ?? pages.height) {
                                    LazyVStack(spacing: 0) {
                                        ForEach(place.month.days) { day in
                                            DayCard(day: day, today: budget.today, ledger: ledger, currency: currency, skin: skin, open: opening,
                                                    mark: mark, name: { naming = .new(mark: $0) }, refund: refund)
                                        }
                                    }
                                }
                            }
                        }
                        .padding(.horizontal, 20)
                        // 退款以后底下那一条不挡住最后一行。
                        .padding(.bottom, 110)
                        .background { Grip(pages: pages) }
                    }
                    .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { pages.height = $0 }
                    .onAppear {
                        self.unfolded = unfolded
                        if let start { proxy.scrollTo(start, anchor: .top) }
                    }
                    // 展开的在最底下时，往上挪到整个看得见。
                    .onChange(of: open) { _, open in
                        pages.glide.stop()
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

    /// 展开一个月，或者折起来。`y` 是点在离这一页滚动的地方顶上多远。
    private func fold(_ months: [SpendingMonth], _ at: Int, _ unfolded: Set<Day>, y: CGFloat) {
        let month = months[at], height = pages.height
        pages.glide.stop()
        guard !unfolded.contains(month.first) else {
            rooms[month.id] = height - y
            return withAnimation(drawer) {
                self.unfolded = unfolded.subtracting([month.first])
                // 里面正开着的那一次也收掉，下次展开时都是收着的。
                if month.days.contains(where: { $0.list.contains { $0.id == open } }) { open = nil }
            }
        }
        // 靠下的月份一边展开一边往上挪，挪到离顶两成的地方，不然它的日子都在屏幕底下。
        let goal = height * 0.2, lifts = y > height * 0.45
        rooms[month.id] = height - (lifts ? goal : y)
        withAnimation(drawer) { self.unfolded = unfolded.union([month.first]) }
        if lifts { pages.lift(by: y - goal, still: reduceMotion) }
    }

    /// 减弱动态效果时不拉抽屉、不滚，直接换好，展开的那几天淡进来（见 `Drawer`）。
    private var drawer: Animation? { reduceMotion ? nil : Motion.drawer }

    /// 点开、收起一次。整页正往上挪的时候不算：手快点了两下月份，第二下会落在刚升上来的某一次上。
    private var opening: Binding<Date?> {
        Binding { open } set: { if CACurrentMediaTime() > pages.settles { open = $0 } }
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

/// 历史整页的数据。一年的账要算好几毫秒，账没变就用上次的：展开一行、改退几份、折起一个月都不用重算。
@MainActor
private final class Pages {
    /// 滚动的地方有多高。
    var height: CGFloat = 0
    weak var scroll: UIScrollView?
    let glide = Glide()
    /// 往上挪到什么时候停稳。
    var settles: CFTimeInterval = 0
    private var ledger: Ledger?
    private var months: [SpendingMonth] = []

    func months(of ledger: Ledger) -> [SpendingMonth] {
        guard ledger != self.ledger else { return months }
        self.ledger = ledger
        months = ledger.history().byMonth()
        return months
    }

    /// 展开靠下的月份时整页往上挪这么多，和抽屉走同一条曲线。日子拉出来多少才挪得了多少，不会挪过底：最早的那个月只有几天，就停在底上。
    /// 手指拖起来就停，跟着手指走。
    ///
    /// 不用 SwiftUI 的滚动：它按还没拉开时的长度算，靠底的月份下面没东西，一点都挪不动（12-24）。
    func lift(by distance: CGFloat, still: Bool) {
        guard let scroll else { return }
        let from = scroll.contentOffset.y, folded = scroll.contentSize.height
        var start: Double?
        settles = CACurrentMediaTime() + 0.6
        glide.run { [weak self] time in
            guard let scroll = self?.scroll, !scroll.isDragging else { return true }
            // 抽屉拉开的头一帧要摆出好几天，慢一拍。等它真的拉开了再算时间，不然一起步就跳一截。
            if start == nil, scroll.contentSize.height > folded { start = time }
            guard let start else { return time > 1 }
            let part = still ? 1 : Motion.slide.value(target: 1, time: time - start)
            let bottom = scroll.contentSize.height + scroll.adjustedContentInset.bottom - scroll.bounds.height
            scroll.contentOffset.y = max(from, min(from + distance * part, bottom))
            return time - start > 0.8
        }
    }
}

/// 拿到包着它的 `UIScrollView`，见 `Pages.lift`。
private struct Grip: UIViewRepresentable {
    var pages: Pages

    func makeUIView(context: Context) -> Finder {
        let view = Finder()
        view.pages = pages
        view.isUserInteractionEnabled = false
        return view
    }

    func updateUIView(_ view: Finder, context: Context) {}

    final class Finder: UIView {
        fileprivate weak var pages: Pages?

        override func didMoveToWindow() {
            super.didMoveToWindow()
            pages?.scroll = sequence(first: self as UIView, next: \.superview).lazy.compactMap { $0 as? UIScrollView }.first
        }
    }
}

/// 一个月摆在什么样的地方：展开着没有，上下挨着的是什么样。
private struct MonthPlace: Identifiable {
    var month: SpendingMonth
    /// 从最近的数起，第几个。
    var at: Int
    /// 能不能折。只有一个月时不能，也没有箭头。
    var folds: Bool
    var open: Bool
    /// 上面、下面那个月展开着没有。没有那个月是 nil。
    var above: Bool?
    var below: Bool?
    var id: Int { month.id }

    static func all(_ months: [SpendingMonth], unfolded: Set<Day>) -> [MonthPlace] {
        // 只有一个月就没什么好折的。
        let folds = months.count > 1, open = months.map { !folds || unfolded.contains($0.first) }
        return months.indices.map { at in
            MonthPlace(month: months[at], at: at, folds: folds, open: open[at],
                       above: at > 0 ? open[at - 1] : nil, below: at + 1 < months.count ? open[at + 1] : nil)
        }
    }
}

/// 拉开、推回的抽屉。底下的月份跟着它的底边走：拉开时让下去，推回时跟上来；里面的东西不动，露出到哪看到哪。
///
/// 一个月能有好几屏长，照全长走的话，看得见的那一屏一眨眼就过去了，剩下的时间都在屏幕外面。所以只走屏幕上看得见的那一截（`room`），
/// 全拉开的那一下才换成全长，多出来的在屏幕外面，看不出来。
private struct Drawer<Content: View>: View, Animatable {
    /// 拉开了多少：0 是推进去了，1 是全拉开。
    var open: CGFloat
    var room: CGFloat
    @ViewBuilder var content: Content

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    nonisolated var animatableData: CGFloat {
        get { open }
        set { open = newValue }
    }

    var body: some View {
        Tray(open: open, room: room) {
            if open > 0 { content.transition(reduceMotion ? .opacity.animation(.easeOut(duration: 0.3)) : .identity) }
        }
        .clipped()
    }

    private struct Tray: Layout {
        var open: CGFloat
        var room: CGFloat

        func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
            guard let content = subviews.first else { return CGSize(width: proposal.width ?? 0, height: 0) }
            let size = content.sizeThatFits(ProposedViewSize(width: proposal.width, height: nil))
            return CGSize(width: size.width, height: open < 1 ? min(size.height, room) * max(open, 0) : size.height)
        }

        func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
            subviews.first?.place(at: bounds.origin, proposal: ProposedViewSize(width: bounds.width, height: nil))
        }
    }
}

/// 一个月开头的一行：几月、这个月一共花了多少，右边的箭头是点一下能展开、能折起来。
/// 展开着的是一行大字，底下接着一天一块。折起来的几个月挨着的连成一块，和一天里的几次一样。
private struct MonthLine: View {
    var place: MonthPlace
    var currency: String
    var skin: any Skin
    /// 点在离顶上多远的地方。
    var toggle: (CGFloat) -> Void

    @Environment(\.colorScheme) private var scheme

    var body: some View {
        let month = place.month, ink = skin.palette.ink(scheme), open = place.open, amount = month.amount.money(currency)
        let joined = (above: !open && place.above == false, below: !open && place.below == false)
        let name = Text(month.first.utcDate, format: Date.FormatStyle(timeZone: .gmt).year().month(.wide))
        HStack(alignment: .firstTextBaseline, spacing: 10) {
            // 几个月挨着，名字要一样大。字大、屏幕窄的时候放不下，金额只写数字。
            name.font(.title3.weight(.semibold)).layoutPriority(1)
            Spacer(minLength: 0)
            ViewThatFits(in: .horizontal) {
                Text("history.month \(amount)")
                Text(verbatim: amount)
            }
            .font(.subheadline.weight(.medium))
            .monospacedDigit()
            .contentTransition(.numericText())
            .opacity(0.6)
            if place.folds {
                Image(systemName: "chevron.right")
                    .font(.system(size: 13, weight: .semibold))
                    .rotationEffect(.degrees(open ? 90 : 0))
                    .opacity(0.4)
            }
        }
        .lineLimit(1)
        .minimumScaleFactor(0.7)
        .padding(.horizontal, open ? 6 : 18)
        .frame(minHeight: 50)
        .background {
            let top: CGFloat = joined.above ? 0 : 18, bottom: CGFloat = joined.below ? 0 : 18
            UnevenRoundedRectangle(topLeadingRadius: top, bottomLeadingRadius: bottom, bottomTrailingRadius: bottom, topTrailingRadius: top, style: .continuous)
                .fill(skin.palette.plate(scheme, open ? 0 : 0.06))
        }
        .overlay(alignment: .top) { Rectangle().fill(ink.opacity(joined.above ? 0.07 : 0)).frame(height: 1).padding(.leading, 18) }
        .contentShape(Rectangle())
        .onTapGesture(coordinateSpace: .scrollView) { if place.folds { toggle($0.y) } }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(name + Text(verbatim: ", ") + Text("history.month \(amount)"))
        .accessibilityValue(place.folds ? Text(open ? "history.unfolded" : "history.folded") : Text(verbatim: ""))
        .accessibilityAddTraits(place.folds ? [.isHeader, .isButton] : .isHeader)
        .accessibilityAction(.default) { if place.folds { toggle(0) } }
        .accessibilityIdentifier("history-month-\(month.first.parts.year)-\(month.first.parts.month)")
        .padding(.top, gap)
        // 这一行为了好点，比字高出一截。展开着的底下接着一天一块，那截空的收回来，字和第一天还是挨着的。
        .padding(.bottom, open ? -13 : 0)
    }

    /// 和上面隔开多少。
    private var gap: CGFloat {
        switch (place.open, place.above) {
        case (true, nil): 3
        case (true, true): 19
        case (true, false): 11
        case (false, nil): 16
        case (false, true): 24
        case (false, false): 0
        }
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
            .background { RoundedRectangle(cornerRadius: 18, style: .continuous).fill(skin.palette.plate(scheme, 0.06)) }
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
                .background { Circle().fill(skin.palette.plate(scheme)) }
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
