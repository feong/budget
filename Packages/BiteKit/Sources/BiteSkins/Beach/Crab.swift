import BiteCore
import CoreGraphics
import Foundation
import simd

/// 沙滩上的一只螃蟹。总在动：横着跑一阵，猛地停一下，再跑；两只钳子轮流夹沙子往嘴里送；举着大钳子一下一下地招手；吐泡泡；和旁边的对上了，都把钳子举起来比谁大。
/// 最安静的时候，两只眼睛也东看看西看看。
///
/// 壳宽 57 个单位，连腿 120；坐标、朝向见 `Walker`。`heading` 是脸朝哪边，走的方向是另一回事：螃蟹横着走，脸多半朝着看的人。
struct Crab: Walker {
    enum Mood: Equatable {
        /// 往 `goal` 横着跑。
        case scuttle
        /// 站着，眼睛转来转去。
        case look
        /// 夹沙子吃。
        case eat
        /// 招手。
        case wave
        /// 吐泡泡。
        case bubble
        /// 和旁边的比钳子。
        case spar
        /// 埋在沙里，只露着两只眼睛。还没轮到的那几天。
        case buried
    }

    static let body = (half: 48.0, tall: 34.0, down: 18.0), berth = SIMD2(50.0, 36)
    static let gravity = 620.0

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
    /// 现在这样还要多久。
    var left = 0.0
    var heading: Double
    /// 这会儿往哪边走，每秒几单位，地上的。
    private(set) var run = SIMD2<Double>.zero
    private var turning = 0.0
    /// 跑起来一秒几单位；这一阵还要跑多久，负的是正停着，还要停多久。
    var cruise = 80.0
    var dash = 0.0
    var course: Double
    var glance = 0.0
    var crowd = 0.0
    var leaving = false
    var rethink = 0.0
    /// 花掉时往哪边跑。
    var flee = 0.0
    /// 眼睛往哪边看，多久换一次；眨眼：哪几只眼睛收下去，还要多久。
    var gaze = 0.0
    var blink = 0.0
    var lids = SIMD2<Double>.zero
    /// 哪只钳子大：1 是左边，-1 是右边。
    let big: Double

    private var joints: Joints
    /// 步子走到哪（弧度，一圈两步），脚下动得多快，往哪边迈（它自己的坐标）。
    private(set) var stride: Double
    private(set) var pacing = 0.0
    private var step = SIMD2(0.0, 1.0)
    private(set) var lift = 0.0
    private(set) var rising = 0.0
    /// 再过多久轮到它（点一下存放处，一圈一圈传过去；醒过来）。
    var cue: Double?
    /// 躲进沙里，还要多久才钻出来。
    var duck = 0.0
    /// 再过多久吐下一个泡泡、蹬起下一蓬沙。
    var puff = 0.0
    var pad: Int?
    var peek = Wild.Peek()

    /// 身上每一处摆成什么样。
    struct Pose {
        /// 左右两只钳子举多高（0 抱在胸前，1 举过头顶），往嘴里送几成，张开多少。
        var left = 0.0, right = 0.0, leftFeed = 0.0, rightFeed = 0.0, leftOpen = 0.18, rightOpen = 0.18
        /// 两只眼睛各竖起来几成，往哪边看。
        var leftEye = 1.0, rightEye = 1.0, look = 0.0
        /// 前仰，左边翘起来，身子抬高多少，腿往里收几成，埋进沙里几成。
        var lean = 0.0, roll = 0.0, up = 0.0, tuck = 0.0, bury = 0.0

        /// 两只钳子一起。
        var claws: Double {
            get { max(left, right) }
            set { (left, right) = (newValue, newValue) }
        }
        var open: Double {
            get { max(leftOpen, rightOpen) }
            set { (leftOpen, rightOpen) = (newValue, newValue) }
        }

        fileprivate var joints: SIMD16<Double> { SIMD16(left, right, leftFeed, rightFeed, leftOpen, rightOpen, leftEye, rightEye, look, lean, roll, up, tuck, bury, 0, 0) }

        init() {}
        fileprivate init(_ joints: SIMD16<Double>) {
            (left, right, leftFeed, rightFeed, leftOpen, rightOpen) = (joints[0], joints[1], joints[2], joints[3], joints[4], joints[5])
            (leftEye, rightEye, look, lean, roll, up, tuck, bury) = (joints[6], joints[7], joints[8], joints[9], joints[10], joints[11], joints[12], joints[13])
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
        var agile = 5.0
        var hurry = 0.09
        var pose = Pose()
        /// 钳子、眼睛、身子动得多快；埋下去、钻出来多快。
        var quick = 13.0
        var dig = 9.0
    }

    init(home: Wild.Home, at: SIMD2<Double>, size: Double, heading: Double, dice: inout Dice) {
        (self.home, self.at, self.size, self.heading) = (home, at, size, heading)
        (goal, den, whole, course) = (at, at, size, 0)
        odd = dice.next()
        stride = dice.between(0, 2 * .pi)
        blink = dice.between(0.6, 4)
        gaze = dice.between(-0.9, 0.9)
        big = dice.next() < 0.5 ? 1 : -1
        joints = Joints(Pose().joints)
    }

    var speed: Double { simd_length(run) }
    var ahead: SIMD2<Double> { speed > 0.5 ? run / speed : SIMD2(cos(course), sin(course)) }
    var pose: Pose { Pose(joints.at) }
    var aloft: Bool { lift > 0.01 || rising > 0 }
    /// 迈着步子，不是站着：0 到 1。
    var going: Double { Ewe.smooth((pacing - 3) / 16) }

    var near: Double { at.y }
    var middle: SIMD2<Double> { at - SIMD2(0, (9 + lift * Ewe.upright) * size) }
    var hidden: Double { 46 * size }

    func reach(to point: SIMD2<Double>) -> Double {
        // 手指粗，再小的四周也多给一点。
        simd_length((point - middle) / SIMD2(max(44 * size + 6, 26), max(27 * size + 6, 26)))
    }

    mutating func leap(_ high: Double) { rising = (2 * Self.gravity * high).squareRoot() }

    /// 往 `way` 那边横着走，脸该朝哪边：两边里挑朝着看的人的那边，差不多时不来回换；也不整个侧过去，总朝着看的人一点。
    func sideways(_ way: Double) -> Double {
        let front = -Double.pi / 2, sides = [way + .pi / 2, way - .pi / 2]
        func cost(_ face: Double) -> Double { abs(Self.turn(from: front, to: face)) + 0.55 * abs(Self.turn(from: heading, to: face)) }
        return front + Self.turn(from: front, to: cost(sides[0]) < cost(sides[1]) ? sides[0] : sides[1]) * 0.72
    }

    /// 直接就是这个样子，不用慢慢变过去。
    mutating func hold(_ pose: Pose = Pose()) {
        joints = Joints(pose.joints)
        (lift, rising, run, turning, pacing, duck, cue, lids) = (0, 0, .zero, 0, 0, 0, nil, .zero)
    }
    /// 一上来就跑着。
    mutating func dart(_ way: Double, _ pace: Double) { (course, run) = (way, SIMD2(cos(way), sin(way)) * pace) }

    // MARK: 往前走一步

    mutating func go(_ will: Will, over h: Double) {
        let rate = min(max(Self.turn(from: heading, to: will.face) * 6, -will.agile), will.agile)
        turning += ((aloft ? turning * 0.98 : rate) - turning) * min(h / 0.07, 1)
        heading += turning * h
        run += (SIMD2(cos(will.way), sin(will.way)) * will.pace + will.shuffle - run) * min(h / will.hurry, 1)
        at += Self.screen(run) * size * h
        // 腿照着地上走了多快迈；在原地转身，脚也要跟着动。
        let tread = will.tread ?? run, fast = simd_length(tread), hidden = joints.at[13] > 0.5
        if fast > 2 {
            let c = cos(heading), s = sin(heading), own = SIMD2(c * tread.x + s * tread.y, c * tread.y - s * tread.x) / fast
            step += (own - step) * min(h / 0.05, 1)
        }
        pacing += ((hidden ? 0 : fast + abs(turning) * 16) - pacing) * min(h / 0.06, 1)
        if !aloft { stride += 2 * .pi * min(pacing, 330) / 34 * h }

        rising -= Self.gravity * h
        lift += rising * h
        if lift <= 0 { (lift, rising) = (0, 0) }

        var pose = will.pose
        lids = simd_max(lids - h, .zero)
        if lids.x > 0 { pose.leftEye = 0.05 }
        if lids.y > 0 { pose.rightEye = 0.05 }
        if aloft { pose.tuck = max(pose.tuck, 0.5) }
        var quick = SIMD16<Double>(repeating: will.quick)
        (quick[6], quick[7], quick[13]) = (24, 24, will.dig)
        joints.go(to: pose.joints, quick: quick, over: h)
    }

    /// 画出来的样子：正中踩在屏幕上 `point`，有 `seen` 那么实，那天有多黑。
    func drawn(at point: SIMD2<Double>, seen: Double, dusk: Double, time: Double) -> BeachPaint.Shape {
        let pose = pose, going = going, still = 1 - going
        var one = BeachPaint.Shape(at: SIMD2<Float>(point), size: Float(size), heading: Float(heading))
        one.way = SIMD2<Float>(step / max(simd_length(step), 0.05))
        (one.stride, one.going) = (Float(stride.truncatingRemainder(dividingBy: 2 * .pi)), Float(going))
        (one.left, one.right, one.leftFeed, one.rightFeed) = (Float(pose.left), Float(pose.right), Float(pose.leftFeed), Float(pose.rightFeed))
        // 站着的时候两只钳子也一张一合。
        let snip = 0.05 * max(sin(time * (1.7 + odd) + odd * 40), 0)
        (one.leftOpen, one.rightOpen, one.big) = (Float(max(pose.leftOpen + snip, 0.04)), Float(max(pose.rightOpen + snip, 0.04)), Float(big))
        (one.leftEye, one.rightEye) = (Float(min(max(pose.leftEye, 0), 1.05)), Float(min(max(pose.rightEye, 0), 1.05)))
        (one.look, one.bury, one.lean) = (Float(pose.look), Float(max(pose.bury, 0)), Float(pose.lean))
        // 跑起来身子一颠一颠，站着时跟着喘气一起一伏。
        one.roll = Float(pose.roll + 0.035 * sin(stride) * going)
        one.up = Float(pose.up + 1.3 * abs(sin(stride)) * going + 0.6 * sin(2 * .pi * (0.42 + 0.14 * odd) * time + odd * 40) * still)
        (one.hop, one.tuck) = (Float(lift), Float(min(max(pose.tuck, 0), 1)))
        (one.seen, one.odd, one.dusk) = (Float(seen), Float(odd), Float(dusk))
        return one
    }
}
