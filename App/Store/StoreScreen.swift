import BiteCore
import BiteSkins
import SwiftUI

/// 存放处：今天的画面往上拖，或者点底下露出的罐口进来；往下拖回去。拖的时候整页跟着手指走，手势在 `CanvasView`。
/// 平时也一直留着，等在今天底下。
/// 上面是一共存下多少，中间是存放处本身（这一期存下的每一份都画出来），下面是一个月每天花了多少的曲线（`MonthChart`），
/// 可以左右翻月份，点一天看那天存下多少、几点花了多少。原来这里的小月历 12-18 去掉了（Feong：和曲线重复）。
/// 存下的没有取出的入口。设置的齿轮只放在这里。
struct StoreScreen: View, Equatable {
    var skin: any Skin
    /// 镜头上下走到哪了。回到今天以后，曲线翻回这个月。
    var rise: Track
    var close: () -> Void
    var settings: () -> Void
    /// 报出罐子该放的位置（本画面的坐标）。罐子本身由 `CanvasView` 画，好和今天底下露出的那截是同一个。
    var placed: (CGRect) -> Void = { _ in }

    @Environment(Budget.self) private var budget
    @Environment(\.colorScheme) private var scheme
    /// 曲线往前翻了几个月；往后翻（看提前用掉的日子）时是负数。
    @State private var monthsBack = 0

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
                VStack(spacing: 4) {
                    MonthHeader(ledger: ledger, today: today, monthsBack: $monthsBack)
                        .padding(.horizontal, 16)
                    let first = MonthHeader.firstDay(of: today, monthsBack: MonthHeader.shown(monthsBack, ledger: ledger, today: today))
                    MonthChart(ledger: ledger, days: ledger.month(of: first, today: today), today: today, currency: currency,
                               ink: ink, mark: skin.palette.accent, rise: rise, height: proxy.size.height < 700 ? 88 : 132)
                        // 换了月份就是另一条线，按月份认，手指按着的那天、弹出的明细都不带过去。
                        .id(first)
                        .padding(.horizontal, 24)
                }
                .modifier(Homing(rise: rise, monthsBack: $monthsBack))
                .padding(.bottom, 20)
            }
            .foregroundStyle(ink)
            .frame(width: proxy.size.width, height: proxy.size.height, alignment: .top)
        }
        .fontDesign(.rounded)
        .dynamicTypeSize(...DynamicTypeSize.xxLarge)
        // 往下拖回今天的手势在画布上；左上角的按钮也能回去。底色用画布的：两页上下错开整块屏幕，不会叠在一起。
        .contentShape(Rectangle())
    }
}

/// 镜头回到今天、停稳以后，把曲线翻回这个月，下次进来又从这个月看起。单独放在这里，镜头开始走、停下时不牵动整页。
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

/// 曲线上面的一行：哪年哪月，左右翻。往前能翻到第一个分法开始的月份；提前用到了以后几个月时，也能往后翻到那个月，放回之后翻过头的那几个月不再显示。
struct MonthHeader: View {
    var ledger: Ledger
    var today: Day
    @Binding var monthsBack: Int

    var body: some View {
        let shown = Self.shown(monthsBack, ledger: ledger, today: today)
        let first = Self.firstDay(of: today, monthsBack: shown)
        let earliest = ledger.plans.first?.from ?? today
        let ahead = Self.ahead(ledger: ledger, today: today)
        HStack {
            pager("chevron.left", label: "store.month.previous", id: "month-previous", enabled: first > earliest) { monthsBack = shown + 1 }
            Spacer()
            Text(first.utcDate, format: Date.FormatStyle(timeZone: .gmt).year().month(.wide))
                .font(.system(size: 16, weight: .semibold, design: .rounded))
                .accessibilityIdentifier("month")
            Spacer()
            pager("chevron.right", label: "store.month.next", id: "month-next", enabled: shown > -ahead) { monthsBack = shown - 1 }
        }
        .sensoryFeedback(.selection, trigger: monthsBack)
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

    /// 提前用掉的日子最远在以后第几个月。
    static func ahead(ledger: Ledger, today: Day) -> Int {
        ledger.lastBorrowedDay(today: today).map { months(from: today, to: $0) } ?? 0
    }

    /// 实际看的是往前第几个月：往后最多到提前用掉的最远那个月。
    static func shown(_ monthsBack: Int, ledger: Ledger, today: Day) -> Int {
        max(monthsBack, -ahead(ledger: ledger, today: today))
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

/// 曲线上点开的一天（原来是月历上点开的）。重点是那天存下多少钱（含零头，提前存下的也算）；还没过完的今天写还剩多少，以后提前用过的日子写提前用了多少。
/// 下面小字是那天几点花了多少钱：连着点的几份合成一次（和今天画面上“这一次花了多少”同一个规则），只写金额，不写几份。
/// 过去和今天按点下去的那天算（`Ledger.purchases(madeOn:)`），一次用掉以后几天的份也整笔写在点下去的那天；
/// 以后提前用过的日子写那天的份是哪几次用掉的（`Ledger.purchases(on:)`），点下去的时刻在前面的日子，连日期一起写。
struct DayPurchases: View {
    var ledger: Ledger
    var day: Day
    var today: Day

    var body: some View {
        // 过去和今天：那天点下去的每一次，一次用掉以后几天的也是整笔（12-18 Feong）。以后的日子：那天的份是哪几次提前用掉的。
        let purchases = day > today ? ledger.purchases(on: day) : ledger.purchases(madeOn: day)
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

    /// 顶上的大字：过去的日子和提前存下的今天是存下多少（日额减去那天点下去花的，花得比日额多就写多花了多少）；还没过完的今天是还剩多少；以后的日子是提前用了多少。
    private func headline(currency: String) -> Text {
        if ledger.savedPortions(on: day, today: today) != nil {
            // 和曲线一样，按那天点下去花的算：日额减去那天花的。一次用掉了以后几天的，这天就是多花了。
            let spent = ledger.purchases(madeOn: day).reduce(Decimal(0)) { $0 + ledger.amount(of: $1.slots) }
            let net = (ledger.plan(on: day)?.dailyAmount(on: day) ?? 0) - spent
            return net < 0 ? Text("store.day.over.amount \((-net).money(currency))")
                : Text("store.day.saved.amount \(net.money(currency))")
        } else if day > today {
            return Text("store.day.ahead.amount \(ledger.amount(of: ledger.spentIndexes(on: day).map { Slot(day, $0) }).money(currency))")
        } else {
            return Text("store.day.left.amount \(ledger.leftAmount(on: day).money(currency))")
        }
    }
}
