import BiteCore
import SwiftUI

/// 存放处下面的曲线：一个月每天花了多少连成一条线，背后一条虚线是每天能花多少。
/// 线在虚线下面的部分就是存下的（还没过完的今天是还剩的），铺一层淡淡的皮肤主色。虚线一直画到月底，花的线只画到今天；
/// 以后已经提前用掉的日子，在用掉的钱数那里画一个空心的点。
///
/// 从今天往上拉进存放处时，线跟着镜头从左往右画出来，松手停在哪画到哪；停稳在存放处时，今天那个点轻轻跳一下。
/// 手指按住左右划，上面一行写那天花了多少、存了多少；松手时弹出那天的明细（`DayPurchases`：存下多少、几点花了多少、那天的皮肤），
/// 和原来月历上点一天一样。在这里竖着拖照常是回今天：一竖着走，就不再算划曲线。
struct MonthChart: View {
    var ledger: Ledger
    var days: [DayMoney]
    var today: Day
    var currency: String
    var ink: Color
    var mark: Color
    var rise: Track
    var height: CGFloat

    /// 手指正按着、或刚松手还在显示的那天。
    @State private var touched: Day?
    /// 这一下竖着走了，是在往下拖回今天，不算划曲线。
    @State private var vertical = false
    /// 松手的次数。松手后过一会儿，上面一行换回本月一共花了多少。
    @State private var releases = 0
    /// 旁白一格一格读到的那天。
    @State private var spoken: Day?
    /// 弹出明细的那天。
    @State private var shownDay: Day?

    var body: some View {
        let top = max(days.map(\.allowance).max() ?? 0, 0.01)
        VStack(alignment: .leading, spacing: 6) {
            caption
                .font(.system(size: 13, weight: .medium, design: .rounded))
                .monospacedDigit()
                .lineLimit(1)
                .minimumScaleFactor(0.7)
                .opacity(touched == nil ? 0.55 : 0.8)
                .frame(maxWidth: .infinity, alignment: .leading)
                .accessibilityHidden(true)
            GeometryReader { proxy in
                let size = proxy.size
                ZStack(alignment: .topLeading) {
                    Lines(days: days, today: today, top: top, ink: ink, mark: mark)
                        .equatable()
                        .modifier(Reveal(rise: rise))
                    if let index = days.firstIndex(where: { $0.day == today }), let spent = days[index].spent {
                        TodayDot(rise: rise, mark: mark)
                            .position(point(index, spent, top: top, in: size))
                    }
                    if let shownDay, let index = days.firstIndex(where: { $0.day == shownDay }) {
                        // 明细从手指停的那天弹出来。
                        Color.clear
                            .frame(width: 1, height: size.height)
                            .position(x: x(index, in: size.width), y: size.height / 2)
                            .popover(isPresented: Binding { self.shownDay != nil } set: { if !$0 { close() } }, arrowEdge: .bottom) {
                                DayPurchases(ledger: ledger, day: shownDay, today: today)
                                    .presentationCompactAdaptation(.popover)
                            }
                    }
                    if let touched, let index = days.firstIndex(where: { $0.day == touched }) {
                        // 手指停的那天：一根竖线，花的线上一个点。
                        Rectangle()
                            .fill(ink.opacity(0.3))
                            .frame(width: 1, height: size.height)
                            .position(x: x(index, in: size.width), y: size.height / 2)
                        if let spent = days[index].spent {
                            Circle()
                                .fill(mark)
                                .stroke(ink.opacity(0.8), lineWidth: 1.5)
                                .frame(width: 8, height: 8)
                                .position(point(index, spent, top: top, in: size))
                        }
                    }
                }
                .contentShape(Rectangle())
                .gesture(scrub(width: size.width))
            }
            .frame(height: height)
        }
        .sensoryFeedback(.selection, trigger: touched) { _, now in now != nil }
        .task(id: releases) {
            guard releases > 0 else { return }
            try? await Task.sleep(for: .seconds(2.5))
            if !Task.isCancelled && shownDay == nil { touched = nil }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text("store.chart"))
        .accessibilityValue((touched ?? spoken).flatMap { day in days.first { $0.day == day } }.map(words) ?? summary)
        .accessibilityAdjustableAction { direction in
            let current = spoken.flatMap { day in days.firstIndex { $0.day == day } } ?? days.firstIndex { $0.day == today } ?? days.count - 1
            let next = direction == .increment ? current + 1 : current - 1
            if days.indices.contains(next) { spoken = days[next].day }
        }
        .accessibilityAction(named: Text("store.chart.show")) { if let spoken, hasDetail(spoken) { shownDay = spoken } }
        .accessibilityIdentifier("month-chart")
    }

    /// 有明细可看的日子：过去、今天、以后提前用过的。和原来月历上画了圆圈、能点的日子一样。
    private func hasDetail(_ day: Day) -> Bool {
        ledger.ring(on: day, today: today) != nil
    }

    /// 明细收起：上面一行过一会儿换回一共花了多少。
    private func close() {
        shownDay = nil
        releases += 1
    }

    /// 上面一行：平时写这个月到今天一共花了多少，手指按着时写那天的。
    private var caption: Text {
        if let touched, let day = days.first(where: { $0.day == touched }) {
            return Text(day.day.utcDate, format: Date.FormatStyle(timeZone: .gmt).month().day()) + Text(verbatim: "  ") + amounts(day)
        }
        return summary
    }

    private var summary: Text {
        Text("store.chart.month \(days.compactMap(\.spent).reduce(0, +).money(currency))")
    }

    /// 那天的数：过去的日子是花了多少、存了多少；还没过完的今天是花了多少、还剩多少；以后的日子是提前用了多少，或者能花多少。
    private func amounts(_ day: DayMoney) -> Text {
        if let spent = day.spent, let saved = day.saved {
            Text("store.chart.day \(spent.money(currency)) \(saved.money(currency))")
        } else if let spent = day.spent, let left = day.left {
            Text("store.chart.today \(spent.money(currency)) \(left.money(currency))")
        } else if let ahead = day.ahead {
            Text("store.day.ahead.amount \(ahead.money(currency))")
        } else {
            Text("store.chart.later \(day.allowance.money(currency))")
        }
    }

    /// 旁白读的一天：日期和那天的数。
    private func words(_ day: DayMoney) -> Text {
        Text(day.day.utcDate, format: Date.FormatStyle(timeZone: .gmt).month().day()) + Text(verbatim: ", ") + amounts(day)
    }

    private func x(_ index: Int, in width: CGFloat) -> CGFloat {
        Lines.x(index, count: days.count, width: width)
    }

    private func point(_ index: Int, _ value: Decimal, top: Decimal, in size: CGSize) -> CGPoint {
        CGPoint(x: x(index, in: size.width), y: Lines.y(value, top: top, height: size.height))
    }

    /// 按住就显示手指底下那天，左右划跟着换；一竖着走就放手，让画布把存放处拖回今天。
    private func scrub(width: CGFloat) -> some Gesture {
        DragGesture(minimumDistance: 0)
            .onChanged { value in
                let move = value.translation
                if !vertical && hypot(move.width, move.height) > Track.slack && abs(move.height) > abs(move.width) {
                    vertical = true
                    touched = nil
                }
                guard !vertical, !days.isEmpty else { return }
                let step = days.count > 1 ? width / CGFloat(days.count - 1) : width
                let index = min(max(Int((value.location.x / max(step, 1)).rounded()), 0), days.count - 1)
                if touched != days[index].day { touched = days[index].day }
            }
            .onEnded { _ in
                defer { vertical = false }
                guard !vertical, let touched else { return }
                if hasDetail(touched) { shownDay = touched } else { releases += 1 }
            }
    }
}

/// 两条线和中间那层淡色。账本没变就不重画，镜头怎么走都不用重算。
private struct Lines: View, Equatable {
    var days: [DayMoney]
    var today: Day
    var top: Decimal
    var ink: Color
    var mark: Color

    var body: some View {
        Canvas { context, size in
            guard !days.isEmpty else { return }
            let allowance = days.indices.map { CGPoint(x: Self.x($0, count: days.count, width: size.width),
                                                        y: Self.y(days[$0].allowance, top: top, height: size.height)) }
            let spent = days.indices.compactMap { index in
                days[index].spent.map { CGPoint(x: Self.x(index, count: days.count, width: size.width), y: Self.y($0, top: top, height: size.height)) }
            }
            let reached = spent.count
            // 花的线和虚线之间：存下的（今天是还剩的）。
            if reached > 1 {
                var area = Path()
                area.addLines(Array(allowance.prefix(reached)) + spent.reversed())
                area.closeSubpath()
                context.fill(area, with: .color(mark.opacity(0.18)))
            }
            // 每天能花多少：到今天为止深一点，以后的淡一点。
            let dash = StrokeStyle(lineWidth: 1, lineCap: .round, dash: [3, 3])
            if reached > 1 {
                context.stroke(Self.line(Array(allowance.prefix(reached))), with: .color(ink.opacity(0.35)), style: dash)
            }
            if reached < allowance.count {
                context.stroke(Self.line(Array(allowance.suffix(from: max(reached - 1, 0)))), with: .color(ink.opacity(0.18)), style: dash)
            }
            // 每天花了多少。
            if reached > 1 {
                context.stroke(Self.line(spent), with: .color(mark), style: StrokeStyle(lineWidth: 2, lineCap: .round, lineJoin: .round))
            }
            // 以后已经提前用掉的日子：空心的点。
            for index in days.indices {
                guard let ahead = days[index].ahead else { continue }
                let center = CGPoint(x: Self.x(index, count: days.count, width: size.width), y: Self.y(ahead, top: top, height: size.height))
                let dot = Path(ellipseIn: CGRect(x: center.x - 3, y: center.y - 3, width: 6, height: 6))
                context.stroke(dot, with: .color(mark), lineWidth: 1.5)
            }
        }
        .accessibilityHidden(true)
    }

    private static func line(_ points: [CGPoint]) -> Path {
        var path = Path()
        path.addLines(points)
        return path
    }

    /// 第 `index` 天的横坐标：1 号在最左，月底在最右。
    static func x(_ index: Int, count: Int, width: CGFloat) -> CGFloat {
        count > 1 ? width * CGFloat(index) / CGFloat(count - 1) : width / 2
    }

    /// 金额的纵坐标：0 在最下，能花的最多的那天在最上，上下各留一点给线的粗细。
    static func y(_ value: Decimal, top: Decimal, height: CGFloat) -> CGFloat {
        let inset: CGFloat = 2
        let ratio = CGFloat(NSDecimalNumber(decimal: value / top).doubleValue)
        return height - inset - min(max(ratio, 0), 1) * (height - inset * 2)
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
