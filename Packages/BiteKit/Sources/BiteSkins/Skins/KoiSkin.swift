import BiteCore
import SwiftUI

/// 锦鲤没有容器，整块屏幕就是一片水：今天的几条、存下的几条都在里面自己游，每条的花纹都不一样。年年有余，余下的就是鱼。
/// 花掉的一条往前一蹿，潜下去不见了。还没轮到的那天，鱼都躲在一张荷叶底下。深色模式下是夜里的水。
///
/// App 里鱼在哪、点中了谁都归 `Lagoon` 管。这里是照片，给不会动的地方用：小组件、换样子的卡片、架子上以前的月份。
package struct KoiSkin: Skin {
    package let id = SkinID.koi
    package let store = StoreKind.water
    package let wild: Wild.Kind? = .water
    /// 底色是两张水（`scene`）的平均颜色。夜里的光和 App 里照在鱼身上的月光（`lagoon.msl`）一样。
    package let palette = Palette(backdrop: 0xCAEAE4, dark: 0x05232A, accent: 0x2A8C99, night: 0xC2CED6, quiet: 0.78)

    package init() {}

    /// 3 到 10 份：一条多长，每一条的身子正中在哪、头朝哪边、从头到尾一共弯了多少（弧度）。
    /// 随便散开，各朝各的，谁也不碰谁；份数少的画得大，好填满画布。先后就是第几份，花纹和 App 里的一样。
    private static let schools: [(long: Double, fish: [(x: Double, y: Double, heading: Double, bend: Double)])] = [
        (166, [(110, 152, -0.01, -0.57), (112, 285, -2.69, 0.71), (262, 111, -1.25, 0.36)]),
        (148, [(117, 279, -2.65, 0.8), (75, 119, 0.69, -0.71), (222, 171, -1.0, 0.16), (219, 49, 3.05, -0.41)]),
        (135, [(271, 104, -1.27, 0.51), (108, 81, -0.51, -0.55), (148, 290, 3.03, 0.2), (79, 188, 2.08, -0.07), (207, 188, -2.51, -0.78)]),
        (125, [(262, 76, -1.14, 0.72), (172, 68, 0.83, 0), (261, 218, -2.41, 0.55), (109, 216, 2.71, 0.57), (141, 297, -0.42, -0.77),
               (60, 84, 1.98, -0.53)]),
        (117, [(258, 49, 0.22, -0.48), (49, 214, -1.72, -0.52), (253, 261, 2.54, -0.79), (136, 129, -2.49, 0.09), (243, 151, 1.76, 0.67),
               (131, 217, 0.9, -0.01), (83, 44, 2.92, 0.33)]),
        (110, [(77, 296, -2.94, -0.73), (91, 141, 2.17, 0.19), (249, 132, -0.9, 0.15), (149, 196, -1.66, 0.26), (244, 277, 0.72, 0.46),
               (265, 211, -0.14, -0.43), (74, 56, -0.41, -0.44), (225, 46, 3.08, 0.02)]),
        (104, [(174, 157, -1.75, 0.57), (77, 159, -0.62, -0.2), (276, 106, 0.65, 0.32), (263, 38, -0.15, 0.5), (280, 251, 2.16, -0.36),
               (91, 274, 2.04, 0.68), (245, 200, -0.63, 0.55), (152, 249, 1.11, -0.48), (98, 58, 0.6, -0.18)]),
        (98, [(64, 265, 1.38, 0.72), (69, 142, -0.15, -0.28), (231, 129, -1.29, -0.74), (208, 219, 0, 0.47), (32, 66, -1.38, 0.67),
              (150, 138, 1.42, -0.24), (147, 43, -2.75, -0.74), (189, 273, 2.88, -0.71), (307, 95, 1.64, 0.63), (268, 284, -0.81, -0.69)]),
    ]
    private static let shoals: [[Swim]] = schools.map { school in
        school.fish.map { Swim(center: CGPoint(x: $0.x, y: $0.y), heading: $0.heading, length: school.long, curve: $0.bend / school.long) }
    }
    private func shoal(_ count: Int) -> [Swim] { Array(Self.shoals[Board.row(count)].prefix(max(count, 0))) }

    /// 第 `index` 条怎么待着。照片照这个拍。
    package func swim(_ index: Int, of count: Int) -> Swim { Self.shoals[Board.row(count)][index] }
    /// 单独一条斜着放在照片正中，头朝右上，一条往左弯、一条往右弯。坐标按照片边长算 1。
    /// 照片比鱼宽 `TokenView.margin` 倍，再斜着，72 点长的鱼放得进 60 点的方框。
    package func swim(token variant: Int) -> Swim {
        let side = 60 * TokenView.margin
        return Swim(center: CGPoint(x: 0.5, y: 0.5), heading: Self.tilt, length: 72 / side, curve: (variant % 2 == 0 ? 0.0035 : -0.0035) * Double(side))
    }
    /// 单独一条的照片里，头朝哪边。
    static let tilt = -0.79

    package func spots(count: Int) -> [CGPoint] { shoal(count).map(\.center) }
    package func reach(count: Int) -> CGFloat { (shoal(count).map(\.length).min() ?? 0) * 0.28 }
    /// 鱼是长长弯弯的一条，按离它的脊背多远来算，点在头上、尾巴上都算。
    package func slot(at point: CGPoint, count: Int, spent: Set<Int>) -> Int? {
        let away = shoal(count).map { $0.distance(to: point) }
        return away.indices.min { away[$0] < away[$1] }.flatMap { away[$0] <= 26 ? $0 : nil }
    }

    /// 朝哪边游、弯成什么样都不一样，所以每种份数、每一条各有一张。底下没有东西，只有落在水底的影子。
    package func piece(_ index: Int, of count: Int) -> Photo {
        let boxes = Self.shoals[Board.row(count)].map(\.box), mine = boxes[index]
        // 同一个文件里每格要一样大，按最大的一条来。凑到 5 的倍数，像素才是整的。右边、下面多留给影子。
        func room(_ body: CGFloat, _ spare: CGFloat) -> CGFloat { ((body + spare) / 5).rounded(.up) * 5 }
        let width = room(boxes.map(\.width).max()!, 34), height = room(boxes.map(\.height).max()!, 44)
        return Photo(Cell("koi-\(count)", index, of: boxes.count), of: mine,
                     frame: CGRect(x: mine.midX - (width - 26) / 2, y: mine.midY - (height - 36) / 2, width: width, height: height))
    }

    package func back(count: Int, scheme: ColorScheme) -> Photo? { nil }
    /// 一片没有鱼的水，拍的是 App 里那片（`LagoonPaint`）停住的一刻。
    package func scene(_ scheme: ColorScheme) -> Photo? {
        let room = CGRect(x: 0, y: 0, width: 500, height: 500)
        return Photo(Cell("koi-water" + (scheme == .dark ? "-dark" : "")), of: room, frame: room)
    }

    /// 还没轮到的那天，几条都躲在一整张荷叶底下，叶子上滚着几颗水珠。轮到时荷叶漂走。几种份数都是同一张。
    package func cover(count: Int, scheme: ColorScheme) -> Cover? {
        Cover(Photo(Cell("koi-lotus"), of: CGRect(around: CGPoint(x: 170, y: 170), width: 324, height: 324), left: 12, top: 12, right: 52, bottom: 76),
              opening: .lift(Exit(offset: CGSize(width: 170, height: -250), turn: .degrees(18), scale: 1.1)))
    }

    package func lift(_ index: Int, of count: Int) -> CGSize {
        let heading = shoal(count)[index].heading
        return CGSize(width: cos(heading) * 7, height: sin(heading) * 7)
    }

    /// 往前一蹿，顺着身子弯的那边拐过去，越潜越深，看不见了。
    package func exit(_ index: Int, of count: Int) -> Exit {
        let swim = shoal(count)[index], there = swim.point(88)
        return Exit(offset: CGSize(width: there.x - swim.center.x, height: there.y - swim.center.y), turn: .radians(swim.curve * 88), scale: 0.62)
    }
}
