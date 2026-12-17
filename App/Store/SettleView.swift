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
    /// 落完以后，存放处里（这一期）有几份。
    var after: Int
    var amount: String
    var done: () -> Void

    @Environment(\.colorScheme) private var scheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    @State private var falling = false
    @State private var landed = false
    @State private var open = true
    @State private var finished = false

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
                    // 正好赶上新的一期时，这一期里还没有它们，也照样先看着它们落进去。
                    StoreView(skin: skin, portions: max(after, dropped), open: open && !reduceMotion,
                              arrival: Arrival(count: dropped, down: falling, height: reduceMotion ? 0 : proxy.size.height))
                        .scaleEffect(scale)
                        .frame(width: StoreView.size.width * scale, height: StoreView.size.height * scale)
                        // 留够地方，罐盖掀起来不挡着上面的字。
                        .padding(.top, 36)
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

    private func play() async {
        #if DEBUG
        guard await pause(DebugLaunch.hold) else { return }
        #endif
        if reduceMotion {
            // 减弱动态效果：一开始就是盖好的，不落、不转，直接淡入结果。
            withAnimation(.easeOut(duration: 0.3)) {
                falling = true
                landed = true
                open = false
            }
            guard await pause(1.6) else { return }
            return finish()
        }
        guard await pause(0.2) else { return }
        falling = true
        guard await pause(Arrival.duration(dropped)) else { return }
        landed = true
        guard await pause(0.15) else { return }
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
