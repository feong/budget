import SwiftUI

/// 玻璃罐：水果类皮肤的存放处。罐里的每一份都真的画出来。
public struct GlassJar: View {
    public static let size = CGSize(width: 280, height: 330)

    var skin: any Skin
    var portions: Int
    var open: Bool

    @Environment(\.colorScheme) private var scheme

    /// `open` 时罐盖掀开、羊圈的门拉开、保险柜的门打开。零点结算时先开着，放进去再关上。
    public init(skin: any Skin, portions: Int, open: Bool = false) {
        self.skin = skin
        self.portions = portions
        self.open = open
    }

    private static let lid = Tone(0xF7E3C4, 0xE6C693, 0x9A7440)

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
            Heap(skin: skin, portions: portions, inner: CGRect(x: 24, y: 62, width: 232, height: 248))
            glass.stroke(.white.opacity(night ? 0.16 : 0.9), lineWidth: 2)
            Path.rounded(26, 72, 10, 120, 5).fill(.white.opacity(night ? 0.22 : 0.85))
            // 盖子从左边掀起。
            Soft(.rounded(36, 0, 208, 40, 12), Self.lid, lift: 0.6)
                .rotationEffect(.degrees(open ? -14 : 0), anchor: UnitPoint(x: 36 / 280, y: 40 / 330))
                .offset(y: open ? -26 : 0)
        }
        .frame(width: Self.size.width, height: Self.size.height, alignment: .topLeading)
    }
}
