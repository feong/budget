import BiteCore
import SwiftUI

/// 没有碟子，一份是一枚金币，直接摆在页面上，一排一排的。花掉时翻着跟头飞走，原地不填颜色，只留一点压过的痕迹。
/// 还没轮到的那天金币背面朝上：粉色的珐琅，画着小猪的背影，屁股上一条打着卷的金尾巴；轮到时一枚接一枚翻过来。
/// 存下的投进一只玻璃小猪，看得见肚子里越堆越高。
///
/// 小猪、金币都是自己设计的，不照着任何卡通形象画；金币上不写面额，不参照任何真币。
struct PiggySkin: Skin {
    let id = SkinID.piggy
    let store = StoreKind.pig
    /// 又圆又硬：一斜就滚，撞上了弹一下。
    let feel = Feel(bounce: 0.26, friction: 0.3, roll: 3)
    /// 金币薄，影子贴得近。
    let shade = Shade(offset: CGVector(dx: 0.03, dy: 0.058), blur: 6, strength: 0.34)
    let palette = Palette(backdrop: 0xFDF4F2, dark: 0x1E1518, accent: 0xE8808F)

    private let center = CGPoint(x: 170, y: 170)
    /// 一枚金币原来多宽。
    private static let coin: CGFloat = 52
    /// 照片是按几倍拍的。
    private static let shot: CGFloat = 1.7

    /// 3 到 10 份：从上到下每排几枚，一枚画成原来的几倍，左右、上下各隔多远。
    private static let layouts: [(rows: [Int], scale: CGFloat, across: CGFloat, down: CGFloat)] = [
        ([1, 2], 2.04, 120, 108), ([2, 2], 2.00, 118, 118), ([2, 3], 1.82, 108, 100), ([3, 3], 1.82, 108, 108),
        ([2, 3, 2], 1.73, 104, 92), ([3, 2, 3], 1.73, 104, 92), ([3, 3, 3], 1.65, 98, 98), ([3, 4, 3], 1.44, 84, 80),
    ]

    func scale(count: Int) -> CGFloat { Self.layouts[Board.row(count)].scale }

    /// 从左上角起，一排排往下数。
    func spots(count: Int) -> [CGPoint] {
        let (rows, _, across, down) = Self.layouts[Board.row(count)]
        // 一步一步算：写成一个式子，编译器推不出类型，编译不过。
        let all = rows.enumerated().flatMap { row, many -> [CGPoint] in
            let left = center.x - CGFloat(many - 1) / 2 * across
            let y = center.y + (CGFloat(row) - CGFloat(rows.count - 1) / 2) * down
            return (0..<many).map { CGPoint(x: left + CGFloat($0) * across, y: y) }
        }
        return Array(all.prefix(max(count, 0)))
    }

    func reach(count: Int) -> CGFloat { Self.coin / 2 * scale(count: count) }
    /// 点在金币上、边上一点点都算。
    func slot(at point: CGPoint, count: Int, spent: Set<Int>) -> Int? { nearest(to: point, count: count, within: reach(count: count) * 1.25) }

    func piece(_ index: Int, of count: Int) -> Photo { coin("piggy", index, of: count) }
    /// 背面朝上。
    func asleep(_ index: Int, of count: Int, scheme: ColorScheme) -> Photo? { coin("piggy-back" + (scheme == .dark ? "-dark" : ""), index, of: count) }

    private func coin(_ file: String, _ index: Int, of count: Int) -> Photo {
        Photo(Cell(file, index, of: 10), at: spots(count: count)[index], box: CGSize(width: Self.coin, height: Self.coin),
              margin: EdgeInsets(top: 10, leading: 10, bottom: 20, trailing: 20), scale: scale(count: count), shot: Self.shot)
    }

    let faint = true
    /// 花掉以后留下的痕迹：每枚底下浅浅一圈印子，只有一点深浅，没有底色，别处全透明。比金币小一点，金币还在时看不见。
    func back(count: Int, scheme: ColorScheme) -> Photo? {
        let coins = spots(count: max(count, Board.counts.lowerBound)).map { CGRect(around: $0, width: reach(count: count) * 2, height: reach(count: count) * 2) }
        return Photo(Cell("piggy-trace-\(count)" + (scheme == .dark ? "-dark" : "")), of: coins.reduce(.null) { $0.union($1) }, left: 4, top: 4, right: 4, bottom: 4)
    }

    /// 没有盖子：金币自己翻过来。
    func cover(count: Int, scheme: ColorScheme) -> Cover? { Cover(nil, opening: .turnover) }

    /// 往外弹起来，翻一个半跟头。
    func exit(_ index: Int, of count: Int) -> Exit {
        let spot = spots(count: count)[index], dx = (spot.x - center.x) / 130, dy = (spot.y - center.y) / 130
        return Exit(offset: CGSize(width: dx * 120, height: dy * 70 - 90), turn: .degrees(dx < 0 ? -24 : 24), scale: 0.86, flips: 1.5)
    }
}
