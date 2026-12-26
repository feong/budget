import AppIntents
import BiteCore
import BiteSkins
import SwiftUI
import WidgetKit

/// 小组件的画面：和 App 里今天的画面一样，板子、还剩多少钱、还剩几份。
/// 点板子花一份（`SpendOne`），角上的按钮放回（`PutBack`）。小组件里只有按钮，没有滑动，也不能长按。
/// 点别的地方打开 App，总是到今天那一页（12-25：原来停在上次离开的地方，可能是设置）。
struct TodayView: View {
    var entry: DayEntry
    @Environment(\.widgetFamily) private var family

    var body: some View {
        content.widgetURL(Doorway.today.url)
    }

    @ViewBuilder private var content: some View {
        if let ledger = entry.ledger {
            let glance = Glance(ledger, at: entry.date)
            if glance.needsSetup {
                Notice(text: "widget.setup")
            } else if family == .systemMedium {
                Medium(glance: glance)
            } else {
                Small(glance: glance)
            }
        } else {
            Notice(text: "widget.unreadable")
        }
    }
}

/// 小号：一块板，底下是还剩多少钱和一行字，右上角是回退。
private struct Small: View {
    var glance: Glance

    var body: some View {
        TodayPanel(glance: glance)
            .containerBackground(for: .widget) { Backdrop(skin: Skins.skin(glance.plate(glance.front).skin), detail: 0.6) }
    }
}

/// 小号的整块画面：能点的板子、还剩多少钱、一行字、右上角的回退。月视图（`MonthWidget`）的左边也用它。
/// 背景由用的那个小组件铺。
struct TodayPanel: View {
    var glance: Glance
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        let day = glance.front, plate = glance.plate(day), skin = Skins.skin(plate.skin)
        let ink = skin.palette.ink(scheme)
        GeometryReader { proxy in
            let height = proxy.size.height
            VStack(spacing: 0) {
                Spend(glance: glance, plate: plate, side: height * 0.6)
                    .padding(.top, height * 0.04)
                Text(verbatim: glance.amount(day))
                    .font(.system(size: height * 0.16, weight: .semibold, design: .rounded))
                    .foregroundStyle(ink)
                    .lineLimit(1)
                    .minimumScaleFactor(0.5)
                    .contentTransition(.numericText(value: NSDecimalNumber(decimal: glance.ledger.leftAmount(on: day)).doubleValue))
                    .padding(.horizontal, 12)
                (glance.caption(day, small: true) ?? glance.count(day))
                    .font(.system(size: height * 0.072, weight: .medium, design: .rounded))
                    .foregroundStyle(ink.opacity(0.55))
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
                    .contentTransition(.numericText())
                    .padding(.horizontal, 12)
                Spacer(minLength: 0)
            }
            .frame(maxWidth: .infinity)
            .overlay(alignment: .topTrailing) {
                if glance.canUndo { Undo(glance: glance, palette: skin.palette).padding(4) }
            }
        }
    }
}

/// 中号：左边今天的板，中间是今天还剩多少钱，右边是明天（或者已经提前用到的那天）。
/// 明天还没轮到时盖着，和 App 里右边露出的那块一样；今天花完了，明天打开，点它用明天的。
private struct Medium: View {
    var glance: Glance
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        let today = glance.today, next = glance.next
        let mine = glance.plate(today), later = glance.plate(next), skin = Skins.skin(mine.skin)
        let ink = skin.palette.ink(scheme)
        GeometryReader { proxy in
            let height = proxy.size.height
            HStack(spacing: 0) {
                Spend(glance: glance, plate: mine, side: height * 0.9)
                    .padding(.leading, height * 0.03)
                VStack(alignment: .leading, spacing: 2) {
                    HStack(alignment: .center, spacing: 6) {
                        Text(verbatim: glance.amount(today))
                            .font(.system(size: height * 0.2, weight: .semibold, design: .rounded))
                            .foregroundStyle(ink)
                            .lineLimit(1)
                            .minimumScaleFactor(0.5)
                            .contentTransition(.numericText(value: NSDecimalNumber(decimal: glance.ledger.leftAmount(on: today)).doubleValue))
                        if glance.canUndo { Undo(glance: glance, palette: skin.palette) }
                    }
                    glance.count(today)
                        .font(.system(size: height * 0.082, weight: .medium, design: .rounded))
                        .foregroundStyle(ink.opacity(0.55))
                        .lineLimit(1)
                        .minimumScaleFactor(0.7)
                        .contentTransition(.numericText())
                    (glance.caption(today, small: false) ?? Text(verbatim: " "))
                        .font(.system(size: height * 0.072, weight: .medium, design: .rounded))
                        .foregroundStyle(ink.opacity(0.55))
                        .lineLimit(2)
                        .minimumScaleFactor(0.8)
                        .contentTransition(.numericText())
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                VStack(spacing: 2) {
                    Spend(glance: glance, plate: later, side: height * 0.52, enabled: glance.open.map { $0 > today } ?? false)
                    (next == today + 1 ? Text("day.tomorrow") : Text(next.utcDate, format: Date.FormatStyle(timeZone: .gmt).month().day()))
                        .font(.system(size: height * 0.068, weight: .medium, design: .rounded))
                        .foregroundStyle(ink.opacity(0.55))
                        .lineLimit(1)
                }
                .padding(.trailing, height * 0.05)
            }
            .frame(maxHeight: .infinity)
        }
        .containerBackground(for: .widget) { Backdrop(skin: skin, detail: 0.6) }
    }
}

/// 一块板子。能花的时候上面盖着一个按钮，点一下花一份；不能花的（中号里还没轮到的那块）点了打开 App。
private struct Spend: View {
    var glance: Glance
    var plate: Glance.Plate
    var side: CGFloat
    var enabled = true
    @Environment(\.displayScale) private var displayScale

    var body: some View {
        let board = Board(skin: Skins.skin(plate.skin), count: plate.count, spent: plate.spent, size: side, closed: plate.covered,
                          stow: plate.stowed ? Stow(target: .zero, size: 1, gone: true, still: true) : nil)
            // 照片只读这么大的：小组件能用的内存很少，存下的画面里一张图也不能比小组件大太多，
            // 大了整条时间线存不下，桌面上一直是旧的。
            .environment(\.photoScale, Board.photoScale(size: side, displayScale: displayScale))
            // 色调、透明的桌面上照片照样是彩色的：按亮暗着色的话，橘子几乎是一片白，看不出花掉了哪份。字和按钮跟着桌面的颜色。
            .environment(\.photoAccent, .fullColor)
            // 不翻跟头、不翻面：用了立体的旋转，桌面重画时后面的钱数会停在上一次。
            .environment(\.flat, true)
            .id(plate.day)
            .transition(.push(from: .trailing))
        if enabled && glance.canSpend && !plate.covered {
            // 按钮是盖在板子上的一层透明的，不包着板子：定了着色方式（`photoAccent`）的照片在按钮里面时，
            // 按钮点不到，点了只会打开 App（iOS 27 上试过）。
            board.accessibilityHidden(true).overlay {
                Button(intent: SpendOne()) { Color.clear.contentShape(Rectangle()) }
                    .buttonStyle(.plain)
                    .accessibilityLabel("intent.spend")
                    .accessibilityValue(glance.reading(plate.day))
            }
        } else {
            board.accessibilityHidden(true)
        }
    }
}

/// 回退：退最近的一步，和 App 里数字旁边的按钮一样。
private struct Undo: View {
    var glance: Glance
    var palette: Palette

    @Environment(\.colorScheme) private var scheme
    @Environment(\.widgetRenderingMode) private var mode

    var body: some View {
        let ink = palette.ink(scheme)
        Button(intent: PutBack()) {
            Image(systemName: "arrow.uturn.backward")
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(ink.opacity(0.7))
                .frame(width: 30, height: 30)
                // 色调、透明的桌面只看多实，不看颜色：垫亮的一层会把箭头盖没。
                .background { Circle().fill(mode == .fullColor ? palette.plate(scheme) : ink.opacity(0.07)) }
                // 按得到的地方比看得见的圆大一圈。
                .frame(width: 40, height: 40)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(glance.undoLabel)
    }
}

/// 还没设置，或者账本打不开：一个整的橘子和一句话，点了打开 App。
struct Notice: View {
    var text: LocalizedStringKey
    @Environment(\.colorScheme) private var scheme
    @Environment(\.displayScale) private var displayScale
    @Environment(\.widgetFamily) private var family

    var body: some View {
        let skin = Skins.skin(.orange), ink = skin.palette.ink(scheme)
        GeometryReader { proxy in
            let height = proxy.size.height, side = height * (family == .systemMedium ? 0.8 : 0.58)
            let orange = Board(skin: skin, count: 6, spent: [], size: side, closed: true)
                .environment(\.photoScale, Board.photoScale(size: side, displayScale: displayScale))
                .environment(\.photoAccent, .fullColor)
            let words = Text(text)
                .font(.system(size: height * 0.08, weight: .medium, design: .rounded))
                .foregroundStyle(ink.opacity(0.7))
                .minimumScaleFactor(0.7)
            if family == .systemMedium {
                HStack(spacing: 12) {
                    orange
                    words.multilineTextAlignment(.leading).frame(maxWidth: .infinity, alignment: .leading)
                }
                .padding(.horizontal, 16)
                .frame(maxHeight: .infinity)
            } else {
                VStack(spacing: 6) {
                    orange
                    words.multilineTextAlignment(.center).padding(.horizontal, 12)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .containerBackground(for: .widget) { skin.palette.backdrop(scheme) }
    }
}
