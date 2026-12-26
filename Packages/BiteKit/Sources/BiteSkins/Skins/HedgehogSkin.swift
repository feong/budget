import BiteCore
import SwiftUI

/// 刺猬：没有容器，整块屏幕是一地金黄的银杏叶，一份是一只刺猬，一颠一颠地拱来拱去。往下是同一地落叶，存下的都在那里站成一个合唱队。
/// 花掉的团成一个球，扬着叶子滚出画面。还没轮到的那天天没亮，都盖着叶子团着睡；轮到时叶子飞开。深色模式下是月光。
///
/// App 里刺猬在哪、点中了谁都归 `Grove` 管。这里是照片，给不会动的地方用：小组件、换样子的卡片、架子上以前的月份。
package struct HedgehogSkin: Skin {
    package let id = SkinID.hedgehog
    package let store = StoreKind.open
    package let wild: Wild.Kind? = .grove
    /// 底色是两地落叶（`scene`）的平均颜色。
    /// 夜里的光比 App 里照在刺猬身上的月光（`grove.msl` 的 `lampAt`）暖：照片整张盖一层颜色，蓝的盖在黄叶子上会发绿。
    package let palette = Palette(backdrop: 0xECC24D, dark: 0x604A2F, accent: 0xB5651D, night: 0xACA0AA, quiet: 0.78, pad: 0xFFF6D6)

    package init() {}

    /// 怎么摆：脸朝哪边（弧度，0 朝右，往画面深处转为正），头往哪边扭、抬多高，站起来、团起来几成，哪只手举着，粘着几片叶子。
    package struct Stance: Sendable {
        package var heading: Double
        package var look = 0.0
        package var nod = 0.0
        package var rear = 0.0
        package var curl = 0.0
        package var left = 0.0
        package var right = 0.0
        /// 闭着眼张着嘴唱。
        package var sing = 0.0
        package var stuck = 0.0
        /// 正走着，步子走到哪（弧度）。
        package var stride: Double?
        /// 睡着时朝哪边。
        package var asleep = -1.4
    }

    /// 十只各有各的样子：几只在走，一只站着招手，一只在唱歌，一只团起来一半，几只头上顶着叶子。存放处里单独一份的八个样子是前八只。
    package static let stances = [
        Stance(heading: -0.70, look: -0.1, nod: -0.05, stuck: 1, stride: 0.8, asleep: -1.0), Stance(heading: -1.45, look: 0.1, nod: -0.50, rear: 1, left: 0.95, asleep: -1.7), Stance(heading: .pi + 0.60, look: 0.15, stride: 2, asleep: -2.1),
        Stance(heading: -1.70, nod: -0.42, rear: 1, sing: 1, asleep: -1.3), Stance(heading: -1.30, nod: 0.05, curl: 0.34, stuck: 3, asleep: -1.5), Stance(heading: -1.75, look: 0.2, stride: 0.5, asleep: -1.9),
        Stance(heading: -1.20, look: -0.25, nod: -0.50, rear: 1, asleep: -1.1), Stance(heading: -0.25, look: -0.2, nod: -0.10, stuck: 2, stride: 1.5, asleep: -2.0), Stance(heading: 2.30, look: 0.7, stuck: 1, asleep: -1.2),
        Stance(heading: -1.80, nod: -0.50, rear: 1, right: 1, asleep: -1.6),
    ]

    /// 3 到 10 份：一个单位画几点（从鼻尖到屁股 91 个单位），每一只的正中在哪。随便散开，谁也不碰谁；份数少的画得大，好填满画布。
    private static let flocks: [(size: CGFloat, spots: [(CGFloat, CGFloat)])] = [
        (1.80, [(252, 96), (88, 118), (178, 244)]),
        (1.68, [(114, 75), (257, 130), (83, 210), (226, 265)]),
        (1.46, [(73, 66), (267, 104), (150, 165), (252, 245), (96, 274)]),
        (1.34, [(162, 61), (272, 112), (68, 132), (183, 188), (74, 243), (255, 279)]),
        (1.22, [(262, 57), (153, 87), (63, 152), (277, 166), (167, 189), (83, 273), (206, 283)]),
        (1.21, [(159, 56), (266, 87), (62, 106), (167, 169), (278, 186), (62, 205), (243, 281), (131, 284)]),
        (1.12, [(230, 53), (58, 69), (150, 112), (282, 132), (69, 173), (167, 203), (282, 224), (88, 266), (207, 287)]),
        (1.04, [(148, 50), (55, 71), (275, 80), (194, 125), (55, 157), (267, 181), (140, 197), (192, 269), (97, 285), (285, 290)]),
    ]

    /// 一只占多大，正中离地多高，四边给影子、竖起来的刺多留多少，刺猬的单位。加起来正好拍成整数像素。
    package static let box = CGSize(width: 88, height: 78), waist: CGFloat = 13
    private static let margin = EdgeInsets(top: 11, leading: 12, bottom: 11, trailing: 25)
    /// 照片是按一单位几点拍的。
    package static let shot: CGFloat = 0.8

    package func scale(count: Int) -> CGFloat { Self.flocks[Board.row(count)].size }
    package func spots(count: Int) -> [CGPoint] { Self.flocks[Board.row(count)].spots.prefix(max(count, 0)).map { CGPoint(x: $0.0, y: $0.1) } }
    package func reach(count: Int) -> CGFloat { 35 * scale(count: count) }

    package func piece(_ index: Int, of count: Int) -> Photo { photo("hedgehog", index, of: count) }
    /// 还没轮到：团着睡，身上盖着叶子。
    package func asleep(_ index: Int, of count: Int, scheme: ColorScheme) -> Photo? { photo("hedgehog-nap", index, of: count) }

    private func photo(_ file: String, _ index: Int, of count: Int) -> Photo {
        Photo(Cell(file, index, of: Self.stances.count), at: spots(count: count)[index], box: Self.box, margin: Self.margin, scale: scale(count: count), shot: Self.shot)
    }

    package func back(count: Int, scheme: ColorScheme) -> Photo? { nil }
    /// 一地没有刺猬的落叶，拍的是 App 里那地（`GrovePaint`）停住的一刻。
    package func scene(_ scheme: ColorScheme) -> Photo? {
        let room = CGRect(x: 0, y: 0, width: 500, height: 500)
        return Photo(Cell("hedgehog-leaves" + (scheme == .dark ? "-dark" : "")), of: room, frame: room)
    }

    /// 没有盖子：还没轮到的那天天没亮，都睡着。
    package func cover(count: Int, scheme: ColorScheme) -> Cover? {
        Cover(nil, opening: .dawn(0xDACED4, 0x8A7E86))
    }

    /// 团成球，往近的那边滚出去。
    package func exit(_ index: Int, of count: Int) -> Exit {
        let right = spots(count: count)[index].x > 170
        return Exit(offset: CGSize(width: right ? 220 : -220, height: 20), turn: .degrees(right ? 400 : -400))
    }
}
