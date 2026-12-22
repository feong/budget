import BiteCore
import Foundation
import Observation

/// 草地上的羊闲着时自己动：隔三四秒有一只低下头吃草，扯几口，再抬起来；平时就在吃草的，抬起头来看看你，或者嚼两口。
/// 盆里的鱼也是：隔三四秒有一条摆几下尾巴，往前游一小段，再慢慢漂回来；被手指按住、花掉、放回时使劲甩几下。
/// 最多两只一起动，刚动过的那只不会接着又是它。花掉的、手指按着的不去动它（`away`）。
///
/// 只管每只羊的头挪到哪了（`Spot.reach`）、每条鱼怎么摆尾（`Spot.stroke`），`Board` 照着换照片（`Skin.head`）、弯照片（`Skin.swim`）。时间由外面给（App 里是 `Pasture`），
/// 测试里一步一步往前算；骰子定好了种子。下一只是谁提前一会儿就定好，趁这会儿在后台把它头的那几格照片读好，
/// 动起来时不卡；动完了就扔掉，一直只留一两只的。
@MainActor @Observable public final class Graze {
    /// 每只单独一个：一帧里只有动了的那只重画，板子和别的羊都不重算。
    @MainActor @Observable public final class Spot {
        /// 羊的头这会儿挪到哪了：0 是平时那张照片，1 是另一头（低下去吃草，或者抬起来看你）。
        public internal(set) var reach = 0.0
        /// 鱼这会儿怎么摆尾。
        var stroke = Stroke.rest
    }

    /// 换了只数、换了皮肤时整个换掉，`Board` 读的是这个，跟着重画一次。
    private(set) var spots: [Spot] = []
    @ObservationIgnored private var heads: [Head?] = []
    @ObservationIgnored private var swims: [Swim?] = []
    /// 有会动的（草地上的羊、盆里的鱼）。别的皮肤什么都不做，也不用叫醒。
    @ObservationIgnored private var grazes = false
    /// 会动的是鱼：尾巴摆得快，一秒要多画几帧。
    @ObservationIgnored public private(set) var swimming = false
    @ObservationIgnored private var acts: [Act?] = []
    @ObservationIgnored private var kind: (skin: SkinID, count: Int)?
    @ObservationIgnored private var dice = Dice(state: 0x6EA2E)
    /// 正看着：隔一会儿有一只动。不看了就不再有新的，正在动的很快回到平时的样子。
    @ObservationIgnored private var awake = false
    /// 下一只什么时候动、是谁，上一只是谁。
    @ObservationIgnored private var next = 0.0
    @ObservationIgnored private var upcoming: Int?
    @ObservationIgnored private var last: Int?
    /// 花掉的、手指按着的：不去动它们。鱼刚被按住、松开的，受惊摆两下尾巴。
    @ObservationIgnored public var away: Set<Int> = [] {
        didSet { startle(away.symmetricDifference(oldValue), sway: 0.45) }
    }
    /// 花掉的。鱼花掉、放回的那一下，使劲甩几下尾巴。
    @ObservationIgnored public var gone: Set<Int> = [] {
        didSet { startle(gone.symmetricDifference(oldValue), sway: 1) }
    }
    /// 受惊的鱼，和摆多大。下一次 `step` 时开始摆。
    @ObservationIgnored private var startled: [Int: Double] = [:]
    /// 有鱼受惊了，停着的话要马上叫 `step`。
    @ObservationIgnored public var roused: (() -> Void)?

    /// 一次最多几只一起动。
    static let together = 2

    public init() {}

    /// 草地上是这种皮肤的 `count` 只。和上次一样就接着动，变了就都回到平时的样子重新来。
    public func fill(_ skin: any Skin, count: Int) {
        guard kind?.skin != skin.id || kind?.count != count else { return }
        kind = (skin.id, count)
        heads = (0..<count).map { skin.head($0, of: count) }
        swims = (0..<count).map { skin.swim($0, of: count) }
        swimming = swims.contains { $0 != nil }
        grazes = swimming || heads.contains { $0 != nil }
        startled = [:]
        spots = (0..<count).map { _ in Spot() }
        acts = Array(repeating: nil, count: count)
        dice = Dice(state: 0x6EA2E &+ UInt64(count))
        last = nil
        upcoming = nil
        if awake { upcoming = pick(besides: nil) }
        warm(upcoming)
    }

    /// 开始看着了：一会儿就有一只动。
    public func begin(at time: Double) {
        guard !awake else { return }
        awake = true
        next = time + dice.between(0.6, 1.4)
        if upcoming == nil { upcoming = pick(besides: nil) }
        warm(upcoming)
    }

    /// 不看了：不再有新的，正在动的抬头、低头回到平时的样子，很快就停。
    public func end(at time: Double) {
        guard awake else { return }
        awake = false
        upcoming = nil
        for index in acts.indices {
            guard let act = acts[index] else { continue }
            let reach = spots[index].reach
            switch act {
            case .nod: acts[index] = reach > 0 ? .nod(Nod(keys: [(time, reach), (time + 0.25 + 0.2 * reach, 0)])) : nil
            case .swim(let paddle): acts[index] = .swim(Paddle(start: time, length: 0.4, rate: paddle.rate, from: spots[index].stroke))
            }
        }
    }

    /// 算到 `time` 秒（一直往前走的时刻）。返回下一次要算的时刻：头正在动时就是 `time`，要一帧一帧算；
    /// 都停着时（低着头没在扯草、还没轮到下一只）是下一次动起来的时刻，这中间不用算；以后都不会再动了是 nil。
    @discardableResult
    public func step(to time: Double) -> Double? {
        if awake, grazes, time >= next { start(at: time) }
        for (index, sway) in startled where spots.indices.contains(index) {
            // 摆得越狠，摆得越快。原来正在摆的接着它这会儿的样子。
            acts[index] = .swim(Paddle(start: time, length: 0.55 + 0.25 * sway, rate: 2.6 + 2.4 * sway, sway: sway, from: spots[index].stroke))
        }
        startled = [:]
        var wake = awake && grazes ? next : Double.infinity
        for index in acts.indices {
            guard let act = acts[index] else { continue }
            switch act {
            case .nod(let nod): show(index, nod.reach(at: time))
            case .swim(let paddle): show(index, time >= paddle.end ? .rest : paddle.stroke(at: time))
            }
            if time >= act.end {
                acts[index] = nil
                if let head = heads[index], upcoming != index { Darkroom.forget(head.frames) }
            } else {
                wake = min(wake, act.moving(after: time) ?? act.end)
            }
        }
        return wake.isFinite ? wake : nil
    }

    /// 第 `index` 只的头、第 `index` 条的尾巴。不会动的（别的皮肤）是 nil。
    func spot(_ index: Int) -> Spot? {
        index < spots.count && (heads[index] != nil || swims[index] != nil) ? spots[index] : nil
    }

    /// 都在平时的样子，也没有在动的。
    var still: Bool { acts.allSatisfy { $0 == nil } && spots.allSatisfy { $0.reach == 0 && $0.stroke.still } }

    /// 头的位置变了才改，停着时不惊动画面。
    private func show(_ index: Int, _ reach: Double) {
        if spots[index].reach != reach { spots[index].reach = reach }
    }

    private func show(_ index: Int, _ stroke: Stroke) {
        if spots[index].stroke != stroke { spots[index].stroke = stroke }
    }

    /// 这几条鱼受惊了。没在看着的时候（刚打开、换了一天）不算。
    private func startle(_ who: Set<Int>, sway: Double) {
        let fish = who.filter { swims.indices.contains($0) && swims[$0] != nil }
        guard awake, !fish.isEmpty else { return }
        for index in fish { startled[index] = max(startled[index] ?? 0, sway) }
        roused?()
    }

    /// 轮到下一只了。已经有两只在动、轮到的那只刚被花掉或按着，就等一会儿再说。
    private func start(at time: Double) {
        next = time + dice.between(2.2, 4.5)
        guard acts.compactMap({ $0 }).count < Self.together else { return }
        guard let who = upcoming, acts[who] == nil, !away.contains(who), heads[who] != nil || swims[who] != nil else {
            // 轮到的那只不在了：换一只，读好照片再动。一只都没有就照常等下一轮。
            upcoming = pick(besides: nil)
            warm(upcoming)
            if upcoming != nil { next = time + 0.5 }
            return
        }
        if let head = heads[who] {
            acts[who] = .nod(plan(low: head.low, at: time))
        } else if let swim = swims[who] {
            // 摆几下，往前游出身子的一小截，再漂回来。
            acts[who] = .swim(Paddle(start: time, length: dice.between(2.2, 3.4), rate: dice.between(1.1, 1.6), sway: dice.between(0.3, 0.46),
                                     ahead: Double(swim.length) * dice.between(0.05, 0.10), from: spots[who].stroke))
        }
        last = who
        upcoming = pick(besides: who)
        warm(upcoming)
    }

    /// 挑下一只：没在动的、没被花掉或按着的，最好不是刚动过的那只。
    private func pick(besides busy: Int?) -> Int? {
        let free = heads.indices.filter { (heads[$0] != nil || swims[$0] != nil) && acts[$0] == nil && !away.contains($0) && $0 != busy }
        let fresh = free.filter { $0 != last }
        let pool = fresh.isEmpty ? free : fresh
        guard !pool.isEmpty else { return nil }
        return pool[min(Int(dice.next() * Double(pool.count)), pool.count - 1)]
    }

    /// 在后台先把这只头的几格照片读好。
    private func warm(_ index: Int?) {
        guard let index, let frame = heads[index]?.frames.first else { return }
        Task.detached(priority: .utility) { _ = Darkroom.photo(frame) }
    }

    /// 这一只羊要做的事，从 `time` 开始。
    private func plan(low: Bool, at time: Double) -> Nod {
        var keys: [(Double, Double)] = [(time, 0)]
        var at = time
        func go(_ seconds: Double, _ reach: Double) {
            at += seconds
            keys.append((at, reach))
        }
        /// 扯一口草、嚼一口：头稍微抬一下又回去。`rest` 是平时在哪头。
        func bite(from rest: Double, toward up: Double) {
            go(dice.between(0.22, 0.7), rest)
            go(0.14, rest + (up - rest) * dice.between(0.12, 0.2))
            go(0.2, rest)
        }
        if !low {
            // 低下头吃草，扯几口，抬起来。
            go(dice.between(0.55, 0.8), 1)
            for _ in 0..<Int(dice.between(1, 5)) { bite(from: 1, toward: 0) }
            go(dice.between(0.3, 1.2), 1)
            go(dice.between(0.55, 0.75), 0)
        } else if dice.next() < 0.55 {
            // 本来在吃草：抬起头看看你，再低下去。
            go(dice.between(0.5, 0.65), 1)
            go(dice.between(1.0, 2.4), 1)
            go(dice.between(0.6, 0.8), 0)
        } else {
            // 本来在吃草：嚼两口。
            for _ in 0..<Int(dice.between(2, 5)) { bite(from: 0, toward: 1) }
        }
        return Nod(keys: keys)
    }

    /// 正在做的事：羊点头，鱼摆尾。
    private enum Act {
        case nod(Nod), swim(Paddle)

        var end: Double {
            switch self {
            case .nod(let nod): nod.end
            case .swim(let paddle): paddle.end
            }
        }

        /// 这会儿在动就是 `time`；停着就是下一次开始动的时刻；后面不再动了是 nil。鱼的尾巴一直在摆。
        func moving(after time: Double) -> Double? {
            switch self {
            case .nod(let nod): nod.moving(after: time)
            case .swim: time
            }
        }
    }

    /// 一条鱼摆几下尾巴：很快摆起来，慢慢停下；往前游一小段，再漂回原处。
    private struct Paddle {
        var start: Double
        var length: Double
        /// 一秒摆几个来回。
        var rate: Double
        var sway = 0.0
        var ahead = 0.0
        /// 开始时是什么样子，接着它往下，不会跳一下。
        var from: Stroke

        var end: Double { start + length }

        func stroke(at time: Double) -> Stroke {
            func ease(_ x: Double) -> Double {
                let t = min(max(x, 0), 1)
                return t * t * (3 - 2 * t)
            }
            let u = (time - start) / length, left = 1 - ease(u / 0.5)
            return Stroke(beat: from.beat + rate * (time - start), sway: max(sway * ease(u / 0.16) * (1 - ease((u - 0.4) / 0.6)), from.sway * left),
                          bend: from.bend * left, ahead: ahead * (ease(u / 0.42) - ease((u - 0.42) / 0.58)) + from.ahead * left)
        }
    }

    /// 一只羊正在做的事：头在这些时刻挪到这些位置，中间平滑地过去，前后两个一样的就是停着。
    private struct Nod {
        var keys: [(time: Double, reach: Double)]

        var end: Double { keys[keys.count - 1].time }

        func reach(at time: Double) -> Double {
            for k in 1..<keys.count where time < keys[k].time {
                let a = keys[k - 1], b = keys[k]
                guard time > a.time else { return a.reach }
                let u = (time - a.time) / (b.time - a.time)
                return a.reach + (b.reach - a.reach) * u * u * (3 - 2 * u)
            }
            return keys[keys.count - 1].reach
        }

        /// 头这会儿在动就是 `time`；停着就是下一次开始动的时刻；后面不再动了是 nil。
        func moving(after time: Double) -> Double? {
            for k in 1..<keys.count where keys[k].time > time && keys[k].reach != keys[k - 1].reach {
                return max(keys[k - 1].time, time)
            }
            return nil
        }
    }
}
