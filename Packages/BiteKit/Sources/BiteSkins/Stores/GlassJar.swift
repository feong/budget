import SwiftUI

/// 玻璃罐：水果类皮肤的存放处。罐里的每一份都真的画出来。
public struct GlassJar: View {
    public static let size = CGSize(width: 280, height: 330)

    var skin: any Skin
    var portions: Int

    @Environment(\.colorScheme) private var scheme

    public init(skin: any Skin, portions: Int) {
        self.skin = skin
        self.portions = portions
    }

    private static let lid = Tone(0xF7E3C4, 0xE6C693, 0x9A7440)
    private static let mostDrawn = 160
    /// 上下两层的间距，按一份的大小算。小于 1，所以看起来是堆在一起的。
    private static let rowPitch: CGFloat = 0.66

    public var body: some View {
        let glass = Path.rounded(6, 34, 268, 290, 56)
        let night = scheme == .dark
        ZStack(alignment: .topLeading) {
            glass.fill(
                LinearGradient(colors: night ? [.white.opacity(0.13), .white.opacity(0.06)] : [.white.opacity(0.95), Color(hex: 0xEAF1F1).opacity(0.9)],
                               startPoint: .top, endPoint: .bottom)
                    .shadow(.inner(color: Color(hex: 0x7F9C9C).opacity(night ? 0.5 : 0.35), radius: 9, y: -4))
                    .shadow(.drop(color: Color(hex: 0x5A6E6E).opacity(night ? 0 : 0.20), radius: 9, y: 6))
            )
            contents(skin)
            glass.stroke(.white.opacity(night ? 0.16 : 0.9), lineWidth: 2)
            Path.rounded(26, 72, 10, 120, 5).fill(.white.opacity(night ? 0.22 : 0.85))
            Soft(.rounded(36, 0, 208, 40, 12), Self.lid, lift: 0.6)
        }
        .frame(width: Self.size.width, height: Self.size.height, alignment: .topLeading)
    }

    /// 从罐底往上一层层码。装满了才开始缩小，罐子始终装得下。
    private func contents(_ skin: some Skin) -> AnyView {
        let drawn = min(portions, Self.mostDrawn)
        let piece = Self.pieceSize(for: drawn)
        let inner = CGRect(x: 24, y: 62, width: 232, height: 248)
        let columns = max(1, Int(inner.width / (piece * 0.88)))
        return AnyView(
            ForEach(0..<drawn, id: \.self) { index in
                let row = index / columns, column = index % columns
                let wobble = Self.wobble(index)
                let pitch = inner.width / CGFloat(columns)
                let x = inner.minX + (CGFloat(column) + 0.5 + (row % 2 == 0 ? 0 : 0.28) - 0.14 + wobble.x * 0.12) * pitch
                let y = inner.maxY - piece * 0.42 - CGFloat(row) * piece * Self.rowPitch + wobble.y * piece * 0.10
                skin.token(size: piece)
                    .rotationEffect(.degrees(wobble.x * 75))
                    .position(x: min(max(x, inner.minX + piece * 0.4), inner.maxX - piece * 0.4), y: y)
            }
        )
    }

    static func pieceSize(for drawn: Int) -> CGFloat {
        for size in stride(from: CGFloat(44), through: 20, by: -1) {
            let columns = max(1, Int(232 / (size * 0.88)))
            let rows = (drawn + columns - 1) / columns
            if CGFloat(rows) * size * rowPitch <= 236 { return size }
        }
        return 20
    }

    /// 每一份固定的小偏移，-1…1。同一份每次画都一样，不会乱跳。
    private static func wobble(_ index: Int) -> CGPoint {
        func noise(_ seed: Double) -> Double {
            let value = sin(seed) * 43_758.5453
            return (value - value.rounded(.down)) * 2 - 1
        }
        return CGPoint(x: noise(Double(index) * 12.9898 + 1), y: noise(Double(index) * 78.233 + 2))
    }
}
