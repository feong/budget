import SwiftUI

/// 垫在板子底下、铺满整块的背景：皮肤的底色；没有容器的皮肤是一片不动的水、草地、天、雪地、海。
/// 小组件、换样子的卡片用。App 里的那片是活的（`Habitat`），不用它。
public struct Backdrop: View {
    var skin: any Skin
    var detail: Double
    @Environment(\.colorScheme) private var scheme

    /// `detail`：照片读原样的几成。小组件能用的内存很少，画得小的读少一点。
    public init(skin: any Skin, detail: Double = 1) {
        self.skin = skin
        self.detail = detail
    }

    public var body: some View {
        skin.palette.backdrop(scheme).overlay {
            if let scene = skin.scene(scheme) {
                Shown(cell: scene.cell).aspectRatio(1, contentMode: .fill).environment(\.photoScale, detail)
            }
        }
        .clipped()
    }
}

/// 锦鲤的水面上漂着的几片小荷叶、一朵荷花：今天那一页的最底下露出一半，往上拖，跟着水一起往上走。照片正中放在屏幕的底边上。
public struct Lilies: View {
    /// 漂着的占多大，按屏幕上的点。
    public nonisolated static let size = CGSize(width: 230, height: 116)
    /// 照片，四周多留的是影子。
    package nonisolated static let photo = Photo(Cell("koi-lily"), of: CGRect(origin: .zero, size: size), left: 10, top: 10, right: 40, bottom: 54)

    var skin: any Skin
    @Environment(\.colorScheme) private var scheme

    public init(skin: any Skin) { self.skin = skin }

    public var body: some View {
        PhotoView(photo: Self.photo)
            .frame(width: Self.size.width, height: Self.size.height)
            .colorMultiply(skin.palette.light(scheme))
    }
}
