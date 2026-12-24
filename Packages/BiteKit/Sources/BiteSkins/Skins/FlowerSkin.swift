import BiteCore
import SwiftUI

/// 一天一朵摊开的波斯菊，一份是一片花瓣：花掉就是摘一瓣，飘走，露出它底下垫着的那片绿萼。
/// 还没轮到的那天是一个花苞，轮到时开花。
struct FlowerSkin: Skin {
    let id = SkinID.flower
    let store = StoreKind.jar
    let snug: CGFloat = 0.5
    /// 薄薄一片，软，不弹；贴着别的滑，斜得很了才翻过来。
    let feel = Feel(bounce: 0.05, friction: 0.5, roll: 24)
    let shade = Shade(offset: CGVector(dx: 0.05, dy: 0.09), blur: 8, strength: 0.26)
    let palette = Palette(backdrop: 0xFAF5F9, dark: 0x1A1419, accent: 0xE873AC)

    private let center = CGPoint(x: 170, y: 170)
    /// 花心到瓣尖。
    private let radius: CGFloat = 150
    /// 一片花瓣最宽的地方一半有多宽，3 到 10 份。份数少的宽，但不会宽到连成一圈。和 `flower.msl` 的 `WIDE` 一样。
    private static let wide: [CGFloat] = [78, 76, 69, 61, 54, 48.5, 43.5, 39.5]

    /// 第一片朝正上方，顺时针数。
    private func middle(_ index: Int, _ count: Int) -> Double { -Double.pi / 2 + Double(index) * 2 * .pi / Double(count) }

    private func point(_ angle: Double, _ distance: CGFloat) -> CGPoint {
        CGPoint(x: center.x + cos(angle) * distance, y: center.y + sin(angle) * distance)
    }

    func spots(count: Int) -> [CGPoint] { (0..<count).map { point(middle($0, count), radius * 0.62) } }

    func reach(count: Int) -> CGFloat { radius * 0.34 }
    /// 按方向看是哪一片，花瓣和花瓣中间的空当算离得近的那片；花心和花外面不算。
    func slot(at point: CGPoint, count: Int, spent: Set<Int>) -> Int? {
        let dx = point.x - center.x, dy = point.y - center.y, far = hypot(dx, dy)
        guard count > 0, far <= radius, far >= 22 else { return nil }
        // 从正上方顺时针转了几片。
        let turn = (atan2(dy, dx) + .pi / 2) / (2 * .pi) * Double(count)
        return (Int(turn.rounded()) + count) % count
    }
    var hub: Hub? { Hub(center: center, radius: radius * 0.22) }

    /// 一片花瓣占到的方框。轮廓照着色器里的来（少了每片各自的那点歪扭），四周多留一点。
    private func box(_ index: Int, _ count: Int) -> CGRect {
        let mid = middle(index, count), wide = Self.wide[Board.row(count)]
        var xs: [CGFloat] = [], ys: [CGFloat] = []
        for step in 0...24 {
            let t = Double(step) / 24, along = 12 + (Double(radius) - 12) * t
            let half = Double(wide) * (0.22 + 0.78 * sin(.pi / 2 * min(t / 0.62, 1)))
            for side in [-half, half] {
                // 瓣尖两边是圆的。
                let reach = min(along, Double(radius) - Double(wide) * 0.36 * pow(abs(side) / Double(wide), 2.3))
                xs.append(center.x + cos(mid) * reach - sin(mid) * side)
                ys.append(center.y + sin(mid) * reach + cos(mid) * side)
            }
        }
        xs.append(point(mid, radius).x)
        ys.append(point(mid, radius).y)
        return CGRect(x: xs.min()!, y: ys.min()!, width: xs.max()! - xs.min()!, height: ys.max()! - ys.min()!).insetBy(dx: -3, dy: -3)
    }

    /// 每一片受光的方向都不一样，所以每种份数、每一片各有一张。
    func piece(_ index: Int, of count: Int) -> Photo {
        let boxes = (0..<count).map { box($0, count) }, mine = boxes[index]
        // 同一个文件里每格要一样大，按最大的一片来，右边、下面多留给影子。
        // 凑到 5 的倍数：1 点拍 3.2 像素，5 点正好 16 像素，拍的时候才能拿空花萼当底来比。
        func up(_ x: CGFloat) -> CGFloat { (x / 5).rounded(.up) * 5 }
        func down(_ x: CGFloat) -> CGFloat { (x / 5).rounded(.down) * 5 }
        let width = up(boxes.map(\.width).max()! + 26), height = up(boxes.map(\.height).max()! + 32)
        let frame = CGRect(x: down(mine.midX - (width - 26) / 2 - 2), y: down(mine.midY - (height - 32) / 2 - 2), width: width + 5, height: height + 5)
        return Photo(Cell("flower-\(count)", index, of: count), of: mine, frame: frame)
    }

    /// 花萼：每片花瓣底下一片。花瓣都摘光了，剩下的就是它和花心。
    func back(count: Int, scheme: ColorScheme) -> Photo? {
        Photo(Cell("flower-calyx-\(count)"), of: CGRect(around: center, width: 192, height: 192), left: 14, top: 14, right: 29, bottom: 34)
    }

    /// 花心压着花瓣的根，所以画在最前面。
    func front(count: Int) -> Photo? {
        Photo(Cell("flower-heart"), of: CGRect(around: center, width: 60, height: 60), left: 10, top: 10, right: 20, bottom: 25)
    }

    /// 还没轮到的那天是一个花苞，八片花瓣拧在一起，底下托着萼。轮到时绽开。几片都是同一张。
    func cover(count: Int, scheme: ColorScheme) -> Cover? {
        Cover(Photo(Cell("flower-bud"), of: CGRect(around: center, width: 284, height: 284), left: 18, top: 18, right: 48, bottom: 68),
              opening: .bloom(center: center, core: Photo(Cell("flower-core"), of: CGRect(around: center, width: 220, height: 220), left: 10, top: 10, right: 10, bottom: 10)))
    }

    func turn(_ index: Int, of count: Int) -> Angle? { .radians(middle(index, count)) }

    func lift(_ index: Int, of count: Int) -> CGSize {
        let angle = middle(index, count)
        return CGSize(width: cos(angle) * 10, height: sin(angle) * 10 - 3)
    }

    /// 摘下来往外飘，边飘边往下落、打一点转。
    func exit(_ index: Int, of count: Int) -> Exit {
        let angle = middle(index, count)
        return Exit(offset: CGSize(width: cos(angle) * 105, height: sin(angle) * 90 + 34), turn: .degrees(cos(angle) < -0.01 ? -38 : 38), scale: 0.82)
    }
}
