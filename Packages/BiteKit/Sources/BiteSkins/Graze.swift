import BiteCore
import Foundation
import Observation

/// 草地上的羊闲着时自己动：隔三四秒有一只低下头吃草，扯几口，再抬起来；平时就在吃草的，抬起头来看看你，或者嚼两口。
/// 最多两只一起动，刚动过的那只不会接着又是它。花掉的、手指按着的不去动它（`away`）。
///
/// 只管每只羊的头挪到哪了（`Spot.reach`），`Board` 照着换照片（`Skin.head`）。时间由外面给（App 里是 `Pasture`），
/// 测试里一步一步往前算；骰子定好了种子。下一只是谁提前一会儿就定好，趁这会儿在后台把它头的那几格照片读好，
/// 动起来时不卡；动完了就扔掉，一直只留一两只的。
@MainActor @Observable public final class Graze {
    /// 一只羊的头这会儿挪到哪了：0 是平时那张照片，1 是另一头（低下去吃草，或者抬起来看你）。
    /// 每只单独一个：一帧里只有动了的那只重画，板子和别的羊都不重算。
    @MainActor @Observable public final class Spot {
        public internal(set) var reach = 0.0
    }

    /// 换了只数、换了皮肤时整个换掉，`Board` 读的是这个，跟着重画一次。
    private(set) var spots: [Spot] = []
    @ObservationIgnored private var heads: [Head?] = []
    /// 有会动的头（草地上的羊）。别的皮肤什么都不做，也不用叫醒。
    @ObservationIgnored private var grazes = false
    @ObservationIgnored private var acts: [Act?] = []
    @ObservationIgnored private var kind: (skin: SkinID, count: Int)?
    @ObservationIgnored private var dice = Dice(state: 0x6EA2E)
    /// 正看着：隔一会儿有一只动。不看了就不再有新的，正在动的很快回到平时的样子。
    @ObservationIgnored private var awake = false
    /// 下一只什么时候动、是谁，上一只是谁。
    @ObservationIgnored private var next = 0.0
    @ObservationIgnored private var upcoming: Int?
    @ObservationIgnored private var last: Int?
    /// 花掉的、手指按着的：不去动它们。
    @ObservationIgnored public var away: Set<Int> = []

    /// 一次最多几只一起动。
    static let together = 2

    public init() {}

    /// 草地上是这种皮肤的 `count` 只。和上次一样就接着动，变了就都回到平时的样子重新来。
    public func fill(_ skin: any Skin, count: Int) {
        guard kind?.skin != skin.id || kind?.count != count else { return }
        kind = (skin.id, count)
        heads = (0..<count).map { skin.head($0, of: count) }
        grazes = heads.contains { $0 != nil }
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
            guard acts[index] != nil else { continue }
            let reach = spots[index].reach
            acts[index] = reach > 0 ? Act(keys: [(time, reach), (time + 0.25 + 0.2 * reach, 0)]) : nil
        }
    }

    /// 算到 `time` 秒（一直往前走的时刻）。返回下一次要算的时刻：头正在动时就是 `time`，要一帧一帧算；
    /// 都停着时（低着头没在扯草、还没轮到下一只）是下一次动起来的时刻，这中间不用算；以后都不会再动了是 nil。
    @discardableResult
    public func step(to time: Double) -> Double? {
        if awake, grazes, time >= next { start(at: time) }
        var wake = awake && grazes ? next : Double.infinity
        for index in acts.indices {
            guard let act = acts[index] else { continue }
            show(index, act.reach(at: time))
            if time >= act.end {
                acts[index] = nil
                if let head = heads[index], upcoming != index { Darkroom.forget(head.frames) }
            } else {
                wake = min(wake, act.moving(after: time) ?? act.end)
            }
        }
        return wake.isFinite ? wake : nil
    }

    /// 第 `index` 只的头。不会动的（别的皮肤）是 nil。
    func spot(_ index: Int) -> Spot? {
        index < spots.count && heads[index] != nil ? spots[index] : nil
    }

    /// 都在平时的样子，也没有在动的。
    var still: Bool { acts.allSatisfy { $0 == nil } && spots.allSatisfy { $0.reach == 0 } }

    /// 头的位置变了才改，停着时不惊动画面。
    private func show(_ index: Int, _ reach: Double) {
        if spots[index].reach != reach { spots[index].reach = reach }
    }

    /// 轮到下一只了。已经有两只在动、轮到的那只刚被花掉或按着，就等一会儿再说。
    private func start(at time: Double) {
        next = time + dice.between(2.2, 4.5)
        guard acts.compactMap({ $0 }).count < Self.together else { return }
        guard let who = upcoming, acts[who] == nil, !away.contains(who), let head = heads[who] else {
            // 轮到的那只不在了：换一只，读好照片再动。一只都没有就照常等下一轮。
            upcoming = pick(besides: nil)
            warm(upcoming)
            if upcoming != nil { next = time + 0.5 }
            return
        }
        acts[who] = plan(low: head.low, at: time)
        last = who
        upcoming = pick(besides: who)
        warm(upcoming)
    }

    /// 挑下一只：没在动的、没被花掉或按着的，最好不是刚动过的那只。
    private func pick(besides busy: Int?) -> Int? {
        let free = heads.indices.filter { heads[$0] != nil && acts[$0] == nil && !away.contains($0) && $0 != busy }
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

    /// 这一只要做的事，从 `time` 开始。
    private func plan(low: Bool, at time: Double) -> Act {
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
        return Act(keys: keys)
    }

    /// 一只羊正在做的事：头在这些时刻挪到这些位置，中间平滑地过去，前后两个一样的就是停着。
    private struct Act {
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
