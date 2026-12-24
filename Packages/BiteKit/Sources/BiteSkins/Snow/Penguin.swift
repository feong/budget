import BiteCore
import CoreGraphics
import Foundation
import simd

/// 雪地上的一只企鹅。总在动：摇摇摆摆地走两步，停下来东张西望，低头理毛，扇两下翅膀，时不时扑倒，肚皮贴着雪滑一段；最安静的时候身子也左右晃着。
///
/// 位置记的是脚踩着的那一点，用它住的那一页自己的坐标：左上角是原点，y 往下，和手指的坐标一样。
/// 朝向 0 是朝右，往画面深处（屏幕上往上）转为正。镜头从斜上方看，往深处走 1，屏幕上只往上走 `slant`；高 1，屏幕上高 `upright`。
/// 走多快、离多远都按它自己的单位算（站着高 100），乘上 `size` 才是点。
struct Penguin: Dweller {
    enum Mood: Equatable {
        /// 往 `goal` 走。
        case walk
        /// 站着东张西望。
        case look
        /// 低头理胸口的毛。
        case preen
        /// 伸直了扇翅膀。
        case stretch
        /// 扑倒，肚皮贴着雪滑一段，再站起来。
        case glide
        /// 低着头站着睡。还没轮到的那几天。
        case sleep
    }

    typealias Spring = Ewe.Spring

    static let slant = Ewe.slant, upright = Ewe.upright
    /// 在屏幕上从头到脚多高、半边多宽。
    static let tall = 84.0, half = 23.0
    /// 蹦起来落得多快。
    static let gravity = 620.0

    var home: Wild.Home
    var tag: Wild.Tag?
    var act = Wild.Act.roam
    var age = 0.0
    var at: SIMD2<Double>
    var goal: SIMD2<Double>
    var den: SIMD2<Double>
    /// 这会儿一单位几点；在它住的那一页上该是几点。去另一页的路上才不一样。
    var size: Double
    var whole: Double
    var seen = 1.0
    /// 哪一只，0 到 1：各有各的节奏。
    var odd: Double

    var mood = Mood.look
    /// 现在这样还要多久。
    var left = 0.0
    var heading: Double
    /// 每秒走几单位，每秒转几弧度；走着去的时候一秒几单位。
    var speed = 0.0
    var turning = 0.0
    var cruise = 13.0
    /// 看好的方向：往要去的地方，绕开别的。再过多久重新看一遍。正前面堵不堵，0 到 1。
    var course: Double
    var glance = 0.0
    var crowd = 0.0
    /// 正从字、按钮底下让出来。过这么久还没出去，就再挑一处。
    var leaving = false
    var rethink = 0.0
    /// 花掉时往哪边滑。
    var flee = 0.0
    /// 这会儿想看哪边（相对身子），多久换一次。
    var gaze = 0.0
    var blink = 0.0

    /// 扭头、低头、张翅膀、前倾、蹲、趴下，都是慢慢过去的。
    private(set) var look = Spring(), nod = Spring(), flap = Spring(value: 0.02), lean = Spring(), squat = Spring(), slide = Spring()
    /// 步子走到哪（弧度，半圈一步），这会儿脚下动得多快。
    private(set) var stride: Double
    private(set) var pacing = 0.0
    /// 离地多高，往上多快；还要蹦几下。
    private(set) var lift = 0.0
    private(set) var rising = 0.0
    var hops = 0
    /// 再过多久轮到它蹦（点一下存放处，一圈一圈传过去）、醒过来。
    var cue: Double?
    /// 身上落着多少雪；抖一抖还要几秒。
    var snow = 0.0
    var shake = 0.0
    /// 挤在存放处那一团里的第几个位置；绕着外面溜达还要几秒，走到哪个方向了。
    var pad: Int?
    var outing = 0.0
    var bearing = 0.0
    var peek = Wild.Peek()
    /// 上一截滑痕画到哪了；那里压得多深：刚落下浅，滑稳了才深。
    var trail: SIMD2<Double>?
    var pressed = 0.0

    /// 这一步想怎样。
    struct Will {
        /// 朝哪边，走多快；往旁边挪着小碎步（不转身），每秒几单位。
        var way: Double
        var pace = 0.0
        var shuffle = SIMD2<Double>.zero
        /// 一秒最多转多少，多久提起、放下速度。
        var agile = 2.2
        var hurry = 0.3
        var look = 0.0
        var nod = 0.0
        var flap = 0.02
        var lean = 0.0
        var squat = 0.0
        var slide = 0.0
        /// 头、翅膀动得多快；趴下、站起来多快。
        var quick = 7.0
        var drop = 10.0
    }

    init(home: Wild.Home, at: SIMD2<Double>, size: Double, heading: Double, dice: inout Dice) {
        (self.home, self.at, self.size, self.heading) = (home, at, size, heading)
        (goal, den, whole, course) = (at, at, size, heading)
        odd = dice.next()
        stride = dice.between(0, 2 * .pi)
        blink = dice.between(0.4, 2.4)
        gaze = dice.between(-0.6, 0.6)
    }

    /// 地上往前的方向，y 往画面深处。
    var ahead: SIMD2<Double> { SIMD2(cos(heading), sin(heading)) }
    /// 屏幕上隔这么多点，地上隔几点；反过来。
    static func ground(_ gap: SIMD2<Double>) -> SIMD2<Double> { Ewe.ground(gap) }
    static func screen(_ gap: SIMD2<Double>) -> SIMD2<Double> { Ewe.screen(gap) }
    static func turn(from: Double, to: Double) -> Double { Ewe.turn(from: from, to: to) }

    var aloft: Bool { lift > 0.01 || rising > 0 }
    /// 趴着。
    var prone: Bool { slide.value > 0.5 }

    var near: Double { at.y }
    /// 看得见的正中。
    var middle: SIMD2<Double> { at - SIMD2(0, (36 - 22 * min(max(slide.value, 0), 1) + lift * Self.upright) * size) }

    var hidden: Double { 90 * size }

    func reach(to point: SIMD2<Double>) -> Double {
        // 手指粗，再小的四周也多给一点。
        let away = point - middle, flat = min(max(slide.value, 0), 1)
        return simd_length(away / SIMD2(max((26 + 16 * flat) * size + 6, 26), max((44 - 20 * flat) * size + 6, 26)))
    }

    /// 两只隔几个「刚好挨着」，照屏幕上看的算：前面的挡住后面的太多，看不清，也点不着。
    static func gap(_ away: SIMD2<Double>, _ one: Double, _ other: Double) -> Double { simd_length(away / ((one + other) * SIMD2(21.5, 25))) }

    mutating func leap(_ high: Double) { rising = (2 * Self.gravity * high).squareRoot() }

    /// 直接就是这个样子，不用慢慢变过去。
    mutating func pose(look: Double = 0, nod: Double = 0, slide: Double = 0) {
        (self.look, self.nod, self.slide) = (Spring(value: look), Spring(value: nod), Spring(value: slide))
        (flap, lean, squat) = (Spring(value: slide > 0.5 ? 0.6 : 0.02), Spring(), Spring())
        (lift, rising, speed, turning, pacing, hops, shake, cue, trail) = (0, 0, 0, 0, 0, 0, 0, nil, nil)
    }

    // MARK: 往前走一步

    /// 身子照着想的做：转过去，迈步，扭头，张翅膀，扑倒，站起来，蹦起来落下去。
    mutating func go(_ will: Will, over h: Double) {
        // 离了地就转不动了；趴着只能慢慢拐。
        let agile = prone ? min(will.agile, 2.4) : will.agile, rate = min(max(Self.turn(from: heading, to: will.way) * 4, -agile), agile)
        turning += ((aloft && !prone ? turning * 0.98 : rate) - turning) * min(h / 0.12, 1)
        heading += turning * h
        speed += (will.pace - speed) * min(h / will.hurry, 1)
        at += (Self.screen(ahead) * speed + Self.screen(will.shuffle)) * size * h
        // 在原地转身、往旁边挪，脚也要跟着动。走得快步子就大。
        pacing += ((prone ? 0 : speed + simd_length(will.shuffle) + abs(turning) * 7) - pacing) * min(h / 0.10, 1)
        if !aloft { stride += .pi * pacing / (9.5 + 0.2 * pacing) * h }

        rising -= Self.gravity * h
        lift += rising * h
        if lift <= 0 { (lift, rising) = (0, 0) }

        var side = will.look, wing = will.flap
        if shake > 0 {
            // 抖雪：头和身子左右甩，越甩越小。
            shake -= h
            side += 0.5 * sin(2 * .pi * 6 * shake) * min(shake * 3, 1)
            wing += 0.25 * min(shake * 3, 1)
        }
        // 走着的时候翅膀架开一点。
        wing += 0.13 * going
        look.go(to: side, quick: shake > 0 ? 28 : will.quick, over: h)
        nod.go(to: will.nod, quick: will.quick, over: h)
        flap.go(to: wing, quick: max(will.quick * 1.6, 12), over: h)
        lean.go(to: will.lean, quick: 9, over: h)
        squat.go(to: will.squat, quick: 16, over: h)
        slide.go(to: will.slide, quick: will.drop, over: h)
    }

    /// 迈着步子，不是站着：0 到 1。
    var going: Double { Ewe.smooth((pacing - 0.6) / 5) }

    /// 画出来的样子：脚踩在屏幕上 `point`，有 `seen` 那么实，那天有多黑。
    func drawn(at point: SIMD2<Double>, seen: Double, dusk: Double, time: Double) -> SnowPaint.Bird {
        let flat = min(max(slide.value, 0), 1), still = (1 - going) * (1 - flat)
        var bird = SnowPaint.Bird(at: SIMD2<Float>(point), size: Float(size), heading: Float(heading + 0.09 * cos(stride) * going))
        // 站着也左右晃，像在倒脚；走起来一步一摇。
        let sway = 0.026 * sin(2 * .pi * (0.27 + 0.1 * odd) * time + odd * 40)
        let judder = shake > 0 ? 0.07 * sin(2 * .pi * 6 * shake + 0.6) * min(shake * 3, 1) : 0
        bird.roll = Float(0.105 * sin(stride) * going + sway * still + judder)
        bird.stride = Float(sin(stride) * going)
        bird.hop = Float(lift + 1.1 * abs(cos(stride)) * going)
        bird.lean = Float(lean.value + 0.04 * going)
        bird.look = Float(look.value + 0.07 * sin(stride * 0.5) * going)
        bird.nod = Float(nod.value + 0.012 * sin(2 * .pi * 0.42 * time + odd * 30))
        bird.flap = Float(max(flap.value + 0.03 * sin(stride) * going, -0.06))
        bird.slide = Float(flat)
        bird.squat = Float(min(max(squat.value, -0.3), 1.2))
        bird.seen = Float(seen)
        bird.odd = Float(odd)
        bird.snow = Float(snow)
        bird.dusk = Float(dusk)
        return bird
    }
}
