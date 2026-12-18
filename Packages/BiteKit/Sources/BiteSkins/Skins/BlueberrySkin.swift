import BiteCore
import SwiftUI

/// 一天一小碟蓝莓，一份是一颗，五颗一排，各坐在自己的小坑里。花掉时滚走。深色模式下换一只黑陶碟。
struct BlueberrySkin: Skin {
    let id = SkinID.blueberry
    let store = StoreKind.jar
    /// 圆的，有点弹，一斜就滚。
    let feel = Feel(bounce: 0.3, friction: 0.3, roll: 2)
    let shade = Shade(offset: CGVector(dx: 0.038, dy: 0.082), blur: 7, strength: 0.25)
    let palette = Palette(backdrop: 0xF6F7FB, dark: 0x15161D, accent: 0x5161AC)

    private let rows = Rows(pitch: CGSize(width: 58, height: 74))

    func spots(count: Int) -> [CGPoint] { rows.spots(count: count) }
    func reach(count: Int) -> CGFloat { 27 }

    func piece(_ index: Int, of count: Int) -> Photo {
        Photo(Cell("blueberry", index, of: 10), of: CGRect(around: spots(count: count)[index], width: 50, height: 50), left: 10, top: 10, right: 27, bottom: 28)
    }

    func back(count: Int, scheme: ColorScheme) -> Photo {
        let dish = rows.bounds(count: count, margin: CGSize(width: 40, height: 41))
        return Photo(Cell("blueberry-dish-\(count)" + (scheme == .dark ? "-dark" : "")), of: dish, left: 18, top: 18, right: 40, bottom: 52)
    }

    /// 还没轮到的那天，碟子上扣着一只同样的瓷盖，顶上一个小钮。轮到时盖子被拿起来移走。
    func cover(count: Int, scheme: ColorScheme) -> Cover? {
        let lid = rows.bounds(count: count, margin: CGSize(width: 42, height: 43))
        return Cover(Photo(Cell("blueberry-lid-\(count)" + (scheme == .dark ? "-dark" : "")), of: lid, left: 18, top: 18, right: 60, bottom: 84),
                     opening: .lift(Exit(offset: CGSize(width: 150, height: -230), turn: .degrees(10), scale: 1.08)))
    }

    /// 往近的那一边滚出碟子，边滚边转。
    func exit(_ index: Int, of count: Int) -> Exit {
        let toLeft = index % Rows.perRow < 2
        return Exit(offset: CGSize(width: toLeft ? -150 : 150, height: 6),
                    turn: .degrees(toLeft ? -220 : 220), scale: 0.9)
    }
}
