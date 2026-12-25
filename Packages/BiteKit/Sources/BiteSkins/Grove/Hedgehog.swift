import BiteCore
import CoreGraphics
import Foundation
import simd

/// 落叶地里的一只刺猬。一颠一颠地走，边走边嗅；站起来看你；有时团成一个球往前滚一圈，滚晕了，晃晃脑袋，把身上的叶子抖掉。
/// 受了惊就团起来：手指按着是一个球，花掉了滚着走。
///
/// 从鼻尖到屁股 91 个单位，站起来高 74；坐标、朝向见 `Walker`，原点在肚子底下的地上。
struct Hedgehog: Walker {
    enum Mood: Equatable {
        /// 往 `goal` 走。
        case wander
        /// 停下来嗅来嗅去。
        case sniff
        /// 用后腿站起来，看着你。
        case look
        /// 团成球，往前滚一圈。
        case tumble
        /// 抖一抖。
        case shake
        /// 团在叶子底下睡着，只露一点脸。还没轮到的那几天。
        case asleep
    }

    static let body = (half: 46.0, tall: 48.0, down: 28.0), berth = SIMD2(46.0, 37)
    static let gravity = 620.0
    /// 团起来时正中离地多高：滚这么远转一弧度。
    static let round = 29.0
    /// 从脖子到脚都算上，趴着时身子是这么长的一根胶囊，半径多少。
    static let hull = (back: 16.0, front: 22.0, wide: 27.0)

    var home: Wild.Home
    var tag: Wild.Tag?
    var act = Wild.Act.roam
    var age = 0.0
    var at: SIMD2<Double>
    var goal: SIMD2<Double>
    var den: SIMD2<Double>
    var size: Double
    var whole: Double
    var seen = 1.0
    var odd: Double

    var mood = Mood.look
    /// 现在这样还要多久，已经多久。
    var left = 0.0
    var since = 0.0
    var heading: Double
    /// 这会儿往哪边走，每秒几单位，地上的。
    private(set) var run = SIMD2<Double>.zero
    private var turning = 0.0
    /// 走起来一秒几单位；这一阵还要走多久，负的是正停着嗅，还要停多久。
    var cruise = 40.0
    var dash = 0.0
    var course: Double
    var glance = 0.0
    var crowd = 0.0
    var leaving = false
    var rethink = 0.0
    /// 花掉时往哪边滚。
    var flee = 0.0
    /// 头往哪边看，多久换一次；眨眼还要多久。
    var gaze = 0.0
    var turn = 1.0
    var blink = 0.0

    private var joints: Joints
    /// 步子走到哪（弧度，一圈两步），脚下动得多快。
    private(set) var stride: Double
    private(set) var pacing = 0.0
    /// 团着滚了多少，弧度。站起来时总是转回正着的。
    private(set) var spin = 0.0
    private(set) var lift = 0.0
    private(set) var rising = 0.0
    /// 滚晕了，还要晃多久。
    var woozy = 0.0
    /// 身上粘着几片叶子：滚过叶堆越粘越多，一抖掉剩平时那几片（`fond`）。
    var stuck: Double
    let fond: Double
    /// 睡着时盖着叶子。
    var quilted = false
    /// 再过多久轮到它（点一下存放处，一圈一圈传过去；醒过来）；团起来躲着，还要躲多久。
    var cue: Double?
    var duck = 0.0
    /// 离上一次扬起叶子滚了多远。
    var churned = 0.0
    var pad: Int?
    var peek = Wild.Peek()

    /// 身上每一处摆成什么样。
    struct Pose {
        /// 头往左扭、往上抬，身子左边翘起来，站起来几成。
        var look = 0.0, nod = 0.0, roll = 0.0, rear = 0.0
        /// 团起来几成，刺竖起来几成，嗅得多起劲，眼皮合上几成。
        var curl = 0.0, puff = 0.0, sniff = 0.0, lid = 0.0
        /// 嘴张成一个小圆几成；站着时左手、右手举起来几成。
        var sing = 0.0, left = 0.0, right = 0.0

        fileprivate var joints: SIMD16<Double> { SIMD16(look, nod, roll, rear, curl, puff, sniff, lid, sing, left, right, 0, 0, 0, 0, 0) }

        init() {}
        fileprivate init(_ joints: SIMD16<Double>) {
            (look, nod, roll, rear, curl, puff, sniff, lid) = (joints[0], joints[1], joints[2], joints[3], joints[4], joints[5], joints[6], joints[7])
            (sing, left, right) = (joints[8], joints[9], joints[10])
        }

        /// 站起来，脸朝着看的人，两只手搭在肚子上。
        static var upright: Pose {
            var pose = Pose()
            (pose.rear, pose.nod, pose.puff) = (1, -0.50, 0.35)
            return pose
        }
        /// 举起一只手，左右摇一摇；`k` 是摇到哪，-1 到 1。
        mutating func wave(_ left: Bool, _ k: Double) { if left { self.left = 0.82 + 0.26 * k } else { right = 0.82 + 0.26 * k } }
        /// 一个球。
        static var ball: Pose {
            var pose = Pose()
            (pose.curl, pose.puff) = (1, 0.6)
            return pose
        }
    }

    /// 这一步想怎样。
    struct Will {
        /// 脸朝哪边；往哪边走，每秒几单位；另外再挪几步，每秒几单位，地上的。
        var face: Double
        var way: Double
        var pace = 0.0
        var shuffle = SIMD2<Double>.zero
        /// 不是自己走的（跟着镜头走）：腿照这个迈。
        var tread: SIMD2<Double>?
        /// 一秒最多转多少，多久提起、放下速度。
        var agile = 2.6
        var hurry = 0.16
        var pose = Pose()
        /// 头、身子动得多快；团起来、打开多快。
        var quick = 9.0
        var tight = 11.0
    }

    init(home: Wild.Home, at: SIMD2<Double>, size: Double, heading: Double, dice: inout Dice) {
        (self.home, self.at, self.size, self.heading) = (home, at, size, heading)
        (goal, den, whole, course) = (at, at, size, heading)
        odd = dice.next()
        stride = dice.between(0, 2 * .pi)
        turn = dice.between(0.3, 2)
        blink = dice.between(0.6, 4)
        gaze = dice.between(-0.5, 0.5)
        let luck = dice.next()
        fond = luck < 0.40 ? 1 : luck < 0.55 ? 2 : 0
        stuck = fond
        joints = Joints(Pose().joints)
    }

    var speed: Double { simd_length(run) }
    var ahead: SIMD2<Double> { speed > 0.5 ? run / speed : SIMD2(cos(course), sin(course)) }
    var pose: Pose { Pose(joints.at) }
    var aloft: Bool { lift > 0.01 || rising > 0 }
    /// 团得够紧，滚得起来。
    var balled: Bool { joints.at[4] > 0.62 }
    /// 迈着步子，不是站着：0 到 1。
    var going: Double { Ewe.smooth((pacing - 3) / 14) }

    var near: Double { at.y }
    var middle: SIMD2<Double> { at - SIMD2(0, (14 + 10 * joints.at[3] + lift * Ewe.upright) * size) }
    var hidden: Double { 50 * size }

    func reach(to point: SIMD2<Double>) -> Double {
        // 手指粗，再小的四周也多给一点。站起来时高，趴着时长。
        let up = joints.at[3], c = abs(cos(heading)) * (1 - max(joints.at[4], 0)) * (1 - up)
        return simd_length((point - middle) / SIMD2(max((34 + 10 * c) * size + 6, 25), max((27 + 6 * up) * size + 6, 25)))
    }

    mutating func leap(_ high: Double) { rising = (2 * Self.gravity * high).squareRoot() }

    /// 直接就是这个样子，不用慢慢变过去。
    mutating func hold(_ pose: Pose = Pose()) {
        joints = Joints(pose.joints)
        (lift, rising, run, turning, pacing, spin, woozy, duck, cue) = (0, 0, .zero, 0, 0, 0, 0, 0, nil)
    }
    /// 一上来就滚着。
    mutating func dart(_ way: Double, _ pace: Double) { (heading, course, run) = (way, way, SIMD2(cos(way), sin(way)) * pace) }

    /// 滚着往 `way` 去，脸该朝哪边：正着滚、倒着滚，挑近的，不用掉头。
    func rolling(_ way: Double) -> Double { abs(Self.turn(from: heading, to: way)) < .pi / 2 ? way : way + .pi }

    // MARK: 往前走一步

    mutating func go(_ will: Will, over h: Double) {
        let rate = min(max(Self.turn(from: heading, to: will.face) * 5, -will.agile), will.agile)
        turning += ((aloft && !balled ? turning * 0.98 : rate) - turning) * min(h / 0.08, 1)
        heading += turning * h
        run += (SIMD2(cos(will.way), sin(will.way)) * will.pace + will.shuffle - run) * min(h / will.hurry, 1)
        at += Self.screen(run) * size * h
        let tread = will.tread ?? run
        if balled {
            spin += min(max(simd_dot(tread, SIMD2(cos(heading), sin(heading))) / Self.round, -30), 30) * h
        } else if spin != 0 {
            // 打开时正好转回来。
            let level = (spin / (2 * .pi)).rounded() * 2 * .pi
            spin += (level - spin) * min(h / 0.06, 1)
            if abs(spin - level) < 0.01 { spin = 0 }
        }
        pacing += ((balled ? 0 : simd_length(tread) + abs(turning) * 14) - pacing) * min(h / 0.08, 1)
        if !aloft { stride += 2 * .pi * min(pacing, 240) / 40 * h }

        rising -= Self.gravity * h
        lift += rising * h
        if lift <= 0 { (lift, rising) = (0, 0) }

        var pose = will.pose
        woozy = max(woozy - h, 0)
        if woozy > 0 {
            // 晕乎乎的：脑袋画着圈，身子跟着晃。
            let k = min(woozy / 0.6, 1), turn = woozy * 8.5
            pose.look += 0.50 * k * sin(turn)
            pose.nod += 0.16 * k * cos(turn)
            pose.roll += 0.13 * k * cos(turn)
            pose.lid = max(pose.lid, 0.42 * k)
        }
        if blink < 0.12 { pose.lid = 1 }
        var quick = SIMD16<Double>(repeating: will.quick)
        (quick[4], quick[5], quick[7], quick[8], quick[9], quick[10]) = (will.tight, 13, 24, 22, 18, 18)
        joints.go(to: pose.joints, quick: quick, over: h)
    }

    /// 画出来的样子：肚子底下踩在屏幕上 `point`，有 `seen` 那么实，那天有多黑。
    func drawn(at point: SIMD2<Double>, seen: Double, dusk: Double, time: Double) -> GrovePaint.Shape {
        let pose = pose, going = going, breath = sin(2 * .pi * (0.34 + 0.10 * odd) * time + odd * 40)
        var one = GrovePaint.Shape(at: SIMD2<Float>(point), size: Float(size), heading: Float(heading))
        // 走起来一扭一扭；站着时跟着喘气。
        (one.look, one.nod, one.roll) = (Float(pose.look), Float(pose.nod + 0.02 * breath), Float(pose.roll + 0.075 * sin(stride) * going))
        (one.rear, one.curl, one.puff) = (Float(max(pose.rear, 0)), Float(min(max(pose.curl, 0), 1)), Float(min(max(pose.puff + 0.05 * breath, 0), 1)))
        (one.spin, one.hop) = (Float(spin), Float(lift + 1.8 * abs(sin(stride)) * going))
        (one.stride, one.going) = (Float(stride.truncatingRemainder(dividingBy: 2 * .pi)), Float(going))
        (one.sniff, one.lid) = (Float(pose.sniff * sin(time * 19 + odd * 60)), Float(min(max(pose.lid, 0), 1)))
        (one.seen, one.odd, one.dusk, one.stuck) = (Float(seen), Float(odd), Float(dusk), Float(stuck))
        (one.sing, one.left, one.right) = (Float(min(max(pose.sing, 0), 1)), Float(max(pose.left, 0)), Float(max(pose.right, 0)))
        return one
    }

    /// 离身子（地上的一根胶囊，团起来是个圆）多远，往外是哪边：地上的单位。`gap` 是地上离 `at` 多远。
    func bump(_ gap: SIMD2<Double>) -> (far: Double, way: SIMD2<Double>) {
        let k = 1 - min(max(joints.at[4] * 1.4, joints.at[3], 0), 1), front = SIMD2(cos(heading), sin(heading))
        let along = min(max(simd_dot(gap, front), -Self.hull.back * k), Self.hull.front * k), o = gap - front * along, far = simd_length(o)
        return (far, far > 0.01 ? o / far : front)
    }
}
