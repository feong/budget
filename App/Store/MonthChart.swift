import BiteCore
import SwiftUI

/// 存放处下面的曲线：这个月从 1 号起一共存下多少，一天天攒起来（12-18 Feong 选的，只有这一种）。下面铺一层淡淡的皮肤主色。
/// 圆滑的一条，不是折线（12-24 Feong），每天的数都准准地在线上（`MonthCurve`）。
/// 横着从 1 号排到月底，一天一格，底下标着 1 号、15 号和月底；还没开始记账的日子空着；
/// 线只画到今天，今天这一点是今天不再花的话今晚的数。
/// 一根淡淡的零线一直画到月底，右头写着 ¥0（12-24 Feong 看不出上面那条线是零）：线在它上面多高就是累计存下多少，在下面多深就是累计多花了多少。
/// 竖着按实际的多少定高低，零总在图里（12-18 Feong 去掉了「一分不花能存多少」那根虚线）。
/// 线从零画起，第一天花超了，也看得出从零掉下去多少；上个月就提前用掉了这个月的，从欠着的数画起。
/// 一次花的钱整笔算在点下去的那天（12-18 Feong），连着用掉以后几天的那天，线会往下掉，甚至掉到零下面；那几天到了、没再花，又补回来。
/// 存放处空出来的地方都给曲线，最高 `tallest`。
///
/// 从今天往上拉进存放处时，线跟着镜头从左往右画出来，松手停在哪画到哪；停稳在存放处时，今天那个点轻轻跳一下。
/// 手指按住左右划，曲线上面那块跟着写那天的明细（`DayDetail`：存下多少、累计多少、几点花了多少、那天的皮肤）。
/// 松手后停在那天，再按别的日子就换过去，点一下停着的那天就收起。
/// 进存放处时默认停在今天（12-21 Feong），上面那块直接是今天的明细；回到今天、停稳以后又放回今天。翻到别的月份时什么都不停着。
/// 原来是松手才弹出一个小框（12-19 改掉：框的箭头对不准那天，开着框时点别的日子只是关框，还挡住上面的月份）。
/// 在这里竖着拖照常是回今天：一竖着走，就不再算划曲线，停着的那天也照旧。
struct MonthChart: View {
    var ledger: Ledger
    var days: [DayMoney]
    var today: Day
    /// 看的是哪个月：那个月的 1 号。
    var first: Day
    var currency: String
    var ink: Color
    var mark: Color
    var rise: Track
    /// 点了明细里几点花了多少那一行：打开消费历史，停在那天。
    var open: (Day) -> Void

    /// 曲线最矮、最高多高。空出来的地方多就高一点，小屏幕上也不会挤得看不清。
    static let shortest: CGFloat = 64
    static let tallest: CGFloat = 170

    /// 停着的那天，上面那块写它的明细。一开始停在今天（看的是这个月时）。
    @State private var selected: Day?
    /// 这一下按下去时停着的是哪天：只是点一下停着的那天，就收起；竖着拖走了，放回这一天。按下去以前是 nil。
    @State private var pressed: Press?
    /// 旁白一格一格读到的那天。
    @State private var spoken: Day?

    init(ledger: Ledger, days: [DayMoney], today: Day, first: Day, currency: String, ink: Color, mark: Color, rise: Track,
         open: @escaping (Day) -> Void) {
        self.ledger = ledger
        self.days = days
        self.today = today
        self.first = first
        self.currency = currency
        self.ink = ink
        self.mark = mark
        self.rise = rise
        self.open = open
        _selected = State(initialValue: Self.home(days, today: today))
    }

    /// 默认停着的那天：这个月就是今天，别的月份什么都不停。
    static func home(_ days: [DayMoney], today: Day) -> Day? {
        days.contains { $0.day == today } ? today : nil
    }

    private struct Press: Equatable {
        var before: Day?
        var vertical = false
        var moved = false
    }

    var body: some View {
        let curve = MonthCurve(days)
        let shown = selected.flatMap { day in days.first { $0.day == day } }
        VStack(alignment: .leading, spacing: 10) {
            DayDetail(ledger: ledger, day: shown, today: today, first: first, currency: currency, ink: ink, open: open)
            HStack(alignment: .zeroLine, spacing: 6) {
                VStack(spacing: 10) {
                    plot(curve)
                    DayMarks(length: length, first: first, ink: ink)
                }
                ZeroMark(currency: currency, ink: ink)
            }
        }
        // 只在手指按着换日子时轻轻一格；默认停回今天时不震。
        .sensoryFeedback(.selection, trigger: selected) { _, now in now != nil && pressed != nil }
        .modifier(Clearing(rise: rise, selected: $selected, home: Self.home(days, today: today)))
    }

    /// 线、今天那个点、停着的那天。按住左右划换日子（`scrub`）。
    private func plot(_ curve: MonthCurve) -> some View {
        GeometryReader { proxy in
            let size = proxy.size
            ZStack(alignment: .topLeading) {
                Lines(curve: curve, length: length, ink: ink, mark: mark)
                    .equatable()
                    .modifier(Reveal(rise: rise))
                    .frame(width: size.width + Lines.overhang)
                if let day = days.first(where: { $0.day == today }), let total = day.total {
                    TodayDot(rise: rise, mark: mark)
                        .position(point(day.day, total, on: curve, in: size))
                }
                if let selected, let day = days.first(where: { $0.day == selected }) {
                    // 停着的那天：一根竖线，存下的线上一个点。
                    Rectangle()
                        .fill(ink.opacity(0.3))
                        .frame(width: 1, height: size.height)
                        .position(x: x(day.day, in: size.width), y: size.height / 2)
                    if let total = day.total {
                        Circle()
                            .fill(mark)
                            .stroke(ink.opacity(0.8), lineWidth: 1.5)
                            .frame(width: 8, height: 8)
                            .position(point(day.day, total, on: curve, in: size))
                    }
                }
            }
            // 月底那天在最右边，手指按在旁边的 ¥0 上也算。
            .contentShape(Rectangle().size(width: size.width + 24, height: size.height))
            .gesture(scrub(width: size.width))
        }
        .frame(minHeight: Self.shortest, maxHeight: Self.tallest)
        .alignmentGuide(.zeroLine) { Lines.y(0, on: curve, height: $0.height) }
        .contentShape(.accessibility, Rectangle())
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text("store.chart"))
        .accessibilityValue((selected ?? spoken).flatMap { day in days.first { $0.day == day } }.map(words) ?? Text(""))
        .accessibilityAdjustableAction { direction in
            let current = (selected ?? spoken).flatMap { day in days.firstIndex { $0.day == day } }
                ?? days.firstIndex { $0.day == today } ?? days.count - 1
            let next = direction == .increment ? current + 1 : current - 1
            if days.indices.contains(next) { selected = days[next].day }
            spoken = selected
        }
        .accessibilityIdentifier("month-chart")
    }

    /// 旁白读的一天：日期和那天的数。
    private func words(_ day: DayMoney) -> Text {
        Text(day.day.utcDate, format: Date.FormatStyle(timeZone: .gmt).month().day()) + Text(verbatim: ", ") + DayDetail.amounts(day, ledger: ledger, currency: currency)
    }

    /// 这个月有几天。横轴总是 1 号到月底。
    private var length: Int {
        Day.daysInMonth(year: first.parts.year, month: first.parts.month)
    }

    private func x(_ day: Day, in width: CGFloat) -> CGFloat {
        Lines.x(Double(day.parts.day), length: length, width: width)
    }

    /// 离手指最近的、有账的那天。
    private func nearest(_ location: CGFloat, width: CGFloat) -> Day? {
        days.map(\.day).min { abs(x($0, in: width) - location) < abs(x($1, in: width) - location) }
    }

    private func point(_ day: Day, _ value: Decimal, on curve: MonthCurve, in size: CGSize) -> CGPoint {
        CGPoint(x: x(day, in: size.width), y: Lines.y(NSDecimalNumber(decimal: value).doubleValue, on: curve, height: size.height))
    }

    /// 按住就停在手指底下那天，左右划跟着换；松手还停着。只是点了一下停着的那天，就收起。
    /// 一竖着走就放手，让画布把存放处拖回今天，停着的那天放回按下去以前的。
    private func scrub(width: CGFloat) -> some Gesture {
        DragGesture(minimumDistance: 0)
            .onChanged { value in
                var press = pressed ?? Press(before: selected)
                defer { pressed = press }
                let move = value.translation
                guard !press.vertical else { return }
                if hypot(move.width, move.height) > Track.slack && abs(move.height) > abs(move.width) {
                    press.vertical = true
                    selected = press.before
                    return
                }
                guard let day = nearest(value.location.x, width: width) else { return }
                if selected != day {
                    if pressed != nil { press.moved = true }
                    selected = day
                }
            }
            .onEnded { _ in
                defer { pressed = nil }
                guard let press = pressed, !press.vertical, !press.moved, selected == press.before else { return }
                selected = nil
            }
    }
}

/// 回到今天、停稳以后，停着的那天放回默认的今天，下次进来还是先看到今天。单独放在这里，镜头开始走、停下时不牵动整条曲线。
private struct Clearing: ViewModifier {
    var rise: Track
    @Binding var selected: Day?
    /// 默认停着的那天：这个月是今天，别的月份是 nil。
    var home: Day?

    func body(content: Content) -> some View {
        content.onChange(of: !rise.moving && rise.end == 0) { _, back in if back { selected = home } }
    }
}

/// 曲线上面那一块：停着的那天的明细（原来是月历上点开、后来是曲线上弹出的小框）。高度固定，换一天、收起来，曲线都不跳。
/// 第一行是日期和那天用的皮肤，右边是到那天累计多少，和曲线上那个点的高低是同一个数；
/// 第二行大字是那天存下多少（还没过完的今天是还剩多少，以后提前用过的日子是提前用了多少），自己占一整行：
/// 原来累计写在大字右边，「这天的钱已在 12月19日 提前用掉」放不下，后面被省略了（12-24 Feong）；
/// 第三行是那天几点花了多少钱：连着点的几份合成一次（和今天画面上“这一次花了多少”同一个规则），记过标签的写上标签，只写金额，不写几份。
/// 一行放不下的后面省略，点一下打开消费历史看那天的全部（12-23，以前花得多的日子后面几次看不到）。
/// 过去和今天按点下去的那天算（`Ledger.purchases(madeOn:)`），一次用掉以后几天的份也整笔写在点下去的那天；
/// 以后提前用过的日子写那天的份是哪几次用掉的（`Ledger.purchases(on:)`），点下去的时刻在前面的日子，连日期一起写。
/// 什么都没停着时，这个月只淡淡写一句怎么看；翻到别的月份，大字写那个月存下多少，免得以为还是这个月。
struct DayDetail: View {
    var ledger: Ledger
    var day: DayMoney?
    var today: Day
    var first: Day
    var currency: String
    var ink: Color
    var open: (Day) -> Void
    @Environment(\.quiet) private var quiet

    static let height: CGFloat = 70

    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            if let day {
                HStack(alignment: .firstTextBaseline, spacing: 12) {
                    Text(day.day.utcDate, format: Date.FormatStyle(timeZone: .gmt).month().day().weekday())
                        + Text(verbatim: " · ") + Text(SkinChoice.fixed(ledger.skin(on: day.day)).name)
                    Spacer(minLength: 0)
                    if let total = Self.total(day, ledger: ledger, currency: currency) { total.monospacedDigit() }
                }
                .font(.system(size: 13, weight: .medium, design: .rounded))
                .opacity(quiet)
                .lineLimit(1)
                .minimumScaleFactor(0.7)
                Self.headline(day, ledger: ledger, currency: currency)
                    .font(.system(size: 22, weight: .semibold, design: .rounded))
                    .monospacedDigit()
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
                purchases(day)
                    .font(.system(size: 13, weight: .medium, design: .rounded))
                    .monospacedDigit()
                    .opacity(quiet)
                    .lineLimit(1)
            } else {
                Text("store.detail.hint")
                    .font(.system(size: 13, weight: .medium, design: .rounded))
                    .opacity(quiet - 0.15)
                if let saved = monthSaved {
                    Text("store.month.saved \(Text(first.utcDate, format: Date.FormatStyle(timeZone: .gmt).month())) \(saved)")
                        .font(.system(size: 22, weight: .semibold, design: .rounded))
                        .monospacedDigit()
                        .lineLimit(1)
                        .minimumScaleFactor(0.7)
                        .accessibilityIdentifier("month-saved")
                }
            }
        }
        .foregroundStyle(ink)
        .frame(maxWidth: .infinity, minHeight: Self.height, maxHeight: Self.height, alignment: .topLeading)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier(day == nil ? "chart-hint" : "day-purchases")
    }

    /// 翻到以前的月份时，那个月存下多少（和那个月的小罐子上写的一样）。看着这个月、或者以后的月份是 nil。
    private var monthSaved: String? {
        let start = MonthHeader.firstDay(of: today, monthsBack: 0)
        guard first < start else { return nil }
        let next = Day(first.parts.year, first.parts.month, Day.daysInMonth(year: first.parts.year, month: first.parts.month)) + 1
        return ledger.saved(since: first, before: next).amount.money(currency)
    }

    /// 第三行：那天几点花了多少，一次一段，放不下的往后省略。过去和今天没花就写没花。
    @ViewBuilder private func purchases(_ day: DayMoney) -> some View {
        let date = day.day
        let list = date > today ? ledger.purchases(on: date) : ledger.purchases(madeOn: date)
        if list.isEmpty {
            if date <= today { Text("store.detail.none") }
        } else {
            let time = Date.FormatStyle.dateTime.hour().minute()
            // 以后的日子提前用过的，是在前面哪天花的就打开哪天。
            let made = list.last.map { Day($0.start) } ?? date
            HStack(spacing: 4) {
                list.enumerated().reduce(Text(verbatim: "")) { line, item in
                    let (index, purchase) = item
                    let tag = ledger.title(ofTag: purchase.tag).map { " " + $0 } ?? ""
                    return line + Text(verbatim: index == 0 ? "" : "  ·  ")
                        + Text(purchase.start, format: Day(purchase.start) == date ? time : time.month().day())
                        + Text(verbatim: tag + " " + ledger.amount(of: purchase.slots).money(currency))
                }
                .accessibilityAddTraits(.isButton)
                .accessibilityAction { open(made) }
                .accessibilityIdentifier("day-history")
                Image(systemName: "chevron.right").font(.system(size: 10, weight: .bold)).accessibilityHidden(true)
            }
            // 字只有一行高，按得到的地方上下都宽一点。
            .contentShape(Rectangle().inset(by: -10))
            .onTapGesture { open(made) }
        }
    }

    /// 大字：过去的日子和提前存下的今天是存下多少（日额减去那天点下去花的，花得比日额多就写多花了多少）；还没过完的今天是还剩多少；
    /// 以后提前用过的日子是提前用了多少，没动过的是那天能花多少。
    static func headline(_ day: DayMoney, ledger: Ledger, currency: String) -> Text {
        if let left = day.left {
            Text("store.day.left.amount \(left.money(currency))")
        } else if let net = day.net, net >= 0, let early = ledger.usedUpEarlier(day.day) {
            // 这天的钱早在前面的日子提前用掉了：不写「存下」（按点下去的那天算，这天几乎没花，会写成存下了一整天），
            // 写是哪天用掉的。多花的那笔记在那天（12-21 Feong）。这天自己又提前用了以后的、多花了的，照旧写多花了。
            Text("store.day.usedEarlier \(Text(early.utcDate, format: Date.FormatStyle(timeZone: .gmt).month().day()))")
        } else if let net = day.net {
            // 和曲线一样，按那天点下去花的算。一次用掉了以后几天的，这天就是多花了。
            net < 0 ? Text("store.day.over.amount \((-net).money(currency))") : Text("store.day.saved.amount \(net.money(currency))")
        } else if let ahead = day.ahead {
            Text("store.day.ahead.amount \(ahead.money(currency))")
        } else {
            Text("store.chart.later \(day.allowance.money(currency))")
        }
    }

    /// 第一行右边：到那天累计存下多少（今天是今晚累计）；以后提前用过的日子是还能花多少；没动过的以后的日子没有。
    /// 曲线在零线下面的日子写「累计多花」，不写负号（12-24）：「累计 -¥1,629」看不出是什么的累计。
    static func total(_ day: DayMoney, ledger: Ledger, currency: String) -> Text? {
        if let total = day.total, total < -0.005 {
            day.left != nil ? Text("store.detail.tonight.over \((-total).money(currency))") : Text("store.detail.total.over \((-total).money(currency))")
        } else if let total = day.total {
            day.left != nil ? Text("store.detail.tonight \(total.money(currency))") : Text("store.detail.total \(total.money(currency))")
        } else if day.ahead != nil {
            Text("store.detail.canSpend \(ledger.leftAmount(on: day.day).money(currency))")
        } else {
            nil
        }
    }

    /// 旁白读的那天的数：大字和到那天累计多少。
    static func amounts(_ day: DayMoney, ledger: Ledger, currency: String) -> Text {
        let headline = headline(day, ledger: ledger, currency: currency)
        guard let total = total(day, ledger: ledger, currency: currency) else { return headline }
        return headline + Text(verbatim: ", ") + total
    }
}

/// 曲线底下标几个日子：1 号、15 号、月底，和曲线上的位置对齐。
private struct DayMarks: View {
    var length: Int
    var first: Day
    var ink: Color
    @Environment(\.quiet) private var quiet

    var body: some View {
        GeometryReader { proxy in
            let width = proxy.size.width
            ZStack(alignment: .topLeading) {
                ForEach([1, 15, length], id: \.self) { day in
                    mark(day).position(x: Lines.x(Double(day), length: length, width: width), y: 7)
                }
            }
        }
        .frame(height: 14)
        .accessibilityHidden(true)
    }

    private func mark(_ day: Int) -> some View {
        Text(Day(first.parts.year, first.parts.month, day).utcDate, format: Date.FormatStyle(timeZone: .gmt).day())
            .font(.system(size: 11, weight: .medium, design: .rounded))
            .monospacedDigit()
            .foregroundStyle(ink.opacity(quiet - 0.15))
            .fixedSize()
    }
}

extension VerticalAlignment {
    private enum ZeroLine: AlignmentID {
        static func defaultValue(in context: ViewDimensions) -> CGFloat { context[VerticalAlignment.center] }
    }

    /// 曲线的零线有多高，右头的「¥0」对着它。
    fileprivate static let zeroLine = VerticalAlignment(ZeroLine.self)
}

/// 零线右头的「¥0」。单独占一窄条，曲线画到月底也不会压着它；不占高度，零线在最上面时曲线不会被它顶下来。
private struct ZeroMark: View {
    var currency: String
    var ink: Color
    @Environment(\.quiet) private var quiet

    var body: some View {
        Text(verbatim: Decimal(0).money(currency))
            .font(.system(size: 11, weight: .medium, design: .rounded))
            .foregroundStyle(ink.opacity(quiet - 0.15))
            .fixedSize()
            .frame(height: 0)
            .allowsHitTesting(false)
            .accessibilityHidden(true)
    }
}

/// 存下的线和下面那层淡色，还有一直画到月底的零线。账本没变就不重画，镜头怎么走都不用重算。
private struct Lines: View, Equatable {
    var curve: MonthCurve
    var length: Int
    var ink: Color
    var mark: Color

    /// 画布比曲线宽出来一点：画到月底时，线头的圆角不会被切掉。
    static let overhang: CGFloat = 3

    var body: some View {
        Canvas { context, size in
            let width = size.width - Self.overhang
            func at(_ number: Double, _ value: Double) -> CGPoint {
                CGPoint(x: Self.x(number, length: length, width: width), y: Self.y(value, on: curve, height: size.height))
            }
            // 零线从 1 号一直画到月底，看得出这个月还剩多少天。天天有剩时它在最下面，天天都是负的时在最上面。
            let zero = at(0, 0).y
            var line = Path()
            line.move(to: CGPoint(x: 0, y: zero))
            line.addLine(to: CGPoint(x: width, y: zero))
            context.stroke(line, with: .color(ink.opacity(0.12)), lineWidth: 1)
            // 从这个月开始时的数（零，或者上个月就欠着的）画起，到今天为止。
            let values = curve.values, slopes = curve.slopes, start = Double(curve.start)
            guard values.count > 1 else { return }
            var saved = Path()
            saved.move(to: at(start, values[0]))
            for index in 1..<values.count {
                let day = start + Double(index)
                saved.addCurve(to: at(day, values[index]),
                               control1: at(day - 2 / 3, values[index - 1] + slopes[index - 1] / 3),
                               control2: at(day - 1 / 3, values[index] - slopes[index] / 3))
            }
            // 存下的线，和它到零之间的淡色。
            var area = saved
            area.addLine(to: at(start + Double(values.count - 1), 0))
            area.addLine(to: at(start, 0))
            area.closeSubpath()
            context.fill(area, with: .color(mark.opacity(0.18)))
            context.stroke(saved, with: .color(mark), style: StrokeStyle(lineWidth: 2, lineCap: .round, lineJoin: .round))
        }
        .accessibilityHidden(true)
    }

    /// 几号过完时的横坐标：一天一格，最左边（0）是这个月刚开始，月底在最右，没账的日子也占着位置。
    nonisolated static func x(_ number: Double, length: Int, width: CGFloat) -> CGFloat {
        width * number / CGFloat(length)
    }

    /// 金额的纵坐标，上下各留一点给线的粗细。
    nonisolated static func y(_ value: Double, on curve: MonthCurve, height: CGFloat) -> CGFloat {
        let inset: CGFloat = 2
        return height - inset - curve.height(of: value) * (height - inset * 2)
    }
}

/// 跟着镜头从左往右露出来：镜头从今天往存放处走到哪，就画到哪。只在这里读 `rise`，曲线本身不跟着重算。
/// 减弱动态效果、或者点按钮进来（不是手指拖的）时，直接整条显示。
private struct Reveal: ViewModifier {
    var rise: Track

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func body(content: Content) -> some View {
        let shown = reduceMotion && !rise.riding ? 1 : Self.progress(rise.at)
        content.mask(alignment: .leading) {
            Rectangle().scaleEffect(x: max(shown, 0.001), y: 1, anchor: .leading)
        }
    }

    /// 存放处升上来三成以后才开始画，到停稳刚好画完：一开始曲线还在屏幕下面，看不到。
    static func progress(_ at: CGFloat) -> CGFloat {
        min(max((at - 0.3) / 0.7, 0), 1)
    }
}

/// 今天花到的那个点。镜头停稳在存放处时轻轻跳一下；没画到今天时不露出来。
private struct TodayDot: View {
    var rise: Track
    var mark: Color

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var bounces = 0

    var body: some View {
        let arrived = rise.end == 1 && !rise.moving
        Circle()
            .fill(mark)
            .frame(width: 7, height: 7)
            .opacity(reduceMotion && !rise.riding || Reveal.progress(rise.at) >= 0.98 ? 1 : 0)
            .keyframeAnimator(initialValue: CGFloat(1), trigger: bounces) { dot, scale in
                dot.scaleEffect(scale)
            } keyframes: { _ in
                KeyframeTrack {
                    SpringKeyframe(1.8, duration: 0.16, spring: .snappy)
                    SpringKeyframe(1, duration: 0.4, spring: .bouncy)
                }
            }
            .onChange(of: arrived) { _, now in if now && !reduceMotion { bounces += 1 } }
            .accessibilityHidden(true)
    }
}
