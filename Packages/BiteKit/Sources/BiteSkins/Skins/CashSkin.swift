import BiteCore
import SwiftUI

/// 一天一个摊开的皮夹，一份是一张钞票，错开叠放，每张露出上面一截。花掉时从皮夹里抽走，底下的绒里就露出来。
///
/// 钞票是自己设计的示意图案：扭索花纹、橘子徽记、金属条，不写面额，不参照任何国家的真钞。
struct CashSkin: Skin {
    let id = SkinID.cash
    let store = StoreKind.safe
    let palette = Palette(backdrop: 0xF4F7F2, dark: 0x131815, accent: 0x6FB58C)

    private let side: CGFloat = 340
    private let noteSize = CGSize(width: 236, height: 118)
    /// 最后一张露出口袋的高度。
    private let strip: CGFloat = 30
    private let pocketHeight: CGFloat = 112

    /// 相邻两张错开的高度：张数少时宽松，十张也能放下。
    private func step(_ count: Int) -> CGFloat {
        count > 1 ? min(40, (336 - strip - pocketHeight) / CGFloat(count - 1)) : 0
    }

    private func top(_ count: Int) -> CGFloat {
        (side - (CGFloat(count - 1) * step(count) + strip + pocketHeight)) / 2
    }

    /// 口袋那一块皮。
    private func pocket(_ count: Int) -> CGRect {
        CGRect(x: 36, y: top(count) + CGFloat(count - 1) * step(count) + strip, width: 268, height: pocketHeight)
    }

    /// 第几张的左上角。单双张左右错开一点。
    private func corner(_ index: Int, _ count: Int) -> CGPoint {
        CGPoint(x: (side - noteSize.width) / 2 + (index % 2 == 0 ? -5 : 5),
                y: top(count) + CGFloat(index) * step(count))
    }

    /// 这一张露在外面的高度：被下一张或口袋挡住之前的那一截。
    private func shown(_ index: Int, _ count: Int) -> CGFloat {
        index == count - 1 ? strip : step(count)
    }

    func spots(count: Int) -> [CGPoint] {
        (0..<count).map { index in
            let origin = corner(index, count)
            return CGPoint(x: origin.x + noteSize.width / 2, y: origin.y + shown(index, count) / 2)
        }
    }

    /// 一次只抽一张，不会滑过几张一起花，这个用不到。
    func reach(count: Int) -> CGFloat { 0 }
    let drawsUp = true

    /// 看见哪张就是哪张：最前面那张还在的、盖住这一点的钞票。前面的抽走以后，后面那张露出来的下半截也是它自己的。
    /// 空出来的绒里、皮夹的边和口袋都不算，所以点在这里只会花，要放回得用数字旁边的回退按钮。
    func slot(at point: CGPoint, count: Int, spent: Set<Int>) -> Int? {
        guard point.y <= pocket(count).minY else { return nil }
        return (0..<count).last { index in
            !spent.contains(index) && CGRect(origin: corner(index, count), size: noteSize).insetBy(dx: -5, dy: 0).contains(point)
        }
    }

    func piece(_ index: Int, of count: Int) -> Photo {
        Photo(Cell("cash-note"), of: CGRect(origin: corner(index, count), size: noteSize), left: 6, top: 8, right: 10, bottom: 10)
    }

    /// 摊开的皮夹，里面是绒面。比最上面一张再高出一点，底边和口袋齐。
    func back(count: Int, scheme: ColorScheme) -> Photo? {
        let pocket = pocket(count), top = top(count) - 10
        return Photo(Cell("cash-wallet-\(count)"), of: CGRect(x: pocket.minX, y: top, width: pocket.width, height: pocket.maxY - top),
                     left: 14, top: 12, right: 24, bottom: 30)
    }

    /// 口袋，挡住每张钞票的下半截。
    func front(count: Int) -> Photo? {
        Photo(Cell("cash-pocket"), of: pocket(count), left: 14, top: 14, right: 24, bottom: 30)
    }

    /// 还没轮到的那天，皮夹合着：一片和皮夹一样大的皮盖在上面，压着橘子印，下沿一颗按扣。轮到时绕着上沿翻开。
    /// 六张以上皮夹一样大，共用一张。
    func cover(count: Int, scheme: ColorScheme) -> Cover? {
        Cover(Photo(Cell("cash-flap-\(min(count, 6))"), of: back(count: count, scheme: scheme)!.subject, left: 14, top: 12, right: 26, bottom: 32),
              opening: .flip)
    }

    func lift(_ index: Int, of count: Int) -> CGSize { CGSize(width: 0, height: -10) }

    /// 往上抽出皮夹。
    func exit(_ index: Int, of count: Int) -> Exit {
        Exit(offset: CGSize(width: index % 2 == 0 ? -8 : 8, height: -(corner(index, count).y + 150)),
             turn: .degrees(index % 2 == 0 ? -4 : 4))
    }
}
