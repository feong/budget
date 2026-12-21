import BiteCore
import BiteSkins
import SwiftUI

/// 新的一个月第一次打开时盖在今天上面的一张卡片：上个月存下多少、提前用过几天（12-21 Feong 要极简，只写这两个数）。
/// 点哪里都收掉，这个月不再出现。没有开关。
struct RecapCard: View {
    let recap: MonthRecap
    let currency: String
    let skin: any Skin
    let dismiss: () -> Void

    @Environment(\.colorScheme) private var scheme

    var body: some View {
        let ink = skin.palette.ink(scheme)
        ZStack {
            // 底下的今天淡下去，整屏都是收起卡片的地方，点到板子上也不会花掉一份。
            skin.palette.backdrop(scheme).opacity(0.72).ignoresSafeArea()
            VStack(spacing: 8) {
                Text(recap.month.utcDate, format: Date.FormatStyle(timeZone: .gmt).month())
                    .font(.system(size: 17, weight: .semibold, design: .rounded))
                    .foregroundStyle(ink.opacity(0.55))
                Text("recap.saved \(recap.saved.money(currency))")
                    .font(.system(size: 34, weight: .semibold, design: .rounded))
                    .foregroundStyle(ink)
                    .lineLimit(1)
                    .minimumScaleFactor(0.5)
                Group {
                    if recap.daysAhead > 0 {
                        Text("recap.ahead \(recap.daysAhead)")
                    } else {
                        Text("recap.ahead.none")
                    }
                }
                .font(.system(size: 17, weight: .medium, design: .rounded))
                .foregroundStyle(ink.opacity(0.7))
            }
            .padding(.horizontal, 32)
            .padding(.vertical, 28)
            .frame(minWidth: 240)
            .background {
                RoundedRectangle(cornerRadius: 28, style: .continuous)
                    .fill(skin.palette.backdrop(scheme))
                    .overlay {
                        RoundedRectangle(cornerRadius: 28, style: .continuous).fill(ink.opacity(0.05))
                    }
                    .shadow(color: .black.opacity(scheme == .dark ? 0.4 : 0.12), radius: 24, y: 8)
            }
            .padding(.horizontal, 40)
            .accessibilityElement(children: .combine)
            .accessibilityAddTraits(.isButton)
            .accessibilityHint("recap.dismiss")
            .accessibilityAction { dismiss() }
            .accessibilityIdentifier("recap")
        }
        .contentShape(Rectangle())
        .onTapGesture(perform: dismiss)
    }
}
