import BiteCore
import BiteSkins
import SwiftUI

/// 设置里点进来的图标一页：每种皮肤一款，全摆出来，点哪款主屏上就换成哪款。页面不关，可以接着换。
struct IconPicker: View {
    var skin: any Skin
    var close: () -> Void

    @Environment(\.colorScheme) private var scheme
    /// 刚才点的那款系统没换成。
    @State private var failed = false

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Button(action: close) {
                    Image(systemName: "chevron.left")
                        .font(.system(size: 18, weight: .semibold))
                        .frame(width: 48, height: 48)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.steady)
                .accessibilityLabel("setup.back")
                .accessibilityIdentifier("icon-close")
                Spacer()
            }
            .padding(.horizontal, 8)
            Text("settings.icon")
                .font(.title2.weight(.semibold))
                .accessibilityAddTraits(.isHeader)
                .padding(.bottom, 12)
            Shelves(ink: skin.palette.ink(scheme)) { id in
                Task { failed = await !AppIcon.shared.use(id) }
            }
        }
        .foregroundStyle(skin.palette.ink(scheme))
        .fontDesign(.rounded)
        .dynamicTypeSize(...DynamicTypeSize.xxLarge)
        .alert("icon.failed", isPresented: $failed) {} message: { Text("icon.failed.hint") }
        .sensoryFeedback(.selection, trigger: AppIcon.shared.current)
    }
}

/// 一行四个，尽量一屏摆满，不用滚就看得全：屏幕窄的、矮的图标小一点，字调得很大、一屏放不下时才滚。
private struct Shelves: View {
    var ink: Color
    var pick: (SkinID) -> Void

    @Environment(\.quiet) private var quiet
    /// 名字一行多高，跟着字号走。
    @ScaledMetric(relativeTo: .footnote) private var line: CGFloat = 18

    private static let across = 4, gap: CGFloat = 16, edge: CGFloat = 12

    var body: some View {
        GeometryReader { proxy in
            let rows = CGFloat((SkinID.allCases.count + Self.across - 1) / Self.across)
            let room = (proxy.size.height - Self.edge * 2 + Self.gap) / rows - Self.gap - line - Self.apart
            // 横着也要放得下：两个图标中间留得出选中的那圈。
            let column = (proxy.size.width - Self.edge * 2) / CGFloat(Self.across)
            let size = min(max(room, 60), column - 14, 100)
            ScrollView {
                LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 0), count: Self.across), spacing: Self.gap) {
                    ForEach(SkinID.allCases, id: \.self) { id in cell(id, size: size.rounded(.down)) }
                }
                .padding(Self.edge)
            }
            .scrollBounceBehavior(.basedOnSize)
            .modifier(SoftTop())
        }
    }

    /// 图标和名字隔多远：中间要放得下选中的那圈。
    private static let apart: CGFloat = 9

    private func cell(_ id: SkinID, size: CGFloat) -> some View {
        let picked = AppIcon.shared.current == id
        return Button { pick(id) } label: {
            VStack(spacing: Self.apart) {
                IconPicture(id: id, size: size, ink: ink)
                    .overlay {
                        // 圈在图标外面，和图标的圆角同心。
                        RoundedRectangle(cornerRadius: size * IconPicture.corner + 5, style: .continuous)
                            .strokeBorder(ink, lineWidth: picked ? 2.5 : 0)
                            .padding(-5)
                            .animation(Motion.touch, value: picked)
                    }
                Text(SkinChoice.fixed(id).name)
                    .font(.footnote.weight(picked ? .bold : .medium))
                    .opacity(picked ? 1 : max(quiet, 0.6))
                    .lineLimit(1)
                    // 英文名字长，屏幕窄、字又调大时缩小一些，不截断；左右留一点空，挨着的两个名字不会连成一片。
                    .minimumScaleFactor(0.5)
                    .padding(.horizontal, 3)
                    .frame(height: line)
            }
            .frame(maxWidth: .infinity)
            .contentShape(Rectangle())
        }
        .buttonStyle(.steady)
        .accessibilityAddTraits(picked ? .isSelected : [])
        .accessibilityIdentifier("icon-\(id.rawValue)")
    }
}

/// 一款图标在主屏上的样子。深色模式里也是浅色那版：桌面默认就这样，App 问不到桌面改没改成深色的。
struct IconPicture: View {
    var id: SkinID
    var size: CGFloat
    var ink: Color

    /// 圆角是边长的几成，照 iOS 27 的桌面量的。
    static let corner: CGFloat = 0.235

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: size * Self.corner, style: .continuous)
        Image(decorative: "Icons/" + id.rawValue)
            .resizable()
            .frame(width: size, height: size)
            .clipShape(shape)
            // 图标的底色可能和这一页的一样，描一道细边才看得出形状。
            .overlay { shape.strokeBorder(ink.opacity(0.14), lineWidth: 0.5) }
    }
}
