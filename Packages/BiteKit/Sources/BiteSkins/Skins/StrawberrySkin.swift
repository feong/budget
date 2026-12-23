import BiteCore
import SwiftUI

/// 一天一块小木板上的草莓，一份是一颗，两三排，每排居中。板上按每一颗的样子挖了浅槽，像小孩的木头拼图，
/// 拿走一颗就露出来。深色模式下换成胡桃木。
struct StrawberrySkin: Skin {
    let id = SkinID.strawberry
    let store = StoreKind.jar
    /// 不太圆，表面有籽，滚得不如蓝莓顺。
    let feel = Feel(bounce: 0.18, friction: 0.45, roll: 9)
    let shade = Shade(offset: CGVector(dx: 0.065, dy: 0.114), blur: 10, strength: 0.37)
    let palette = Palette(backdrop: 0xFCF6F4, dark: 0x1C1415, accent: 0xE8434F)

    /// 木板，不算顶上的把手。
    private static let plank = CGRect(x: 22, y: 58, width: 296, height: 270)
    private let rows = Rows(settings: [
        .init(rows: [2, 1], scale: 1.95, across: 112, down: 104),
        .init(rows: [2, 2], scale: 1.85, across: 116, down: 120),
        .init(rows: [3, 2], scale: 1.62, across: 90, down: 106),
        .init(rows: [3, 3], scale: 1.62, across: 90, down: 116),
        .init(rows: [2, 3, 2], scale: 1.42, across: 84, down: 78),
        .init(rows: [3, 2, 3], scale: 1.42, across: 84, down: 78),
        .init(rows: [3, 3, 3], scale: 1.28, across: 88, down: 83),
        .init(rows: [3, 4, 3], scale: 1.24, across: 68, down: 79),
    ], center: CGPoint(x: plank.midX, y: plank.midY + 1))
    /// 照片是按几倍拍的。
    private static let shot: CGFloat = 1.62

    func scale(count: Int) -> CGFloat { rows.scale(count: count) }
    func spots(count: Int) -> [CGPoint] { rows.spots(count: count) }
    func reach(count: Int) -> CGFloat { 26 * scale(count: count) }

    func piece(_ index: Int, of count: Int) -> Photo {
        Photo(Cell("strawberry", index, of: 10), at: spots(count: count)[index], box: CGSize(width: 50, height: 60),
              margin: EdgeInsets(top: 14, leading: 12, bottom: 30, trailing: 20), scale: scale(count: count), shot: Self.shot)
    }

    func back(count: Int, scheme: ColorScheme) -> Photo? {
        // 上面多留的是把手。
        Photo(Cell("strawberry-board-\(count)" + (scheme == .dark ? "-dark" : "")), of: Self.plank, left: 18, top: 64, right: 42, bottom: 50)
    }

    /// 还没轮到的那天，木板上盖着一块格子布，草莓在底下一颗颗鼓起来，把手露在外面。轮到时布被揭走。深色模式下布换成黑红格。
    func cover(count: Int, scheme: ColorScheme) -> Cover? {
        Cover(Photo(Cell("strawberry-cloth" + (scheme == .dark ? "-dark" : "")), of: Self.plank.insetBy(dx: -10, dy: -8), left: 14, top: 14, right: 60, bottom: 80),
              opening: .lift(Exit(offset: CGSize(width: 170, height: -250), turn: .degrees(14), scale: 1.1)))
    }

    /// 像被手指捏起来：往上抬、微微变大、淡出。
    func exit(_ index: Int, of count: Int) -> Exit {
        Exit(offset: CGSize(width: index % 2 == 0 ? 14 : -14, height: -150),
             turn: .degrees(index % 2 == 0 ? 10 : -10), scale: 1.12)
    }
}
