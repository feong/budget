import BiteCore
import SwiftUI

/// 一天一小碟蓝莓，一份是一颗，五颗一排。花掉时滚走。
struct BlueberrySkin: Skin {
    let id = SkinID.blueberry
    let store = StoreKind.jar
    let palette = Palette(backdrop: 0xF6F7FB, dark: 0x15161D, accent: berry)

    private static let berry = Tone(0x8E9DDA, 0x5161AC, 0x252E63)
    private static let plate = Tone(0xFFFFFF, 0xEDEFF6, 0x8D94AE)
    private let rows = Rows(pitch: CGSize(width: 62, height: 76))
    private let radius: CGFloat = 25

    func spots(count: Int) -> [CGPoint] { rows.spots(count: count) }
    func reach(count: Int) -> CGFloat { 27 }

    /// 顶上的萼片：五个小尖围成一圈，中间是个小坑。
    private func crown(_ center: CGPoint, _ size: CGFloat) -> Path {
        Path.star(center, size, points: 5, inner: 0.5).puffed(size * 0.12)
    }

    @ViewBuilder func piece(_ index: Int, of count: Int) -> some View {
        let c = spots(count: count)[index]
        ZStack {
            Soft(.circle(c, radius), Self.berry, lift: 0.5)
            // 果霜：左上一片浅浅的白。
            Path.circle(CGPoint(x: c.x - radius * 0.28, y: c.y - radius * 0.30), radius * 0.48).fill(.white.opacity(0.14))
            crown(CGPoint(x: c.x + radius * 0.08, y: c.y - radius * 0.06), radius * 0.30).fill(Self.berry.dark.opacity(0.7))
        }
    }

    func hole(_ index: Int, of count: Int, scheme: ColorScheme) -> some View {
        Hollow(.circle(spots(count: count)[index], radius), tint: Self.plate.dark)
    }

    @ViewBuilder func back(count: Int, scheme: ColorScheme) -> some View {
        let edge = rows.bounds(count: count, margin: CGSize(width: radius + 18, height: radius + 18))
        let rim = edge.insetBy(dx: 12, dy: 12)
        ZStack {
            Soft(.rounded(edge.minX, edge.minY, edge.width, edge.height, 40), Self.plate, lift: 1.2)
            Path.rounded(rim.minX, rim.minY, rim.width, rim.height, 30)
                .fill(Self.plate.dark.opacity(scheme == .dark ? 0.16 : 0.08))
        }
    }

    func token(size: CGFloat) -> some View {
        ZStack {
            Soft(.circle(CGPoint(x: size * 0.5, y: size * 0.56), size * 0.40), Self.berry, lift: 0.15)
            crown(CGPoint(x: size * 0.5, y: size * 0.22), size * 0.13).fill(Self.berry.dark)
        }
        .frame(width: size, height: size)
    }

    /// 往近的那一边滚出盘子，边滚边转。
    func exit(_ index: Int, of count: Int) -> Exit {
        let toLeft = index % Rows.perRow < 2
        return Exit(offset: CGSize(width: toLeft ? -150 : 150, height: 6),
                    turn: .degrees(toLeft ? -220 : 220), scale: 0.9)
    }
}
