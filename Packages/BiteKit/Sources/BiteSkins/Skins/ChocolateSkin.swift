import BiteCore
import SwiftUI

/// 一天一板巧克力，摊在拆开的金箔上，一份是一块，每块都一样大。花掉就是掰一块，底下的金箔露出来，还印着它压过的格子。
/// 还没轮到的那天包着包装纸，轮到时撕开。
struct ChocolateSkin: Skin {
    let id = SkinID.chocolate
    let store = StoreKind.jar
    let snug: CGFloat = 0.52
    /// 方的，硬，不太弹；滑着走，斜得很了才翻过来。
    let feel = Feel(bounce: 0.14, friction: 0.42, roll: 22)
    let shade = Shade(offset: CGVector(dx: 0.055, dy: 0.1), blur: 8, strength: 0.36)
    let palette = Palette(backdrop: 0xFAF5EE, dark: 0x1B1512, accent: 0xC98B4B)

    /// 整板巧克力。
    private static let bar = CGRect(x: 50, y: 25, width: 240, height: 290)

    /// 3 到 10 份：从上到下每一排几块。一排里的块一样宽，排的高矮和块数成正比，所以每一块都一样大。
    private static let rows: [[Int]] = [[1, 1, 1], [2, 2], [2, 1, 2], [2, 2, 2], [2, 3, 2], [2, 2, 2, 2], [3, 3, 3], [2, 2, 2, 2, 2]]
    /// 每种份数里每一块占的地方，从左到右、从上到下。只算一次。
    private static let blocks: [[CGRect]] = rows.map { rows in
        let share = bar.height / CGFloat(rows.reduce(0, +))
        var y = bar.minY
        return rows.flatMap { across in
            let height = share * CGFloat(across), width = bar.width / CGFloat(across)
            defer { y += height }
            return (0..<across).map { CGRect(x: bar.minX + CGFloat($0) * width, y: y, width: width, height: height) }
        }
    }

    /// 第几块占的地方。`count` 不到 3 时借 3 份的前几块。
    private func block(_ index: Int, of count: Int) -> CGRect { Self.blocks[Board.row(count)][index] }

    func spots(count: Int) -> [CGPoint] { (0..<max(count, 0)).map { CGPoint(x: block($0, of: count).midX, y: block($0, of: count).midY) } }

    /// 手指滑过时，离一块的中心多近算经过了它：短边的一半多一点。
    func reach(count: Int) -> CGFloat { Self.blocks[Board.row(count)].map { min($0.width, $0.height) }.min()! * 0.56 }
    /// 点在哪一块上就是哪一块。巧克力外面的金箔不算。
    func slot(at point: CGPoint, count: Int, spent: Set<Int>) -> Int? { (0..<max(count, 0)).first { block($0, of: count).contains(point) } }

    /// 每种份数的块大小、形状都不一样，各拍各的。
    func piece(_ index: Int, of count: Int) -> Photo {
        let mine = block(index, of: count), all = Self.blocks[Board.row(count)]
        // 同一个文件里每格要一样大，按最宽、最高的来。凑到 5 的倍数，和金箔那张的像素对得齐，拍的时候才能拿空金箔当底来比。
        func up(_ x: CGFloat) -> CGFloat { (x / 5).rounded(.up) * 5 }
        func down(_ x: CGFloat) -> CGFloat { (x / 5).rounded(.down) * 5 }
        let width = up(all.map(\.width).max()! + 26), height = up(all.map(\.height).max()! + 30)
        let frame = CGRect(x: down(mine.midX - (width - 16) / 2), y: down(mine.midY - (height - 20) / 2), width: width + 5, height: height + 5)
        return Photo(Cell("chocolate-\(count)", index, of: Self.rows[Board.row(count)].reduce(0, +)), of: mine, frame: frame)
    }

    /// 拆开摊平的金箔，比巧克力大一圈，上面压着每一块的印子。
    func back(count: Int, scheme: ColorScheme) -> Photo? {
        Photo(Cell("chocolate-foil-\(count)"), of: Self.bar.insetBy(dx: -20, dy: -20), left: 15, top: 15, right: 25, bottom: 25)
    }

    /// 还没轮到的那天，整板包在包装纸里，两头露着折好的金箔，正中烫着橘子印。轮到时从上往下撕开。几块都是同一张。
    func cover(count: Int, scheme: ColorScheme) -> Cover? {
        Cover(Photo(Cell("chocolate-wrapper"), of: Self.bar.insetBy(dx: -20, dy: -20), left: 15, top: 15, right: 45, bottom: 60), opening: .tear)
    }

    func lift(_ index: Int, of count: Int) -> CGSize { CGSize(width: 0, height: -8) }

    /// 掰下来，朝它那一边斜着拿走。
    func exit(_ index: Int, of count: Int) -> Exit {
        let mine = block(index, of: count), aside = (mine.midX - Self.bar.midX) / Self.bar.width
        return Exit(offset: CGSize(width: aside * 120 + (index % 2 == 0 ? -10 : 10), height: -120 + (mine.midY - Self.bar.midY) * 0.2),
                    turn: .degrees(aside < -0.1 || (abs(aside) <= 0.1 && index % 2 == 0) ? -16 : 16), scale: 1.08)
    }
}
