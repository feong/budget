import BiteCore
import SwiftUI

/// 螃蟹：没有容器，整块屏幕是一片沙滩，一份是一只螃蟹，横着跑来跑去。往下是同一片沙滩，存下的都在那里排着队跳舞。
/// 花掉的举着钳子横着跑出画面。还没轮到的那天天没亮，都埋在沙里，只露着两只眼睛；轮到时蹦出来。深色模式下是月光。
///
/// App 里螃蟹在哪、点中了谁都归 `Beach` 管。这里是照片，给不会动的地方用：小组件、换样子的卡片、架子上以前的月份。
package struct CrabSkin: Skin {
    package let id = SkinID.crab
    package let store = StoreKind.open
    package let wild: Wild.Kind? = .beach
    /// 底色是两张沙滩（`scene`）的平均颜色。夜里的光和 App 里照在螃蟹身上的月光（`beach.msl` 的 `lampAt`）差不多。
    package let palette = Palette(backdrop: 0xECE1C9, dark: 0x45485A, accent: 0xE0533A, night: 0x9CA4C8, quiet: 0.70)

    package init() {}

    /// 怎么摆：脸朝哪边（弧度，0 朝右，往画面深处转为正），两只钳子各举多高、张开多少，哪只大（1 左，-1 右），眼睛往哪边看。
    package struct Stance: Sendable {
        package var heading: Double
        package var left = 0.06
        package var right = 0.06
        package var open = 0.25
        package var big = 1.0
        package var look = 0.0
        /// 往嘴里送：正的是左边的钳子，负的是右边的，2 是两只一起。
        package var feed = 0.0
        package var roll = 0.0
        package var up = 0.0
        /// 正横着跑，步子走到哪（弧度）。
        package var stride: Double?
    }

    /// 十只各有各的样子：招手的、举着两只钳子的、正吃的、正跑的、两只钳子捂着嘴的。存放处里单独一份的八个样子是前八只。
    package static let stances = [
        Stance(heading: -1.30, left: 1.12, open: 0.55, look: 0.2, roll: 0.06, up: 5), Stance(heading: -1.72, left: 1.10, right: 1.10, open: 0.5, big: -1, up: 5), Stance(heading: -1.25, open: 0.30, look: -0.3, feed: 1),
        Stance(heading: -1.95, left: 0.2, right: 0.2, big: -1, look: -0.7, up: 2, stride: 0.9), Stance(heading: -1.62, right: 1.14, open: 0.6, big: -1, look: -0.1, roll: -0.06, up: 5), Stance(heading: -1.45, open: 0.15, look: 0.15, feed: 2, up: 2),
        Stance(heading: -2.00, look: 0.7), Stance(heading: -1.50, left: 0.95, right: 0.80, open: 0.35, big: -1, up: 3), Stance(heading: -1.15, left: 0.2, right: 0.2, look: 0.7, up: 2, stride: 2.4),
        Stance(heading: -1.80, open: 0.30, big: -1, look: 0.3, feed: -1),
    ]

    /// 3 到 10 份：一个单位画几点（壳宽 57 个单位），每一只的正中在哪。随便散开，谁也不碰谁；份数少的画得大，好填满画布。
    private static let flocks: [(size: CGFloat, spots: [(CGFloat, CGFloat)])] = [
        (1.66, [(106, 83), (230, 172), (155, 272)]),
        (1.45, [(122, 71), (220, 145), (240, 280), (99, 203)]),
        (1.36, [(246, 115), (88, 167), (121, 54), (246, 227), (89, 291)]),
        (1.32, [(86, 75), (85, 288), (250, 49), (86, 191), (251, 160), (248, 246)]),
        (1.27, [(83, 64), (168, 132), (243, 47), (82, 197), (243, 213), (87, 293), (251, 283)]),
        (1.22, [(85, 60), (237, 56), (103, 127), (254, 131), (79, 220), (247, 215), (86, 285), (249, 297)]),
        (1.10, [(244, 56), (106, 50), (261, 127), (113, 108), (75, 176), (72, 242), (227, 208), (112, 301), (256, 288)]),
        (1.05, [(71, 115), (90, 50), (245, 41), (202, 110), (137, 169), (250, 237), (71, 224), (266, 176), (126, 291), (264, 297)]),
    ]

    /// 一只占多大，正中离踩着的地方多高，四边给影子、举起来的钳子多留多少，螃蟹的单位。加起来正好拍成整数像素。
    package static let box = CGSize(width: 104, height: 56), waist: CGFloat = 12
    private static let margin = EdgeInsets(top: 17, leading: 13, bottom: 27, trailing: 33)
    /// 照片是按一单位几点拍的。
    package static let shot: CGFloat = 0.8

    package func scale(count: Int) -> CGFloat { Self.flocks[Board.row(count)].size }
    package func spots(count: Int) -> [CGPoint] { Self.flocks[Board.row(count)].spots.prefix(max(count, 0)).map { CGPoint(x: $0.0, y: $0.1) } }
    package func reach(count: Int) -> CGFloat { 34 * scale(count: count) }

    package func piece(_ index: Int, of count: Int) -> Photo { photo("crab", index, of: count) }
    /// 还没轮到：埋在沙里，只露着两只眼睛。
    package func asleep(_ index: Int, of count: Int, scheme: ColorScheme) -> Photo? { photo("crab-nap", index, of: count) }

    private func photo(_ file: String, _ index: Int, of count: Int) -> Photo {
        Photo(Cell(file, index, of: Self.stances.count), at: spots(count: count)[index], box: Self.box, margin: Self.margin, scale: scale(count: count), shot: Self.shot)
    }

    package func back(count: Int, scheme: ColorScheme) -> Photo? { nil }
    /// 一片没有螃蟹的沙滩，拍的是 App 里那片（`BeachPaint`）停住的一刻。
    package func scene(_ scheme: ColorScheme) -> Photo? {
        let room = CGRect(x: 0, y: 0, width: 500, height: 500)
        return Photo(Cell("crab-sand" + (scheme == .dark ? "-dark" : "")), of: room, frame: room)
    }

    /// 没有盖子：还没轮到的那天天没亮，都埋着。
    package func cover(count: Int, scheme: ColorScheme) -> Cover? {
        Cover(nil, opening: .dawn(0xD9D9E9, 0x7E86A8))
    }

    /// 横着往近的那边跑出去。
    package func exit(_ index: Int, of count: Int) -> Exit {
        Exit(offset: CGSize(width: spots(count: count)[index].x > 170 ? 230 : -230, height: -8))
    }
}
