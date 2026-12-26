import BiteCore
import SwiftUI

/// 企鹅：没有容器，整块屏幕是一片雪地，一份是一只企鹅，摇摇摆摆地走来走去。往下是同一片雪地，存下的都在那里挤成一团取暖。
/// 花掉的跳一下，扑倒，肚皮贴着雪滑出画面。还没轮到的那天下着大雪，都低着头站着睡，头上落了一层雪；轮到时抖掉。深色模式下是月光。
///
/// App 里企鹅在哪、点中了谁都归 `Snow` 管。这里是照片，给不会动的地方用：小组件、换样子的卡片、架子上以前的月份。
package struct PenguinSkin: Skin {
    package let id = SkinID.penguin
    package let store = StoreKind.open
    package let wild: Wild.Kind? = .snow
    /// 底色是两张雪地（`scene`）的平均颜色。夜里的光和 App 里照在企鹅身上的月光（`snow.msl` 的 `lampAt`）差不多。
    package let palette = Palette(backdrop: 0xEFF5FB, dark: 0x3B4971, accent: 0x3F6FB5, night: 0x9CA6C8, quiet: 0.66)

    package init() {}

    /// 怎么站着：朝哪边（弧度，0 朝右，往画面深处转为正），头往哪边扭，低不低头，身子晃到哪边，迈着哪只脚，翅膀张开多少。
    package struct Stance: Sendable {
        package var heading: Double
        package var look = 0.0
        package var nod = 0.0
        package var roll = 0.0
        package var stride = 0.0
        package var flap = 0.02
        /// 睡着时朝哪边：多半背着风。
        package var asleep = -1.2
    }

    /// 十只各有各的姿势：看得见白肚子的多，几只在走，一只张着翅膀，一只在理毛。存放处里单独一份的八个样子是前八只。
    package static let stances = [
        Stance(heading: -0.62, look: 0.1, roll: 0.08, stride: 0.8, flap: 0.14, asleep: -1.0), Stance(heading: -1.50, look: 0.35, asleep: -1.7), Stance(heading: .pi + 0.75, look: -0.2, asleep: -2.2),
        Stance(heading: -1.05, look: -0.30, nod: 0.05, flap: 0.62, asleep: -0.9), Stance(heading: .pi + 0.30, look: 0.15, roll: -0.08, stride: -0.8, flap: 0.12, asleep: -2.5), Stance(heading: -0.30, look: -0.25, asleep: -0.7),
        Stance(heading: .pi + 1.15, look: 0.55, nod: 0.5, asleep: -2.0), Stance(heading: 0.85, look: -0.5, asleep: -1.4), Stance(heading: -1.9, look: 0.2, roll: 0.07, stride: 0.7, flap: 0.12, asleep: -1.9),
        Stance(heading: 2.2, look: 0.5, asleep: -1.1),
    ]

    /// 3 到 10 份：一个单位画几点（站着的一只高 100 个单位，从斜上方看着是 79），每一只的正中在哪。随便散开，谁也不碰谁；份数少的画得大，好填满画布。
    private static let flocks: [(size: CGFloat, spots: [(CGFloat, CGFloat)])] = [
        (2.00, [(272, 137), (170, 183), (68, 196)]),
        (1.81, [(147, 85), (55, 120), (192, 234), (285, 246)]),
        (1.65, [(51, 78), (283, 117), (175, 181), (88, 218), (250, 260)]),
        (1.51, [(145, 72), (216, 135), (293, 163), (47, 175), (124, 205), (196, 268)]),
        (1.42, [(285, 76), (71, 115), (146, 133), (221, 163), (295, 210), (45, 240), (120, 259)]),
        (1.33, [(263, 70), (114, 89), (42, 123), (209, 163), (298, 183), (139, 207), (49, 250), (244, 276)]),
        (1.26, [(136, 61), (204, 82), (272, 96), (40, 154), (107, 170), (300, 208), (167, 234), (233, 250), (76, 279)]),
        (1.19, [(218, 58), (63, 77), (298, 103), (161, 115), (241, 165), (103, 175), (39, 191), (183, 222), (271, 267), (125, 282)]),
    ]

    /// 一只占多大，正中离脚踩着的地方多高，四边给影子、张开的翅膀多留多少，企鹅的单位。加起来正好拍成整数像素。
    package static let box = CGSize(width: 54, height: 86), waist: CGFloat = 36
    private static let margin = EdgeInsets(top: 6, leading: 19, bottom: 8, trailing: 77)
    /// 照片是按一单位几点拍的。
    package static let shot: CGFloat = 0.8

    package func scale(count: Int) -> CGFloat { Self.flocks[Board.row(count)].size }
    package func spots(count: Int) -> [CGPoint] { Self.flocks[Board.row(count)].spots.prefix(max(count, 0)).map { CGPoint(x: $0.0, y: $0.1) } }
    package func reach(count: Int) -> CGFloat { 30 * scale(count: count) }

    package func piece(_ index: Int, of count: Int) -> Photo { photo("penguin", index, of: count) }
    /// 还没轮到：低着头站着睡，头上、肩上落着雪。
    package func asleep(_ index: Int, of count: Int, scheme: ColorScheme) -> Photo? { photo("penguin-nap", index, of: count) }

    private func photo(_ file: String, _ index: Int, of count: Int) -> Photo {
        Photo(Cell(file, index, of: Self.stances.count), at: spots(count: count)[index], box: Self.box, margin: Self.margin, scale: scale(count: count), shot: Self.shot)
    }

    package func back(count: Int, scheme: ColorScheme) -> Photo? { nil }
    /// 一片没有企鹅的雪地，拍的是 App 里那片（`SnowPaint`）停住的一刻。
    package func scene(_ scheme: ColorScheme) -> Photo? {
        let room = CGRect(x: 0, y: 0, width: 500, height: 500)
        return Photo(Cell("penguin-snow" + (scheme == .dark ? "-dark" : "")), of: room, frame: room)
    }

    /// 没有盖子：还没轮到的那天都在睡，天色暗一点。
    package func cover(count: Int, scheme: ColorScheme) -> Cover? {
        Cover(nil, opening: .dawn(0xE4EAF3, 0x8494B4))
    }

    /// 肚皮贴着雪，朝着近的那边滑出去。
    package func exit(_ index: Int, of count: Int) -> Exit {
        let right = cos(Self.stances[index % Self.stances.count].heading) > 0
        return Exit(offset: CGSize(width: right ? 190 : -190, height: 46), turn: .degrees(right ? 70 : -70))
    }
}
