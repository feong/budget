import BiteCore
import SwiftUI

/// 水豚：没有容器，整块屏幕是一池温泉，一份是一只水豚，头上顶着橘子泡着。往下是同一池水，存下的都在那里挨着泡。
/// 花掉的像汽艇一样开出画面，橘子留在水上漂着。还没轮到的那天天没亮，都只露着头顶睡，还没有橘子；轮到时掉下来一个。深色模式下是月光。
///
/// App 里水豚在哪、点中了谁都归 `Onsen` 管。这里是照片，给不会动的地方用：小组件、换样子的卡片、架子上以前的月份。
package struct CapybaraSkin: Skin {
    package let id = SkinID.capybara
    package let store = StoreKind.open
    package let wild: Wild.Kind? = .onsen
    /// 底色是两池水（`scene`）的平均颜色。夜里的光和 App 里照在水豚身上的月光（`onsen.msl` 的 `lampAt`）差不多。
    package let palette = Palette(backdrop: 0xCFEBE3, dark: 0x305156, accent: 0xD4741E, night: 0xA0ACBE, quiet: 0.74)

    package init() {}

    /// 头上顶着什么：一个橘子，叠好的毛巾上一个橘子，两个橘子。
    package enum Hat: Sendable { case one, towel, two }

    /// 怎么泡着：脸朝哪边（弧度，0 朝右，往画面深处转为正），头往哪边扭、抬多高，身子怎么歪，眼皮合上几成，嘴嚼到哪边，头上顶着什么。
    package struct Stance: Sendable {
        package var heading: Double
        package var hat = Hat.one
        package var look = 0.0
        package var nod = 0.0
        package var lids = 0.45
        package var roll = 0.0
        package var pitch = 0.0
        package var jaw = 0.0
        /// 睡着时朝哪边。
        package var asleep = -1.4
    }

    /// 十只各有各的姿势：看得见脸的多，几只闭着眼，两只头上垫着毛巾，几只顶着两个橘子。存放处里单独一份的八个样子是前八只。
    package static let stances = [
        Stance(heading: -1.05, asleep: -1.0), Stance(heading: -2.25, hat: .towel, lids: 1, asleep: -2.2), Stance(heading: -0.45, hat: .two, look: -0.25, lids: 0.5, asleep: -0.8),
        Stance(heading: -1.65, lids: 0.10, pitch: 0.16, asleep: -1.7), Stance(heading: .pi + 0.35, look: 0.3, lids: 0.5, asleep: -2.4), Stance(heading: -0.95, hat: .towel, look: -0.3, lids: 0.35, asleep: -1.2),
        Stance(heading: -1.80, hat: .two, lids: 1, roll: 0.06, asleep: -1.9), Stance(heading: .pi + 0.80, look: 0.2, asleep: -2.1), Stance(heading: 0.45, look: -0.7, asleep: -0.9),
        Stance(heading: -1.35, hat: .two, lids: 0.6, jaw: 0.8, asleep: -1.5),
    ]

    /// 3 到 10 份：一个单位画几点（连身子长 106 个单位），每一只的正中在哪。随便散开，谁也不碰谁；份数少的画得大，好填满画布。
    private static let flocks: [(size: CGFloat, spots: [(CGFloat, CGFloat)])] = [
        (1.72, [(245, 77), (95, 147), (170, 263)]),
        (1.59, [(190, 65), (88, 158), (252, 182), (147, 275)]),
        (1.46, [(140, 67), (258, 136), (82, 166), (258, 244), (109, 273)]),
        (1.38, [(217, 57), (78, 86), (262, 154), (123, 183), (250, 256), (98, 283)]),
        (1.20, [(214, 51), (78, 82), (180, 136), (69, 179), (271, 197), (126, 258), (245, 289)]),
        (1.15, [(103, 49), (223, 66), (95, 134), (274, 143), (179, 196), (66, 226), (259, 260), (145, 291)]),
        (1.09, [(195, 49), (84, 73), (276, 106), (146, 141), (246, 184), (64, 202), (164, 241), (276, 262), (72, 291)]),
        (1.04, [(208, 45), (69, 64), (279, 103), (155, 112), (72, 163), (227, 171), (140, 224), (279, 238), (61, 278), (205, 295)]),
    ]

    /// 一只占多大，正中离水面多高，四边给水纹、倒影、头上的橘子多留多少，水豚的单位。加起来正好拍成整数像素。
    package static let box = CGSize(width: 100, height: 70), waist: CGFloat = 9
    private static let margin = EdgeInsets(top: 10, leading: 22, bottom: 20, trailing: 28)
    /// 照片是按一单位几点拍的。
    package static let shot: CGFloat = 0.8

    package func scale(count: Int) -> CGFloat { Self.flocks[Board.row(count)].size }
    package func spots(count: Int) -> [CGPoint] { Self.flocks[Board.row(count)].spots.prefix(max(count, 0)).map { CGPoint(x: $0.0, y: $0.1) } }
    package func reach(count: Int) -> CGFloat { 36 * scale(count: count) }

    package func piece(_ index: Int, of count: Int) -> Photo { photo("capybara", index, of: count) }
    /// 还没轮到：只露着头顶睡，没有橘子。
    package func asleep(_ index: Int, of count: Int, scheme: ColorScheme) -> Photo? { photo("capybara-nap", index, of: count) }

    private func photo(_ file: String, _ index: Int, of count: Int) -> Photo {
        Photo(Cell(file, index, of: Self.stances.count), at: spots(count: count)[index], box: Self.box, margin: Self.margin, scale: scale(count: count), shot: Self.shot)
    }

    package func back(count: Int, scheme: ColorScheme) -> Photo? { nil }
    /// 一池没有水豚的水，拍的是 App 里那池（`OnsenPaint`）停住的一刻。
    package func scene(_ scheme: ColorScheme) -> Photo? {
        let room = CGRect(x: 0, y: 0, width: 500, height: 500)
        return Photo(Cell("capybara-spring" + (scheme == .dark ? "-dark" : "")), of: room, frame: room)
    }

    /// 没有盖子：还没轮到的那天天没亮，都睡着。
    package func cover(count: Int, scheme: ColorScheme) -> Cover? {
        Cover(nil, opening: .dawn(0xD2DAE6, 0x7F8CA0))
    }

    /// 小组件里没有地方开走，就沉下去。
    package func exit(_ index: Int, of count: Int) -> Exit { Exit(offset: CGSize(width: 0, height: 26), scale: 0.55) }
}
