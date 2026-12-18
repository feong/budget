import BiteCore
import BiteSkins
import SwiftUI

/// 存放处：今天的画面往上拖，或者点底下露出的罐口进来；往下拖回去。拖的时候整页跟着手指走，手势在 `CanvasView`。
/// 平时也一直留着，等在今天底下。
/// 上面是一共存下多少，中间是存放处本身（这一期存下的每一份都画出来），下面是本月每天花了多少的一小条曲线（`MonthChart`），
/// 最下面是每天还剩多少（过去的就是存下的）、以后哪几天已经提前用掉的小月历。
/// 存下的没有取出的入口。设置的齿轮只放在这里。
struct StoreScreen: View, Equatable {
    var skin: any Skin
    /// 镜头上下走到哪了。回到今天以后，月历翻回这个月。
    var rise: Track
    var close: () -> Void
    var settings: () -> Void
    /// 报出罐子该放的位置（本画面的坐标）。罐子本身由 `CanvasView` 画，好和今天底下露出的那截是同一个。
    var placed: (CGRect) -> Void = { _ in }

    @Environment(Budget.self) private var budget
    @Environment(\.colorScheme) private var scheme
    /// 月历往前翻了几个月；往后翻（看提前用掉的日子）时是负数。
    @State private var monthsBack = 0
    /// 在曲线上划到哪天松手，月历就把那天圈出来一会儿。
    @State private var chartDay: Day?

    /// 画布每次重算都会给一套新的回调，样子没变就不用跟着重算。账本变了它自己会知道。
    nonisolated static func == (a: StoreScreen, b: StoreScreen) -> Bool { a.skin.id == b.skin.id && a.rise === b.rise }

    var body: some View {
        let ledger = budget.ledger, today = budget.today
        let currency = ledger.plan(on: today)?.currency ?? "CNY"
        // 今天提前存下了，今天的也算进去。
        let end = ledger.savedEnd(today: today)
        let total = ledger.saved(before: end)
        let period = ledger.plan(on: today)?.period(containing: today)
        let thisPeriod = ledger.saved(since: period?.start, before: end)
        let ink = skin.palette.ink(scheme)
        GeometryReader { proxy in
            let width = proxy.size.width, slot = Self.slotSize(in: proxy.size)
            VStack(spacing: 0) {
                VStack(spacing: 0) {
                    HStack {
                        Button(action: close) {
                            Image(systemName: "chevron.down")
                                .font(.system(size: 18, weight: .semibold))
                                .frame(width: 48, height: 48)
                                .contentShape(Rectangle())
                        }
                        .accessibilityLabel("store.close")
                        .accessibilityIdentifier("store-close")
                        Spacer()
                        Button(action: settings) {
                            Image(systemName: "gearshape")
                                .font(.system(size: 19, weight: .semibold))
                                .frame(width: 48, height: 48)
                                .contentShape(Rectangle())
                        }
                        .accessibilityLabel("settings.title")
                        .accessibilityIdentifier("settings")
                    }
                    .padding(.horizontal, 8)

                    Text(verbatim: total.amount.money(currency))
                        .font(.system(size: 52, weight: .semibold, design: .rounded))
                        .minimumScaleFactor(0.5)
                        .lineLimit(1)
                        .padding(.horizontal, 24)
                        .accessibilityLabel(Text("store.total \(total.portions) \(total.amount.money(currency))"))
                        .accessibilityIdentifier("saved-total")
                    Text("store.total.portions \(total.portions)")
                        .font(.system(size: 15, weight: .medium, design: .rounded))
                        .opacity(0.55)
                        .accessibilityHidden(true)
                }
                // 只量高度，空位在哪自己算。直接量空位的位置的话，整页挪动时每一帧量出来都不一样，罐子会跟着上下抖。
                .onGeometryChange(for: CGRect.self) {
                    CGRect(x: (width - slot.width) / 2, y: $0.size.height + 16, width: slot.width, height: slot.height)
                } action: { placed($0) }

                // 罐子的空位。
                Color.clear
                    .frame(width: slot.width, height: slot.height)
                    .padding(.top, 16)
                    .accessibilityHidden(true)
                Text("store.period \(thisPeriod.portions) \(thisPeriod.amount.money(currency))")
                    .font(.system(size: 15, weight: .medium, design: .rounded))
                    .opacity(0.55)
                    .padding(.top, 8)
                    .accessibilityIdentifier("saved-period")

                Spacer(minLength: 12)
                let month = ledger.month(of: today, today: today)
                if month.count > 1 {
                    MonthChart(days: month, today: today, currency: currency, ink: ink, mark: skin.palette.accent, rise: rise,
                               height: proxy.size.height < 700 ? 40 : 56) { day in
                        monthsBack = MonthCalendar.months(from: day, to: today)
                        chartDay = day
                    }
                    .padding(.horizontal, 24)
                    .padding(.bottom, 10)
                }
                MonthCalendar(ledger: ledger, today: today, ink: ink, mark: skin.palette.accent, monthsBack: $monthsBack, circled: chartDay)
                    .modifier(Homing(rise: rise, monthsBack: $monthsBack))
                    .padding(.horizontal, 16)
                    .padding(.bottom, 12)
            }
            .foregroundStyle(ink)
            .frame(width: proxy.size.width, height: proxy.size.height, alignment: .top)
        }
        .fontDesign(.rounded)
        .dynamicTypeSize(...DynamicTypeSize.xxLarge)
        // 往下拖回今天的手势在画布上；左上角的按钮也能回去。底色用画布的：两页上下错开整块屏幕，不会叠在一起。
        .contentShape(Rectangle())
        .task(id: chartDay) {
            guard chartDay != nil else { return }
            try? await Task.sleep(for: .seconds(2.5))
            if !Task.isCancelled { chartDay = nil }
        }
    }
}

/// 镜头回到今天、停稳以后，把月历翻回这个月，下次进来又从这个月看起。单独放在这里，镜头开始走、停下时不牵动整页。
private struct Homing: ViewModifier {
    var rise: Track
    @Binding var monthsBack: Int

    func body(content: Content) -> some View {
        content.onChange(of: !rise.moving && rise.end == 0) { _, home in if home { monthsBack = 0 } }
    }
}

extension StoreScreen {
    /// 存放处还没报出空位时，罐子位置的估算：顶栏、总额和一行小字下面。
    static func estimatedSlot(in size: CGSize) -> CGRect {
        let slot = slotSize(in: size)
        return CGRect(x: (size.width - slot.width) / 2, y: 150, width: slot.width, height: slot.height)
    }

    private static func slotSize(in size: CGSize) -> CGSize {
        let full = StoreView.size, scale = min(1, size.height * 0.3 / full.height, size.width * 0.7 / full.width)
        return CGSize(width: full.width * scale, height: full.height * scale)
    }
}

/// 小月历，可以往前翻。每个日期外面套一个圆圈表示那天还剩多少：没花是整圈，花了就缺一块。以后的日子只有提前用掉过才画圈。圆圈底下画那天用的皮肤的一小份，过去的日子按当时用的皮肤。今天的日期用主色，整格铺一层淡底。
/// 提前用到了下个月时，也能往后翻到那个月。
struct MonthCalendar: View {
    var ledger: Ledger
    var today: Day
    var ink: Color
    var mark: Color
    @Binding var monthsBack: Int
    /// 在曲线上松手停的那天，圈出来一会儿。
    var circled: Day? = nil
    /// 点开了哪一天，看那天几点花了多少。
    @State private var shownDay: Day?

    private var calendar: Calendar { .current }

    var body: some View {
        // 提前用掉的日子在以后几个月时，最多能往后翻到那个月；放回之后翻过头的那几个月不再显示。
        let ahead = ledger.lastBorrowedDay(today: today).map { Self.months(from: today, to: $0) } ?? 0
        let shown = max(monthsBack, -ahead)
        let first = Self.firstDay(of: today, monthsBack: shown)
        let next = Self.firstDay(of: today, monthsBack: shown - 1)
        let earliest = ledger.plans.first?.from ?? today
        let lead = ((first.weekday - calendar.firstWeekday) % 7 + 7) % 7
        let cells: [Day?] = Array(repeating: nil, count: lead) + (0..<(next - first)).map { first + $0 }
        VStack(spacing: 6) {
            HStack {
                pager("chevron.left", label: "store.month.previous", id: "month-previous", enabled: first > earliest) { monthsBack = shown + 1 }
                Spacer()
                Text(first.utcDate, format: Date.FormatStyle(timeZone: .gmt).year().month(.wide))
                    .font(.system(size: 16, weight: .semibold, design: .rounded))
                    .accessibilityIdentifier("month")
                Spacer()
                pager("chevron.right", label: "store.month.next", id: "month-next", enabled: shown > -ahead) { monthsBack = shown - 1 }
            }
            // 不用 LazyVGrid：它要等一行露出来才去摆，正好摆在手指往上拖的时候。
            VStack(spacing: 2) {
                HStack(spacing: 2) {
                    ForEach(0..<7, id: \.self) { column in
                        Text(verbatim: weekdaySymbol(column))
                            .font(.system(size: 12, weight: .medium, design: .rounded))
                            .opacity(0.45)
                            .frame(maxWidth: .infinity)
                            .accessibilityHidden(true)
                    }
                }
                ForEach(0..<(cells.count + 6) / 7, id: \.self) { week in
                    HStack(spacing: 2) {
                        ForEach(0..<7, id: \.self) { column in
                            let index = week * 7 + column
                            if index < cells.count, let day = cells[index] { cell(day) } else { Color.clear.frame(height: 39) }
                        }
                    }
                }
            }
        }
        .animation(Motion.camera, value: monthsBack)
        .sensoryFeedback(.selection, trigger: monthsBack)
    }

    private func cell(_ day: Day) -> some View {
        let saved = ledger.savedPortions(on: day, today: today)
        let used = ledger.usedAhead(on: day, today: today)
        let ring = ledger.ring(on: day, today: today)
        let isToday = day == today
        let skin = ledger.skin(on: day)
        return VStack(spacing: 2) {
            Text(day.parts.day, format: .number)
                .font(.system(size: 11, weight: isToday ? .bold : .medium, design: .rounded))
                // 今天的日期用皮肤的主色，整格再铺一层同色的淡底。
                .foregroundStyle(isToday ? mark : ink)
                .opacity(isToday ? 1 : ring == nil ? 0.45 : 0.75)
                .frame(width: 24, height: 24)
                .overlay {
                    if let ring {
                        // 圆圈套住日期，表示这天还剩多少：没花是整圈，花一份就缺一块，花完只剩底下那圈淡的。
                        // 亮的弧线从正上方顺时针走到剩下的比例。
                        ZStack {
                            Circle().stroke(ink.opacity(0.12), lineWidth: 2)
                            Circle()
                                .trim(from: 0, to: Double(ring.left) / Double(ring.whole))
                                .stroke(ink.opacity(0.55), style: StrokeStyle(lineWidth: 2, lineCap: .round))
                                .rotationEffect(.degrees(-90))
                        }
                        .frame(width: 22, height: 22)
                        .transition(.opacity)
                    }
                }
            // 圆圈底下是那天用的皮肤的一小份（橘子一瓣、一只羊、一张钞票……），过去的日子按当时用的画。
            // 用实物而不是颜色：草莓和石榴、羊和钞票的主色太像，小格子里分不出来。
            ZStack {
                if ring != nil { TokenView(skin: Skins.skin(skin), size: 11, variant: day.number) }
            }
            .frame(height: 11)
        }
        .frame(maxWidth: .infinity, minHeight: 39)
        .background {
            if isToday { RoundedRectangle(cornerRadius: 10, style: .continuous).fill(mark.opacity(0.16)) }
        }
        .overlay {
            // 曲线上划到这天松手：描一圈主色的框，过一会儿淡掉。
            if circled == day {
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .stroke(mark, lineWidth: 1.5)
                    .transition(.opacity)
            }
        }
        .animation(Motion.touch, value: circled == day)
        // 有圆圈的日子（过去、今天、提前用过的以后）点一下，看那天几点花了多少。
        .contentShape(Rectangle())
        .onTapGesture { if ring != nil { shownDay = day } }
        .popover(isPresented: Binding { shownDay == day } set: { if !$0 { shownDay = nil } }, arrowEdge: .bottom) {
            DayPurchases(ledger: ledger, day: day, today: today)
                .presentationCompactAdaptation(.popover)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(ring == nil
            ? Text(day.utcDate, format: Date.FormatStyle(timeZone: .gmt).month().day())
            : Text(day.utcDate, format: Date.FormatStyle(timeZone: .gmt).month().day()) + Text(verbatim: ", ") + Text(SkinChoice.fixed(skin).name))
        .accessibilityValue(saved.map { Text("store.day.saved \($0)") }
            ?? used.map { Text("store.day.ahead \($0) \(ring?.whole ?? 0)") }
            ?? ring.map { Text("store.day.left \($0.left) \($0.whole)") }
            ?? Text(verbatim: ""))
        .accessibilityAddTraits(ring != nil ? .isButton : [])
        .accessibilityAction { if ring != nil { shownDay = day } }
        .accessibilityIdentifier("day-\(day)")
    }

    private func pager(_ symbol: String, label: LocalizedStringKey, id: String, enabled: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 15, weight: .semibold))
                .frame(width: 44, height: 44)
                .contentShape(Rectangle())
        }
        .disabled(!enabled)
        .opacity(enabled ? 1 : 0.25)
        .accessibilityLabel(label)
        .accessibilityIdentifier(id)
    }

    private func weekdaySymbol(_ column: Int) -> String {
        let symbols = calendar.veryShortStandaloneWeekdaySymbols
        return symbols[(column + calendar.firstWeekday - 1) % 7]
    }

    /// 从 `from` 所在的月份到 `to` 所在的月份隔了几个月。
    static func months(from: Day, to: Day) -> Int {
        let a = from.parts, b = to.parts
        return (b.year * 12 + b.month) - (a.year * 12 + a.month)
    }

    /// 今天所在的月份往前数 `monthsBack` 个月，那个月的 1 号。
    static func firstDay(of today: Day, monthsBack: Int) -> Day {
        let parts = today.parts
        let months = parts.year * 12 + parts.month - 1 - monthsBack
        let year = months >= 0 ? months / 12 : (months - 11) / 12
        return Day(year, months - year * 12 + 1, 1)
    }
}

/// 月历上点开的一天。重点是那天存下多少钱（含零头，提前存下的也算）；还没过完的今天写还剩多少，以后提前用过的日子写提前用了多少。
/// 下面小字是那天的份是几点花掉的，每次多少钱：连着点的几份合成一次（`Ledger.purchases(on:)`，和今天画面上“这一次花了多少”同一个规则），
/// 只写金额，不写几份。提前用掉的日子，点下去的时刻在前面的日子，连日期一起写。
struct DayPurchases: View {
    var ledger: Ledger
    var day: Day
    var today: Day

    var body: some View {
        let purchases = ledger.purchases(on: day)
        let currency = ledger.plan(on: day)?.currency ?? "CNY"
        VStack(alignment: .leading, spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                // 日期后面写那天用的皮肤。
                (Text(day.utcDate, format: Date.FormatStyle(timeZone: .gmt).month().day().weekday())
                    + Text(verbatim: " · ") + Text(SkinChoice.fixed(ledger.skin(on: day)).name))
                    .font(.system(size: 13, weight: .medium, design: .rounded))
                    .foregroundStyle(.secondary)
                headline(currency: currency)
                    .font(.system(size: 26, weight: .semibold, design: .rounded))
                    .monospacedDigit()
                    .lineLimit(1)
                    .minimumScaleFactor(0.6)
            }
            if !purchases.isEmpty {
                // 一天点很多次时也放得下：超过一屏就在里面滚。
                ScrollView {
                    VStack(spacing: 6) {
                        ForEach(purchases, id: \.self) { purchase in
                            let time = Date.FormatStyle.dateTime.hour().minute()
                            HStack {
                                Text(purchase.start, format: Day(purchase.start) == day ? time : time.month().day())
                                Spacer(minLength: 24)
                                Text(verbatim: ledger.amount(of: purchase.slots).money(currency))
                            }
                            .font(.system(size: 15, weight: .medium, design: .rounded))
                            .foregroundStyle(.secondary)
                            .monospacedDigit()
                            .accessibilityElement(children: .combine)
                        }
                    }
                }
                .scrollBounceBehavior(.basedOnSize)
                .frame(maxHeight: 240)
                .fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(16)
        .frame(minWidth: 200, alignment: .leading)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("day-purchases")
    }

    /// 顶上的大字：过去的日子和提前存下的今天是存下多少；还没过完的今天是还剩多少；以后的日子是提前用了多少。
    private func headline(currency: String) -> Text {
        if ledger.savedPortions(on: day, today: today) != nil {
            Text("store.day.saved.amount \(ledger.saved(since: day, before: day + 1).amount.money(currency))")
        } else if day > today {
            Text("store.day.ahead.amount \(ledger.amount(of: ledger.spentIndexes(on: day).map { Slot(day, $0) }).money(currency))")
        } else {
            Text("store.day.left.amount \(ledger.leftAmount(on: day).money(currency))")
        }
    }
}
