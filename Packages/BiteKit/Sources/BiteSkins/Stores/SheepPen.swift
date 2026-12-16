import SwiftUI

/// 羊圈：数羊皮肤的存放处。后面一道栅栏，圈里是草地，存下的羊挤在里面。
public struct SheepPen: View {
    public static let size = CGSize(width: 280, height: 330)

    var skin: any Skin
    var portions: Int

    public init(skin: any Skin, portions: Int) {
        self.skin = skin
        self.portions = portions
    }

    public var body: some View {
        ZStack(alignment: .topLeading) {
            Soft(SheepSkin.fence(from: 22, to: 258, top: 24, height: 62), SheepSkin.wood, lift: 0.5)
            Soft(.rounded(6, 70, 268, 254, 44), SheepSkin.grass, lift: 1)
            // 羊是站着的，只轻轻歪一点。
            Heap(skin: skin, portions: portions, inner: CGRect(x: 24, y: 92, width: 232, height: 210), tumble: 6)
            Soft(.rounded(10, 300, 260, 11, 5), SheepSkin.wood, lift: 0.4)
        }
        .frame(width: Self.size.width, height: Self.size.height, alignment: .topLeading)
    }
}
