import BiteCore
import SwiftUI

/// 一天一个横切开的橘子，一份是一瓣。花掉时顺着它朝外的方向飞出去，皮里留下一个空窝。
struct OrangeSkin: Skin {
    let id = SkinID.orange
    let store = StoreKind.jar
    let snug: CGFloat = 0.47
    /// 一瓣是扁的，软，不怎么弹，湿湿的挺滑：多半是滑着走，斜得很了才翻过来。
    let feel = Feel(bounce: 0.08, friction: 0.4, roll: 20)
    let shade = Shade(offset: CGVector(dx: 0.065, dy: 0.114), blur: 9, strength: 0.32)
    let palette = Palette(backdrop: 0xFDF8F0, dark: 0x1D1813, accent: 0xFF9A2E)

    private let center = CGPoint(x: 170, y: 170)
    private let radius: CGFloat = 148

    /// 从正上方开始顺时针数。
    private func middle(_ index: Int, _ count: Int) -> Double {
        -Double.pi / 2 + (Double(index) + 0.5) * 2 * .pi / Double(count)
    }

    private func point(_ angle: Double, _ distance: CGFloat) -> CGPoint {
        CGPoint(x: center.x + cos(angle) * distance, y: center.y + sin(angle) * distance)
    }

    func spots(count: Int) -> [CGPoint] {
        (0..<count).map { point(middle($0, count), radius * 0.58) }
    }

    func reach(count: Int) -> CGFloat { radius * 0.34 }
    /// 整个橘子都算，按方向看是哪一瓣；皮外面不算。
    func slot(at point: CGPoint, count: Int, spent: Set<Int>) -> Int? {
        let dx = point.x - center.x, dy = point.y - center.y
        guard count > 0, hypot(dx, dy) <= radius else { return nil }
        // 从正上方顺时针转了几成。
        let turn = (atan2(dy, dx) + .pi / 2) / (2 * .pi)
        return min(Int((turn < 0 ? turn + 1 : turn) * Double(count)), count - 1)
    }
    var hub: Hub? { Hub(center: center, radius: radius * 0.22) }

    /// 这一瓣从中心到外沿占到的方框。
    private func box(_ index: Int, _ count: Int) -> CGRect {
        let mid = middle(index, count), half = .pi / Double(count)
        // 两条边，加上中间经过的正上、正右、正下、正左。
        let angles = [mid - half, mid + half] + (-2...4).map { Double($0) * .pi / 2 }.filter { abs($0 - mid) < half }
        let corners = [center] + angles.map { point($0, radius * 0.91) }
        let xs = corners.map(\.x), ys = corners.map(\.y)
        return CGRect(x: xs.min()!, y: ys.min()!, width: xs.max()! - xs.min()!, height: ys.max()! - ys.min()!)
    }

    /// 每一瓣受光的角度都不一样，所以每种份数、每一瓣各有一张。
    func piece(_ index: Int, of count: Int) -> Photo {
        let boxes = (0..<count).map { box($0, count) }, mine = boxes[index]
        // 同一个文件里每格要一样大，按最大的一瓣来，四周再留一点。
        // 凑到 5 的倍数，和橘子皮那张的像素对得齐，拍的时候才能拿空橘子当底来比。
        func whole(_ x: CGFloat) -> CGFloat { (x / 5).rounded(.up) * 5 }
        let width = whole(boxes.map(\.width).max()! + 8) + 5, height = whole(boxes.map(\.height).max()! + 8) + 5
        let frame = CGRect(x: whole(mine.midX - width / 2) - 5, y: whole(mine.midY - height / 2) - 5, width: width, height: height)
        return Photo(Cell("orange-\(count)", index, of: count), of: mine, frame: frame)
    }

    func back(count: Int, scheme: ColorScheme) -> Photo? {
        Photo(Cell("orange-peel-\(count)"), of: CGRect(around: center, width: radius * 2, height: radius * 2), left: 22, top: 22, right: 42, bottom: 57)
    }

    /// 还没轮到的那天是一整个没切开的橘子。轮到时，切下来的上半个被拿起来移走，露出切面。几瓣都是同一张。
    /// 照片里是上半个，加上它比半个橘子多投下的那一圈影子；它更高，影子落得更远。
    func cover(count: Int, scheme: ColorScheme) -> Cover? {
        Cover(Photo(Cell("orange-whole"), of: CGRect(around: center, width: radius * 2, height: radius * 2), left: 22, top: 22, right: 64, bottom: 90),
              opening: .lift(Exit(offset: CGSize(width: 170, height: -250), turn: .degrees(16), scale: 1.1)))
    }

    func turn(_ index: Int, of count: Int) -> Angle? { .radians(middle(index, count)) }

    func lift(_ index: Int, of count: Int) -> CGSize {
        let angle = middle(index, count)
        return CGSize(width: cos(angle) * 11, height: sin(angle) * 11)
    }

    func exit(_ index: Int, of count: Int) -> Exit {
        let angle = middle(index, count)
        return Exit(offset: CGSize(width: cos(angle) * 120, height: sin(angle) * 120),
                    turn: .degrees(index % 2 == 0 ? 16 : -16), scale: 0.72)
    }
}
