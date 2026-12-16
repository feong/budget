import SwiftUI

/// 羊圈：数羊皮肤的存放处。后面一道栅栏，圈里是草地，存下的羊挤在里面，前面一扇小门。
public struct SheepPen: View {
    public static let size = CGSize(width: 280, height: 330)

    var skin: any Skin
    var portions: Int
    var open: Bool

    /// `open` 时罐盖掀开、羊圈的门拉开、保险柜的门打开。零点结算时先开着，放进去再关上。
    public init(skin: any Skin, portions: Int, open: Bool = false) {
        self.skin = skin
        self.portions = portions
        self.open = open
    }

    public var body: some View {
        ZStack(alignment: .topLeading) {
            Soft(SheepSkin.fence(from: 22, to: 258, top: 24, height: 62), SheepSkin.wood, lift: 0.5)
            Soft(.rounded(6, 70, 268, 254, 44), SheepSkin.grass, lift: 1)
            // 羊是站着的，只轻轻歪一点。
            Heap(skin: skin, portions: portions, inner: CGRect(x: 24, y: 92, width: 232, height: 210), tumble: 6)
            Soft(.rounded(10, 300, 260, 11, 5), SheepSkin.wood, lift: 0.4)
            // 小门：开着时拉到右边去。
            Soft(Self.gate, SheepSkin.wood, lift: 0.5)
                .offset(x: open ? 150 : 0)
                .opacity(open ? 0 : 1)
        }
        .frame(width: Self.size.width, height: Self.size.height, alignment: .topLeading)
    }

    private static let gate: Path = {
        var path = Path.rounded(104, 236, 12, 76, 5).union(.rounded(168, 236, 12, 76, 5))
        path = path.union(.rounded(98, 252, 88, 9, 4)).union(.rounded(98, 284, 88, 9, 4))
        return path
    }()
}
