import SwiftUI

/// 单独一份，画满边长 `size` 的方框。手里只有 `any Skin` 时（比如挑皮肤的按钮）用它。
public struct TokenView: View {
    var skin: any Skin
    var size: CGFloat

    public init(skin: any Skin, size: CGFloat) {
        self.skin = skin
        self.size = size
    }

    public var body: some View { render(skin) }

    private func render(_ skin: some Skin) -> AnyView {
        AnyView(skin.token(size: size))
    }
}
