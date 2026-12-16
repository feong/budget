import BiteSkins
import SwiftUI

/// 零点结算：新一天第一次打开时播一次。没花完的几份从上面落进存放处，然后盖上盖子、关上栅栏，或者关门转拨盘。
/// 3 秒以内播完，点一下就跳过。隔了几天才打开，合起来只播一次。
struct SettleView: View {
    var skin: any Skin
    /// 这次落进去几份。
    var dropped: Int
    /// 合并了几天。
    var days: Int
    /// 落下前后，存放处里（这一期）有几份。
    var before: Int
    var after: Int
    var amount: String
    var done: () -> Void

    @Environment(\.colorScheme) private var scheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    @State private var falling = false
    @State private var landed = false
    @State private var open = true
    @State private var finished = false

    /// 最多画几份在往下落，多了只是挤成一团。
    private static let mostFalling = 8
    private var falls: Int { min(dropped, Self.mostFalling) }

    var body: some View {
        GeometryReader { proxy in
            let scale = min(1, proxy.size.width * 0.78 / StoreView.size.width, proxy.size.height * 0.5 / StoreView.size.height)
            let ink = skin.palette.ink(scheme)
            ZStack {
                skin.palette.backdrop(scheme).ignoresSafeArea()
                VStack(spacing: 10) {
                    caption
                        .font(.system(size: 22, weight: .semibold, design: .rounded))
                    Text(verbatim: amount)
                        .font(.system(size: 17, weight: .medium, design: .rounded))
                        .opacity(0.55)
                    ZStack {
                        StoreView(skin: skin, portions: landed ? after : before, open: open)
                        if !landed && !reduceMotion {
                            ForEach(0..<falls, id: \.self) { index in
                                TokenView(skin: skin, size: 40)
                                    .offset(x: Self.spread(index, of: falls), y: falling ? 70 : -420)
                                    .rotationEffect(.degrees(falling ? Double(index % 3 - 1) * 40 : 0))
                                    .animation(Motion.drop.delay(Double(index) * 0.07), value: falling)
                            }
                        }
                    }
                    .frame(width: StoreView.size.width, height: StoreView.size.height)
                    .scaleEffect(scale)
                    .frame(width: StoreView.size.width * scale, height: StoreView.size.height * scale)
                    .padding(.top, 24)
                }
                .foregroundStyle(ink)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
            .contentShape(Rectangle())
            .onTapGesture(perform: finish)
        }
        .dynamicTypeSize(...DynamicTypeSize.xxLarge)
        .task { await play() }
        .sensoryFeedback(.impact(weight: .light), trigger: landed) { _, now in now }
        .sensoryFeedback(.impact(weight: .medium), trigger: open) { was, now in was && !now }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(caption)
        .accessibilityValue(Text(verbatim: amount))
        .accessibilityHint("settle.skip")
        .accessibilityAddTraits(.isButton)
        .accessibilityAction(.default, finish)
        .accessibilityIdentifier("settlement")
    }

    private var caption: Text {
        days == 1 ? Text("settle.yesterday \(dropped)") : Text("settle.days \(days) \(dropped)")
    }

    /// 落下来的几份左右散开，中间的先落。
    private static func spread(_ index: Int, of count: Int) -> CGFloat {
        guard count > 1 else { return 0 }
        let step: CGFloat = 150 / CGFloat(count - 1)
        let order = index.isMultiple(of: 2) ? index / 2 : -(index + 1) / 2
        return CGFloat(order) * step
    }

    private func play() async {
        if reduceMotion {
            // 减弱动态效果：不落、不转，直接淡入结果。
            withAnimation(.easeOut(duration: 0.3)) {
                landed = true
                open = false
            }
            guard await pause(1.6) else { return }
            return finish()
        }
        guard await pause(0.2) else { return }
        falling = true
        guard await pause(0.45 + 0.07 * Double(max(falls - 1, 0))) else { return }
        withAnimation(Motion.portion) { landed = true }
        guard await pause(0.3) else { return }
        withAnimation(Motion.close) { open = false }
        guard await pause(0.85) else { return }
        finish()
    }

    /// 等一会儿。被跳过（视图已撤掉）时返回 false。
    private func pause(_ seconds: Double) async -> Bool {
        try? await Task.sleep(for: .seconds(seconds))
        return !Task.isCancelled && !finished
    }

    private func finish() {
        guard !finished else { return }
        finished = true
        done()
    }
}
