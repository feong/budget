import BiteCore
import SwiftUI

/// 一天一块小木板上的草莓（木板带把手，所以整组往左挪一点），一份是一颗，五颗一排。花掉时被拿走。
struct StrawberrySkin: Skin {
    let id = SkinID.strawberry
    let store = StoreKind.jar
    let palette = Palette(backdrop: 0xFCF6F4, dark: 0x1C1415, accent: berry)

    private static let berry = Tone(0xFF8A8A, 0xE8434F, 0x9E1B2A)
    private static let leaf = Tone(0x9BD77F, 0x5DAF4A, 0x2E6B23)
    private static let wood = Tone(0xF6E2C4, 0xE9CBA0, 0x9C7444)
    private static let seed = Color(hex: 0xFFE9A8)
    private let rows = Rows(pitch: CGSize(width: 62, height: 80), center: CGPoint(x: 160, y: 176))
    private let size: CGFloat = 50

    func spots(count: Int) -> [CGPoint] { rows.spots(count: count) }
    func reach(count: Int) -> CGFloat { 27 }

    /// 圆圆的肩膀，往下收成一个钝尖。`c` 是果身中间，`s` 是宽度。
    private func fruit(_ c: CGPoint, _ s: CGFloat) -> Path {
        func p(_ x: CGFloat, _ y: CGFloat) -> CGPoint { CGPoint(x: c.x + x * s, y: c.y + y * s) }
        var path = Path()
        path.move(to: p(0, 0.55))
        path.addCurve(to: p(-0.5, -0.18), control1: p(-0.22, 0.45), control2: p(-0.52, 0.16))
        path.addCurve(to: p(0, -0.40), control1: p(-0.48, -0.42), control2: p(-0.20, -0.46))
        path.addCurve(to: p(0.5, -0.18), control1: p(0.20, -0.46), control2: p(0.48, -0.42))
        path.addCurve(to: p(0, 0.55), control1: p(0.52, 0.16), control2: p(0.22, 0.45))
        path.closeSubpath()
        return path.puffed(s * 0.04)
    }

    private func leaves(_ c: CGPoint, _ s: CGFloat) -> Path {
        Path.star(CGPoint(x: c.x, y: c.y - s * 0.40), s * 0.26, points: 5, inner: 0.42, turn: .pi / 5)
            .puffed(s * 0.04)
    }

    /// 几颗固定位置的籽，排得松松的，不求对称。
    private func seeds(_ c: CGPoint, _ s: CGFloat) -> Path {
        let dots: [(CGFloat, CGFloat)] = [(-0.24, -0.08), (0.02, -0.12), (0.26, -0.06), (-0.14, 0.12),
                                           (0.14, 0.12), (-0.02, 0.30), (0.20, 0.30), (-0.22, 0.28)]
        var path = Path()
        for (x, y) in dots {
            path.addEllipse(in: CGRect(x: c.x + x * s - s * 0.025, y: c.y + y * s - s * 0.04, width: s * 0.05, height: s * 0.08))
        }
        return path
    }

    @ViewBuilder func piece(_ index: Int, of count: Int) -> some View {
        let c = spots(count: count)[index]
        ZStack {
            Soft(fruit(c, size), Self.berry, lift: 0.5)
            seeds(c, size).fill(Self.seed.opacity(0.85))
            Soft(leaves(c, size), Self.leaf, lift: 0)
        }
    }

    func hole(_ index: Int, of count: Int, scheme: ColorScheme) -> some View {
        Hollow(fruit(spots(count: count)[index], size), tint: Self.wood.dark)
    }

    /// 一块圆角木板，右边伸出一个把手。
    @ViewBuilder func back(count: Int, scheme: ColorScheme) -> some View {
        let edge = rows.bounds(count: count, margin: CGSize(width: 34, height: 50))
        let handle = Path.rounded(edge.maxX - 20, edge.midY - 16, 38, 32, 16)
        let board = Path.rounded(edge.minX, edge.minY, edge.width, edge.height, 30).union(handle)
        ZStack {
            Soft(board, Self.wood, lift: 1.2)
            Path.circle(CGPoint(x: edge.maxX + 4, y: edge.midY), 6)
                .fill(Color(hex: scheme == .dark ? 0x1C1415 : 0xFCF6F4))
        }
    }

    func token(size: CGFloat) -> some View {
        let c = CGPoint(x: size * 0.5, y: size * 0.48)
        return ZStack {
            Soft(fruit(c, size * 0.78), Self.berry, lift: 0.15)
            Soft(leaves(c, size * 0.78), Self.leaf, lift: 0)
        }
        .frame(width: size, height: size)
    }

    /// 像被手指捏起来：往上抬、微微变大、淡出。
    func exit(_ index: Int, of count: Int) -> Exit {
        Exit(offset: CGSize(width: index % 2 == 0 ? 14 : -14, height: -150),
             turn: .degrees(index % 2 == 0 ? 10 : -10), scale: 1.12)
    }
}
