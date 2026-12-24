import BiteCore
import CoreGraphics
import Foundation
import simd

/// 天上的一只热气球。总在动：慢慢地飘，一上一下，隔一阵喷一口火往上升一截，伞自己也在转；落在谷地里的跟着风晃，时不时有一只系着绳子升起来一会儿。
///
/// 位置记的是球伞正中，用它住的那一页自己的坐标。长短都按球伞的半径（`size`）算：伞顶在上面 1，吊篮的底在下面 `foot`。
struct Balloon: Dweller {
    /// 吊篮的底、篮子正中离球伞正中多远，几个半径。
    static let foot = 2.19, basket = 1.62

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
    /// 哪种花样（`Livery`），哪一只（0 到 1）：各有各的节奏。
    var look: Int
    var odd: Double

    /// 每秒飘几点，这一趟慢悠悠地飘多快。
    var speed = SIMD2<Double>.zero
    var cruise = 9.0
    /// 过这么久还没飘到，就换个地方去。
    var left = 0.0
    /// 伞转到哪儿，每秒转多少。
    var yaw: Double
    var spin: Double
    /// 歪了多少（吊篮偏到右边为正），正往哪边晃：吊篮比伞重，伞一动，它总慢半拍。
    var sway = 0.0
    var swing = 0.0
    /// 火这会儿多大；还要喷几秒；歇几秒才想得起再喷。
    var fire = 0.0
    var burn = 0.0
    var pause: Double
    /// 灯笼亮了几成：还没轮到的那天没点火，夜里是暗的。
    var lit = 1.0
    /// 还没轮到，停在云里。
    var moored = false
    /// 落在谷地里的第几处（`Sky.pads`），刚落下时离那里还差多少；升起来几点，正往上几点，想升到几点。
    var pad: Int?
    var slip = SIMD2<Double>.zero
    var high = 0.0
    var climb = 0.0
    var aim = 0.0
    /// 再过多久轮到它喷一口火、跳一下：点一下谷地，一圈一圈传过去。
    var cue: Double?
    var peek = Wild.Peek()

    init(home: Wild.Home, at: SIMD2<Double>, size: Double, look: Int, dice: inout Dice) {
        self.home = home
        self.at = at
        self.size = size
        self.look = look
        (goal, den, whole) = (at, at, size)
        odd = dice.next()
        yaw = dice.between(0, 2 * .pi)
        spin = dice.between(0.06, 0.16) * (dice.next() < 0.5 ? -1 : 1)
        pause = dice.between(0.5, 6)
    }

    /// 伞和吊篮加起来的正中。
    var middle: SIMD2<Double> { at + SIMD2(0, 0.35 * size) }
    /// 落在地上的，脚离看的人越近越在前面；天上的，大的在前面。正往谷地里去的在它们前面。
    var near: Double { home == .store ? foot.y + (act == .travel ? 2000 : 0) : size }
    /// 吊篮的底（没升起来的时候就是地上那一点）。
    var foot: SIMD2<Double> { at + SIMD2(sin(sway), cos(sway)) * (Self.foot * size) + SIMD2(0, high) }

    var hidden: Double { 1.2 * size }

    func reach(to point: SIMD2<Double>) -> Double {
        /// 手指粗，再小的四周也多给一点。
        func far(_ middle: SIMD2<Double>, _ wide: Double, _ high: Double) -> Double { simd_length((point - middle) / SIMD2(max(wide * size + 6, 24), max(high * size + 6, 24))) }
        return min(far(at, 1, 1), far(at + SIMD2(0, Self.basket * size), 0.42, 0.62))
    }

    /// 占的地方有多挤：两只隔开几个「刚好挨着」。伞加吊篮是竖着的一长条，上下要隔得远一点。
    static func gap(_ a: SIMD2<Double>, _ wide: Double, _ b: SIMD2<Double>, _ other: Double) -> SIMD2<Double> {
        let away = a - b + SIMD2(0, 0.55 * (wide - other))
        return away / ((wide + other) * SIMD2(1.04, 1.50))
    }

    // MARK: 往前走一步

    /// 往 `want`（每秒几点）那边慢慢加上去，`slack` 秒到六成多。伞被带着歪一点，吊篮晃两下才停。
    mutating func go(_ want: SIMD2<Double>, slack: Double, wind: Double, over h: Double) {
        let push = (want - speed) * min(h / slack, 1)
        speed += push
        at += speed * h
        rock(push.x / h, wind: wind, over: h)
    }

    /// 晃：往一边加速时伞先过去，吊篮拖在后面；没人推时跟着风轻轻地晃。
    mutating func rock(_ push: Double, wind: Double, over h: Double) {
        swing += (7.2 * (wind - sway) - 0.95 * swing - 0.011 * min(max(push, -200), 200)) * h
        sway += swing * h
    }

    /// 火、灯、伞自己转，哪一页上都一样。
    mutating func breathe(over h: Double) {
        burn = max(burn - h, 0)
        let want: Double = burn > 0 ? 1 : 0
        fire += (want - fire) * min(h / (want > fire ? 0.07 : 0.16), 1)
        lit += ((moored ? 0 : 1) - lit) * min(h / 0.45, 1)
        yaw += spin * h
    }
}
