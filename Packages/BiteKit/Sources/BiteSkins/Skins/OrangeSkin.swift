import BiteCore
import SwiftUI

/// 一天一个橘子，一份是一瓣。
struct OrangeSkin: Skin {
    let id = SkinID.orange
    let store = StoreKind.jar
    let palette = Palette(backdrop: 0xFDF8F0, dark: 0x1D1813, accent: flesh)

    private static let peel = Tone(0xFFB65C, 0xF58A1F, 0xB4560A)
    private static let flesh = Tone(0xFFC169, 0xFF9A2E, 0xD96A0B)
    private let center = CGPoint(x: 170, y: 170)
    private let radius: CGFloat = 148

    /// 从正上方开始顺时针数。
    private func middle(_ index: Int, _ count: Int) -> Double {
        -Double.pi / 2 + (Double(index) + 0.5) * 2 * .pi / Double(count)
    }

    private func point(_ angle: Double, _ distance: CGFloat) -> CGPoint {
        CGPoint(x: center.x + cos(angle) * distance, y: center.y + sin(angle) * distance)
    }

    private func wedge(_ index: Int, _ count: Int) -> Path {
        let mid = middle(index, count), half = Double.pi / Double(count)
        let corner = radius * 0.085
        let inset = corner + radius * 0.022
        let outer = radius * 0.80
        let spread = half - asin(inset / outer)
        var path = Path()
        path.move(to: point(mid, min(inset / sin(half), outer * 0.6)))
        path.addArc(center: center, radius: outer, startAngle: .radians(mid - spread), endAngle: .radians(mid + spread), clockwise: false)
        path.closeSubpath()
        return path.puffed(corner)
    }

    private func pulp(_ index: Int, _ count: Int) -> Path {
        let mid = middle(index, count), step = 2 * Double.pi / Double(count)
        var path = Path()
        for (turn, from, to) in [(-0.24, 0.52, 0.72), (0.02, 0.42, 0.66), (0.26, 0.55, 0.70)] {
            path.move(to: point(mid + turn * step, radius * from))
            path.addLine(to: point(mid + turn * step, radius * to))
        }
        return path
    }

    func spots(count: Int) -> [CGPoint] {
        (0..<count).map { point(middle($0, count), radius * 0.58) }
    }

    func reach(count: Int) -> CGFloat { radius * 0.34 }
    /// 整个橘子都算，皮外面不算。
    func grabs(_ point: CGPoint, count: Int) -> Bool { hypot(point.x - center.x, point.y - center.y) <= radius }
    var hub: Hub? { Hub(center: center, radius: radius * 0.22) }

    func piece(_ index: Int, of count: Int) -> some View {
        ZStack {
            Soft(wedge(index, count), Self.flesh, lift: 0.35)
            pulp(index, count).stroke(.white.opacity(0.42), style: StrokeStyle(lineWidth: 3.2, lineCap: .round))
        }
    }

    func hole(_ index: Int, of count: Int, scheme: ColorScheme) -> some View {
        Hollow(wedge(index, count), tint: Self.peel.dark)
    }

    func back(count: Int, scheme: ColorScheme) -> some View {
        ZStack {
            Soft(.circle(center, radius), Self.peel, lift: 1.5)
            Path.circle(center, radius * 0.925).fill(Color(hex: scheme == .dark ? 0xF3E2C8 : 0xFFF1DC))
        }
    }

    func token(size: CGFloat) -> some View {
        // 从旁边看的一瓣：月牙形。
        var path = Path()
        path.move(to: CGPoint(x: size * 0.08, y: size * 0.30))
        path.addQuadCurve(to: CGPoint(x: size * 0.92, y: size * 0.30), control: CGPoint(x: size * 0.50, y: size * 0.38))
        path.addCurve(to: CGPoint(x: size * 0.08, y: size * 0.30),
                      control1: CGPoint(x: size * 0.88, y: size * 1.02), control2: CGPoint(x: size * 0.12, y: size * 1.02))
        path.closeSubpath()
        return Soft(path.puffed(size * 0.06), Self.flesh, lift: 0.15)
            .frame(width: size, height: size)
    }

    func lift(_ index: Int, of count: Int) -> CGSize {
        let angle = middle(index, count)
        return CGSize(width: cos(angle) * 11, height: sin(angle) * 11)
    }

    func exit(_ index: Int, of count: Int) -> Exit {
        let angle = middle(index, count)
        return Exit(offset: CGSize(width: cos(angle) * 120, height: sin(angle) * 120),
                    turn: .degrees(index % 2 == 0 ? 16 : -16), scale: 0.72)
    }
}
