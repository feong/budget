import BiteCore
import SwiftUI

/// 一天一碟蓝莓，一份是一颗，在圆碟里围成一圈，各坐在自己的小坑里。花掉时滚出碟子。深色模式下换一只黑釉的。
struct BlueberrySkin: Skin {
    let id = SkinID.blueberry
    let store = StoreKind.jar
    /// 圆的，有点弹，一斜就滚。
    let feel = Feel(bounce: 0.3, friction: 0.3, roll: 2)
    let shade = Shade(offset: CGVector(dx: 0.038, dy: 0.082), blur: 7, strength: 0.25)
    let palette = Palette(backdrop: 0xF6F7FB, dark: 0x15161D, accent: 0x5161AC)

    private let center = CGPoint(x: 170, y: 168)
    /// 碟子的半径。
    private let radius: CGFloat = 150

    /// 3 到 10 份：外面一圈几颗、离碟心多远，正中几颗，一颗画成原来的几倍（原来直径 49）。
    private static let rings: [(around: Int, radius: CGFloat, inside: Int, scale: CGFloat)] = [
        (3, 61, 0, 1.86), (4, 68, 0, 1.74), (5, 75, 0, 1.62), (5, 85, 1, 1.55),
        (6, 85, 1, 1.55), (7, 89, 1, 1.42), (8, 92, 1, 1.32), (8, 92, 2, 1.20),
    ]
    /// 照片是按几倍拍的。
    private static let shot: CGFloat = 1.62

    func scale(count: Int) -> CGFloat { Self.rings[Board.row(count)].scale }

    /// 一圈从正上方起顺时针数，正中的排在最后。
    func spots(count: Int) -> [CGPoint] {
        let ring = Self.rings[Board.row(count)]
        // 四颗摆成正的方块；正中有两颗时，那两颗对着外圈的空当。
        let start = -Double.pi / 2 + (ring.around == 4 || ring.inside == 2 ? .pi / Double(ring.around) : 0)
        let around = (0..<ring.around).map { index in
            let angle = start + Double(index) / Double(ring.around) * 2 * .pi
            return CGPoint(x: center.x + cos(angle) * ring.radius, y: center.y + sin(angle) * ring.radius)
        }
        let inside = (0..<ring.inside).map { index in
            CGPoint(x: center.x + (CGFloat(index) - CGFloat(ring.inside - 1) / 2) * 49 * ring.scale * 1.08, y: center.y)
        }
        return Array((around + inside).prefix(max(count, 0)))
    }

    func reach(count: Int) -> CGFloat { 27 * scale(count: count) }

    func piece(_ index: Int, of count: Int) -> Photo {
        Photo(Cell("blueberry", index, of: 10), at: spots(count: count)[index], box: CGSize(width: 50, height: 50),
              margin: EdgeInsets(top: 10, leading: 10, bottom: 28, trailing: 27), scale: scale(count: count), shot: Self.shot)
    }

    func back(count: Int, scheme: ColorScheme) -> Photo? {
        Photo(Cell("blueberry-dish-\(count)" + (scheme == .dark ? "-dark" : "")), of: CGRect(around: center, width: radius * 2, height: radius * 2),
              left: 18, top: 18, right: 47, bottom: 62)
    }

    /// 还没轮到的那天，碟子上扣着一只同样的瓷盖，盖钮是一颗瓷的蓝莓。轮到时盖子被拿起来移走。几颗都是同一只。
    func cover(count: Int, scheme: ColorScheme) -> Cover? {
        Cover(Photo(Cell("blueberry-lid" + (scheme == .dark ? "-dark" : "")), of: CGRect(around: center, width: radius * 2 + 6, height: radius * 2 + 6),
                    left: 18, top: 18, right: 72, bottom: 99),
              opening: .lift(Exit(offset: CGSize(width: 170, height: -250), turn: .degrees(12), scale: 1.1)))
    }

    /// 从碟心往这一颗去的方向。正中的那颗没有方向，往上。
    private func outward(_ index: Int, of count: Int) -> CGSize {
        let spot = spots(count: count)[index], dx = spot.x - center.x, dy = spot.y - center.y, far = hypot(dx, dy)
        return far > 1 ? CGSize(width: dx / far, height: dy / far) : CGSize(width: 0, height: -1)
    }

    /// 往近的那一边滚出碟子，边滚边转。只转一点：照片里拍下的影子也跟着转，转多了会跑到朝光的那一边去。
    func exit(_ index: Int, of count: Int) -> Exit {
        let out = outward(index, of: count)
        return Exit(offset: CGSize(width: out.width * 130, height: out.height * 130), turn: .degrees(out.width < 0 ? -60 : 60), scale: 0.9)
    }
}
