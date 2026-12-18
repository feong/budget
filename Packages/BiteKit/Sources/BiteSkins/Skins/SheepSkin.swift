import BiteCore
import SwiftUI

/// 数羊：一天一片草地，从斜上方看，一份是一只羊，五只一排。
/// 花掉的羊跳过栅栏跑走，站过的地方草还是平的；存下的在零点结算时进羊圈。
struct SheepSkin: Skin {
    let id = SkinID.sheep
    let store = StoreKind.pen
    let palette = Palette(backdrop: 0xF4F8EE, dark: 0x0F151B, accent: 0x8DBF5E, night: 0x8FA8D8)

    private let rows = Rows(pitch: CGSize(width: 60, height: 80), center: CGPoint(x: 170, y: 190))

    func spots(count: Int) -> [CGPoint] {
        // 单数的羊站低一点，不像列队。
        rows.spots(count: count).enumerated().map { index, spot in
            CGPoint(x: spot.x, y: spot.y + (index % 2 == 0 ? 0 : 6))
        }
    }

    func reach(count: Int) -> CGFloat { 27 }

    func piece(_ index: Int, of count: Int) -> Photo {
        Photo(Cell("sheep", index, of: 10), of: CGRect(around: spots(count: count)[index], width: 56, height: 44), left: 10, top: 12, right: 24, bottom: 20)
    }

    func back(count: Int, scheme: ColorScheme) -> Photo {
        // 上面多留的是栅栏。
        Photo(Cell("sheep-meadow-\(count)"), of: rows.bounds(count: count, margin: CGSize(width: 37, height: 52)), left: 22, top: 36, right: 36, bottom: 46)
    }

    /// 羊没有盖子：还没轮到的那天是夜里，羊都在，只是暗，轮到时天亮。深色模式本来就是月光，夜里再暗一些。
    func cover(count: Int, scheme: ColorScheme) -> Cover? {
        Cover(nil, opening: .dawn(0x5B6A93, 0x3A4766))
    }

    /// 往右上方一跃，越过上沿的栅栏。
    func exit(_ index: Int, of count: Int) -> Exit {
        Exit(offset: CGSize(width: 64, height: -190), turn: .degrees(-14), scale: 0.8)
    }

    /// 平时抬着头的低下去吃草；每五只里的第四只平时就在吃草，抬起头来看着你（`SkinStudio` 的 sheep.msl 里，头的样子按这个轮）。
    /// 一只一个文件，八格。份数不同时第几只还是同一张照片（`piece`），所以也和份数无关。
    func head(_ index: Int, of count: Int) -> Head? {
        Head(frames: (0..<8).map { Cell("sheep-head-\(index)", $0, of: 8) }, low: index % 5 == 3)
    }
}
