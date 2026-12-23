import BiteCore
import SwiftUI

/// 数羊：一天一片草地，从斜上方看，一份是一只羊，三三两两地站着。
/// 花掉的羊跳过栅栏跑走，站过的地方草还是平的；存下的在零点结算时进羊圈。
struct SheepSkin: Skin {
    let id = SkinID.sheep
    let store = StoreKind.pen
    let palette = Palette(backdrop: 0xF4F8EE, dark: 0x0F151B, accent: 0x8DBF5E, night: 0x8FA8D8)

    private let rows = Rows(settings: [
        .init(rows: [1, 2], scale: 1.62, across: 122, down: 94),
        .init(rows: [2, 2], scale: 1.58, across: 122, down: 98),
        .init(rows: [2, 3], scale: 1.45, across: 97, down: 92),
        .init(rows: [3, 3], scale: 1.45, across: 95, down: 94),
        .init(rows: [2, 3, 2], scale: 1.32, across: 92, down: 70),
        .init(rows: [3, 2, 3], scale: 1.32, across: 92, down: 70),
        .init(rows: [3, 3, 3], scale: 1.28, across: 90, down: 70),
        .init(rows: [3, 4, 3], scale: 1.14, across: 77, down: 70),
    ], center: CGPoint(x: 168, y: 196))
    /// 照片是按几倍拍的。
    private static let shot: CGFloat = 1.45
    /// 每只往旁边、往前后挪开一点，不像列队。
    private static let strays: [CGSize] = [
        CGSize(width: -5, height: 3), CGSize(width: 2, height: -4), CGSize(width: 4, height: 5), CGSize(width: -4, height: -3),
        CGSize(width: -2, height: 4), CGSize(width: 5, height: 1), CGSize(width: -5, height: -2), CGSize(width: 0, height: 5),
        CGSize(width: 4, height: -4), CGSize(width: 3, height: 3),
    ]

    func scale(count: Int) -> CGFloat { rows.scale(count: count) }

    func spots(count: Int) -> [CGPoint] {
        zip(rows.spots(count: count), Self.strays).map { CGPoint(x: $0.x + $1.width, y: $0.y + $1.height) }
    }

    func reach(count: Int) -> CGFloat { 27 * scale(count: count) }

    func piece(_ index: Int, of count: Int) -> Photo {
        Photo(Cell("sheep", index, of: 10), at: spots(count: count)[index], box: CGSize(width: 56, height: 44),
              margin: EdgeInsets(top: 12, leading: 10, bottom: 20, trailing: 24), scale: scale(count: count), shot: Self.shot)
    }

    func back(count: Int, scheme: ColorScheme) -> Photo? {
        // 上面多留的是栅栏。
        Photo(Cell("sheep-meadow-\(count)"), of: CGRect(x: 14, y: 72, width: 312, height: 246), left: 22, top: 50, right: 36, bottom: 46)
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
