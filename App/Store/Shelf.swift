import BiteCore
import BiteSkins
import SwiftUI

/// 存放处大罐子底下的一排架子：以前的每个月一个小罐子，装着那个月存下的，底下写几月、存下多少（12-19）。
/// 每个月从 1 号起是一个新罐子；换月那天，今天的画面底下上个月的罐子盖好走开，新的空罐子进来，这里就多出一个。
/// 从左到右是从早到晚，排得下就摆在中间；排不下时最近的月份在最右边，一进来就滚到最右。这个月的就是上面的大罐子，不在架子上。
/// 点一个，曲线翻到那个月；再点一下翻回这个月。小罐子都用现在的样子画：别的样子的照片要另读，进存放处会卡一下。
struct Shelf: View {
    struct Month: Hashable, Identifiable {
        /// 那个月的 1 号。
        var first: Day
        var portions: Int
        var amount: Decimal

        var id: Day { first }
    }

    var months: [Month]
    var skin: any Skin
    var currency: String
    /// 曲线正看着的月份（那个月的 1 号）。
    var shown: Day
    /// 架子有多宽。排得下时一排罐子摆在中间，排不下才左右滚。
    var width: CGFloat
    /// 小屏幕上挤：小罐子再小一点。
    var compact = false
    var ink: Color
    /// 点了一个月；点的是正看着的那个，翻回这个月，给 nil。
    var choose: (Day?) -> Void
    @Environment(\.quiet) private var quiet

    /// 小罐子多大，和存放处一样的比例。
    static func jar(compact: Bool) -> CGSize {
        let width: CGFloat = compact ? 36 : 44
        return CGSize(width: width, height: width * StoreView.size.height / StoreView.size.width)
    }

    /// `start`（这个月的 1 号）以前每个月存下多少，从第一个分法开始的那个月起。没有以前的月份就是空的。
    static func months(of ledger: Ledger, before start: Day) -> [Month] {
        guard let from = ledger.plans.first?.from, from < start else { return [] }
        var months: [Month] = []
        var first = Day(from.parts.year, from.parts.month, 1)
        while first < start {
            let next = first + Day.daysInMonth(year: first.parts.year, month: first.parts.month)
            let saved = ledger.saved(since: first, before: min(next, start))
            months.append(Month(first: first, portions: saved.portions, amount: saved.amount))
            first = next
        }
        return months
    }

    var body: some View {
        let focused = months.contains { $0.first == shown }
        ScrollView(.horizontal) {
            HStack(alignment: .bottom, spacing: 12) {
                ForEach(months) { month in
                    let chosen = month.first == shown
                    Button { choose(chosen ? nil : month.first) } label: { item(month) }
                        .buttonStyle(.steady)
                        // 看着这个月时一排都一样；翻到架子上的哪个月，那一个亮着，别的淡一点。
                        .opacity(!focused || chosen ? 1 : 0.45)
                        .accessibilityElement(children: .ignore)
                        .accessibilityLabel(Text("shelf.month \(name(month)) \(month.amount.money(currency))"))
                        .accessibilityAddTraits(chosen ? [.isButton, .isSelected] : .isButton)
                        .accessibilityIdentifier("shelf-\(month.first)")
                }
            }
            .padding(.horizontal, 24)
            .frame(minWidth: width)
        }
        .scrollIndicators(.hidden)
        .defaultScrollAnchor(.trailing)
        .scrollBounceBehavior(.basedOnSize)
        .animation(.easeOut(duration: 0.2), value: shown)
    }

    private func item(_ month: Month) -> some View {
        VStack(spacing: 4) {
            Jarlet(skin: skin, portions: month.portions, size: Self.jar(compact: compact))
                .equatable()
            (name(month) + Text(verbatim: " " + month.amount.money(currency)))
                .font(.system(size: 11, weight: .medium, design: .rounded))
                .monospacedDigit()
                .foregroundStyle(ink.opacity(max(quiet, 0.6)))
                .lineLimit(1)
                .fixedSize()
        }
        .contentShape(Rectangle())
    }

    private func name(_ month: Month) -> Text {
        Text(month.first.utcDate, format: Date.FormatStyle(timeZone: .gmt).month())
    }
}

/// 架子上的一个小罐子：存放处的样子缩小，存下的照样一份份画出来，压成一张来画，一排罐子也不费事。
private struct Jarlet: View, Equatable {
    var skin: any Skin
    var portions: Int
    var size: CGSize

    nonisolated static func == (a: Jarlet, b: Jarlet) -> Bool { a.skin.id == b.skin.id && a.portions == b.portions && a.size == b.size }

    var body: some View {
        StoreView(skin: skin, portions: portions)
            .scaleEffect(size.width / StoreView.size.width)
            .frame(width: size.width, height: size.height)
            .drawingGroup()
            .accessibilityHidden(true)
    }
}
