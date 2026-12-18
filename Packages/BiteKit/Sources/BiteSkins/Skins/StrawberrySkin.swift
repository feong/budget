import BiteCore
import SwiftUI

/// 一天一块小木板上的草莓（木板带把手，所以整组往左挪一点），一份是一颗，五颗一排。
/// 板上按草莓的样子挖了浅槽，像小孩的木头拼图，拿走一颗就露出来。深色模式下换成胡桃木。
struct StrawberrySkin: Skin {
    let id = SkinID.strawberry
    let store = StoreKind.jar
    /// 不太圆，表面有籽，滚得不如蓝莓顺。
    let feel = Feel(bounce: 0.18, friction: 0.45, roll: 9)
    let shade = Shade(offset: CGVector(dx: 0.065, dy: 0.114), blur: 10, strength: 0.37)
    let palette = Palette(backdrop: 0xFCF6F4, dark: 0x1C1415, accent: 0xE8434F)

    private let rows = Rows(pitch: CGSize(width: 58, height: 78), center: CGPoint(x: 158, y: 176))

    func spots(count: Int) -> [CGPoint] { rows.spots(count: count) }
    func reach(count: Int) -> CGFloat { 27 }

    func piece(_ index: Int, of count: Int) -> Photo {
        Photo(Cell("strawberry", index, of: 10), of: CGRect(around: spots(count: count)[index], width: 50, height: 60), left: 12, top: 14, right: 20, bottom: 30)
    }

    func back(count: Int, scheme: ColorScheme) -> Photo {
        // 右边多留的还有把手。
        let board = rows.bounds(count: count, margin: CGSize(width: 33, height: 48))
        return Photo(Cell("strawberry-board-\(count)" + (scheme == .dark ? "-dark" : "")), of: board, left: 18, top: 18, right: 58, bottom: 46)
    }

    /// 还没轮到的那天，木板上罩着一只同样木头的盒盖，把手露在外面，盖上挖一道指槽。轮到时盒盖被拿起来移走。
    func cover(count: Int, scheme: ColorScheme) -> Cover? {
        let board = rows.bounds(count: count, margin: CGSize(width: 33, height: 48))
        return Cover(Photo(Cell("strawberry-lid-\(count)" + (scheme == .dark ? "-dark" : "")), of: board, left: 18, top: 18, right: 60, bottom: 84),
                     opening: .lift(Exit(offset: CGSize(width: 150, height: -230), turn: .degrees(10), scale: 1.08)))
    }

    /// 像被手指捏起来：往上抬、微微变大、淡出。
    func exit(_ index: Int, of count: Int) -> Exit {
        Exit(offset: CGSize(width: index % 2 == 0 ? 14 : -14, height: -150),
             turn: .degrees(index % 2 == 0 ? 10 : -10), scale: 1.12)
    }
}
