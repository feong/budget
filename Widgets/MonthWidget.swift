import BiteCore
import BiteSkins
import SwiftUI
import WidgetKit

/// 桌面上的这个月（中号）：左边和小号小组件一样，点板子花一份、角上回退、底下写提前用了几天和哪天能花；
/// 右边一个月的日子排成小圆点，一眼看出每天还剩多少、哪几天已经提前用掉、下一次能花是哪天（12-21 Feong 要的，
/// 先做成大号，Feong 说不用这么大、做成长方形，又要左边能点）。点右边的日历打开 App 的存放处，曲线正停在今天；
/// 点左边板子以外的地方打开今天那一页（12-25）。
/// 时间线和今天的小组件同一条（`Days`），零点换日、改账马上重画。
struct MonthWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "month", provider: Days(sample: { Glance.monthSample(at: $0) })) { entry in
            MonthView(entry: entry)
        }
        .configurationDisplayName("widget.month.name")
        .description("widget.month.description")
        .supportedFamilies([.systemMedium])
        // 左边的板子照片四周本来就留着白，和小号一样自己留边距。
        .contentMarginsDisabled()
    }
}

struct MonthView: View {
    var entry: DayEntry

    var body: some View {
        Group {
            if let ledger = entry.ledger {
                let glance = Glance(ledger, at: entry.date)
                if glance.needsSetup { Notice(text: "widget.setup") } else { MonthDots(glance: glance) }
            } else {
                Notice(text: "widget.unreadable")
            }
        }
        .widgetURL(Doorway.today.url)
    }
}

/// 左边是 `TodayPanel`（小号那一整块）。右边这个月每天一个圆点，一行一个星期，不写日期：
/// 过去和今天的点是个饼，还剩几成填几成（`Ledger.ring`，没花是整个圆，花完只剩淡的底）；以后提前用掉的日子用皮肤的主色；
/// 今天底下铺一块淡的主色；今天花完以后，下一个能花的日子套一圈主色的环。以后没动过的日子只是一个淡的小点。
private struct MonthDots: View {
    var glance: Glance
    @Environment(\.colorScheme) private var scheme
    @Environment(\.widgetRenderingMode) private var mode

    private var calendar: Calendar { .current }

    var body: some View {
        let today = glance.today
        // 和左边的板子同一种皮肤（花到哪一天的那块），背景才连成一片。
        let skin = Skins.skin(glance.plate(glance.front).skin)
        let ink = skin.palette.ink(scheme), mark = skin.palette.accent
        // 色调、透明的桌面只看多实，不看颜色：垫亮的一层会把圆点盖没。
        let spot = mode == .fullColor ? skin.palette.spot(scheme) : mark.opacity(0.2)
        let parts = today.parts, first = Day(parts.year, parts.month, 1)
        let length = Day.daysInMonth(year: parts.year, month: parts.month)
        let lead = ((first.weekday - calendar.firstWeekday) % 7 + 7) % 7
        let cells: [Day?] = Array(repeating: nil, count: lead) + (0..<length).map { first + $0 }
        let weeks = (cells.count + 6) / 7
        // 今天花完了（或者提前存下了），下一个能花的日子。还在今天就不另外标。
        let next = glance.open.flatMap { $0 > today ? $0 : nil }
        GeometryReader { proxy in
            // 左边和小号一样大的一块，右边留下的放日历，四周留出小组件平常的边距。
            let panel = proxy.size.height, margin: CGFloat = 14
            let room = CGSize(width: proxy.size.width - panel - margin, height: proxy.size.height - margin * 2)
            let side = min(room.width / 7, room.height / CGFloat(weeks))
            HStack(spacing: 0) {
                TodayPanel(glance: glance).frame(width: panel)
                VStack(spacing: 0) {
                    ForEach(0..<weeks, id: \.self) { week in
                        HStack(spacing: 0) {
                            ForEach(0..<7, id: \.self) { column in
                                let index = week * 7 + column
                                Group {
                                    if index < cells.count, let day = cells[index] {
                                        dot(day, next: next, ink: ink, mark: mark, spot: spot, side: side)
                                    } else {
                                        Color.clear
                                    }
                                }
                                .frame(width: side, height: side)
                            }
                        }
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                // 盖一层透明的，不包着日历：包着的话，旁白把一个月的日子并成一句念。
                .overlay {
                    Link(destination: Doorway.store.url) { Color.clear.contentShape(Rectangle()) }
                        .accessibilityLabel("store.open")
                }
                .padding(.trailing, margin)
            }
        }
        .containerBackground(for: .widget) { Backdrop(skin: skin, detail: 0.6) }
    }

    private func dot(_ day: Day, next: Day?, ink: Color, mark: Color, spot: Color, side: CGFloat) -> some View {
        let ledger = glance.ledger, today = glance.today
        let ring = ledger.ring(on: day, today: today)
        let ahead = ledger.usedAhead(on: day, today: today) != nil
        let color = ahead ? mark : ink
        let size = side * 0.62
        return ZStack {
            if day == today {
                RoundedRectangle(cornerRadius: side * 0.28, style: .continuous).fill(spot).frame(width: side * 0.92, height: side * 0.92)
            }
            if let ring {
                Circle().fill(color.opacity(0.16)).frame(width: size, height: size)
                Pie(fraction: Double(ring.left) / Double(ring.whole))
                    .fill(color.opacity(ahead ? 0.9 : 0.6))
                    .frame(width: size, height: size)
            } else {
                Circle().fill(ink.opacity(0.18)).frame(width: size * 0.36, height: size * 0.36)
            }
            if day == next {
                Circle().stroke(mark, lineWidth: 1.5).frame(width: size + 5, height: size + 5)
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(day.utcDate, format: Date.FormatStyle(timeZone: .gmt).month().day()))
        .accessibilityValue(value(day, next: next))
    }

    /// 旁白读一格：过去存下多少、今天还剩多少、以后提前用了多少；下一个能花的日子再说一句。
    private func value(_ day: Day, next: Day?) -> Text {
        let ledger = glance.ledger, today = glance.today, currency = glance.currency
        var text: Text
        if ledger.savedPortions(on: day, today: today) != nil {
            text = Text("store.day.saved.amount \(ledger.saved(since: day, before: day + 1).amount.money(currency))")
        } else if ledger.usedAhead(on: day, today: today) != nil {
            text = Text("store.day.ahead.amount \(ledger.amount(of: ledger.spentIndexes(on: day).map { Slot(day, $0) }).money(currency))")
        } else if day == today {
            text = Text("store.day.left.amount \(glance.amount(day))")
        } else {
            text = Text(verbatim: "")
        }
        if day == next { text = text + Text(verbatim: " ") + Text("open.day") }
        return text
    }
}

/// 从正上方顺时针填到 `fraction` 的饼。整个是圆，0 是空的。
private struct Pie: Shape {
    var fraction: Double

    func path(in rect: CGRect) -> Path {
        let f = min(max(fraction, 0), 1)
        if f >= 1 { return Path(ellipseIn: rect) }
        var path = Path()
        guard f > 0 else { return path }
        let center = CGPoint(x: rect.midX, y: rect.midY), radius = min(rect.width, rect.height) / 2
        path.move(to: center)
        path.addArc(center: center, radius: radius, startAngle: .degrees(-90), endAngle: .degrees(-90 + 360 * f), clockwise: false)
        path.closeSubpath()
        return path
    }
}

extension Glance {
    /// 添加小组件那一页上，还没设置的人看的这个月：从 1 号用起，过去的日子花得有多有少，今天花了两份。
    static func monthSample(at now: Date) -> Ledger {
        var ledger = Ledger()
        let today = Day(now), parts = today.parts, first = Day(parts.year, parts.month, 1)
        let currency = Locale.current.currency?.identifier ?? "CNY"
        ledger.adopt(Plan(from: first, income: 6000, reserved: 0, payday: 1, split: .count(6), currency: currency), today: first)
        var day = first
        while day < today {
            ledger.spend([4, 6, 3, 5, 2, 6, 4][day.number % 7], today: day, at: day.start().addingTimeInterval(13 * 3600))
            day = day + 1
        }
        ledger.spend(2, today: today, at: now.addingTimeInterval(-3 * 3600))
        return ledger
    }
}
