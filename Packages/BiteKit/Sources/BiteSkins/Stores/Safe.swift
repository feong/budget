import SwiftUI

/// 保险柜：钞票皮肤的存放处。门开着，存下的钞票一张张码在里面。顶上是拨盘，今天的画面底下露出的就是这一截。
public struct Safe: View {
    public static let size = CGSize(width: 280, height: 330)

    var skin: any Skin
    var portions: Int

    @Environment(\.colorScheme) private var scheme

    public init(skin: any Skin, portions: Int) {
        self.skin = skin
        self.portions = portions
    }

    private static let steel = Tone(0x9AA6B2, 0x6C7A89, 0x27313B)
    private static let brass = Tone(0xF2E2B8, 0xDDC07C, 0x7C6020)

    public var body: some View {
        let inside = Path.rounded(22, 88, 236, 214, 16)
        ZStack(alignment: .topLeading) {
            Soft(.rounded(30, 306, 36, 24, 8).union(.rounded(214, 306, 36, 24, 8)), Self.steel, lift: 0.4)
            Soft(.rounded(4, 22, 272, 294, 30), Self.steel, lift: 1.6)
            Soft(.circle(CGPoint(x: 140, y: 55), 19), Self.brass, lift: 0.5)
            Path.circle(CGPoint(x: 140, y: 55), 5).fill(Self.brass.dark.opacity(0.7))
            Path.rounded(137.5, 36, 5, 10, 2.5).fill(Self.brass.dark.opacity(0.6))
            inside.fill(Color(hex: scheme == .dark ? 0x1C232A : 0x2B343D)
                .shadow(.inner(color: .black.opacity(0.5), radius: 8, y: 4)))
            // 钞票码得整整齐齐，几乎不歪。
            Heap(skin: skin, portions: portions, inner: CGRect(x: 30, y: 96, width: 220, height: 198), tumble: 4)
        }
        .frame(width: Self.size.width, height: Self.size.height, alignment: .topLeading)
    }
}
