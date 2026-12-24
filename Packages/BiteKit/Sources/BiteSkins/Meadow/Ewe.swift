import BiteCore
import CoreGraphics
import Foundation
import simd

/// 草地上的一只羊。总在动：走两步，低头吃几口，抬头看看，蹦一下，耳朵抖一抖，尾巴摇一摇，最安静的时候身子也跟着喘气一鼓一鼓。
///
/// 位置记的是身子正中底下、脚踩着的那一点，用它住的那一页自己的坐标：左上角是原点，y 往下，和手指的坐标一样。
/// 朝向 0 是朝右，往画面深处（屏幕上往上）转为正。镜头斜着看，往深处走 1，屏幕上只往上走 `slant`。
/// 走多快、离多远都按它自己的单位算（身子连头大约 50），乘上 `size` 才是点。
struct Ewe {
    enum Act: Equatable {
        /// 自在地待着，在做什么看 `mood`。
        case roam
        /// 花掉了：一跃而起，跑出画面。
        case bolt
        /// 跑没影了，看不见。放回来时从跑出去的那边回来。
        case gone
        /// 跑回原来站的地方。
        case back
        /// 换一页：存下的往下跑进存放处，取回来的跑回那一天。
        case rush
    }

    enum Mood: Equatable {
        /// 往 `goal` 走。
        case walk
        /// 低头吃草，吃几口往前挪一步。
        case graze
        /// 站着抬头张望，嘴里嚼着。
        case look
        /// 撒欢：连着蹦几下。
        case hop
        /// 趴着睡。天还没亮的那几天。
        case nap
    }

    /// 镜头仰角 38° 的正弦、余弦，和影棚里拍的一样。
    static let slant = sin(38 * Double.pi / 180), upright = cos(38 * Double.pi / 180)
    /// 身子占地：前后各一个圆，圆心离正中多远，半径多大。身子正中离地多高，趴下时低多少。
    static let half = 9.0, girth = 13.0, tall = 21.5, low = 10.6
    /// 蹦起来落得多快。
    static let gravity = 460.0

    var home: Wild.Home
    var tag: Wild.Tag?
    /// 哪一只，0 到 1：各有各的节奏。
    var odd: Double
    /// 一单位几点。
    var size: Double
    var at: SIMD2<Double>
    var heading: Double
    /// 每秒走几单位，每秒转几弧度。
    var speed = 0.0
    var turning = 0.0

    var act = Act.roam
    /// 这件事做了几秒，负的是还要等几秒才开始。
    var age = 0.0
    var mood = Mood.walk
    /// 现在这样还要多久。
    var left = 0.0
    var seen = 1.0

    /// 想去哪，走着去的时候一秒几单位。
    var goal: SIMD2<Double>
    var cruise = 15.0
    /// 看好的方向：往要去的地方，绕开别的羊。再过多久重新看一遍。
    var course: Double
    var glance = 0.0
    /// 正从字、按钮底下让出来，`goal` 是最近的空地方。过这么久还没出去，就再挑一处。
    var leaving = false
    var rethink = 0.0
    /// 正前面堵不堵，0 到 1。
    var crowd = 0.0
    /// 花掉以前站在哪，放回来时跑回这里。
    var den: SIMD2<Double>

    /// 腿迈到一圈的几成，这会儿脚下动得多快。
    private(set) var stride: Double
    private(set) var pacing = 0.0
    /// 头低下去几成（0 抬着，1 吃草，负的是抬得更高），左右扭多少，趴下去几成。
    private(set) var nod: Spring
    private(set) var turn = Spring()
    private(set) var lying = Spring()
    /// 离地多高，往上多快。
    private(set) var lift = 0.0
    private(set) var rising = 0.0
    /// 还要蹦几下。
    var hops = 0
    /// 两只耳朵再过几秒抖一下（负的是正抖着），尾巴还要摇几秒。
    private(set) var twitch: SIMD2<Double>
    var wagging = 0.0
    /// 吃草时再过几秒往前挪一步（负的是正挪着），头偏向哪边。
    var nibble = 1.0
    var lean = 0.0
    /// 被叫醒了抬头看几秒；抖一抖身上的毛还要几秒。
    var peek = 0.0
    var shake = 0.0
    /// 吓着了还有几秒的劲，往哪边跑；再过多久才吓着。
    var fright = 0.0
    var flee = 0.0
    var startle: Double?

    /// 跟着目标走、不冲过头的一个数。
    struct Spring {
        var value = 0.0
        var velocity = 0.0

        /// `quick` 越大到得越快，差不多 4 / quick 秒到。
        mutating func go(to target: Double, quick: Double, over h: Double) {
            velocity += (quick * quick * (target - value) - 2 * quick * velocity) * h
            value += velocity * h
        }
    }

    /// 这一步想怎样。
    struct Will {
        /// 朝哪边，走多快，一秒最多转多少，多久提起、放下速度。要刹得比提速快时另给 `brake`。
        var way: Double
        var pace = 0.0
        var agile = 1.5
        var hurry = 0.35
        var brake = Double.infinity
        var nod = 0.0
        var turn = 0.0
        var lying = 0.0
        /// 头动得多快。
        var quick = 7.0
    }

    init(home: Wild.Home, tag: Wild.Tag?, size: Double, at: SIMD2<Double>, heading: Double, dice: inout Dice) {
        self.home = home
        self.tag = tag
        self.size = size
        self.at = at
        self.heading = heading
        odd = dice.next()
        goal = at
        course = heading
        den = at
        stride = dice.next()
        nod = Spring()
        twitch = SIMD2(dice.between(0.3, 4), dice.between(0.3, 4))
    }

    /// 地上往前的方向，y 往画面深处。
    var ahead: SIMD2<Double> { SIMD2(cos(heading), sin(heading)) }
    /// 手指点得到：没被花掉。
    var alive: Bool { act != .bolt && act != .gone }
    /// 离了地。
    var aloft: Bool { lift > 0.01 || rising > 0 }

    /// 屏幕上隔这么多点，地上隔几点；反过来。
    static func ground(_ gap: SIMD2<Double>) -> SIMD2<Double> { SIMD2(gap.x, -gap.y / slant) }
    static func screen(_ gap: SIMD2<Double>) -> SIMD2<Double> { SIMD2(gap.x, -gap.y * slant) }

    /// 身子前后两个圆的圆心，那一页的坐标。
    var ends: (front: SIMD2<Double>, rear: SIMD2<Double>) {
        let out = Self.screen(ahead) * (Self.half * size)
        return (at + out, at - out)
    }

    /// 身子正中在画面上哪里。
    var middle: SIMD2<Double> { at - SIMD2(0, (Self.tall - Self.low * lying.value + lift) * Self.upright * size) }

    /// 手指离它多远：身子和头那一块里面不到 1，越往外越大。
    func reach(to point: SIMD2<Double>) -> Double {
        func far(_ middle: SIMD2<Double>, _ wide: Double, _ high: Double) -> Double {
            // 手指粗，再小的羊四周也多给一点。
            simd_length((point - middle) / SIMD2(max(wide * size + 6, 26), max(high * size + 6, 24)))
        }
        let nose = middle + Self.screen(ahead) * (19 * size) + SIMD2(0, (nod.value > 0 ? 13 * nod.value : 0) - 6) * size
        return min(far(middle, 25, 19), far(nose, 11, 12))
    }

    /// 从朝着 `from` 转到朝着 `to`，近的那边要转多少。
    static func turn(from: Double, to: Double) -> Double { Carp.turn(from: from, to: to) }

    /// 整只搬到别处，姿势不变。
    mutating func move(by shift: SIMD2<Double>) {
        at += shift
        goal += shift
        den += shift
    }

    mutating func leap(_ high: Double) { rising = (2 * Self.gravity * high).squareRoot() }

    /// 直接就是这个样子，不用慢慢变过去。
    mutating func pose(nod: Double, turn: Double = 0, lying: Double = 0) {
        self.nod = Spring(value: nod)
        self.turn = Spring(value: turn)
        self.lying = Spring(value: lying)
        (lift, rising, speed, turning, pacing) = (0, 0, 0, 0, 0)
    }

    // MARK: 往前走一步

    /// 身子照着想的做：转过去，迈腿，低头抬头，蹦起来落下去。
    mutating func go(_ will: Will, over h: Double, time: Double, dice: inout Dice) {
        let want = Self.turn(from: heading, to: will.way)
        // 离了地就转不动了。
        let rate = aloft ? 0 : min(max(want * (will.agile > 4 ? 7 : 2.4), -will.agile), will.agile)
        turning += (rate - turning) * min(h / (will.agile > 4 ? 0.05 : 0.16), 1)
        heading += turning * h
        if !aloft { speed += (will.pace - speed) * min(h / (will.pace < speed ? min(will.hurry, will.brake) : will.hurry), 1) }
        at += Self.screen(ahead) * (speed * size * h)
        // 在原地转身，脚也要跟着挪。
        pacing += (speed + abs(turning) * 7 - pacing) * min(h / 0.10, 1)
        if !aloft { stride = (stride + pacing / gait.long * h).truncatingRemainder(dividingBy: 1) }

        rising -= Self.gravity * h
        lift += rising * h
        if lift <= 0 { (lift, rising) = (0, 0) }

        var head = will.nod, side = will.turn
        if shake > 0 {
            // 抖毛：头左右甩，越甩越小。
            shake -= h
            side += 0.42 * sin(2 * .pi * 6.5 * shake) * min(shake * 3, 1)
            head -= 0.1
        }
        // 走一步点一下头。
        head += 0.05 * sin(4 * .pi * stride + 1) * going
        nod.go(to: head, quick: shake > 0 ? 24 : will.quick, over: h)
        turn.go(to: side, quick: shake > 0 ? 30 : will.quick, over: h)
        lying.go(to: will.lying, quick: will.lying > 0.5 ? 6 : 11, over: h)
        for ear in 0..<2 {
            twitch[ear] -= h
            if twitch[ear] < -Self.flick { twitch[ear] = dice.between(0.8, lying.value > 0.5 ? 6 : 4.2) }
        }
        wagging = max(wagging - h, 0)
        nibble -= h
        peek = max(peek - h, 0)
    }

    /// 耳朵抖一下多久。
    private static let flick = 0.26

    /// 迈着步子，不是站着：0 到 1。
    private var going: Double { Self.smooth((pacing - 0.6) / 6) }

    /// 这个速度下怎么迈腿：小跑几成、撒开跑几成，脚前后各伸多远，一步里踩在地上几成，一圈走多远。
    private var gait: (trot: Double, gallop: Double, far: Double, down: Double, long: Double) {
        let trot = Self.smooth((pacing - 26) / 34), gallop = Self.smooth((pacing - 85) / 60)
        let far = 4.4 + 1.1 * trot + 2.2 * gallop, down = 0.62 - 0.16 * trot - 0.12 * gallop
        // 脚踩着地的时候，身子往前走多少，脚往后退多少，不打滑。跑得太快时一秒最多四步多，再快就看不清了。
        return (trot, gallop, far, down, max(2 * far * max(going, 0.25) / down, pacing / 4.6))
    }

    static func smooth(_ x: Double) -> Double {
        let t = min(max(x, 0), 1)
        return t * t * (3 - 2 * t)
    }

    /// 画出来的样子：脚踩在屏幕上 `point`，有 `seen` 那么实。
    func drawn(at point: SIMD2<Double>, seen: Double, time: Double) -> MeadowPaint.Sheep {
        let gait = gait, going = going, air = Self.smooth(lift / 5), lying = min(max(lying.value, 0), 1.1)
        /// 四条腿错开多少：走的时候一条一条地迈，小跑时斜对着的两条一起，撒开跑时后面两条一起蹬、前面两条一起落。
        let walk = SIMD4(0, 0.5, 0.25, 0.75), trot = SIMD4(0, 0.5, 0.5, 1), run = SIMD4(0, 0.10, 0.45, 0.55)
        let apart = (walk + (trot - walk) * gait.trot) * (1 - gait.gallop) + run * gait.gallop
        // 蹦在空中时，前腿往前伸，后腿往后蹬。
        let spread = SIMD4(-5.0, -4.4, 4.6, 5.2), tuck = SIMD4(1.2, 1.6, 3.2, 2.6)
        var swing = SIMD4<Double>.zero, raise = SIMD4<Double>.zero
        for leg in 0..<4 {
            let t = (stride + apart[leg]).truncatingRemainder(dividingBy: 1)
            var step = 0.0, high = 0.0
            if t < gait.down {
                step = 1 - 2 * t / gait.down
            } else {
                let u = (t - gait.down) / (1 - gait.down)
                step = -1 + 2 * Self.smooth(u)
                high = sin(.pi * u) * (2.1 + 1.5 * gait.trot)
            }
            swing[leg] = (step * gait.far * going) * (1 - air) + spread[leg] * air
            // 趴下时脚还踩在原处，身子低下来。
            raise[leg] = high * going * (1 - air) + tuck[leg] * air + Self.low * lying
        }
        let beat = 2 * .pi * stride
        let bob = going * (0.35 * sin(2 * beat) * (1 - gait.trot) + 1.2 * abs(sin(beat)) * gait.trot * (1 - gait.gallop))
            + gait.gallop * going * 5 * max(sin(beat), 0) * (1 - air)
        let tip = gait.gallop * going * 0.12 * sin(beat + 0.9) * (1 - air) + air * min(max(rising / 900, -0.16), 0.16)
        let breath = (lying > 0.5 ? 0.020 : 0.009) * sin(2 * .pi * ((lying > 0.5 ? 0.24 : 0.42) * time + odd))
        func ear(_ left: Double) -> Double { left < 0 ? sin(.pi * min(-left / Self.flick, 1)) * 1.15 : 0 }
        // 跑起来耳朵往后贴。
        let back = 0.5 * gait.gallop + 0.22 * lying
        var sheep = MeadowPaint.Sheep(at: SIMD2(Float(point.x), Float(point.y)), size: Float(size), heading: Float(heading))
        sheep.lift = Float(lift + bob - Self.low * lying)
        sheep.pitch = Float(tip)
        sheep.turn = Float(turn.value)
        sheep.nod = Float(nod.value)
        sheep.ears = SIMD2(Float(ear(twitch.x) + back), Float(ear(twitch.y) + back))
        sheep.wag = Float(sin(2 * .pi * (5.2 * time + odd)) * min(wagging * 4, 1) + 0.18 * sin(2 * .pi * (0.31 * time + odd)))
        sheep.puff = Float(breath)
        sheep.seen = Float(seen)
        sheep.odd = Float(odd)
        sheep.swing = SIMD4<Float>(swing)
        sheep.raise = SIMD4<Float>(raise)
        return sheep
    }
}
