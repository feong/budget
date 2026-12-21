import BiteCore
import BiteSkins
import SwiftUI
import WidgetKit

/// 桌面上的这个月（大号）：整个月的日历，一眼看出每天还剩多少、哪几天已经提前用掉、下一次能花是哪天（12-21 Feong 要的）。
/// 只看不点：点哪里都打开 App。花一份、放回还是用今天的小组件。时间线和今天的小组件同一条（`Days`），零点换日、改账马上重画。
struct MonthWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "month", provider: Days(sample: { Glance.monthSample(at: $0) })) { entry in
            MonthView(entry: entry)
        }
        .configurationDisplayName("widget.month.name")
        .description("widget.month.description")
        .supportedFamilies([.systemLarge])
    }
}

struct MonthView: View {
    var entry: DayEntry

    var body: some View {
        if let ledger = entry.ledger {
            let glance = Glance(ledger, at: entry.date)
            if glance.needsSetup { Notice(text: "widget.setup") } else { MonthGrid(glance: glance) }
        } else {
            Notice(text: "widget.unreadable")
        }
    }
}

/// 顶上一行：几月，右边今天还剩多少钱。中间是日历，和以前存放处的月历一个画法：
/// 过去和今天的日期套一个圆圈，没花是整圈，花一份缺一块（`Ledger.ring`）；以后的日子提前用掉了的，圆圈和日期用皮肤的主色；
/// 今天整格铺一层淡的主色；今天花完以后，下一个能花的日子描一圈主色的框。以后没动过的日子只写日期，淡一点。
/// 底下一行和中号小组件一样：提前用了几天、哪天起能花，没有提前用就是今天还剩几份、一份多少钱。
private struct MonthGrid: View {
    var glance: Glance
    @Environment(\.colorScheme) private var scheme

    private var calendar: Calendar { .current }

    var body: some View {
        let today = glance.today, ledger = glance.ledger
        let skin = Skins.skin(ledger.skin(on: today))
        let ink = skin.palette.ink(scheme), mark = skin.palette.accent
        let parts = today.parts, first = Day(parts.year, parts.month, 1)
        let length = Day.daysInMonth(year: parts.year, month: parts.month)
        let lead = ((first.weekday - calendar.firstWeekday) % 7 + 7) % 7
        let cells: [Day?] = Array(repeating: nil, count: lead) + (0..<length).map { first + $0 }
        let weeks = (cells.count + 6) / 7
        // 今天花完了（或者提前存下了），下一个能花的日子。还在今天就不另外标。
        let next = glance.open.flatMap { $0 > today ? $0 : nil }
        GeometryReader { proxy in
            let rowHeight = (proxy.size.height - 64) / CGFloat(weeks)
            VStack(spacing: 0) {
                HStack(alignment: .firstTextBaseline) {
                    Text(today.utcDate, format: Date.FormatStyle(timeZone: .gmt).month(.wide))
                        .font(.system(size: 17, weight: .semibold, design: .rounded))
                        .foregroundStyle(ink)
                    Spacer(minLength: 8)
                    Text(verbatim: glance.amount(today))
                        .font(.system(size: 17, weight: .semibold, design: .rounded))
                        .foregroundStyle(ink)
                        .lineLimit(1)
                        .minimumScaleFactor(0.6)
                        .contentTransition(.numericText(value: NSDecimalNumber(decimal: ledger.leftAmount(on: today)).doubleValue))
                        .accessibilityLabel(Text("widget.month.today \(glance.amount(today))"))
                }
                .frame(height: 24)
                HStack(spacing: 0) {
                    ForEach(0..<7, id: \.self) { column in
                        Text(verbatim: weekdaySymbol(column))
                            .font(.system(size: 11, weight: .medium, design: .rounded))
                            .foregroundStyle(ink.opacity(0.45))
                            .frame(maxWidth: .infinity)
                    }
                }
                .frame(height: 18)
                .accessibilityHidden(true)
                VStack(spacing: 0) {
                    ForEach(0..<weeks, id: \.self) { week in
                        HStack(spacing: 0) {
                            ForEach(0..<7, id: \.self) { column in
                                let index = week * 7 + column
                                if index < cells.count, let day = cells[index] {
                                    cell(day, next: next, ink: ink, mark: mark, height: rowHeight)
                                } else {
                                    Color.clear.frame(maxWidth: .infinity)
                                }
                            }
                        }
                        .frame(height: rowHeight)
                    }
                }
                (glance.caption(today, small: false) ?? glance.count(today))
                    .font(.system(size: 12, weight: .medium, design: .rounded))
                    .foregroundStyle(ink.opacity(0.55))
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .frame(height: 22, alignment: .bottom)
            }
        }
        .padding(.horizontal, 2)
        .containerBackground(for: .widget) { skin.palette.backdrop(scheme) }
    }

    private func cell(_ day: Day, next: Day?, ink: Color, mark: Color, height: CGFloat) -> some View {
        let ledger = glance.ledger, today = glance.today
        let ring = ledger.ring(on: day, today: today)
        let ahead = ledger.usedAhead(on: day, today: today) != nil
        let isToday = day == today
        let side = min(height - 6, 30)
        let color = isToday || ahead ? mark : ink
        return Text(day.parts.day, format: .number)
            .font(.system(size: 12, weight: isToday ? .bold : .medium, design: .rounded))
            .foregroundStyle(color.opacity(isToday || ahead ? 1 : ring == nil ? 0.4 : 0.75))
            .frame(width: side, height: side)
            .overlay {
                if let ring {
                    // 亮的弧线从正上方顺时针走到还剩的比例；花完只剩底下那圈淡的。
                    ZStack {
                        Circle().stroke(color.opacity(0.14), lineWidth: 2)
                        Circle()
                            .trim(from: 0, to: Double(ring.left) / Double(ring.whole))
                            .stroke(color.opacity(ahead ? 0.9 : 0.55), style: StrokeStyle(lineWidth: 2, lineCap: .round))
                            .rotationEffect(.degrees(-90))
                    }
                    .padding(1)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background {
                if isToday {
                    RoundedRectangle(cornerRadius: 9, style: .continuous).fill(mark.opacity(0.16)).padding(1.5)
                }
            }
            .overlay {
                if day == next {
                    RoundedRectangle(cornerRadius: 9, style: .continuous).stroke(mark, lineWidth: 1.5).padding(1.5)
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

    private func weekdaySymbol(_ column: Int) -> String {
        let symbols = calendar.veryShortStandaloneWeekdaySymbols
        return symbols[(column + calendar.firstWeekday - 1) % 7]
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
