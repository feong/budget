import BiteCore
import BiteSkins
import SwiftUI

/// 存放处：今天的画面往上拖，或者点底下露出的罐口进来；往下拖回去。拖的时候整页跟着手指走，手势在 `CanvasView`。
/// 平时也一直留着，等在今天底下。
/// 上面是一共存下多少，下面一行小字「照这样花，月底还能剩 ¥…」（12-21），中间是存放处本身（这个月存下的每一份都画出来），下面是这个月一天天累计存下多少的曲线（`MonthChart`），
/// 可以左右翻月份，按住曲线看那天存下多少、几点花了多少。原来这里的小月历 12-18 去掉了（Feong：和曲线重复）。
/// 同一个数只写一次（12-19）：一共存下多少写在最上面；罐子底下写这个月存下多少，只在有以前的月份、和上面的数不一样时才写；
/// 原来罐子底下的「这一期」和曲线上面的「这个月存下」都去掉了。以前的月份一个月一个小罐子，排在罐子底下的架子上（`Shelf`），
/// 点一个曲线翻到那个月。空出来的地方给曲线。
/// 存下的没有取出的入口。设置的齿轮只放在这里，它左边是消费历史（`HistoryView`，12-23 Feong）。
struct StoreScreen: View, Equatable {
    var skin: any Skin
    /// 镜头上下走到哪了。回到今天以后，曲线翻回这个月。
    var rise: Track
    var close: () -> Void
    var settings: () -> Void
    /// 打开消费历史，停在哪天。nil 是从最近的看起。
    var history: (Day?) -> Void
    /// 报出罐子该放的位置（本画面的坐标）。罐子本身由 `CanvasView` 画，好和今天底下露出的那截是同一个。
    var placed: (CGRect) -> Void = { _ in }

    @Environment(Budget.self) private var budget
    @Environment(\.colorScheme) private var scheme
    @Environment(\.quiet) private var quiet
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
        // 罐子里装的是这个月（每个月从 1 号算）。以前的月份有存下的，罐子底下才写这个月存下多少，不然和最上面的数一样。
        let start = ledger.plan(on: today)?.period(containing: today).start ?? MonthHeader.firstDay(of: today, monthsBack: 0)
        let thisMonth = ledger.saved(since: start, before: end)
        // 照这样花到月底还能剩多少，只看这个月，不跟着曲线翻。这个月剩下的都提前用完了就写确定的数。
        let monthEnd = ledger.monthEnd(today: today)
        // 以前的月份一个月一个小罐子，摆在大罐子底下的架子上。
        let months = Shelf.months(of: ledger, before: start)
        let first = MonthHeader.firstDay(of: today, monthsBack: MonthHeader.shown(monthsBack, ledger: ledger, today: today))
        let ink = skin.palette.ink(scheme)
        GeometryReader { proxy in
            // 有架子时小屏幕上罐子小一点，曲线才放得下。
            let crowded = !months.isEmpty && proxy.size.height < Self.roomy
            let width = proxy.size.width, slot = Self.slotSize(in: proxy.size, crowded: crowded)
            VStack(spacing: 0) {
                VStack(spacing: 0) {
                    HStack {
                        Button(action: close) {
                            Image(systemName: "chevron.down")
                                .font(.system(size: 18, weight: .semibold))
                                .frame(width: 48, height: 48)
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(.steady)
                        .accessibilityLabel("store.close")
                        .accessibilityIdentifier("store-close")
                        Spacer()
                        Button { history(nil) } label: {
                            Image(systemName: "list.bullet")
                                .font(.system(size: 18, weight: .semibold))
                                .frame(width: 48, height: 48)
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(.steady)
                        .accessibilityLabel("history.title")
                        .accessibilityIdentifier("history")
                        Button(action: settings) {
                            Image(systemName: "gearshape")
                                .font(.system(size: 19, weight: .semibold))
                                .frame(width: 48, height: 48)
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(.steady)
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
                        .opacity(quiet)
                        .accessibilityHidden(true)
                    // 照这样花，月底还能剩多少（12-21 Feong）：提前用了几天时一眼看出撑不撑得到月底。算法在 `Ledger.monthEnd`。
                    if let monthEnd {
                        Group {
                            switch monthEnd {
                            case .forecast(let forecast) where forecast < 0:
                                Text("store.forecast.over \((-forecast).about(currency))")
                            case .forecast(let forecast):
                                Text("store.forecast \(forecast.about(currency))")
                            // 这个月剩下的都提前用完了，月底存下多少已经定了，写准确的数。
                            case .settled(let saved):
                                Text("store.forecast.settled \(saved.money(currency))")
                            }
                        }
                        .font(.system(size: 15, weight: .medium, design: .rounded))
                        .opacity(quiet)
                        .lineLimit(1)
                        .minimumScaleFactor(0.8)
                        .padding(.top, 2)
                        .padding(.horizontal, 24)
                        .accessibilityIdentifier("forecast")
                    } else if total.portions == 0 {
                        // 头一天进来，一个空罐子写着 0：说一声怎么才会有（12-25）。
                        Text("guide.save.title")
                            .font(.system(size: 15, weight: .medium, design: .rounded))
                            .opacity(quiet)
                            .padding(.top, 2)
                            .accessibilityIdentifier("saved-none")
                    }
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
                if !months.isEmpty {
                    Text("store.month.saved \(Text(start.utcDate, format: Date.FormatStyle(timeZone: .gmt).month())) \(thisMonth.amount.money(currency))")
                        .font(.system(size: 15, weight: .medium, design: .rounded))
                        .opacity(quiet)
                        .padding(.top, 8)
                        .accessibilityIdentifier("saved-month")
                }

                Spacer(minLength: 8)
                if !months.isEmpty {
                    Shelf(months: months, skin: skin, currency: currency, shown: first, width: width, compact: crowded, ink: ink) { chosen in
                        monthsBack = chosen.map { MonthHeader.months(from: $0, to: today) } ?? 0
                    }
                    .padding(.bottom, 6)
                }
                VStack(spacing: 4) {
                    MonthHeader(ledger: ledger, today: today, monthsBack: $monthsBack)
                        .padding(.horizontal, 16)
                    MonthChart(ledger: ledger, days: ledger.month(of: first, today: today), today: today, first: first, currency: currency,
                               ink: ink, mark: skin.palette.accent, rise: rise) { history($0) }
                        // 换了月份就是另一条线，按月份认，停着的那天不带过去。
                        .id(first)
                        .padding(.horizontal, 24)
                }
                // 空出来的地方先给曲线，长到最高还有剩，才留在罐子和曲线中间。
                .layoutPriority(1)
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

    /// 比这矮的屏幕（iPhone SE 这样的）有架子时挤：罐子、架子上的小罐子都小一点。
    static let roomy: CGFloat = 700

    /// 罐子的空位多大：平时占屏幕高度的三成，挤的时候两成四。
    private static func slotSize(in size: CGSize, crowded: Bool = false) -> CGSize {
        let full = StoreView.size, share = crowded ? 0.24 : 0.3
        let scale = min(1, size.height * share / full.height, size.width * 0.7 / full.width)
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
        .buttonStyle(.steady)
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
