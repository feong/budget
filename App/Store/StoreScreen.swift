import BiteCore
import BiteSkins
import SwiftUI

/// 存放处：今天的画面往上拖，或者点底下露出的罐口进来；往下拖回去。拖的时候画面跟着手指走，手势在 `CanvasView`。
/// 上面是一共存下多少，中间是存放处本身（这一期存下的每一份都画出来），下面是每天存下几份、以后哪几天已经提前用掉的小月历。
/// 存下的没有取出的入口。设置的齿轮只放在这里。
struct StoreScreen: View {
    var skin: any Skin
    var close: () -> Void
    var settings: () -> Void
    /// 报出罐子该放的位置（本画面的坐标）。罐子本身由 `CanvasView` 画，好和今天底下露出的那截是同一个。
    var placed: (CGRect) -> Void = { _ in }

    @Environment(Budget.self) private var budget
    @Environment(\.colorScheme) private var scheme
    /// 月历往前翻了几个月；往后翻（看提前用掉的日子）时是负数。
    @State private var monthsBack = 0

    var body: some View {
        let ledger = budget.ledger, today = budget.today
        let currency = ledger.plan(on: today)?.currency ?? "CNY"
        let total = ledger.saved(before: today)
        let period = ledger.plan(on: today)?.period(containing: today)
        let thisPeriod = ledger.saved(since: period?.start, before: today)
        let ink = skin.palette.ink(scheme)
        GeometryReader { proxy in
            let scale = min(1, proxy.size.height * 0.3 / StoreView.size.height, proxy.size.width * 0.7 / StoreView.size.width)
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

                // 罐子的空位。
                Color.clear
                    .frame(width: StoreView.size.width * scale, height: StoreView.size.height * scale)
                    .onGeometryChange(for: CGRect.self) { $0.frame(in: .named("store")) } action: { placed($0) }
                    .padding(.top, 16)
                    .accessibilityHidden(true)
                Text("store.period \(thisPeriod.portions) \(thisPeriod.amount.money(currency))")
                    .font(.system(size: 15, weight: .medium, design: .rounded))
                    .opacity(0.55)
                    .padding(.top, 8)
                    .accessibilityIdentifier("saved-period")

                Spacer(minLength: 12)
                MonthCalendar(ledger: ledger, today: today, ink: ink, mark: skin.palette.accent.base, monthsBack: $monthsBack)
                    .padding(.horizontal, 16)
                    .padding(.bottom, 12)
            }
            .foregroundStyle(ink)
            .frame(width: proxy.size.width, height: proxy.size.height)
            .coordinateSpace(.named("store"))
        }
        .fontDesign(.rounded)
        .dynamicTypeSize(...DynamicTypeSize.xxLarge)
        // 有底色，拖动时盖住下面的今天。往下拖回今天的手势在画布上，跟着手指走；左上角的按钮也能回去。
        .background { skin.palette.backdrop(scheme).ignoresSafeArea() }
        .contentShape(Rectangle())
    }
}

extension StoreScreen {
    /// 还没打开过存放处时，罐子位置的估算：顶栏、总额和一行小字下面。
    @MainActor static func estimatedSlot(in size: CGSize) -> CGRect {
        let scale = min(1, size.height * 0.3 / StoreView.size.height, size.width * 0.7 / StoreView.size.width)
        let width = StoreView.size.width * scale, height = StoreView.size.height * scale
        return CGRect(x: (size.width - width) / 2, y: 150, width: width, height: height)
    }
}

/// 每天存下几份的小月历，可以往前翻。今天和以后还没结算；以后的日子里已经提前用掉的，画一个灰色的饼，用掉多少就填多少，用完是整个实心。
/// 提前用到了下个月时，也能往后翻到那个月。
struct MonthCalendar: View {
    var ledger: Ledger
    var today: Day
    var ink: Color
    var mark: Color
    @Binding var monthsBack: Int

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
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 2), count: 7), spacing: 2) {
                ForEach(0..<7, id: \.self) { column in
                    Text(verbatim: weekdaySymbol(column))
                        .font(.system(size: 12, weight: .medium, design: .rounded))
                        .opacity(0.45)
                        .accessibilityHidden(true)
                }
                ForEach(Array(cells.enumerated()), id: \.offset) { _, day in
                    if let day { cell(day) } else { Color.clear.frame(height: 38) }
                }
            }
        }
        .animation(Motion.camera, value: monthsBack)
        .sensoryFeedback(.selection, trigger: monthsBack)
    }

    private func cell(_ day: Day) -> some View {
        let saved = ledger.savedPortions(on: day, today: today)
        let used = ledger.usedAhead(on: day, today: today)
        let whole = ledger.portions(on: day)
        let most = CGFloat(Plan.portionRange.upperBound)
        return VStack(spacing: 1) {
            Text(day.parts.day, format: .number)
                .font(.system(size: 11, weight: day == today ? .bold : .medium, design: .rounded))
                .opacity(day == today ? 0.9 : 0.45)
            ZStack {
                if let saved, saved > 0 {
                    // 圆点越大，那天存下越多。
                    Circle().fill(mark).frame(width: 10 + 14 * CGFloat(saved) / most, height: 10 + 14 * CGFloat(saved) / most)
                    Text(saved, format: .number)
                        .font(.system(size: 10, weight: .bold, design: .rounded))
                        .foregroundStyle(.white)
                } else if saved == 0 {
                    Circle().strokeBorder(ink.opacity(0.18), lineWidth: 1).frame(width: 10, height: 10)
                } else if let used {
                    // 提前用掉的：灰色描边里填一块饼，用掉几成填几成，和存下的彩色圆点分开。
                    ZStack {
                        Circle().strokeBorder(ink.opacity(0.4), lineWidth: 1.5)
                        Wedge(fraction: Double(used) / Double(max(whole, 1)))
                            .fill(ink.opacity(0.4))
                            .padding(3)
                    }
                    .frame(width: 18, height: 18)
                    .transition(.scale.combined(with: .opacity))
                }
            }
            .frame(height: 24)
        }
        .frame(maxWidth: .infinity, minHeight: 38)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(day.utcDate, format: Date.FormatStyle(timeZone: .gmt).month().day()))
        .accessibilityValue(saved.map { Text("store.day.saved \($0)") }
            ?? used.map { Text("store.day.ahead \($0) \(whole)") }
            ?? Text(verbatim: ""))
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

/// 从正上方顺时针填到 `fraction`（0…1）的一块饼。
private struct Wedge: Shape {
    var fraction: Double

    var animatableData: Double {
        get { fraction }
        set { fraction = newValue }
    }

    func path(in rect: CGRect) -> Path {
        let f = min(max(fraction, 0), 1)
        if f >= 1 { return Path(ellipseIn: rect) }
        let center = CGPoint(x: rect.midX, y: rect.midY)
        var path = Path()
        path.move(to: center)
        path.addArc(center: center, radius: min(rect.width, rect.height) / 2,
                    startAngle: .degrees(-90), endAngle: .degrees(-90 + 360 * f), clockwise: false)
        path.closeSubpath()
        return path
    }
}
