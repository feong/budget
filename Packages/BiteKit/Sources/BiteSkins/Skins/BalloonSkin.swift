import BiteCore
import SwiftUI

/// 热气球：没有容器，整块屏幕是一片早晨的天，一份是一只热气球，慢慢地飘。往下是谷地，存下的都落在那里。
/// 花掉的点一把火，升上去飞出画面。还没轮到的那天是一片云海，只露出球顶，轮到时云散开。深色模式下是夜里，每一只都从里面亮起来，像灯笼。
///
/// App 里球在哪、点中了谁都归 `Sky` 管。这里是照片，给不会动的地方用：小组件、换样子的卡片、架子上以前的月份。
package struct BalloonSkin: Skin {
    package let id = SkinID.balloon
    package let store = StoreKind.open
    package let wild: Wild.Kind? = .sky
    /// 底色是两张天（`scene`）的平均颜色。夜里的球是另外拍的，照片上不再加光。
    package let palette = Palette(backdrop: 0xC1D8E7, dark: 0x1C1E49, accent: 0xD9562F, quiet: 0.68)
    package let glows = true

    package init() {}

    /// 十只各是什么花样（`Livery` 的第几种），伞转到哪儿，吊篮往哪边荡开一点。存放处里单独一份的八个样子是前八只。
    package static let stances: [(look: Int, yaw: Double, sway: Double)] = [
        (2, 0.4, 0.03), (0, 1.1, -0.04), (8, 0.2, 0.02), (10, 2.0, -0.02), (4, 0.9, 0.04), (3, 0.1, -0.03), (1, 0.7, 0.02), (9, 2.6, -0.04), (5, 1.4, 0.03), (6, 0.3, -0.02),
    ]

    /// 3 到 10 份：球伞半径几点，每一只（连吊篮）的正中在哪。随便散开，谁也不碰谁；份数少的画得大，好填满画布。
    private static let fleets: [(size: CGFloat, spots: [(CGFloat, CGFloat)])] = [
        (60, [(67, 125), (273, 142), (166, 237)]),
        (52, [(127, 94), (281, 112), (201, 224), (72, 250)]),
        (47.5, [(84, 87), (193, 96), (286, 156), (68, 249), (211, 257)]),
        (44, [(205, 77), (116, 117), (291, 126), (48, 215), (224, 223), (135, 263)]),
        (40.5, [(172, 72), (79, 88), (264, 98), (205, 203), (48, 221), (286, 254), (129, 268)]),
        (37.5, [(230, 67), (142, 72), (66, 116), (296, 139), (193, 201), (45, 243), (265, 261), (127, 273)]),
        (35.5, [(115, 64), (273, 80), (191, 98), (43, 107), (127, 187), (239, 198), (55, 230), (298, 274), (182, 276)]),
        (33.5, [(224, 60), (52, 69), (300, 87), (152, 94), (96, 166), (249, 174), (177, 208), (41, 238), (286, 279), (120, 280)]),
    ]

    /// 球伞的半径是 20 个单位。一只连吊篮占多大；四边多留的，夜里给光晕，云海里给云。
    package static let radius: CGFloat = 20
    private static let box = CGSize(width: 40, height: 64)
    private static let margin = EdgeInsets(top: 12, leading: 12, bottom: 6, trailing: 12), clouded = EdgeInsets(top: 12, leading: 20, bottom: 12, trailing: 20)
    /// 照片是按一单位几点拍的。
    package static let shot: CGFloat = 2

    package func scale(count: Int) -> CGFloat { Self.fleets[Board.row(count)].size / Self.radius }
    package func spots(count: Int) -> [CGPoint] { Self.fleets[Board.row(count)].spots.prefix(max(count, 0)).map { CGPoint(x: $0.0, y: $0.1) } }
    package func reach(count: Int) -> CGFloat { Self.radius * scale(count: count) }

    package func piece(_ index: Int, of count: Int) -> Photo { photo("balloon", index, of: count, margin: Self.margin) }
    /// 云还没散，只露出球顶。
    package func asleep(_ index: Int, of count: Int, scheme: ColorScheme) -> Photo? { photo("balloon-nap", index, of: count, margin: Self.clouded) }

    private func photo(_ file: String, _ index: Int, of count: Int, margin: EdgeInsets) -> Photo {
        Photo(Cell(file, index, of: Self.stances.count), at: spots(count: count)[index], box: Self.box, margin: margin, scale: scale(count: count), shot: Self.shot)
    }

    package func back(count: Int, scheme: ColorScheme) -> Photo? { nil }
    /// 一片没有球的天，拍的是 App 里那片（`SkyPaint`）停住的一刻。
    package func scene(_ scheme: ColorScheme) -> Photo? {
        let room = CGRect(x: 0, y: 0, width: 500, height: 500)
        return Photo(Cell("balloon-sky" + (scheme == .dark ? "-dark" : "")), of: room, frame: room)
    }

    /// 没有盖子：还没轮到的那天，云挡着。云已经拍在照片里了，光不用变。
    package func cover(count: Int, scheme: ColorScheme) -> Cover? {
        Cover(nil, opening: .dawn(0xFFFFFF, 0xFFFFFF))
    }

    /// 升上去，飞出画面。
    package func exit(_ index: Int, of count: Int) -> Exit {
        Exit(offset: CGSize(width: index % 2 == 0 ? 14 : -14, height: -250), scale: 0.92)
    }
}
