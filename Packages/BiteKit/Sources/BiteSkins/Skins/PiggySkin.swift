import BiteCore
import SwiftUI

/// 一天一只猪脸瓷碟，一份是一枚金币，围着鼻子摆一圈，各躺在自己的浅窝里。花掉时翻着跟头往外飞走，窝底露出一个猪鼻子印。
/// 还没轮到的那天扣着一只瓷盖，盖上是睡着的猪脸。存下的投进一只玻璃小猪，看得见肚子里越堆越高。深色模式下换一只梅子色釉的。
///
/// 小猪、金币都是自己设计的，不照着任何卡通形象画；金币上压的也是这张猪脸，不写面额，不参照任何真币。
struct PiggySkin: Skin {
    let id = SkinID.piggy
    let store = StoreKind.pig
    /// 又圆又硬：一斜就滚，撞上了弹一下。
    let feel = Feel(bounce: 0.26, friction: 0.3, roll: 3)
    /// 金币薄，影子贴得近。
    let shade = Shade(offset: CGVector(dx: 0.03, dy: 0.058), blur: 6, strength: 0.34)
    let palette = Palette(backdrop: 0xFDF4F2, dark: 0x1E1518, accent: 0xE8808F)

    private let center = CGPoint(x: 170, y: 177)
    /// 碟子的半径。
    private let radius: CGFloat = 138
    /// 一枚金币原来多宽。
    private static let coin: CGFloat = 52

    /// 3 到 10 份：离鼻子正中多远，一枚画成原来的几倍，第一枚在哪（度，0 朝右，90 朝上）。鼻子的左右两边窄，份数少、金币大的时候让开那两处。
    private static let rings: [(radius: CGFloat, scale: CGFloat, start: Double)] = [
        (79, 1.60, 30), (80, 1.56, 45), (83, 1.44, 90), (86, 1.32, 90), (89, 1.21, 90), (91.5, 1.11, 67.5), (94, 1.02, 90), (96, 0.94, 90),
    ]
    /// 照片是按几倍拍的。
    private static let shot: CGFloat = 1.5

    func scale(count: Int) -> CGFloat { Self.rings[Board.row(count)].scale }

    /// 从 `start` 起顺时针数一圈。
    func spots(count: Int) -> [CGPoint] {
        let ring = Self.rings[Board.row(count)], around = max(count, Board.counts.lowerBound)
        return (0..<max(count, 0)).map { index in
            let angle = (ring.start - 360 / Double(around) * Double(index)) * .pi / 180
            return CGPoint(x: center.x + cos(angle) * ring.radius, y: center.y - sin(angle) * ring.radius)
        }
    }

    func reach(count: Int) -> CGFloat { Self.coin / 2 * scale(count: count) }
    /// 点在金币上、边上一点点都算；点鼻子、点碟子的空处不算。
    func slot(at point: CGPoint, count: Int, spent: Set<Int>) -> Int? { nearest(to: point, count: count, within: reach(count: count) * 1.25) }

    func piece(_ index: Int, of count: Int) -> Photo {
        Photo(Cell("piggy", index, of: 10), at: spots(count: count)[index], box: CGSize(width: Self.coin, height: Self.coin),
              margin: EdgeInsets(top: 8, leading: 8, bottom: 15, trailing: 15), scale: scale(count: count), shot: Self.shot)
    }

    /// 碟子连两只耳朵。底下比上面高出来的一截是耳朵。
    func back(count: Int, scheme: ColorScheme) -> Photo? {
        Photo(Cell("piggy-dish-\(count)" + (scheme == .dark ? "-dark" : "")),
              of: CGRect(x: center.x - radius, y: center.y - radius - 14, width: radius * 2, height: radius * 2 + 14), left: 17, top: 13, right: 47, bottom: 62)
    }

    /// 还没轮到的那天扣着的盖：睡着的猪脸，耳朵是碟子的，露在外面。轮到时盖子被拿起来移走。几枚都是同一只。
    func cover(count: Int, scheme: ColorScheme) -> Cover? {
        Cover(Photo(Cell("piggy-lid" + (scheme == .dark ? "-dark" : "")), of: CGRect(around: center, width: radius * 2 + 6, height: radius * 2 + 6),
                    left: 18, top: 18, right: 75, bottom: 100),
              opening: .lift(Exit(offset: CGSize(width: 170, height: -250), turn: .degrees(12), scale: 1.1)))
    }

    /// 往外弹起来，翻一个半跟头。
    func exit(_ index: Int, of count: Int) -> Exit {
        let spot = spots(count: count)[index], dx = (spot.x - center.x) / Self.rings[Board.row(count)].radius, dy = (spot.y - center.y) / Self.rings[Board.row(count)].radius
        return Exit(offset: CGSize(width: dx * 120, height: dy * 70 - 90), turn: .degrees(dx < 0 ? -24 : 24), scale: 0.86, flips: 1.5)
    }
}
