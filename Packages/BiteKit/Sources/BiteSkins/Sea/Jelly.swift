import BiteCore
import CoreGraphics
import Foundation
import simd

/// 海里的一只水母。总在动：伞一收一放，收的时候往前一蹿，放开时慢慢沉下来一点；触手拖在后面，它拐弯、停下，触手过一会儿才跟过来。
///
/// 位置记的是伞口正中，用它住的那一页自己的坐标。长短都按伞的半径（`size`）算：伞顶离伞口 1，触手伸直了 `long`。
struct Jelly: Dweller {
    /// 触手拖着的那条线分几节，伸直了多长。和 `sea.msl` 的 `KNOTS`、`LONG` 一样。
    static let knots = 8, long = 4.1
    /// 触手看得清的那一截垂到伞口底下多远：再往下就淡得快没了。
    static let foot = 2.5
    /// 几种颜色。
    static let looks = 6

    var home: Wild.Home
    var tag: Wild.Tag?
    var act = Wild.Act.roam
    var age = 0.0
    var at: SIMD2<Double>
    var goal: SIMD2<Double>
    var den: SIMD2<Double>
    /// 这会儿半径几点；在它住的那一页上该是几点。去另一页的路上才不一样。
    var size: Double
    var whole: Double
    var seen = 1.0
    /// 哪种颜色，哪一只（0 到 1）：各有各的节奏。
    var look: Int
    var odd: Double

    /// 每秒游几点，这一趟慢悠悠地游多快；过这么久还没游到，就换个地方去。
    var speed = SIMD2<Double>.zero
    var cruise = 9.0
    var left = 0.0
    /// 伞顶往右歪多少（弧度，头朝下是 π），每秒歪过去多少。
    var turn: Double
    private(set) var turning = 0.0
    /// 这一下收放到哪了，0 到 1；几秒一下。
    private(set) var beat: Double
    private(set) var tempo = 3.0
    /// 这会儿收得多紧；游得多快，触手拉得多直，0 到 1。
    private(set) var pulse = 0.0
    private(set) var taut = 0.0
    /// 亮着几成：还没轮到的那天没亮。猛地亮一下还剩几成。
    var lit = 1.0
    var flash = 0.0
    /// 还没轮到，暗着漂在那里。
    var moored = false
    /// 在存放处里的第几个位置。
    var pad: Int?
    /// 再过多久轮到它亮一下、收一下：点一下存放处，一圈一圈传过去；轮到时往哪边窜开。
    var cue: Double?
    var kick = SIMD2<Double>.zero
    var peek = Wild.Peek()
    /// 触手拖着的那条线，一节一节离伞口正中多远，点：横、竖挨着放。
    private(set) var tail: SIMD16<Float>

    init(home: Wild.Home, at: SIMD2<Double>, size: Double, look: Int, dice: inout Dice) {
        self.home = home
        self.at = at
        self.size = size
        self.look = look
        (goal, den, whole) = (at, at, size)
        odd = dice.next()
        turn = dice.between(-0.18, 0.18)
        beat = dice.next()
        tail = Self.hanging(turn: turn, bend: dice.between(-0.3, 0.3), size: size)
    }

    /// 伞顶朝着的方向，屏幕上的。
    var up: SIMD2<Double> { SIMD2(sin(turn), -cos(turn)) }
    /// 朝 `way` 游，伞顶往右歪多少。
    static func heading(_ way: SIMD2<Double>) -> Double { atan2(way.x, -way.y) }
    /// 从 `from` 转到 `to`，近的那边转多少。
    static func swing(from: Double, to: Double) -> Double { (to - from).remainder(dividingBy: 2 * .pi) }

    /// 看得见的正中：伞的中间。
    var middle: SIMD2<Double> { at + up * (0.26 * size) }
    /// 大的在前面。
    var near: Double { size }
    var hidden: Double { 1.15 * size }

    func reach(to point: SIMD2<Double>) -> Double {
        let away = point - at, high = simd_dot(away, up), side = away.x * -up.y + away.y * up.x
        /// 手指粗，再小的四周也多给一点。
        func far(_ middle: Double, _ wide: Double, _ tall: Double) -> Double { hypot(side / max(wide * size + 6, 24), (high - middle * size) / max(tall * size + 6, 24)) }
        // 伞，和伞底下看得清的一截触手。
        return min(far(0.36, 1, 0.66), far(-0.7, 0.72, 1))
    }

    /// 占的地方有多挤：两只隔开几个「刚好挨着」。伞加触手是竖着的一长条，上下要隔得远一点。
    static func gap(_ a: SIMD2<Double>, _ wide: Double, _ b: SIMD2<Double>, _ other: Double) -> SIMD2<Double> {
        let away = a - b + SIMD2(0, 0.6 * (wide - other))
        return away / ((wide + other) * SIMD2(1.05, 1.50))
    }

    // MARK: 往前走一步

    /// 这一下收得多紧：收得快，放得慢。
    static func squeeze(_ beat: Double) -> Double { eased(beat / 0.22) * eased((1 - beat) / 0.70) }
    /// 这一下蹿上去多远，又沉回来。
    private static func bob(_ beat: Double) -> Double { eased((beat - 0.02) / 0.40) - eased((beat - 0.42) / 0.58) }
    /// 收的那一下游得快，放开时慢下来；一整下平均是 1。
    private static func surge(_ beat: Double) -> Double { 0.42 + 1.95 * eased(beat / 0.16) * exp(-4.5 * max(beat - 0.16, 0)) }

    /// 从头收一下。正收着就不用。
    mutating func contract() { if beat > 0.3 { beat = 0 } }

    /// 这一步想怎样。
    struct Will {
        /// 往哪边去，每秒几点；`slack` 秒加到六成多。
        var way = SIMD2<Double>.zero
        var slack = 1.0
        /// 伞顶往右歪多少，转得多快。
        var aim = 0.0
        var agile = 1.0
        /// 几秒收放一下，收得多用力。
        var tempo = 3.0
        var vigor = 1.0
        /// 一蹿一蹿地走得多明显。
        var gush = 1.0
        /// 水往哪边流，每秒几点：触手被带过去。
        var flow = SIMD2<Double>.zero
        /// 跟着镜头走得多快：自己没游，触手也得拉直。
        var rush = 0.0
        /// 手指按着，收成一团。
        var held = false
    }

    /// 一收一放地游，伞顶慢慢转过去，触手拖在后面。
    mutating func go(_ will: Will, over h: Double) {
        let before = beat
        tempo += (will.tempo - tempo) * min(h / 0.3, 1)
        beat += h / tempo
        if beat >= 1 { beat -= 1 }
        let want = will.held ? 0.75 : Self.squeeze(beat) * will.vigor
        pulse += (want - pulse) * min(h / 0.045, 1)

        speed += (will.way - speed) * min(h / will.slack, 1)
        let step = speed * (1 + (Self.surge(beat) - 1) * will.gush) * h + up * (0.30 * size * will.vigor * (will.held ? 0 : Self.bob(beat) - Self.bob(before)))
        at += step

        taut += (min(max(simd_length(speed), will.rush) / (8 * size), 1) - taut) * min(h / 0.15, 1)
        turning += (Self.swing(from: turn, to: will.aim) * 30 * will.agile - 9.5 * will.agile.squareRoot() * turning) * h
        turn += turning * h
        lit += ((moored ? 0 : 1) - lit) * min(h / 0.40, 1)
        flash *= 1 - min(h / 0.50, 1)
        trail(step, flow: will.flow, over: h)
    }

    /// 触手被拖着走：伞走了 `step`，水往 `flow` 流。一节跟着一节；头一节大致顺着伞口，越往后越软。
    private mutating func trail(_ step: SIMD2<Double>, flow: SIMD2<Double>, over h: Double) {
        let link = Float(Self.long * size) / Float(Self.knots - 1), drift = SIMD2<Float>((flow + SIMD2(0, 0.55 * size)) * h - step)
        var last = SIMD2<Float>.zero, way = -SIMD2<Float>(up)
        for k in 1..<Self.knots {
            let stiff: Float = k == 1 ? 0.35 : k == 2 ? 0.10 : 0.028
            var spot = SIMD2(tail[2 * k], tail[2 * k + 1]) + drift
            spot += (last + way * link - spot) * stiff
            let off = spot - last, far = simd_length(off), next = far > 0.01 ? off / far : way
            // 一节最多拐这么多：翻身时整条甩过去，不会卷成一圈。
            if simd_dot(next, way) < cos(Self.supple) {
                let side: Float = way.x * next.y - way.y * next.x < 0 ? -Self.supple : Self.supple
                way = SIMD2(way.x * cos(side) - way.y * sin(side), way.x * sin(side) + way.y * cos(side))
            } else {
                way = next
            }
            // 拖着的时候拉直，往下沉的时候松一点。
            spot = last + way * min(max(far, 0.82 * link), link)
            (tail[2 * k], tail[2 * k + 1]) = (spot.x, spot.y)
            last = spot
        }
    }

    /// 一节和前一节最多拐多少，弧度。
    private static let supple: Float = 0.40

    /// 直直垂着的触手，往一边弯一点。`share` 是伸开了几成长。
    static func hanging(turn: Double, bend: Double = 0, size: Double, share: Double = 1) -> SIMD16<Float> {
        var tail = SIMD16<Float>.zero, at = SIMD2<Double>.zero
        for k in 1..<knots {
            let lean = turn * max(1 - 0.3 * Double(k), 0) + bend * Double(k) / Double(knots)
            at += SIMD2(-sin(lean), cos(lean)) * (long * size * share / Double(knots - 1))
            (tail[2 * k], tail[2 * k + 1]) = (Float(at.x), Float(at.y))
        }
        return tail
    }

    /// 触手跟着长长、缩短。
    mutating func swell(to size: Double) {
        tail *= Float(size / self.size)
        self.size = size
    }

    /// 直接就是这个样子，不用慢慢变过去。
    mutating func pose(turn: Double, bend: Double = 0) {
        (self.turn, turning, speed, flash, cue, kick) = (turn, 0, .zero, 0, nil, .zero)
        (pulse, taut, lit) = (0.12, 0, moored ? 0 : 1)
        tail = Self.hanging(turn: turn, bend: bend, size: size)
    }
}
