import SwiftUI

/// 单独一份，画满边长 `size` 的方框，影子往外多出来一点。存放处里的每一份、挑皮肤的按钮都用它。
public struct TokenView: View {
    /// 照片比东西本身宽多少，多出来的是影子。
    package nonisolated static let margin: CGFloat = 1.3

    var skin: any Skin
    var size: CGFloat
    var variant: Int
    var dim: Int
    @Environment(\.colorScheme) private var scheme

    /// `variant` 是第几个样子，随便给，轮着用。`dim` 是暗几档。
    public init(skin: any Skin, size: CGFloat, variant: Int = 0, dim: Int = 0) {
        self.skin = skin
        self.size = size
        self.variant = variant
        self.dim = dim
    }

    public var body: some View {
        Shown(cell: skin.token(variant, dim: dim).lit(skin, scheme))
            .frame(width: size * Self.margin, height: size * Self.margin)
            .frame(width: size, height: size)
    }
}
