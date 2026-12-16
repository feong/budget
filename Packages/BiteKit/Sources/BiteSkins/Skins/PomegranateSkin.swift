import BiteCore
import SwiftUI

/// 一天半个剥开的石榴，一份是一粒。五粒一组，摆成骰子上"五"的样子，一眼就能数。花掉时蹦出来。
struct PomegranateSkin: Skin {
    let id = SkinID.pomegranate
    let store = StoreKind.jar
    let palette = Palette(backdrop: 0xFCF5F3, dark: 0x1C1314, accent: aril)

    private static let rind = Tone(0xF08A74, 0xD2483D, 0x7E1F1B)
    private static let aril = Tone(0xFF8DA0, 0xE0334F, 0x8A1230)
    private let center = CGPoint(x: 170, y: 180)
    private let radius: CGFloat = 140
    /// 骰子点到组中心的横、纵距离。
    private let corner: CGFloat = 27
    private let seed: CGFloat = 14

    /// 第几组的中心。一组居中，两组左右各一。
    private func group(_ index: Int, of count: Int) -> CGPoint {
        let groups = Rows.rows(count)
        guard groups > 1 else { return center }
        return CGPoint(x: center.x + (index / Rows.perRow == 0 ? -68 : 68), y: center.y)
    }

    /// 骰子上 1 到 5 的摆法，按先后顺序。
    private static let dice: [[CGPoint]] = [
        [CGPoint(x: 0, y: 0)],
        [CGPoint(x: -1, y: -1), CGPoint(x: 1, y: 1)],
        [CGPoint(x: -1, y: -1), CGPoint(x: 0, y: 0), CGPoint(x: 1, y: 1)],
        [CGPoint(x: -1, y: -1), CGPoint(x: 1, y: -1), CGPoint(x: -1, y: 1), CGPoint(x: 1, y: 1)],
        [CGPoint(x: -1, y: -1), CGPoint(x: 1, y: -1), CGPoint(x: 0, y: 0), CGPoint(x: -1, y: 1), CGPoint(x: 1, y: 1)],
    ]

    func spots(count: Int) -> [CGPoint] {
        (0..<count).map { index in
            let first = index / Rows.perRow * Rows.perRow
            let inGroup = min(Rows.perRow, count - first)
            let place = Self.dice[inGroup - 1][index - first]
            let middle = group(index, of: count)
            return CGPoint(x: middle.x + place.x * corner, y: middle.y + place.y * corner)
        }
    }

    func reach(count: Int) -> CGFloat { 17 }
    /// 整个石榴都算，皮外面不算。
    func grabs(_ point: CGPoint, count: Int) -> Bool { hypot(point.x - center.x, point.y - center.y) <= radius }

    /// 一粒：圆角的六边形，像挤在一起被压出棱角。每粒转一点角度，看起来不呆板。
    private func kernel(_ c: CGPoint, _ size: CGFloat, turn: Double) -> Path {
        var path = Path()
        for k in 0..<6 {
            let angle = turn + Double(k) * .pi / 3
            let point = CGPoint(x: c.x + cos(angle) * size * 0.80, y: c.y + sin(angle) * size * 0.92)
            if k == 0 { path.move(to: point) } else { path.addLine(to: point) }
        }
        path.closeSubpath()
        return path.puffed(size * 0.22)
    }

    private func kernel(_ index: Int, _ count: Int) -> Path {
        kernel(spots(count: count)[index], seed, turn: Double(index) * 0.7)
    }

    @ViewBuilder func piece(_ index: Int, of count: Int) -> some View {
        let c = spots(count: count)[index]
        ZStack {
            Soft(kernel(index, count), Self.aril, lift: 0.3)
            // 透出来的籽。
            Path(ellipseIn: CGRect(x: c.x - seed * 0.18, y: c.y - seed * 0.05, width: seed * 0.36, height: seed * 0.6))
                .fill(.white.opacity(0.5))
        }
    }

    func hole(_ index: Int, of count: Int, scheme: ColorScheme) -> some View {
        Hollow(kernel(index, count), tint: Self.rind.dark)
    }

    /// 顶上的小冠、红皮、里面一层浅色的隔膜；两组之间隔一道膜。
    @ViewBuilder func back(count: Int, scheme: ColorScheme) -> some View {
        let crown = Path.star(CGPoint(x: center.x, y: center.y - radius - 6), 22, points: 6, inner: 0.55)
            .union(.rounded(center.x - 15, center.y - radius - 4, 30, 24, 6))
            .puffed(2)
        let pith = Color(hex: scheme == .dark ? 0xEBCFC2 : 0xFCE6D8)
        ZStack {
            Soft(crown, Self.rind, lift: 0.6)
            Soft(.circle(center, radius), Self.rind, lift: 1.5)
            Path.circle(center, radius * 0.88).fill(pith)
            if Rows.rows(count) > 1 {
                Path.rounded(center.x - 3, center.y - radius * 0.72, 6, radius * 1.44, 3)
                    .fill(Self.rind.base.opacity(0.18))
            }
        }
    }

    func token(size: CGFloat) -> some View {
        Soft(kernel(CGPoint(x: size * 0.5, y: size * 0.5), size * 0.34, turn: 0.3), Self.aril, lift: 0.15)
            .frame(width: size, height: size)
    }

    /// 从组中心往外、往上蹦出去。
    func exit(_ index: Int, of count: Int) -> Exit {
        let spot = spots(count: count)[index], middle = group(index, of: count)
        let dx = spot.x - middle.x, dy = spot.y - middle.y
        let length = max(hypot(dx, dy), 1)
        let out = length > 1 ? CGSize(width: dx / length, height: dy / length) : .zero
        return Exit(offset: CGSize(width: out.width * 46, height: out.height * 30 - 110),
                    turn: .degrees(index % 2 == 0 ? 40 : -40), scale: 0.7)
    }
}
