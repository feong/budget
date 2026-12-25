import SwiftUI

/// 镜头走的一条直线，`at` 是现在在哪。上下（今天 0、存放处 1）、左右（存放处 0、设置 1）、看前后几天各一条。
/// 手指拖着时直接跟手；松手后从当时的位置、带着手指的速度自己走完；没走完又按上来，就从那里接着拖。
///
/// 拖的时候每一帧都在变的只有 `at`，而读它的只有挪画面的几个小修饰器（`Page` 这些）。
/// 画面里的东西一样都不用重算，所以不管账本多长、罐子多满，拖起来都一样顺。别在大的 `body` 里读它。
@MainActor @Observable
final class Track {
    private(set) var at: CGFloat = 0
    /// 正要去、或者已经停在哪一头。
    private(set) var end: CGFloat = 0
    /// 还没停稳：手指拖着，或者正自己走。
    private(set) var moving = false
    /// 这一趟是手指拖出来的，到停稳为止。点按钮走的不算。
    private(set) var riding = false

    @ObservationIgnored private let range: ClosedRange<CGFloat>
    @ObservationIgnored private let glide = Glide()
    @ObservationIgnored private var grip: Grip?
    /// 松手那一刻每秒走几成。只给紧接着的 `go` 用。
    @ObservationIgnored private var speed: CGFloat = 0
    /// 手指最后一次挪动画面是什么时候。
    @ObservationIgnored private var lastMove: CFTimeInterval = 0

    init(_ range: ClosedRange<CGFloat> = 0...1) {
        self.range = range
    }

    /// 手指从按下到现在。
    private struct Grip {
        /// 按上来时镜头在哪。
        var from: CGFloat
        /// 手指要走开一小段才算拖动。画面不补上这一小段，不然一动就先跳一下。
        var slack: CGFloat
        /// 手指最近走到过哪里，用来算速度。
        var trail: [(time: Date, way: CGFloat)] = []
        /// 手指一共走了几成。画面走的可能比它少（拖不过去的方向），也可能已经到头了。
        var way: CGFloat = 0
        /// 画面跟手的程度，1 就是一步不差。
        var give: CGFloat = 1
    }

    /// 手指正拖着。
    var held: Bool { grip != nil }

    /// 手指从按下起往大的那头走了 `moved` 点，`length` 点是全程。`ahead`、`back` 是往大、往小的那头拖时跟手的程度，
    /// 小于 1 就像拉橡皮筋。
    func drag(_ moved: CGFloat, of length: CGFloat, ahead: CGFloat = 1, back: CGFloat = 1, at time: Date) {
        guard length > 0 else { return }
        if grip == nil {
            glide.stop()
            moving = true
            riding = true
        }
        var now = grip ?? Grip(from: at, slack: min(max(moved, -Self.slack), Self.slack))
        now.way = (moved - now.slack) / length
        now.give = now.way > 0 ? ahead : back
        now.trail.removeAll { time.timeIntervalSince($0.time) > Self.memory }
        now.trail.append((time, now.way))
        grip = now
        lastMove = CACurrentMediaTime()
        // 手势里改值时，SwiftUI 会替跟着动的每一样东西记速度，留给松手后的弹簧用。这里自己算，不用它记。
        var quiet = Transaction()
        quiet.tracksVelocity = false
        withTransaction(quiet) { at = min(max(now.from + now.way * now.give, range.lowerBound), range.upperBound) }
    }

    /// 松手，接着要调 `go`。`way` 是手指一共走了几成，`flung` 是照松手时的速度再走四分之一秒还会走几成。
    func release(at time: Date) -> (way: CGFloat, flung: CGFloat) {
        guard let grip else { return (0, 0) }
        self.grip = nil
        // 速度自己从走过的路算。系统给的是最后一次移动时的，手指停住了再松手它也不归零，画面会在松手那一下冲出去。
        var pace: CGFloat = 0
        if let first = grip.trail.first, let last = grip.trail.last, last.time > first.time, time.timeIntervalSince(last.time) < Self.pause {
            pace = (last.way - first.way) / last.time.timeIntervalSince(first.time)
        }
        speed = pace * grip.give
        return (grip.way, pace * 0.25)
    }

    /// 从 `home` 那一头拖起，松手后该停在哪一头：拖得够远、或者甩得够快才去另一头。
    func release(from home: CGFloat, at time: Date) -> CGFloat {
        let (way, flung) = release(at: time), out: CGFloat = home == 0 ? 1 : -1
        return way * out > 0 && (at - home + flung) * out > 0.3 ? 1 - home : home
    }

    /// 走到 `end`。刚松手时带着手指的速度出发，其余时候从静止出发。
    func go(to end: CGFloat) {
        let from = at, left = end - from, start = left == 0 ? 0 : speed / left
        self.end = end
        moving = true
        grip = nil
        speed = 0
        // 自己一帧一帧推，不交给 SwiftUI 的动画：那样松手那一帧，罐子和月历会直接跳到终点附近。
        glide.run(after: lastMove) { [weak self] time in
            guard let self else { return true }
            let path = Motion.settle(at: time, speed: start)
            let settled = path.settled || left == 0
            at = settled ? end : from + left * path.progress
            if settled {
                moving = false
                riding = false
            }
            return settled
        }
    }

    /// 换一个起点来量，画面不动。翻到后一天时，同一个地方就从「今天往后半格」变成「明天往前半格」。
    func rebase(by shift: CGFloat) {
        at += shift
    }

    /// 和 `DragGesture` 的 `minimumDistance` 一样大。
    static let slack: CGFloat = 12
    /// 按最近多久走的路算速度。
    private static let memory = 0.07
    /// 松手前停了这么久，就当手指是停着的。
    private static let pause = 0.05
}

/// 一页画面，跟着镜头整页地挪。
struct Page: ViewModifier {
    var rise: Track
    var side: Track
    /// 镜头上下走到 `rise`、左右走到 `side` 时，这一页挪开多远；减弱动态效果时不挪，只变淡到 `fade`。
    var place: (_ rise: CGFloat, _ side: CGFloat) -> (away: CGSize, fade: CGFloat)

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func body(content: Content) -> some View {
        let (away, fade) = place(rise.at, side.at)
        content
            // 整页合成一层来挪。不合的话，页上每张照片、每个字都各是一层，每一帧要把一两百层挨个挪一遍。
            .compositingGroup()
            // 减弱动态效果时，手指拖出来的移动照常跟手、连贯走完，只有点按钮进出才不移动。
            // 用 transformEffect 而不用 offset：offset 会把新位置一路传给页里的每一样东西，每一帧把整页的位置都重算一遍。
            .transformEffect(CGAffineTransform(translationX: reduceMotion && !side.riding ? 0 : away.width,
                                               y: reduceMotion && !rise.riding ? 0 : away.height))
            .opacity(reduceMotion ? fade : 1)
    }
}

extension View {
    /// 一直留着的一页，`here` 是镜头在不在它那里。不在时点不到，旁白也不读。
    ///
    /// 藏的是整页这个容器，不直接藏里面的东西：按钮藏着的时候更新过（比如今天花了一份），再露出来旁白还当它藏着，就点不到了。
    ///
    /// `hushed`：不在镜头里时，账本或皮肤变了就直接变过去，不播动画。今天花一份时，画面外的月历不用陪着一帧一帧地动。
    ///
    /// `back`：从这一页回去。旁白开着时两根手指画个 Z 就叫它，和系统里的返回一样，不用先找到左上角的按钮。
    @ViewBuilder func present(_ here: Bool, hushed: Bool = false, back: (() -> Void)? = nil) -> some View {
        let page = transaction { if hushed && !here { $0.animation = nil } }
            .allowsHitTesting(here)
            .accessibilityElement(children: .contain)
            .accessibilityHidden(!here)
        if let back { page.accessibilityAction(.escape, back) } else { page }
    }
}

/// 会跟着手指整页挪的页（存放处、设置、设置里点进去的几页）上的按钮：用点按手势来按，不用系统按钮的按下、松开。
/// 系统按钮从它上面开始拖、整页跟着手指走时，手指一直在按钮上，松手会当成点了一下（12-19 查出来的：
/// 在货币页往右滑回设置，选上了手指底下那种货币；在存放处往下拖，开了设置）。点按手势拖动过就不算，
/// 和今天画面上回退按钮、罐口的做法一样。按下去不变暗，也和那几个一样。旁白和标识照旧是按钮。
struct Steady: PrimitiveButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        SteadyButton(configuration: configuration)
    }
}

extension PrimitiveButtonStyle where Self == Steady {
    static var steady: Steady { Steady() }
}

private struct SteadyButton: View {
    var configuration: PrimitiveButtonStyleConfiguration
    @Environment(\.isEnabled) private var isEnabled

    var body: some View {
        configuration.label
            .contentShape(Rectangle())
            .onTapGesture { if isEnabled { configuration.trigger() } }
    }
}

/// 一次拖动，连同被系统打断（来电、控制中心）时的收尾：那时不会有松手的回调，等一会儿还没等到就叫 `broken`。
/// 手势自己的状态只放在这里，手指按下、抬起时不牵动里面的画面。
struct Dragging: ViewModifier {
    var space = CoordinateSpace.local
    var changed: (DragGesture.Value) -> Void
    var ended: (DragGesture.Value) -> Void
    var broken: () -> Void

    /// 手势还在不在。手势结束时它会比松手的回调先复位。
    @GestureState private var touching = false
    /// 动过了，还没收尾。
    @State private var open = false

    func body(content: Content) -> some View {
        content
            .simultaneousGesture(
                DragGesture(minimumDistance: Track.slack, coordinateSpace: space)
                    .updating($touching) { _, touching, _ in touching = true }
                    .onChanged { value in
                        open = true
                        changed(value)
                    }
                    .onEnded { value in
                        open = false
                        ended(value)
                    }
            )
            .onChange(of: touching) { _, now in
                guard !now else { return }
                Task { @MainActor in
                    try? await Task.sleep(for: .milliseconds(300))
                    guard !touching, open else { return }
                    open = false
                    broken()
                }
            }
    }
}
