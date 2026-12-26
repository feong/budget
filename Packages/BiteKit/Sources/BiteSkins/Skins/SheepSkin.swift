import BiteCore
import SwiftUI

/// 数羊：没有容器，整块屏幕是一片草地，一份是一只羊，今天的几只、存下的几只都在里面自己走来走去。
/// 花掉的一跃而起，跑出画面。还没轮到的那天天没亮，羊都趴着睡，轮到时天亮。深色模式下是月光。
///
/// App 里羊在哪、点中了谁都归 `Meadow` 管。这里是照片，给不会动的地方用：小组件、换样子的卡片、架子上以前的月份。
package struct SheepSkin: Skin {
    package let id = SkinID.sheep
    package let store = StoreKind.open
    package let wild: Wild.Kind? = .meadow
    /// 底色是两张草地（`scene`）的平均颜色。夜里的光和 App 里照在羊身上的月光（`meadow.msl` 的 `lightAt`）一样。
    package let palette = Palette(backdrop: 0xA4C577, dark: 0x0F2925, accent: 0x2D7838, night: 0x9EB8E0, quiet: 0.72)

    package init() {}

    /// 怎么站着：朝哪边（弧度，0 朝右，往画面深处转为正），头低下去几成，是不是正迈着步子。
    package struct Stance: Sendable {
        package var heading: Double
        package var nod = 0.0
        package var walking = false
    }

    /// 十只各有各的姿势：侧着的多，看得见脸；几只在吃草，几只在走。存放处里单独一份的八个样子也是这几只。
    package static let stances = [
        Stance(heading: -0.30), Stance(heading: .pi + 0.35, nod: 1), Stance(heading: -1.25, walking: true), Stance(heading: 0.30, nod: 1),
        Stance(heading: .pi - 0.30, nod: -0.15, walking: true), Stance(heading: -0.75, walking: true), Stance(heading: .pi + 1.0),
        Stance(heading: 0.85, walking: true), Stance(heading: .pi + 0.15, nod: 1), Stance(heading: -0.15, nod: -0.2, walking: true),
    ]

    /// 3 到 10 份：羊身上的一个单位画几点，每一只的身子正中在哪。随便散开，头都大致朝着里面，谁也不挡着谁；份数少的画得大，好填满画布。
    private static let flocks: [(size: CGFloat, spots: [(CGFloat, CGFloat)])] = [
        (2.25, [(90, 85), (249, 168), (97, 248)]),
        (2.10, [(84, 79), (256, 127), (241, 254), (84, 212)]),
        (1.95, [(77, 267), (265, 71), (81, 67), (162, 171), (264, 269)]),
        (1.80, [(66, 275), (235, 169), (207, 59), (81, 171), (272, 277), (68, 60)]),
        (1.68, [(71, 279), (278, 280), (68, 56), (168, 218), (277, 151), (64, 158), (216, 55)]),
        (1.58, [(59, 157), (280, 162), (65, 55), (165, 110), (280, 58), (160, 212), (271, 267), (64, 280)]),
        (1.50, [(79, 139), (181, 193), (149, 282), (53, 53), (280, 276), (167, 79), (281, 48), (56, 231), (281, 146)]),
        (1.42, [(165, 48), (285, 56), (55, 146), (121, 215), (268, 175), (158, 132), (175, 288), (53, 290), (286, 287), (59, 62)]),
    ]

    /// 一只占多大，四边给影子、伸出去的头多留多少，羊的单位。身子正中在方框正中。
    private static let box = CGSize(width: 52, height: 44)
    private static let margin = EdgeInsets(top: 14, leading: 8, bottom: 18, trailing: 22)
    /// 照片是按一单位几点拍的。
    package static let shot: CGFloat = 1.5

    package func scale(count: Int) -> CGFloat { Self.flocks[Board.row(count)].size }
    package func spots(count: Int) -> [CGPoint] { Self.flocks[Board.row(count)].spots.prefix(max(count, 0)).map { CGPoint(x: $0.0, y: $0.1) } }
    package func reach(count: Int) -> CGFloat { 21 * scale(count: count) }

    package func piece(_ index: Int, of count: Int) -> Photo { photo("sheep", index, of: count) }
    /// 天没亮，趴着睡。
    package func asleep(_ index: Int, of count: Int, scheme: ColorScheme) -> Photo? { photo("sheep-nap", index, of: count) }

    private func photo(_ file: String, _ index: Int, of count: Int) -> Photo {
        Photo(Cell(file, index, of: Self.stances.count), at: spots(count: count)[index], box: Self.box, margin: Self.margin, scale: scale(count: count), shot: Self.shot)
    }

    package func back(count: Int, scheme: ColorScheme) -> Photo? { nil }
    /// 一片没有羊的草地，拍的是 App 里那片（`MeadowPaint`）停住的一刻。
    package func scene(_ scheme: ColorScheme) -> Photo? {
        let room = CGRect(x: 0, y: 0, width: 500, height: 500)
        return Photo(Cell("sheep-meadow" + (scheme == .dark ? "-dark" : "")), of: room, frame: room)
    }
    /// 那张照片上不开花的三块（占整张的几成）：小号小组件写数字的地方；中号的照片上下各裁掉一截，右边写数字、画一个月小圆点的地方，
    /// 和「一个月」左边写数字的地方。
    package static let plain = [CGRect(x: 0.22, y: 0.66, width: 0.56, height: 0.28), CGRect(x: 0.42, y: 0.28, width: 0.55, height: 0.44),
                                CGRect(x: 0.08, y: 0.55, width: 0.32, height: 0.16)]

    /// 羊没有盖子：还没轮到的那天天没亮，羊都在，只是趴着，身上蒙着一层青灰。App 里那天整页的天都暗着；
    /// 这里底下的草地还是亮的，所以比那边（`lightAt`）淡得多，不然成了蓝羊。
    package func cover(count: Int, scheme: ColorScheme) -> Cover? {
        Cover(nil, opening: .dawn(0xDDE4EA, 0x7E90AB))
    }

    /// 一跃而起，朝着它面对的那边跑开。
    package func exit(_ index: Int, of count: Int) -> Exit {
        let right = cos(Self.stances[index % Self.stances.count].heading) > 0
        return Exit(offset: CGSize(width: right ? 170 : -170, height: -36), turn: .degrees(right ? -6 : 6))
    }
}
