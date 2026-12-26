import BiteCore
import SwiftUI

/// 水母：没有容器，整块屏幕是一片海，一份是一只水母，一收一放地游。往下是同一片海的深处，存下的都沉在那里，聚成一群。
/// 花掉的收紧一蹿，往上游出画面。还没轮到的那天水母没亮，像一片片薄玻璃漂着，轮到时一只接一只亮起来。深色模式下是夜里的深海，每一只都发着光。
///
/// App 里水母在哪、点中了谁都归 `Sea` 管。这里是照片，给不会动的地方用：小组件、换样子的卡片、架子上以前的月份。
package struct JellyfishSkin: Skin {
    package let id = SkinID.jellyfish
    package let store = StoreKind.open
    package let wild: Wild.Kind? = .sea
    /// 底色是两张海水（`scene`）的平均颜色。夜里的水母是另外拍的，照片上不再加光。
    package let palette = Palette(backdrop: 0xDEE2F2, dark: 0x1A163D, accent: 0xC2508C, quiet: 0.70)
    package let glows = true

    package init() {}

    /// 一只什么颜色（`sea.msl` 的 `dye`），伞顶往右歪多少，触手往哪边弯，收紧几成。
    package struct Stance: Sendable {
        package var look: Int
        package var turn: Double
        package var bend: Double
        package var pulse: Double
    }

    /// 十只各有各的样子。存放处里单独一份的八个样子是前八只。
    package static let stances = [
        Stance(look: 0, turn: 0.12, bend: 0.30, pulse: 0.15), Stance(look: 4, turn: -0.14, bend: -0.25, pulse: 0.55), Stance(look: 2, turn: 0.05, bend: 0.20, pulse: 0.05), Stance(look: 3, turn: -0.10, bend: 0.28, pulse: 0.35),
        Stance(look: 1, turn: 0.16, bend: -0.20, pulse: 0.20), Stance(look: 5, turn: -0.06, bend: -0.30, pulse: 0.45), Stance(look: 2, turn: -0.18, bend: -0.24, pulse: 0.60), Stance(look: 0, turn: -0.08, bend: 0.22, pulse: 0.30),
        Stance(look: 4, turn: 0.14, bend: 0.26, pulse: 0.10), Stance(look: 1, turn: -0.12, bend: -0.28, pulse: 0.40),
    ]

    /// 3 到 10 份：伞的半径几点，每一只（连触手）的正中在哪。随便散开，谁也不碰谁；份数少的画得大，好填满画布。
    private static let schools: [(size: CGFloat, spots: [(CGFloat, CGFloat)])] = [
        (58, [(66, 109), (274, 140), (165, 232)]),
        (50.5, [(135, 95), (281, 95), (59, 240), (208, 245)]),
        (46, [(168, 88), (54, 93), (286, 111), (113, 244), (218, 253)]),
        (42.5, [(146, 81), (244, 87), (50, 101), (290, 234), (98, 246), (195, 259)]),
        (39, [(211, 75), (47, 88), (293, 116), (129, 125), (193, 236), (62, 254), (280, 265)]),
        (36.5, [(135, 71), (51, 89), (217, 95), (296, 130), (121, 210), (203, 237), (44, 266), (282, 269)]),
        (34.5, [(176, 67), (298, 67), (42, 85), (112, 137), (237, 153), (51, 221), (298, 244), (122, 267), (201, 273)]),
        (32.5, [(168, 64), (40, 74), (289, 80), (106, 140), (226, 151), (40, 199), (300, 204), (170, 245), (100, 276), (239, 276)]),
    ]

    /// 伞的半径是 20 个单位。一只连触手占多大，伞口在正中上面多高；四边多留的，夜里给光晕，歪着的给触手。
    package static let radius: CGFloat = 20, mouth: CGFloat = 16
    private static let box = CGSize(width: 41, height: 70), margin = EdgeInsets(top: 12, leading: 12, bottom: 8, trailing: 12)
    /// 照片上的触手只伸开这么长：板子小，拖得太长就都缠在一起了。
    package static let trail = 0.62
    /// 照片是按一单位几点拍的。
    package static let shot: CGFloat = 2

    package func scale(count: Int) -> CGFloat { Self.schools[Board.row(count)].size / Self.radius }
    package func spots(count: Int) -> [CGPoint] { Self.schools[Board.row(count)].spots.prefix(max(count, 0)).map { CGPoint(x: $0.0, y: $0.1) } }
    package func reach(count: Int) -> CGFloat { Self.radius * scale(count: count) }

    package func piece(_ index: Int, of count: Int) -> Photo { photo("jellyfish", index, of: count) }
    /// 还没轮到，没亮。
    package func asleep(_ index: Int, of count: Int, scheme: ColorScheme) -> Photo? { photo("jellyfish-nap", index, of: count) }

    private func photo(_ file: String, _ index: Int, of count: Int) -> Photo {
        Photo(Cell(file, index, of: Self.stances.count), at: spots(count: count)[index], box: Self.box, margin: Self.margin, scale: scale(count: count), shot: Self.shot)
    }

    package func back(count: Int, scheme: ColorScheme) -> Photo? { nil }
    /// 一片没有水母的海，拍的是 App 里那片（`SeaPaint`）停住的一刻。
    package func scene(_ scheme: ColorScheme) -> Photo? {
        let room = CGRect(x: 0, y: 0, width: 500, height: 500)
        return Photo(Cell("jellyfish-sea" + (scheme == .dark ? "-dark" : "")), of: room, frame: room)
    }

    /// 没有盖子：还没轮到的那天，水母没亮。没亮的样子已经拍在照片里了，光不用变。
    package func cover(count: Int, scheme: ColorScheme) -> Cover? {
        Cover(nil, opening: .dawn(0xFFFFFF, 0xFFFFFF))
    }

    /// 往上一蹿，游出画面。
    package func exit(_ index: Int, of count: Int) -> Exit {
        let turn = Self.stances[index % Self.stances.count].turn
        return Exit(offset: CGSize(width: 90 * turn, height: -250), scale: 0.94)
    }
}
