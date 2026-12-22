import BiteCore
import SwiftUI

/// 一天一盆锦鲤，一份是一条，首尾相接地绕着游，每条的花纹都不一样。年年有余，余下的就是鱼。
/// 花掉的一条往前一蹿，潜下去不见了，水面留着它荡开的涟漪。还没轮到的那天，盆上盖着一张荷叶。深色模式下是夜里的水。
struct KoiSkin: Skin {
    let id = SkinID.koi
    let store = StoreKind.pond
    let palette = Palette(backdrop: 0xF1F6F5, dark: 0x0E1618, accent: 0x3FA6AE)

    private let center = CGPoint(x: 170, y: 170)
    /// 盆的半径。
    private let radius: CGFloat = 150

    /// 3 到 10 份：外面一圈几条、离盆心多远、多长，里面几条、离盆心多远、多长。
    private static let schools: [(around: Int, radius: CGFloat, long: CGFloat, inside: Int, inner: CGFloat, short: CGFloat)] = [
        (3, 80, 146, 0, 0, 0), (4, 86, 126, 0, 0, 0), (5, 91, 110, 0, 0, 0), (5, 96, 108, 1, 0, 100),
        (6, 99, 93, 1, 0, 96), (6, 100, 92, 2, 31, 84), (7, 103, 84, 2, 32, 80), (7, 104, 82, 3, 43, 70),
    ]
    /// 每条歪开一点，不像排着队：离盆心远一点近一点，往前往后一点，头偏一点。
    private static let strays: [(out: Double, ahead: Double, turn: Double)] = [
        (-2, 0.03, 0.06), (3, -0.04, -0.05), (-1, 0.02, -0.07), (2, 0.05, 0.04), (-3, -0.03, 0.05),
        (2, 0.0, -0.06), (-2, -0.04, 0.03), (1, 0.03, -0.04), (-1, 0.0, 0.05), (2, -0.02, -0.03),
    ]

    /// 每种份数里每一条怎么待着。只算一次。外圈从正上方起顺时针数，都顺时针游；里面的排在最后。
    private static let shoals: [[Swim]] = schools.map { school in
        let middle = CGPoint(x: 170, y: 170)
        let outer = (0..<school.around).map { index in
            let stray = strays[index], out = Double(school.radius) + stray.out
            let angle = -Double.pi / 2 + (Double(index) + 0.5) / Double(school.around) * 2 * .pi + stray.ahead
            return Swim(center: CGPoint(x: middle.x + cos(angle) * out, y: middle.y + sin(angle) * out), heading: angle + .pi / 2 + stray.turn,
                        length: school.long, curve: 1 / out)
        }
        let inner = (0..<school.inside).map { index in
            guard school.inside > 1 else { return Swim(center: middle, heading: -0.7, length: school.short, curve: -1 / 95) }
            let angle = 0.35 + Double(index) / Double(school.inside) * 2 * .pi, out = Double(school.inner)
            return Swim(center: CGPoint(x: middle.x + cos(angle) * out, y: middle.y + sin(angle) * out), heading: angle + .pi / 2 + strays[index + 5].turn,
                        length: school.short, curve: 0.55 / out)
        }
        return outer + inner
    }

    func swim(_ index: Int, of count: Int) -> Swim? { Self.shoals[Board.row(count)][index] }
    /// 单独一条斜着放在照片正中，头朝右上，一条往左弯、一条往右弯。照片比鱼宽 `TokenView.margin` 倍，再斜着，72 点长的鱼放得进 60 点的方框。
    func swim(token variant: Int) -> Swim? {
        let side = 60 * TokenView.margin
        return Swim(center: CGPoint(x: 0.5, y: 0.5), heading: -0.79, length: 72 / side, curve: (variant % 2 == 0 ? 0.0035 : -0.0035) * Double(side))
    }
    private func shoal(_ count: Int) -> [Swim] { Array(Self.shoals[Board.row(count)].prefix(max(count, 0))) }

    func spots(count: Int) -> [CGPoint] { shoal(count).map(\.center) }
    func reach(count: Int) -> CGFloat { (shoal(count).map(\.length).min() ?? 0) * 0.28 }
    /// 鱼是长长弯弯的一条，按离它的脊背多远来算，点在头上、尾巴上都算。
    func slot(at point: CGPoint, count: Int, spent: Set<Int>) -> Int? {
        let away = shoal(count).map { $0.distance(to: point) }
        return away.indices.min { away[$0] < away[$1] }.flatMap { away[$0] <= 26 ? $0 : nil }
    }

    /// 朝哪边游、弯成什么样都不一样，所以每种份数、每一条各有一张。
    func piece(_ index: Int, of count: Int) -> Photo {
        let boxes = Self.shoals[Board.row(count)].map(\.box), mine = boxes[index]
        // 同一个文件里每格要一样大，按最大的一条来，右边、下面多留给落在盆底的影子。
        // 凑到 5 的倍数，和空盆那张的像素对得齐，拍的时候才能拿空盆当底来比。
        func up(_ x: CGFloat) -> CGFloat { (x / 5).rounded(.up) * 5 }
        func down(_ x: CGFloat) -> CGFloat { (x / 5).rounded(.down) * 5 }
        let width = up(boxes.map(\.width).max()! + 24), height = up(boxes.map(\.height).max()! + 32)
        let frame = CGRect(x: down(mine.midX - (width - 20) / 2), y: down(mine.midY - (height - 28) / 2), width: width + 5, height: height + 5)
        return Photo(Cell("koi-\(count)", index, of: boxes.count), of: mine, frame: frame)
    }

    func back(count: Int, scheme: ColorScheme) -> Photo {
        Photo(Cell("koi-basin-\(count)" + (scheme == .dark ? "-dark" : "")), of: CGRect(around: center, width: radius * 2, height: radius * 2),
              left: 20, top: 20, right: 50, bottom: 70)
    }

    /// 还没轮到的那天，盆上盖着一整张荷叶，叶子上滚着几颗水珠。轮到时荷叶被拿走。几条都是同一张。
    func cover(count: Int, scheme: ColorScheme) -> Cover? {
        Cover(Photo(Cell("koi-lotus"), of: CGRect(around: center, width: 324, height: 324), left: 12, top: 12, right: 52, bottom: 76),
              opening: .lift(Exit(offset: CGSize(width: 170, height: -250), turn: .degrees(18), scale: 1.1)))
    }

    func lift(_ index: Int, of count: Int) -> CGSize {
        let heading = shoal(count)[index].heading
        return CGSize(width: cos(heading) * 7, height: sin(heading) * 7)
    }

    /// 往前一蹿，顺着身子弯的那边拐过去，越潜越深，看不见了。
    func exit(_ index: Int, of count: Int) -> Exit { along(shoal(count)[index], 88) }
    /// 从后面的深处浮上来，往前游回自己的位置。鱼不会倒着游。
    func entry(_ index: Int, of count: Int) -> Exit? { along(shoal(count)[index], -80) }

    /// 顺着身子的弧往前 `far` 点，在深处。
    private func along(_ swim: Swim, _ far: Double) -> Exit {
        let there = swim.point(far)
        return Exit(offset: CGSize(width: there.x - swim.center.x, height: there.y - swim.center.y), turn: .radians(swim.curve * far), scale: 0.62)
    }
}
