import BiteCore
import SwiftUI

/// 数羊：一天一片草地，一份是一只羊，五只一排。花掉的羊跳过栅栏跑走；存下的在零点结算时进羊圈。
struct SheepSkin: Skin {
    let id = SkinID.sheep
    let store = StoreKind.pen
    let palette = Palette(backdrop: 0xF4F8EE, dark: 0x131911, accent: grass)

    static let wool = Tone(0xFFFFFF, 0xF3EDE3, 0x9C8F7C)
    static let face = Tone(0x5A5560, 0x45414C, 0x1E1B24)
    static let grass = Tone(0xD5EBB8, 0xB6D991, 0x5B8A39)
    static let wood = Tone(0xE9C9A0, 0xD3A873, 0x84582A)
    private let rows = Rows(pitch: CGSize(width: 62, height: 80), center: CGPoint(x: 170, y: 190))
    private let size: CGFloat = 56

    func spots(count: Int) -> [CGPoint] {
        // 单数的羊站低一点，不像列队。
        rows.spots(count: count).enumerated().map { index, spot in
            CGPoint(x: spot.x, y: spot.y + (index % 2 == 0 ? 0 : 6))
        }
    }

    func reach(count: Int) -> CGFloat { 27 }

    @ViewBuilder func piece(_ index: Int, of count: Int) -> some View {
        let sheep = Sheep(at: spots(count: count)[index], size: size)
        ZStack {
            sheep.legs.fill(Self.face.base)
            Soft(sheep.wool, Self.wool, lift: 0.5)
            Soft(sheep.head, Self.face, lift: 0.2)
            sheep.ear.fill(Color(hex: 0x6B6572))
        }
    }

    func hole(_ index: Int, of count: Int, scheme: ColorScheme) -> some View {
        Hollow(Sheep(at: spots(count: count)[index], size: size).outline, tint: Self.grass.dark)
    }

    /// 一片圆角草地，上沿是栅栏。
    @ViewBuilder func back(count: Int, scheme: ColorScheme) -> some View {
        let edge = rows.bounds(count: count, margin: CGSize(width: 40, height: 52))
        ZStack {
            Soft(.rounded(edge.minX, edge.minY, edge.width, edge.height, 36), Self.grass, lift: 1)
            Soft(Self.fence(from: edge.minX + 8, to: edge.maxX - 8, top: edge.minY - 34, height: 46), Self.wood, lift: 0.5)
        }
    }

    /// 两根横杆加一排竖桩，合成一个形状，只画一次光影。
    static func fence(from left: CGFloat, to right: CGFloat, top: CGFloat, height: CGFloat) -> Path {
        var path = Path.rounded(left - 6, top + height * 0.26, right - left + 12, 9, 4)
            .union(.rounded(left - 6, top + height * 0.62, right - left + 12, 9, 4))
        let posts = max(2, Int(((right - left) / 44).rounded()) + 1)
        for k in 0..<posts {
            let x = left + (right - left) * CGFloat(k) / CGFloat(posts - 1)
            path = path.union(.rounded(x - 7, top, 14, height, 6))
        }
        return path
    }

    func token(size: CGFloat) -> some View {
        let sheep = Sheep(at: CGPoint(x: size * 0.5, y: size * 0.5), size: size * 0.95)
        return ZStack {
            sheep.legs.fill(Self.face.base)
            Soft(sheep.wool, Self.wool, lift: 0.15)
            Soft(sheep.head, Self.face, lift: 0)
        }
        .frame(width: size, height: size)
    }

    /// 往右上方一跃，越过上沿的栅栏。
    func exit(_ index: Int, of count: Int) -> Exit {
        Exit(offset: CGSize(width: 64, height: -190), turn: .degrees(-14), scale: 0.8)
    }
}

/// 一只羊的几个形状，朝右站。`center` 是身体中间，`size` 是宽度。
struct Sheep {
    var wool: Path
    var head: Path
    var ear: Path
    var legs: Path

    var outline: Path { legs.union(wool).union(head) }

    init(at center: CGPoint, size: CGFloat) {
        let origin = CGPoint(x: center.x - size * 0.5, y: center.y - size * 0.48)
        func p(_ x: CGFloat, _ y: CGFloat) -> CGPoint { CGPoint(x: origin.x + x * size, y: origin.y + y * size) }

        // 一圈小圆合成一朵云。
        let middle = p(0.46, 0.42)
        var wool = Path(ellipseIn: CGRect(x: middle.x - size * 0.33, y: middle.y - size * 0.23, width: size * 0.66, height: size * 0.46))
        for k in 0..<9 {
            let angle = Double(k) / 9 * 2 * .pi
            wool = wool.union(.circle(CGPoint(x: middle.x + cos(angle) * size * 0.30, y: middle.y + sin(angle) * size * 0.20), size * 0.135))
        }
        self.wool = wool

        let face = CGRect(origin: p(0.72, 0.24), size: CGSize(width: size * 0.25, height: size * 0.31))
        let tilt = CGAffineTransform(translationX: face.midX, y: face.midY)
            .rotated(by: -16 * .pi / 180)
            .translatedBy(x: -face.midX, y: -face.midY)
        head = Path(ellipseIn: face).applying(tilt)
        ear = Path(ellipseIn: CGRect(origin: p(0.665, 0.27), size: CGSize(width: size * 0.16, height: size * 0.085)))

        var legs = Path()
        for x in [0.27, 0.37, 0.56, 0.66] as [CGFloat] {
            legs.addPath(.rounded(origin.x + (x - 0.028) * size, origin.y + 0.60 * size, size * 0.056, size * 0.24, size * 0.028))
        }
        self.legs = legs
    }
}
