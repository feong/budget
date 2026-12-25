import BiteCore
import BiteSkins
import SwiftUI

/// 全部的样子排成小圆按钮，两排，一排八个，一眼看得全，点哪个就是哪个。
/// 第一次设置挑样子、换样子那一页（12-25）都用它。
struct SkinChips: View {
    /// 按现在这种样子的颜色画。
    var palette: Palette
    var chosen: SkinChoice
    /// 两排隔多远。
    var apart: CGFloat = 10
    /// 标识的前半截：`skin-koi`。
    var id: String
    var pick: (SkinChoice) -> Void

    @Environment(\.colorScheme) private var scheme

    var body: some View {
        // 屏幕多宽就画多大：Pro Max 44，多数手机 40，iPhone SE 36，SE 开了放大显示 32。
        ViewThatFits(in: .horizontal) {
            rows(size: 44)
            rows(size: 40)
            rows(size: 36)
            rows(size: 32)
        }
    }

    /// 画得比 44 小的，手指点在空隙上也算。
    private func rows(size: CGFloat) -> some View {
        let all = SkinPicker.choices, row = (all.count + 1) / 2, ink = palette.ink(scheme)
        return VStack(spacing: apart) {
            ForEach([0, row], id: \.self) { first in
                HStack(spacing: 5) {
                    ForEach(all[first..<min(first + row, all.count)], id: \.self) { choice in
                        let picked = chosen == choice
                        Button { pick(choice) } label: {
                            token(choice, size: size)
                                .frame(width: size, height: size)
                                .background { Circle().fill(palette.plate(scheme, picked ? 0.14 : 0.05)) }
                                .overlay { Circle().strokeBorder(ink, lineWidth: picked ? 2 : 0) }
                                .contentShape(Rectangle().inset(by: -2.5))
                        }
                        .buttonStyle(.steady)
                        .accessibilityLabel(choice.name)
                        .accessibilityAddTraits(picked ? .isSelected : [])
                        .accessibilityIdentifier("\(id)-\(choice.tag)")
                    }
                }
            }
        }
        .padding(.horizontal, 12)
    }

    @ViewBuilder private func token(_ choice: SkinChoice, size: CGFloat) -> some View {
        switch choice {
        case .fixed(let id): TokenView(skin: Skins.skin(id), size: size * 0.68)
        case .daily: Image(systemName: "shuffle").font(.system(size: size * 0.36, weight: .semibold))
        }
    }
}
