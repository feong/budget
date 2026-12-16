import SwiftUI

/// 保险柜：钞票皮肤的存放处。存下的钞票一张张码在里面，隔着门上的栅栏也看得见。顶上是拨盘，今天的画面底下露出的就是这一截。
public struct Safe: View {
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

    private static let steel = Tone(0x9AA6B2, 0x6C7A89, 0x27313B)
    private static let brass = Tone(0xF2E2B8, 0xDDC07C, 0x7C6020)

    public var body: some View {
        let inside = Path.rounded(22, 88, 236, 214, 16)
        ZStack(alignment: .topLeading) {
            Soft(.rounded(30, 306, 36, 24, 8).union(.rounded(214, 306, 36, 24, 8)), Self.steel, lift: 0.4)
            Soft(.rounded(4, 22, 272, 294, 30), Self.steel, lift: 1.6)
            Soft(.circle(CGPoint(x: 140, y: 55), 19), Self.brass, lift: 0.5)
            // 关门时拨盘转一圈多。
            ZStack(alignment: .topLeading) {
                Path.circle(CGPoint(x: 140, y: 55), 5).fill(Self.brass.dark.opacity(0.7))
                Path.rounded(137.5, 36, 5, 10, 2.5).fill(Self.brass.dark.opacity(0.6))
            }
            .rotationEffect(.degrees(open ? 0 : 300), anchor: UnitPoint(x: 140 / 280, y: 55 / 330))
            inside.fill(Color(hex: scheme == .dark ? 0x1C232A : 0x2B343D)
                .shadow(.inner(color: .black.opacity(0.5), radius: 8, y: 4)))
            // 钞票码得整整齐齐，几乎不歪。
            Heap(skin: skin, portions: portions, inner: CGRect(x: 30, y: 96, width: 220, height: 198), tumble: 4)
            // 门从左边的合页转开。门是一圈框加两根栅栏，关着也看得见里面。
            ZStack(alignment: .topLeading) {
                Soft(Self.door, Self.steel, lift: 0.4)
                Soft(.rounded(228, 172, 14, 46, 7), Self.brass, lift: 0.3)
            }
            .scaleEffect(x: open ? 0.04 : 1, anchor: UnitPoint(x: 22 / 280, y: 0.5))
            .opacity(open ? 0 : 1)
        }
        .frame(width: Self.size.width, height: Self.size.height, alignment: .topLeading)
    }

    private static let door: Path = {
        let frame = Path.rounded(22, 88, 236, 214, 16).subtracting(.rounded(40, 106, 200, 178, 10))
        return frame.union(.rounded(103, 106, 8, 178, 4)).union(.rounded(169, 106, 8, 178, 4))
    }()
}
