import BiteCore
import SwiftUI

/// 一天半个剥开的石榴，一份是一粒，各嵌在自己的小窝里。五粒一组，摆成骰子上"五"的样子，一眼就能数。花掉时蹦出来。
struct PomegranateSkin: Skin {
    let id = SkinID.pomegranate
    let store = StoreKind.jar
    let palette = Palette(backdrop: 0xFCF5F3, dark: 0x1C1314, accent: 0xE0334F)

    private let center = CGPoint(x: 170, y: 180)
    private let radius: CGFloat = 146

    /// 五粒以内只有一组，籽大一点；多了分左右两组。
    private func small(_ count: Int) -> Bool { count > Rows.perRow }
    /// 一粒籽有多大（半径）。
    private func seed(_ count: Int) -> CGFloat { small(count) ? 23.5 : 33 }

    /// 第几组的中心。一组居中，两组左右各一。
    private func group(_ index: Int, of count: Int) -> CGPoint {
        guard small(count) else { return center }
        return CGPoint(x: center.x + (index / Rows.perRow == 0 ? -66 : 66), y: center.y)
    }

    /// 骰子上 1 到 5 的摆法，按先后顺序。
    private static let dice: [[CGPoint]] = [
        [CGPoint(x: 0, y: 0)],
        [CGPoint(x: -1, y: -1), CGPoint(x: 1, y: 1)],
        [CGPoint(x: -1, y: -1), CGPoint(x: 0, y: 0), CGPoint(x: 1, y: 1)],
        [CGPoint(x: -1, y: -1), CGPoint(x: 1, y: -1), CGPoint(x: -1, y: 1), CGPoint(x: 1, y: 1)],
        [CGPoint(x: -1, y: -1), CGPoint(x: 1, y: -1), CGPoint(x: 0, y: 0), CGPoint(x: -1, y: 1), CGPoint(x: 1, y: 1)],
    ]

    func spots(count: Int) -> [CGPoint] {
        // 骰子点到组中心的横、纵距离。
        let corner: CGFloat = small(count) ? 34 : 50
        return (0..<count).map { index in
            let first = index / Rows.perRow * Rows.perRow
            let inGroup = min(Rows.perRow, count - first)
            let place = Self.dice[inGroup - 1][index - first]
            let middle = group(index, of: count)
            return CGPoint(x: middle.x + place.x * corner, y: middle.y + place.y * corner)
        }
    }

    func reach(count: Int) -> CGFloat { seed(count) }
    /// 整个石榴都算，取最近的一粒或一个空窝；皮外面不算。
    func slot(at point: CGPoint, count: Int, spent: Set<Int>) -> Int? {
        hypot(point.x - center.x, point.y - center.y) <= radius ? nearest(to: point, count: count, within: .infinity) : nil
    }

    func piece(_ index: Int, of count: Int) -> Photo {
        Photo(small(count) ? Cell("pomegranate-small", index, of: 10) : Cell("pomegranate-big", index, of: 5),
              of: CGRect(around: spots(count: count)[index], width: seed(count) * 2, height: seed(count) * 2), left: 8, top: 8, right: 18, bottom: 24)
    }

    func back(count: Int, scheme: ColorScheme) -> Photo {
        // 上面多留的是小冠。
        Photo(Cell("pomegranate-husk-\(count)"), of: CGRect(around: center, width: radius * 2, height: radius * 2), left: 24, top: 40, right: 44, bottom: 54)
    }

    /// 还没轮到的那天是一整个没剖开的石榴。轮到时，剖下来的上半个被拿起来移走。小冠长在下半个上，一直在。几粒都是同一张。
    func cover(count: Int, scheme: ColorScheme) -> Cover? {
        Cover(Photo(Cell("pomegranate-whole"), of: CGRect(around: center, width: radius * 2, height: radius * 2), left: 22, top: 22, right: 64, bottom: 90),
              opening: .lift(Exit(offset: CGSize(width: 170, height: -250), turn: .degrees(16), scale: 1.1)))
    }

    /// 从组中心往外、往上蹦出去。
    func exit(_ index: Int, of count: Int) -> Exit {
        let spot = spots(count: count)[index], middle = group(index, of: count)
        let dx = spot.x - middle.x, dy = spot.y - middle.y
        let length = max(hypot(dx, dy), 1)
        let out = length > 1 ? CGSize(width: dx / length, height: dy / length) : .zero
        return Exit(offset: CGSize(width: out.width * 46, height: out.height * 30 - 110),
                    turn: .degrees(index % 2 == 0 ? 40 : -40), scale: 0.7)
    }
}
