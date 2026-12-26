import BiteCore
import SwiftUI

/// 试份数时的板子：设置里的「分成几份」，和第一次设置。几份都在，不花、不盖着；停下来以后和 `Board` 画得一模一样，别的时候都用它。
///
/// 份数一变（12-24 Feong）：留下的几份挪到新的地方、变大变小，多出来的一份接一份飞进来，少掉的一份接一份飞走，和没有容器的几种（`Wild.trial`）一个意思。
/// 和花掉、放回一样，每一份一直留在画面树里，连着点几下随时能打断、掉头。
public struct TrialBoard: View {
    var skin: any Skin
    var count: Int
    var size: CGFloat

    @State private var laid: Laid
    @Environment(\.colorScheme) private var scheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    /// `count` 是 0：还没有分法。头一次有了分法，整块一起出现，不一份一份地飞；又没有了，留着原来的样子，那时整块正滑走。
    public init(skin: any Skin, count: Int, size: CGFloat) {
        self.skin = skin
        self.count = count
        self.size = size
        _laid = State(initialValue: Laid(count, on: skin))
    }

    public var body: some View {
        ZStack {
            if reduceMotion {
                Board(skin: skin, count: count, spent: [], size: size).id(count).transition(.opacity)
            } else {
                moving
            }
        }
        .frame(width: size, height: size)
        .onChange(of: count) { _, now in laid.lay(now, on: skin, at: Date.now) }
    }

    /// 一份挪过去、飞进来，和 App 里花掉、放回一样快。
    private static let spring = Animation.spring(duration: 0.5, bounce: 0.18)

    private var moving: some View {
        // 还没有分法时，是最少份数的空盘子。
        let plate = max(laid.count, Board.counts.lowerBound), spring = laid.whole ? nil : Self.spring
        return ZStack {
            if let back = skin.back(count: plate, scheme: scheme) { Part(photo: back, dissolves: true).animation(spring, value: plate).zIndex(-1) }
            ForEach(laid.pieces.indices, id: \.self) { slot in
                // 走掉的照它最近一次在板子上的样子飞出去。
                let piece = laid.pieces[slot], seat = piece.seat, spot = seat.map { skin.spots(count: $0.count)[$0.index] } ?? .zero
                Part(photo: seat.map { skin.piece($0.index, of: $0.count).lit(skin, scheme) }, turn: seat.flatMap { skin.turn($0.index, of: $0.count) },
                     hub: skin.hub.map { UnitPoint(x: $0.center.x / Board.side, y: $0.center.y / Board.side) } ?? .center)
                    .animation(piece.fresh ? nil : spring, value: seat)
                    .modifier(Away(progress: piece.here ? 0 : 1, exit: seat.map { skin.exit($0.index, of: $0.count) } ?? Exit(offset: .zero),
                                   anchor: UnitPoint(x: spot.x / Board.side, y: spot.y / Board.side), fresh: piece.fresh))
                    .animation(spring?.delay(piece.wait), value: piece.here)
                    // 谁压着谁，和平时的板子一样照第几份排。
                    .zIndex(Double(seat?.index ?? 0))
            }
            if let front = skin.front(count: plate) { Part(photo: front, dissolves: true).animation(spring, value: plate).zIndex(100) }
        }
        .frame(width: Board.side, height: Board.side)
        .colorMultiply(skin.palette.light(scheme))
        .scaleEffect(size / Board.side)
    }

    /// 摆着几份，每一份在哪、从哪来、往哪去。
    struct Laid: Equatable {
        /// 分成 `count` 份时的第 `index` 份。
        struct Seat: Equatable { var index, count: Int }

        struct Piece: Equatable {
            /// 最近一次在板子上时是第几份。没来过的是 nil。
            var seat: Seat?
            var here = false
            /// 这一次才来的，直接换成新的样子再飞进来。刚走、还没走没影的不算，它掉头就行。
            var fresh = false
            /// 等多久再动身。
            var wait = 0.0
            /// 什么时候走的。
            var left = Date.distantPast
        }

        private(set) var count = 0
        /// 最多几份就有几个。走掉的还留着，记得自己从哪走的。
        private(set) var pieces = [Piece](repeating: Piece(), count: Board.counts.upperBound)
        /// 头一次摆，整块一起出现。
        private(set) var whole = true

        init(_ count: Int, on skin: any Skin) { lay(count, on: skin, at: .distantPast) }

        mutating func lay(_ wanted: Int, on skin: any Skin, at now: Date) {
            let next = min(wanted, pieces.count)
            guard next > 0, next != count else { return }
            whole = count == 0
            let spots = skin.spots(count: next), old = skin.spots(count: count)
            func from(_ slot: Int) -> CGPoint { pieces[slot].seat.map { skin.spots(count: $0.count)[$0.index] } ?? .zero }
            // 现在在板子上的，按第几份排。
            let staying = pieces.indices.filter { pieces[$0].here }.sorted { pieces[$0].seat!.index < pieces[$1].seat!.index }
            /// 新的第几份由谁来当。
            var taken = [Int?](repeating: nil, count: next)
            if skin.drawsUp || skin.turn(0, of: next) != nil {
                // 排成一溜的（钞票、橘子、花）谁也不插队，从最后一份起添、起减。
                for (index, slot) in staying.enumerated() where index < next { taken[index] = slot }
            } else {
                // 散着摆的，各去最近的地方：正中的还在正中，不用绕过别的。
                for pair in Self.nearest(old, spots) { taken[pair.to] = staying[pair.from] }
            }
            // 走的从最后一份起，一份接一份。
            for (order, slot) in staying.filter({ !taken.contains($0) }).reversed().enumerated() {
                (pieces[slot].here, pieces[slot].fresh, pieces[slot].wait, pieces[slot].left) = (false, false, 0.03 * Double(order), now)
            }
            // 来的先等留下的挪开，让出地方。还没走没影的先叫回来，挑离得最近的。
            var order = 0
            for index in 0..<next {
                if let slot = taken[index] {
                    (pieces[slot].seat, pieces[slot].fresh, pieces[slot].wait) = (Seat(index: index, count: next), false, 0)
                } else {
                    func far(_ slot: Int) -> Double {
                        gone(slot, by: now) ? 10_000 + Double(slot) : Double(hypot(from(slot).x - spots[index].x, from(slot).y - spots[index].y))
                    }
                    let slot = pieces.indices.filter { !pieces[$0].here && !taken.contains($0) }.min { far($0) < far($1) }!
                    taken[index] = slot
                    (pieces[slot].fresh, pieces[slot].here, pieces[slot].wait) = (gone(slot, by: now), true, 0.06 + 0.045 * Double(order))
                    pieces[slot].seat = Seat(index: index, count: next)
                    order += 1
                }
            }
            count = next
        }

        /// 没来过，或者早就走没影了。
        private func gone(_ slot: Int, by now: Date) -> Bool { pieces[slot].seat == nil || now.timeIntervalSince(pieces[slot].left) > 0.8 }

        /// 从一处挪到另一处，怎么配对大家一共走得最近（按距离的平方算，谁都不绕远）。哪边少就配几对。
        /// 都不到十处：把多的那边选了哪几处记成一个数，一处一处往上加，一共几千步。
        static func nearest(_ from: [CGPoint], _ to: [CGPoint]) -> [(from: Int, to: Int)] {
            let flipped = from.count > to.count, few = flipped ? to : from, many = flipped ? from : to
            var best: [Int: (cost: Double, picks: [Int])] = [0: (0, [])]
            for spot in few {
                var next: [Int: (cost: Double, picks: [Int])] = [:]
                for (used, plan) in best {
                    for (index, other) in many.enumerated() where used & (1 << index) == 0 {
                        let dx = Double(spot.x - other.x), dy = Double(spot.y - other.y), cost = plan.cost + dx * dx + dy * dy, key = used | (1 << index)
                        if cost < next[key]?.cost ?? .infinity { next[key] = (cost, plan.picks + [index]) }
                    }
                }
                best = next
            }
            let picks = best.min { ($0.value.cost, $0.key) < ($1.value.cost, $1.key) }?.value.picks ?? []
            return picks.enumerated().map { flipped ? (from: $1, to: $0) : (from: $0, to: $1) }
        }
    }
}

/// 板子上的一样东西。同一份在每种份数里各是各的照片：先都摆正、摆成一样大，再一起挪、一起转、一起放大缩小，换照片时才一直对得上。
private struct Part: View {
    var photo: Photo?
    /// 围着中心转的（橘子、花）朝哪边。
    var turn: Angle?
    var hub = UnitPoint.center
    /// 垫在底下、挡在前面的整整一块（橘子皮、碟子）：淡出的和淡入的加起来正好是一块。别的那样新的先盖上来的话，两块的影子叠着，会深一下。
    var dissolves = false

    /// 摆正以后东西有多大。
    private static let unit: CGFloat = 100

    var body: some View {
        let middle = Board.side / 2, place = turn == nil ? photo?.subject : nil
        ZStack {
            if let photo {
                // 新的盖上来，旧的再退，中间不会变淡。几种份数共用一张照片的（蓝莓、草莓、钞票）一直是这一张。
                upright(photo).id(photo.cell)
                    .transition(dissolves ? .modifier(active: Dissolve(shown: 0), identity: Dissolve(shown: 1)).animation(.easeInOut(duration: 0.24))
                        : .asymmetric(insertion: .opacity.animation(.easeOut(duration: 0.18)), removal: .opacity.animation(.easeOut(duration: 0.14).delay(0.12))))
            }
        }
        .modifier(Grouped(on: dissolves))
        .frame(width: Board.side, height: Board.side)
        .scaleEffect(x: (place?.width ?? Self.unit) / Self.unit, y: (place?.height ?? Self.unit) / Self.unit)
        .offset(x: (place?.midX ?? middle) - middle, y: (place?.midY ?? middle) - middle)
        .rotationEffect(turn ?? .zero, anchor: hub)
    }

    @ViewBuilder private func upright(_ photo: Photo) -> some View {
        if let turn {
            PhotoView(photo: photo).rotationEffect(-turn, anchor: hub)
        } else {
            let middle = Board.side / 2, plain = photo.natural.moved(by: CGSize(width: middle - photo.subject.midX, height: middle - photo.subject.midY))
            PhotoView(photo: plain).scaleEffect(x: Self.unit / plain.subject.width, y: Self.unit / plain.subject.height)
        }
    }
}

/// 淡入、淡出的两块加在一起，不是一块盖着另一块。外面要有一层 `compositingGroup`，不然会和后面的页面加在一起。
struct Dissolve: ViewModifier {
    var shown: Double

    func body(content: Content) -> some View { content.opacity(shown).blendMode(.plusLighter) }
}

private struct Grouped: ViewModifier {
    var on: Bool

    func body(content: Content) -> some View { if on { content.compositingGroup() } else { content } }
}

/// 不在板子上的一份：照花掉时的路飞出去，飞进来是倒着走。
private struct Away: ViewModifier, Animatable {
    /// 0 在板子上，1 走没影了。
    var progress: Double
    var exit: Exit
    var anchor: UnitPoint
    /// 这一次才来的：从哪条路来是这一刻才定的，马上就到那条路的起点上等着。不这么说的话，挪开多远也会跟着动画从零变过去，看着是在原地冒出来的。
    var fresh: Bool

    nonisolated var animatableData: Double {
        get { progress }
        set { progress = newValue }
    }

    func body(content: Content) -> some View {
        content
            .tumbling(exit.flips, progress: progress, anchor: anchor)
            .scaleEffect(1 + (exit.scale - 1) * progress, anchor: anchor)
            .rotationEffect(exit.turn * progress, anchor: anchor)
            .offset(x: exit.offset.width * progress, y: exit.offset.height * progress)
            .opacity(1 - progress)
            .transaction { if fresh { $0.animation = nil } }
    }
}

public extension Skins {
    /// 试份数时把每种份数的照片都读好，点哪个都不卡。一种皮肤有四十到一百 MB，走开了就扔掉（`forgetTrial`）。
    static func loadTrial(_ skin: any Skin, scheme: ColorScheme) {
        load(skin, counts: Array(Board.counts), scheme: scheme, store: false)
    }

    /// 只留 `counts` 这几种份数的。
    static func forgetTrial(_ skin: any Skin, keeping counts: Set<Int>) {
        func cells(_ counts: some Sequence<Int>) -> Set<Cell> {
            Set(counts.flatMap { count in
                [ColorScheme.light, .dark].flatMap { scheme in
                    ((0..<count).map { skin.piece($0, of: count).lit(skin, scheme) } + [skin.back(count: count, scheme: scheme), skin.front(count: count)].compactMap { $0 }).map(\.cell)
                }
            })
        }
        Darkroom.forget(Array(cells(Board.counts).subtracting(cells(counts.filter(Board.counts.contains)))))
    }
}
