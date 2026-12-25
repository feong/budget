import SwiftUI

/// 能滚的一页，滚上去的东西到了标题底下慢慢淡掉，不是齐齐地切一刀（12-25）。没往上滚的时候什么都不遮。
struct SoftTop: ViewModifier {
    @State private var scrolled = false

    /// 淡掉的一段有多高。
    private static let height: CGFloat = 20

    func body(content: Content) -> some View {
        content
            .onScrollGeometryChange(for: Bool.self) { $0.contentOffset.y + $0.contentInsets.top > 1 } action: { _, now in scrolled = now }
            .mask {
                VStack(spacing: 0) {
                    LinearGradient(colors: [.black.opacity(scrolled ? 0 : 1), .black], startPoint: .top, endPoint: .bottom).frame(height: Self.height)
                    Color.black
                }
                // 滚动的东西一直画到屏幕最底下，遮罩也要盖到那里。
                .ignoresSafeArea(edges: .bottom)
                .animation(.easeOut(duration: 0.15), value: scrolled)
            }
    }
}
