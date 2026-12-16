import SwiftUI

/// 存放处里的一堆：从底往上一层层码，每一份都真的画出来。装满了才开始缩小，始终装得下。
/// 玻璃罐、羊圈、保险柜共用。
struct Heap: View {
    var skin: any Skin
    var portions: Int
    /// 能码东西的范围，用存放处自己的坐标。
    var inner: CGRect
    /// 每一份最多转多少度。罐子里的水果随便滚，保险柜里的钞票码得整齐。
    var tumble: Double = 75

    static let mostDrawn = 160
    /// 上下两层的间距，按一份的大小算。小于 1，所以看起来是堆在一起的。
    static let rowPitch: CGFloat = 0.66

    var body: some View { pile(skin) }

    private func pile(_ skin: some Skin) -> AnyView {
        let drawn = min(portions, Self.mostDrawn)
        let piece = Self.pieceSize(for: drawn, in: inner)
        let columns = max(1, Int(inner.width / (piece * 0.88)))
        let pitch = inner.width / CGFloat(columns)
        return AnyView(
            ForEach(0..<drawn, id: \.self) { index in
                let row = index / columns, column = index % columns
                let wobble = Self.wobble(index)
                let x = inner.minX + (CGFloat(column) + 0.5 + (row % 2 == 0 ? 0 : 0.28) - 0.14 + wobble.x * 0.12) * pitch
                let y = inner.maxY - piece * 0.42 - CGFloat(row) * piece * Self.rowPitch + wobble.y * piece * 0.10
                skin.token(size: piece)
                    .rotationEffect(.degrees(wobble.x * tumble))
                    .position(x: min(max(x, inner.minX + piece * 0.4), inner.maxX - piece * 0.4), y: y)
            }
        )
    }

    static func pieceSize(for drawn: Int, in inner: CGRect) -> CGFloat {
        for size in stride(from: CGFloat(44), through: 20, by: -1) {
            let columns = max(1, Int(inner.width / (size * 0.88)))
            let rows = (drawn + columns - 1) / columns
            if CGFloat(rows) * size * rowPitch <= inner.height - 12 { return size }
        }
        return 20
    }

    /// 每一份固定的小偏移，-1…1。同一份每次画都一样，不会乱跳。
    static func wobble(_ index: Int) -> CGPoint {
        func noise(_ seed: Double) -> Double {
            let value = sin(seed) * 43_758.5453
            return (value - value.rounded(.down)) * 2 - 1
        }
        return CGPoint(x: noise(Double(index) * 12.9898 + 1), y: noise(Double(index) * 78.233 + 2))
    }
}

/// 按皮肤选存放处。三种存放处一样大（都是 280 × 330），所以今天的画面底下露出的那一截位置不用跟着变。
public struct StoreView: View {
    public static let size = CGSize(width: 280, height: 330)

    var skin: any Skin
    var portions: Int
    var open: Bool

    public init(skin: any Skin, portions: Int, open: Bool = false) {
        self.skin = skin
        self.portions = portions
        self.open = open
    }

    public var body: some View {
        switch skin.store {
        case .jar: GlassJar(skin: skin, portions: portions, open: open)
        case .pen: SheepPen(skin: skin, portions: portions, open: open)
        case .safe: Safe(skin: skin, portions: portions, open: open)
        }
    }
}
