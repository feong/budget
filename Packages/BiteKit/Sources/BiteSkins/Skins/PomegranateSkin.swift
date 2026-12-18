import BiteCore
import SwiftUI

/// 一天半个剖开的石榴，一份是一格籽。格和格之间隔着奶油色的隔膜，和真的石榴切开一样，每格里挤满了籽。
/// 花掉一份，这一格的籽整块被挖起来拿走，留下一格空的白瓤，格底是籽压出来的一个个浅窝。
struct PomegranateSkin: Skin {
    let id = SkinID.pomegranate
    let store = StoreKind.jar
    /// 罐子里的一份是一粒籽：小，滑，弹一下。
    let feel = Feel(bounce: 0.25, friction: 0.25, roll: 5)
    /// 籽是透光的，照片里的影子淡，带一点红。
    let shade = Shade(offset: CGVector(dx: 0.06, dy: 0.092), blur: 8, strength: 0.19)
    let palette = Palette(backdrop: 0xFCF5F3, dark: 0x1C1314, accent: 0xE0334F)

    private let center = CGPoint(x: 170, y: 180)
    private let radius: CGFloat = 146
    /// 隔膜围住的那一圈的半径，外面是皮。和 `pomegranate.msl` 的 `ROOM` 一样。
    private static let room: CGFloat = 131

    /// 3 到 10 份，每一格的中心，从石榴中心量起，y 往下。
    /// 在圆里撒几个点，让它们互相推开到每格差不多大（Lloyd），转到有一道隔膜通向顶上的小冠，再各挪开几点，才不会太整齐。
    /// 从小冠右边那格起顺时针排，正中的一两格排在最后：新一天收剩下的时候，一格接一格绕着走。
    private static let layouts: [[CGPoint]] = [
        [CGPoint(x: 64.5, y: -31.5), CGPoint(x: -2.5, y: 73), CGPoint(x: -64, y: -40.5)],
        [CGPoint(x: 52, y: -56), CGPoint(x: 56.5, y: 51), CGPoint(x: -58, y: 57.5), CGPoint(x: -60, y: -55.5)],
        [CGPoint(x: 44.5, y: -68), CGPoint(x: 73.5, y: 23), CGPoint(x: -3, y: 80.5), CGPoint(x: -79.5, y: 29), CGPoint(x: -51.5, y: -63)],
        [CGPoint(x: 50, y: -70.5), CGPoint(x: 84.5, y: 24.5), CGPoint(x: -1, y: 95), CGPoint(x: -85, y: 31), CGPoint(x: -54, y: -69),
         CGPoint(x: 2, y: -2)],
        [CGPoint(x: 46.5, y: -82.5), CGPoint(x: 92, y: 3.5), CGPoint(x: 45.5, y: 83), CGPoint(x: -47.5, y: 75.5), CGPoint(x: -93, y: 2),
         CGPoint(x: -47.5, y: -82.5), CGPoint(x: 5, y: 1)],
        [CGPoint(x: 44, y: -82.5), CGPoint(x: 85.5, y: -20.5), CGPoint(x: 69.5, y: 59), CGPoint(x: -4.5, y: 92), CGPoint(x: -69, y: 54.5),
         CGPoint(x: -87, y: -22.5), CGPoint(x: -35.5, y: -83), CGPoint(x: -1, y: -4)],
        [CGPoint(x: 31.5, y: -85.5), CGPoint(x: 84.5, y: -32.5), CGPoint(x: 90, y: 36), CGPoint(x: 39.5, y: 83), CGPoint(x: -38, y: 88.5),
         CGPoint(x: -83, y: 35.5), CGPoint(x: -85.5, y: -32), CGPoint(x: -33.5, y: -89.5), CGPoint(x: 0, y: -3)],
        [CGPoint(x: 32.5, y: -88), CGPoint(x: 87, y: -40.5), CGPoint(x: 92.5, y: 33), CGPoint(x: 37.5, y: 94), CGPoint(x: -35, y: 87.5),
         CGPoint(x: -84.5, y: 37.5), CGPoint(x: -95, y: -36.5), CGPoint(x: -35, y: -92.5), CGPoint(x: -30, y: -10), CGPoint(x: 31, y: 11)],
    ]

    /// 每种份数里每一格占到的方框，从石榴中心量起。只算一次。
    private static let boxes: [[CGRect]] = layouts.map { points in points.indices.map { box($0, in: points) } }

    /// 按哪种份数摆。照片只拍了 3 到 10 份；更少的（只有很旧的账本会有）借 3 份的前几格。
    private static func row(_ count: Int) -> Int {
        min(max(count, Board.counts.lowerBound), Board.counts.upperBound) - Board.counts.lowerBound
    }

    private func layout(_ count: Int) -> [CGPoint] {
        count > 0 ? Array(Self.layouts[Self.row(count)].prefix(count)) : []
    }

    func spots(count: Int) -> [CGPoint] {
        layout(count).map { CGPoint(x: center.x + $0.x, y: center.y + $0.y) }
    }

    /// 手指滑过时，离一格的中心多近算经过了它。一格差不多是这么大的一个圆。
    func reach(count: Int) -> CGFloat { Self.room / sqrt(CGFloat(max(count, 1))) * 0.6 }
    /// 整个石榴都算，点在哪一格就是哪一份；皮外面不算。
    func slot(at point: CGPoint, count: Int, spent: Set<Int>) -> Int? {
        hypot(point.x - center.x, point.y - center.y) <= radius ? nearest(to: point, count: count, within: .infinity) : nil
    }

    /// 每种份数、每一格各一张：每一格的形状、受光的方向都不一样。
    func piece(_ index: Int, of count: Int) -> Photo {
        let boxes = Self.boxes[Self.row(count)].map { $0.offsetBy(dx: center.x, dy: center.y) }, mine = boxes[index]
        // 同一个文件里每格要一样大，按最大的一格来，四周再留一点给影子。
        // 对齐到石榴那张照片 5 点一格的网格上（1 点拍 3.2 像素，5 点正好 16 像素），拍的时候才能拿空石榴当底来比。
        let origin = back(count: count, scheme: .light).frame.origin
        func up(_ x: CGFloat) -> CGFloat { (x / 5).rounded(.up) * 5 }
        func down(_ x: CGFloat) -> CGFloat { (x / 5).rounded(.down) * 5 }
        let width = up(boxes.map(\.width).max()! + 14), height = up(boxes.map(\.height).max()! + 14)
        let frame = CGRect(x: origin.x + down(mine.midX - width / 2 - origin.x), y: origin.y + down(mine.midY - height / 2 - origin.y),
                           width: width + 5, height: height + 5)
        return Photo(Cell("pomegranate-\(count)", index, of: count), of: mine, frame: frame)
    }

    func back(count: Int, scheme: ColorScheme) -> Photo {
        // 上面多留的是小冠。
        Photo(Cell("pomegranate-husk-\(count)"), of: CGRect(around: center, width: radius * 2, height: radius * 2), left: 24, top: 40, right: 44, bottom: 54)
    }

    /// 还没轮到的那天是一整个没剖开的石榴。轮到时，剖下来的上半个被拿起来移走。小冠长在下半个上，一直在。几格都是同一张。
    func cover(count: Int, scheme: ColorScheme) -> Cover? {
        Cover(Photo(Cell("pomegranate-whole"), of: CGRect(around: center, width: radius * 2, height: radius * 2), left: 22, top: 22, right: 64, bottom: 90),
              opening: .lift(Exit(offset: CGSize(width: 170, height: -250), turn: .degrees(16), scale: 1.1)))
    }

    /// 从石榴中心往这一格去的方向。正中的那格没有方向，往上。
    private func outward(_ index: Int, of count: Int) -> CGSize {
        let out = layout(count)[index], length = hypot(out.x, out.y)
        return length > 30 ? CGSize(width: out.x / length, height: out.y / length) : CGSize(width: 0, height: -1)
    }

    /// 按住时整格往外、往上挪一点，像要被挖起来。
    func lift(_ index: Int, of count: Int) -> CGSize {
        let out = outward(index, of: count)
        return CGSize(width: out.width * 6, height: out.height * 6 - 4)
    }

    /// 整格挖起来，往外、往上拿走。
    func exit(_ index: Int, of count: Int) -> Exit {
        let out = outward(index, of: count)
        return Exit(offset: CGSize(width: out.width * 110, height: out.height * 110 - 50), turn: .degrees(index % 2 == 0 ? 12 : -12), scale: 0.8)
    }

    // MARK: 一格占到的方框

    /// 离这一格的中心比离别的中心都近、又在隔膜那一圈里的地方。先拿一个大方块，按每一个别的中心切一刀，
    /// 剩下的凸多边形再和圆取交。着色器里隔膜扭过（`sway`，最多挪开 6 点多），四周多留一点。
    private static func box(_ index: Int, in points: [CGPoint]) -> CGRect {
        let mine = points[index]
        var shape = [CGPoint(x: -400, y: -400), CGPoint(x: 400, y: -400), CGPoint(x: 400, y: 400), CGPoint(x: -400, y: 400)]
        // 每一刀只留下 n·p ≤ c 的一边：离 mine 比离另一个中心近。
        var cuts: [(n: CGPoint, c: CGFloat)] = []
        for (other, point) in points.enumerated() where other != index {
            let n = CGPoint(x: point.x - mine.x, y: point.y - mine.y)
            let c = (point.x * point.x + point.y * point.y - mine.x * mine.x - mine.y * mine.y) / 2
            cuts.append((n, c))
            shape = clip(shape, n, c)
        }
        func ours(_ p: CGPoint) -> Bool { cuts.allSatisfy { $0.n.x * p.x + $0.n.y * p.y <= $0.c } }
        // 圆里的顶点；圆周上落在这一格里的点；边上落在圆里的点。后两样细细地取一遍，边和圆的交点就在里面了。
        var marks = shape.filter { hypot($0.x, $0.y) <= room }
        for step in 0..<360 {
            let angle = Double(step) / 360 * 2 * .pi, p = CGPoint(x: cos(angle) * room, y: sin(angle) * room)
            if ours(p) { marks.append(p) }
        }
        for (k, a) in shape.enumerated() {
            let b = shape[(k + 1) % shape.count]
            for step in 0...64 {
                let t = CGFloat(step) / 64, p = CGPoint(x: a.x + (b.x - a.x) * t, y: a.y + (b.y - a.y) * t)
                if hypot(p.x, p.y) <= room { marks.append(p) }
            }
        }
        let xs = marks.map(\.x), ys = marks.map(\.y), bend: CGFloat = 6.5
        return CGRect(x: xs.min()! - bend, y: ys.min()! - bend, width: xs.max()! - xs.min()! + bend * 2, height: ys.max()! - ys.min()! + bend * 2)
    }

    /// 凸多边形只留下 n·p ≤ c 的那一边。
    private static func clip(_ shape: [CGPoint], _ n: CGPoint, _ c: CGFloat) -> [CGPoint] {
        var kept: [CGPoint] = []
        for (k, a) in shape.enumerated() {
            let b = shape[(k + 1) % shape.count]
            let da = n.x * a.x + n.y * a.y - c, db = n.x * b.x + n.y * b.y - c
            if da <= 0 { kept.append(a) }
            if (da < 0 && db > 0) || (da > 0 && db < 0) {
                let t = da / (da - db)
                kept.append(CGPoint(x: a.x + (b.x - a.x) * t, y: a.y + (b.y - a.y) * t))
            }
        }
        return kept
    }
}
