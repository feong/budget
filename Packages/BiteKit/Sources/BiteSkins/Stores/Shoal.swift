import CoreGraphics
import Foundation
import simd

/// 池塘里的鱼。鱼停不住：刚打开存放处的一会儿，各自慢悠悠地游，快到岸就拐弯，挨近了就错开；
/// 看久了都歇下来，隔一会儿才有一条游一小段，不用一直一帧一帧地算。手机一斜，都往低的那边游；摇一摇，吓得四处乱窜。
///
/// 坐标是存放处画布上的点，从正上方看，横竖一样。朝向 0 是朝右，顺时针为正。
struct Shoal {
    struct Fish {
        var at: SIMD2<Double>
        var heading: Double
        /// 每秒往前几点，每秒转几弧度。
        var speed = 0.0
        var turning = 0.0
        /// 尾巴摆了几个来回，这会儿摆多大。
        var beat: Double
        var sway = 0.0
        /// 这会儿想游多快、往哪边慢慢拐，再过多久换个主意。
        var cruise = 0.0
        var veer = 0.0
        var mood = 0.0
        /// 吓着的劲还有几秒，往哪边窜；再过多久才吓着（一池鱼不是一齐蹿的）。
        var fright = 0.0
        var flee = 0.0
        var startle: Double?
    }

    /// 一小步多长，秒。
    static let step = 1.0 / 120
    /// 一条鱼多长，画出来的点（`KoiSkin` 的单独一条）。
    static let length = 72.0 / 60 * Double(Heap.size)
    /// 身子正中能到的地方，和角上的圆弧。
    static let bank = Heap.pond
    static let bend = 62.0
    /// 慢悠悠地游，每秒几点；吓着了窜多快。
    static let stroll = 13.0...25.0
    static let bolt = 190.0
    static let scare = 0.7
    /// 手机斜过多少（g，sin 12°）鱼才觉得。
    static let footing = sin(12 * Double.pi / 180)
    /// 打开以后热闹多久，然后慢慢歇下来，秒。
    static let lively = 26.0
    /// 一秒最多转几弧度，平时、吓着时。
    static let agile = 1.7, frantic = 8.0

    private(set) var fish: [Fish] = []
    /// 正看着存放处。
    private(set) var watched = false
    /// 看了多久没有动静了。
    private var calm = 0.0
    /// 都歇着时，离下一条自己游起来还有多久。
    private var idle = 0.0
    private var lean: SIMD3<Double>?
    private var level: Double?
    private var dice: Dice

    init(places: [Heap.Place]) {
        dice = Dice(state: 0xF15A &+ UInt64(places.count))
        herd(places)
    }

    /// 池塘里换成这么多条：多出来的从码好的位置开始游，原来的还在它们游到的地方；少了就去掉后面的。
    mutating func herd(_ places: [Heap.Place]) {
        if places.count < fish.count { fish.removeLast(fish.count - places.count) }
        for index in fish.count..<places.count {
            let place = places[index]
            fish.append(Fish(at: SIMD2(Double(place.center.x), Double(place.center.y)), heading: place.turn * .pi / 180, beat: dice.next()))
        }
    }

    /// 打开存放处了：都游起来，有先有后。
    mutating func look() {
        watched = true
        lean = nil
        level = nil
        calm = 0
        idle = dice.between(0.4, 1.2)
        for index in fish.indices { fish[index].mood = dice.between(0, 0.9) }
    }

    /// 不看了：都慢慢停下来。
    mutating func leave() {
        watched = false
        for index in fish.indices {
            fish[index].cruise = 0
            fish[index].veer = 0
            fish[index].startle = nil
            fish[index].fright = 0
        }
    }

    /// 这一帧手机怎么样，参数同 `Jostle.step`。返回往哪边低（g，存放处的坐标），和手机晃的那一下。
    /// 往旁边斜照实算；前后看比平常拿着时多斜了多少：每个人拿手机仰的角度都不一样。
    mutating func sense(pull: SIMD2<Double>, press: Double, shake: SIMD2<Double>, over elapsed: Double) -> (downhill: SIMD2<Double>, kick: SIMD2<Double>) {
        let now = SIMD3(pull.x - shake.x, pull.y - shake.y, press)
        var lean = self.lean ?? now
        lean += (now - lean) * (1 - exp(-elapsed / 0.08))
        self.lean = lean
        guard watched else { return (.zero, .zero) }
        var level = self.level ?? min(max(lean.y, 0.2), 1)
        if abs(lean.y - level) < Self.footing { level += (lean.y - level) * min(elapsed / 1.2, 1) }
        self.level = level
        return (SIMD2(lean.x, lean.y - level), shake)
    }

    /// 每一帧想一想：吓着了没有，热闹够了没有，都歇着时该不该有一条游两下。都停着、也没有新的动静时返回 false，就不用算。
    mutating func mind(downhill: SIMD2<Double>, kick: SIMD2<Double>, over elapsed: Double) -> Bool {
        guard watched, !fish.isEmpty else { return false }
        var stirred = false
        let shock = simd_length(kick)
        if shock > 0.75 {
            for index in fish.indices where fish[index].startle == nil && fish[index].fright < Self.scare * 0.35 {
                fish[index].startle = dice.between(0, 0.14)
                fish[index].flee = atan2(kick.y, kick.x) + dice.between(-1.3, 1.3)
            }
            stirred = true
        }
        if stirred || simd_length(downhill) > Self.footing { calm = 0 } else { calm += elapsed }
        // 一条一条地换主意：热闹的时候多半接着游，歇下来以后就停着。
        let busy = calm < Self.lively
        for index in fish.indices {
            fish[index].mood -= elapsed
            guard fish[index].mood <= 0 else { continue }
            if busy, dice.next() < 0.86 {
                fish[index].cruise = dice.between(Self.stroll.lowerBound, Self.stroll.upperBound)
                fish[index].veer = dice.between(-0.55, 0.55)
                fish[index].mood = dice.between(1.6, 4.6)
            } else {
                fish[index].cruise = 0
                fish[index].veer = 0
                fish[index].mood = busy ? dice.between(0.6, 1.8) : 1e9
            }
        }
        // 都停稳了才数下一条：一次只有一条在游，中间真的歇一会儿。
        if !busy, quiet {
            idle -= elapsed
            if idle <= 0 {
                let who = min(Int(dice.next() * Double(fish.count)), fish.count - 1)
                fish[who].cruise = dice.between(Self.stroll.lowerBound, Self.stroll.upperBound)
                fish[who].veer = dice.between(-0.5, 0.5)
                fish[who].mood = dice.between(2.6, 4.8)
                idle = dice.between(1.6, 4.0)
            }
        }
        return stirred || !quiet
    }

    /// 往前走一小步（`step`）。`downhill` 是 `sense` 算出来的。
    mutating func advance(downhill: SIMD2<Double>) {
        let h = Self.step, steep = simd_length(downhill)
        let slope: Double? = watched && steep > Self.footing ? atan2(downhill.y, downhill.x) : nil
        for index in fish.indices {
            var one = fish[index]
            if let wait = one.startle {
                one.startle = wait <= 0 ? nil : wait - h
                if wait <= 0 { one.fright = Self.scare }
            }
            let ahead = SIMD2(cos(one.heading), sin(one.heading)), right = SIMD2(-ahead.y, ahead.x)
            var want = one.veer, pace = one.cruise, most = Self.agile
            if let slope {
                // 低的那边：转过去，快快地游；到了那头的岸边就在那里转悠。
                want = Self.turn(from: one.heading, to: slope) * 2.4
                pace = max(pace, min(30 + 60 * steep, 74))
            }
            if one.fright > 0 {
                want = Self.turn(from: one.heading, to: one.flee) * 9
                pace = Self.bolt * (one.fright / Self.scare)
                most = Self.frantic
                one.fright = max(one.fright - h, 0)
            }
            // 前面快到岸了：往池塘里面拐，越近拐得越急。
            let probe = one.at + ahead * (Self.length * 0.30 + max(one.speed, 6) * 0.9), out = Self.beyond(probe)
            if out > 0, pace > 0 {
                let home = SIMD2(Double(Self.bank.midX), Double(Self.bank.midY)) - one.at
                want += (simd_dot(home, right) >= 0 ? 1 : -1) * min(0.5 + out * 0.10, 3.2)
                most = max(most, 2.4)
            }
            // 挨着的错开：谁在旁边、在前面，就往另一边拐一点，也慢一点。
            for other in fish.indices where other != index {
                let apart = fish[other].at - one.at, far = simd_length(apart), reach = Self.length * 0.62
                guard far < reach, far > 0.01 else { continue }
                let front = simd_dot(apart, ahead) / far, side = simd_dot(apart, right) / far
                guard front > -0.3 else { continue }
                want -= (side >= 0 ? 1 : -1) * (1 - far / reach) * 1.5
                if pace > 0, one.fright == 0 { pace *= 1 - 0.35 * (1 - far / reach) * max(front, 0) }
            }
            want = min(max(want, -most), most)
            // 停着的鱼转不动身子，正要游起来的转得动一点。
            want *= min((pace > 0 ? 0.12 : 0) + one.speed / 12, 1)
            one.turning += (want - one.turning) * min(h / (one.fright > 0 ? 0.05 : 0.22), 1)
            one.heading += one.turning * h
            // 不看了停得快一点。
            one.speed += (pace - one.speed) * min(h / (one.fright > 0 ? 0.06 : pace > one.speed ? 0.45 : watched ? 0.8 : 0.35), 1)
            one.at += SIMD2(cos(one.heading), sin(one.heading)) * (one.speed * h)
            one.at = Self.inside(one.at)
            // 游得越快摆得越勤、越大；停在水里也轻轻摆着，不看了才停。
            let hover = watched && calm < Self.lively ? 0.10 : 0
            let sway = pace < 0.5 && one.speed < 1.5 ? hover : min(0.16 + one.speed / 85, 1)
            one.sway += (sway - one.sway) * min(h / 0.3, 1)
            if one.sway < 0.004, sway == 0 { one.sway = 0 }
            one.beat += h * (0.55 + one.speed / 24)
            fish[index] = one
        }
    }

    /// 都停住了。
    var quiet: Bool {
        fish.allSatisfy { $0.speed < 0.6 && $0.sway == 0 && $0.startle == nil && $0.fright == 0 && $0.cruise == 0 && abs($0.turning) < 0.02 }
    }

    /// 站住：速度归零，下一次从停着开始。
    mutating func halt() {
        for index in fish.indices {
            fish[index].speed = 0
            fish[index].turning = 0
        }
    }

    /// 第 `index` 条画在哪、怎么画。拐弯的时候身子跟着弯过去。
    func pose(_ index: Int) -> Jostle.Pose {
        let one = fish[index], bend = one.turning / max(one.speed, 16) * Self.length
        return Jostle.Pose(center: CGPoint(x: one.at.x, y: one.at.y), turn: one.heading * 180 / .pi,
                           stroke: Stroke(beat: one.beat, sway: one.sway, bend: min(max(bend, -0.95), 0.95)))
    }

    /// 从朝着 `from` 转到朝着 `to`，近的那边要转多少。
    static func turn(from: Double, to: Double) -> Double {
        let turn = (to - from).truncatingRemainder(dividingBy: 2 * .pi)
        return turn > .pi ? turn - 2 * .pi : turn < -.pi ? turn + 2 * .pi : turn
    }

    /// 出了身子正中能到的地方多远，在里面是负的。
    static func beyond(_ at: SIMD2<Double>) -> Double {
        let q = SIMD2(abs(at.x - Double(bank.midX)) - Double(bank.width) / 2, abs(at.y - Double(bank.midY)) - Double(bank.height) / 2) + bend
        return min(max(q.x, q.y), 0) + hypot(max(q.x, 0), max(q.y, 0)) - bend
    }

    /// 拦在岸里面。
    static func inside(_ at: SIMD2<Double>) -> SIMD2<Double> {
        let out = beyond(at)
        guard out > 0 else { return at }
        // 往里推：朝着最近的岸的反方向。
        let e = 0.01, normal = SIMD2(beyond(at + SIMD2(e, 0)) - beyond(at - SIMD2(e, 0)), beyond(at + SIMD2(0, e)) - beyond(at - SIMD2(0, e))) / (2 * e)
        return at - normal * out
    }
}
