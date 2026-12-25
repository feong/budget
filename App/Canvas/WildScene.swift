import BiteCore
import BiteSkins
import Metal
import QuartzCore
import SwiftUI

/// 没有容器的皮肤（锦鲤的水、小羊的草地）：一片活的地方铺满整块屏幕，垫在所有东西底下。里面的动物怎么动、怎么画归 `Habitat` 管，
/// 这里管什么时候算、什么时候画，和镜头在哪：今天、存放处、设置之间怎么走，那片地方就怎么跟着走，和上面的字一帧不差。
struct WildScene: View {
    /// 镜头走的几条线，见 `CanvasView`。
    struct Tracks {
        var pan, rise, side, deep, stage: Track

        @MainActor var moving: Bool { pan.moving || rise.moving || side.moving || deep.moving || stage.moving }
    }

    var place: any Habitat
    var stock: Wild.Stock
    var layout: Wild.Layout
    var focus: Day
    var tracks: Tracks
    var tilt: Tilt
    /// 换样子是从今天打开的：今天的几只跟着淡掉。从设置打开的，接着往左走。
    var picking: Bool

    var body: some View {
        // 点两边那天时镜头由 SwiftUI 推，手指拖时由 `pan` 推。两样加在一起再交给动画：拖完换成从新的那天量起时，加起来没变，就不会跳一下。
        Scene(along: Double(focus.number) + Double(tracks.pan.at), wild: self)
    }

    private struct Scene: View, Animatable {
        var along: Double
        var wild: WildScene

        nonisolated var animatableData: Double {
            get { along }
            set { along = newValue }
        }

        var body: some View { Sheet(along: along, wild: wild) }
    }

    private struct Sheet: UIViewRepresentable {
        var along: Double
        var wild: WildScene

        func makeUIView(context: Context) -> WildView { WildView(place: wild.place, tracks: wild.tracks, tilt: wild.tilt) }

        func updateUIView(_ view: WildView, context: Context) {
            view.fadesToday = wild.picking
            view.trying = wild.stock.pages.contains { $0.day == Wild.trial }
            view.night = context.environment.colorScheme == .dark ? 1 : 0
            wild.place.hush(context.environment.accessibilityReduceMotion)
            wild.place.lens.along = along
            wild.place.arrange(wild.layout)
            wild.place.fill(wild.stock)
            view.refresh()
        }

        static func dismantleUIView(_ view: WildView, coordinator: ()) { view.stop() }
    }
}

/// 画那片地方的一层。屏幕刷新时算到这一帧，真正画是在这一轮改动交上去的时候（`display`）：那时手指、镜头、SwiftUI 都动完了，
/// 水、草地和上面的字、荷叶一起上屏，不会差一帧。
final class WildView: UIView {
    override class var layerClass: AnyClass { CAMetalLayer.self }

    private let place: any Habitat
    private let tracks: WildScene.Tracks
    private let tilt: Tilt
    /// 把这一刻画到一张上。备好以前是 nil。
    private var paint: ((MTLTexture) -> MTLCommandBuffer?)?
    private var link: CADisplayLink?
    var fadesToday = false
    /// 设置里「分成几份」那一页开着，上面也有动物。
    var trying = false
    /// 要变成白天（0）还是夜里（1），慢慢变过去。
    var night = 0.0
    private var clock: Double?
    /// 上次有动静（镜头动、多了少了、手指点了）是什么时候。看久了没动静，就少画几帧，省电。
    private var stirred = CACurrentMediaTime()
    /// 减弱动态效果时，和上次画的一样就不画。
    private var stale = true
    private var drawn = Wild.Lens()
    /// 刚交给显卡、还不知道画没画成的那一次。
    private var sent: MTLCommandBuffer?

    private var metal: CAMetalLayer { layer as! CAMetalLayer }

    init(place: any Habitat, tracks: WildScene.Tracks, tilt: Tilt) {
        self.place = place
        self.tracks = tracks
        self.tilt = tilt
        super.init(frame: .zero)
        isUserInteractionEnabled = false
        // 着色器还没编好、照片还没读好之前看到的是底下的底色（就是那片水、那片草地的平均颜色），备好了再淡进来。
        alpha = 0
        metal.device = MTLCreateSystemDefaultDevice()
        metal.pixelFormat = Wild.format
        metal.colorspace = Wild.space
        metal.isOpaque = true
        metal.presentsWithTransaction = true
        #if DEBUG
        place.calm = DebugLaunch.calm
        #endif
    }

    @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }

    override func didMoveToWindow() {
        super.didMoveToWindow()
        guard window != nil else { return stop() }
        start()
        place.ready = paint != nil
        guard paint == nil, let device = metal.device else { return }
        Task {
            guard let paint = await place.painter(on: device) else { return }
            self.paint = paint
            refresh()
            // 等第一帧画好了再露出来。
            UIView.animate(withDuration: 0.35, delay: 0.05) { self.alpha = 1 }
            place.ready = window != nil
        }
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        let scale = window?.screen.scale ?? traitCollection.displayScale
        metal.contentsScale = scale
        let size = CGSize(width: (bounds.width * scale).rounded(), height: (bounds.height * scale).rounded())
        if metal.drawableSize != size {
            metal.drawableSize = size
            refresh()
        }
    }

    /// 有东西变了，这一帧要重画。
    func refresh() {
        stirred = CACurrentMediaTime()
        stale = true
        metal.setNeedsDisplay()
    }

    private func start() {
        guard link == nil else { return }
        let link = CADisplayLink(target: self, selector: #selector(tick(_:)))
        link.preferredFrameRateRange = CAFrameRateRange(minimum: 30, maximum: 60, preferred: 60)
        link.add(to: .main, forMode: .common)
        self.link = link
    }

    func stop() {
        link?.invalidate()
        link = nil
        place.ready = false
    }

    @objc private func tick(_ link: CADisplayLink) {
        let time = link.targetTimestamp, elapsed = clock.map { min(max(time - $0, 0), 0.1) } ?? 0
        clock = time
        if tracks.moving { stirred = CACurrentMediaTime() }
        if let now = tilt.wild(at: time) {
            place.feel(pull: now.pull, shake: now.shake, over: elapsed)
        } else {
            place.rest()
        }
        if place.night != night {
            let left = night - place.night
            place.night = abs(left) < 0.01 ? night : place.night + left * min(elapsed / 0.12, 1)
            stale = true
        }
        place.advance(to: time)
        pace(link)
        // 上一次没画成，再画一次。
        if let last = sent, last.status == .completed || last.status == .error {
            if last.status == .error { stale = true }
            sent = nil
        }
        // 减弱动态效果时，什么都没变就不画。
        if !place.still || stale || place.fading || lens() != drawn { metal.setNeedsDisplay() }
    }

    /// 镜头在动、手指按着时跟着屏幕刷新，拖起来才跟手；它们自己动时 60 次看不出差别；半分钟没动静就 30 次。
    private func pace(_ link: CADisplayLink) {
        let idle = CACurrentMediaTime() - stirred, saving = ProcessInfo.processInfo.isLowPowerModeEnabled
        let rate: Float = tracks.moving || idle < 1 ? 120 : saving || idle > 30 ? 30 : 60
        let range = CAFrameRateRange(minimum: min(rate, 60), maximum: rate, preferred: rate)
        if link.preferredFrameRateRange != range { link.preferredFrameRateRange = range }
    }

    /// 镜头这会儿在哪。左右看着哪天由 SwiftUI 那边给，别的几条线自己读。
    private func lens() -> Wild.Lens {
        var lens = place.lens
        // 那一页上的动物也要跟着手指走。
        let calm = place.still && !tracks.rise.riding && !tracks.side.riding && !(trying && tracks.deep.riding)
        lens.rise = Double(tracks.rise.at)
        lens.aside = Double(tracks.side.at + tracks.deep.at + (fadesToday ? 0 : tracks.stage.at))
        lens.flat = calm
        return lens
    }

    override func display(_ layer: CALayer) {
        guard let paint, bounds.width > 0, UIApplication.shared.applicationState != .background else { return }
        place.lens = lens()
        place.fade = fadesToday ? Double(1 - tracks.stage.at) : 1
        drawn = place.lens
        stale = false
        guard let drawable = metal.nextDrawable(), let buffer = paint(drawable.texture) else { return }
        sent = buffer
        // 和这一轮改动一起上屏。
        buffer.waitUntilScheduled()
        drawable.present()
    }
}

#if DEBUG
/// `-calm 1`：每条鱼、每只羊在哪报给 UI 测试。看不见，也不挡手指。
struct WildMarks: View {
    private struct Mark: Identifiable {
        var slot: Int
        var at: CGPoint
        var id: Int { slot }
    }

    var place: any Habitat
    var day: Day

    var body: some View {
        GeometryReader { proxy in
            // 它们的位置从屏幕左上角量起。
            let corner = proxy.frame(in: .global).origin
            TimelineView(.periodic(from: .now, by: 0.2)) { _ in
                // 先在这里取好再交给 `ForEach`：它们不是会通知画面的那种数据，写在里面不会跟着更新。
                let marks = (0..<10).compactMap { slot in place.place(of: slot, on: day).map { Mark(slot: slot, at: $0) } }
                ZStack {
                    ForEach(marks) { mark in
                        Color.clear.frame(width: 20, height: 20)
                            .accessibilityElement()
                            .accessibilityIdentifier("animal-\(mark.slot)")
                            .position(x: mark.at.x - corner.x, y: mark.at.y - corner.y)
                    }
                }
            }
        }
        .allowsHitTesting(false)
    }
}
#endif
