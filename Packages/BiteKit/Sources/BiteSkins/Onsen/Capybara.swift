import BiteCore
import CoreGraphics
import Foundation
import simd

/// 泡在温泉里的一只水豚，头上顶着橘子。什么都不着急：慢慢地划，泡着打盹，左右磨着嘴嚼，沉下去只剩眼睛和鼻孔，过一会儿再浮上来；耳朵时不时抖一下。
/// 做什么都是同一张脸。
///
/// 连身子长 106 个单位，头顶离水面 28；坐标、朝向见 `Walker`，原点在脖子底下的水面上。
struct Capybara: Walker {
    enum Mood: Equatable {
        /// 往 `goal` 划。
        case swim
        /// 闭着眼泡着。
        case soak
        /// 嚼东西。
        case chew
        /// 抬起头来看你。
        case look
        /// 沉下去，只剩眼睛、鼻孔和橘子在外面，咕噜咕噜吐泡泡。
        case sink
        /// 睡着：只露着头顶，没有橘子。还没轮到的那几天。
        case asleep
    }

    /// 头上顶着什么：一个橘子；叠好的毛巾上一个橘子；一大一小两个。
    typealias Hat = CapybaraSkin.Hat

    /// 橘子（连同它上面的小的）在哪。
    struct Fruit {
        enum Place {
            /// 没有。
            case none
            /// 在头上，`lift` 是蹦起来离头多高。
            case worn
            /// 漂在水上：花掉的走了，橘子留在原处。
            case afloat
            /// 从水上往头上跳。
            case tossed
        }
        var place = Place.worn
        /// 离头顶、离水面多高，往上多快。
        var lift = 0.0
        var rise = 0.0
        /// 往哪边歪，地上的方向，弧度。
        var lean = SIMD2<Double>.zero
        var sway = SIMD2<Double>.zero
        /// 漂在哪（那一页的坐标），从多高跳起来的，跳了多久。
        var at = SIMD2<Double>.zero
        var high = 0.0
        var age = 0.0
        var turn = 0.0
    }

    static let body = (half: 52.0, tall: 42.0, down: 32.0), berth = SIMD2(52.0, 37)
    static let gravity = 640.0
    /// 从水上跳到头上要多久。
    static let hop = 0.42
    /// 完全在水面底下。
    static let deep = -54.0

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

    var mood = Mood.soak
    /// 现在这样还要多久。
    var left = 0.0
    var heading: Double
    /// 往前划多快，每秒几单位；另外还漂着多快，地上的。
    private(set) var speed = 0.0
    private(set) var drift = SIMD2<Double>.zero
    private var turning = 0.0
    var cruise = 24.0
    var course: Double
    var glance = 0.0
    var crowd = 0.0
    var leaving = false
    var rethink = 0.0
    /// 花掉时往哪边走。
    var flee = 0.0
    /// 头往哪边看，多久换一次。
    var gaze = 0.0
    var turn = 1.0
    /// 眼皮眨下去、哪只耳朵在抖，还要多久。
    var blink = 0.0
    var flick = SIMD2<Double>.zero

    private var joints: Joints
    /// 橘子砸下来、被人一晃，身子往下一沉再浮上来。
    private(set) var dip = Ewe.Spring()
    var hat: Hat
    var fruit = Fruit()
    /// 再过多久轮到它（点一下存放处，一圈一圈传过去；醒过来）。
    var cue: Double?
    /// 离上一圈涟漪划了多远；再过多久冒一个泡、溅一蓬水。
    var wake = 0.0
    var puff = 0.0
    var pad: Int?
    var peek = Wild.Peek()

    /// 身上每一处摆成什么样。
    struct Pose {
        /// 头往左扭、往上抬，身子左边翘起来、船头翘起来，浮起来多少（负的是沉下去）。
        var look = 0.0, nod = 0.0, roll = 0.0, pitch = 0.0, up = 0.0
        /// 两只眼皮合上几成：平时就半睁着。下巴往哪边嚼。耳朵往后甩多少。
        var left = 0.45, right = 0.45, jaw = 0.0, leftEar = 0.0, rightEar = 0.0

        /// 两只眼皮一起。
        var lids: Double {
            get { max(left, right) }
            set { (left, right) = (newValue, newValue) }
        }

        fileprivate var joints: SIMD16<Double> { SIMD16(look, nod, roll, pitch, up, left, right, jaw, leftEar, rightEar, 0, 0, 0, 0, 0, 0) }

        init() {}
        fileprivate init(_ joints: SIMD16<Double>) {
            (look, nod, roll, pitch, up) = (joints[0], joints[1], joints[2], joints[3], joints[4])
            (left, right, jaw, leftEar, rightEar) = (joints[5], joints[6], joints[7], joints[8], joints[9])
        }
    }

    /// 这一步想怎样。
    struct Will {
        /// 朝哪边划，每秒几单位；另外再漂几步，地上的。
        var way: Double
        var pace = 0.0
        var shuffle = SIMD2<Double>.zero
        /// 一秒最多转多少，多久提起、放下速度。
        var agile = 1.1
        var hurry = 0.45
        var pose = Pose()
        /// 头、身子动得多快；沉下去、浮上来多快。
        var quick = 7.0
        var float = 5.0
    }

    init(home: Wild.Home, at: SIMD2<Double>, size: Double, heading: Double, dice: inout Dice) {
        (self.home, self.at, self.size, self.heading) = (home, at, size, heading)
        (goal, den, whole, course) = (at, at, size, heading)
        odd = dice.next()
        turn = dice.between(0.4, 2)
        blink = dice.between(0.5, 4)
        let luck = dice.next()
        hat = luck < 0.22 ? .towel : luck < 0.42 ? .two : .one
        joints = Joints(Pose().joints)
        fruit.turn = dice.between(-0.9, 0.9)
    }

    var ahead: SIMD2<Double> { SIMD2(cos(heading), sin(heading)) }
    var pose: Pose { Pose(joints.at) }
    /// 离水面多高：姿势的，加上晃的。
    var float: Double { joints.at[4] + dip.value }

    var near: Double { at.y }
    var middle: SIMD2<Double> { at - SIMD2(0, 9 * size) }
    var hidden: Double { 48 * size }

    /// 头和身子各一个圆。手指粗，再小的四周也多给一点。
    func reach(to point: SIMD2<Double>) -> Double {
        func far(_ along: Double, _ up: Double, _ half: SIMD2<Double>) -> Double {
            let c = abs(cos(heading)), s = abs(sin(heading)), o = point - at - (Self.screen(ahead * along) - SIMD2(0, up * Ewe.upright)) * size
            return simd_length(o / simd_max(SIMD2(half.x * c + half.y * s, (half.x * s + half.y * c) * Ewe.slant + 6) * size + 6, SIMD2(22, 22)))
        }
        return min(far(22, 18, SIMD2(30, 19)), far(-24, 6, SIMD2(31, 25)))
    }

    mutating func jolt(_ kick: Double) { dip.velocity += kick }
    /// 水一荡，整只往旁边漂。
    mutating func shove(_ push: SIMD2<Double>) {
        let now = drift + push, hard = simd_length(now)
        drift = hard > 150 ? now * (150 / hard) : now
    }
    /// 橘子蹦起来 `high` 那么高。
    mutating func toss(_ high: Double) { if fruit.place == .worn { fruit.rise = max(fruit.rise, (2 * Self.gravity * high).squareRoot()) } }

    /// 直接就是这个样子，不用慢慢变过去。
    mutating func hold(_ pose: Pose = Pose()) {
        joints = Joints(pose.joints)
        (dip, speed, drift, turning, cue, flick) = (Ewe.Spring(), 0, .zero, 0, nil, .zero)
        (fruit.lift, fruit.rise, fruit.lean, fruit.sway) = (0, 0, .zero, .zero)
    }
    /// 一上来就划着；一上来就在水底下。
    mutating func dart(_ way: Double, _ pace: Double) { (heading, course, speed) = (way, way, pace) }
    mutating func dive(_ way: SIMD2<Double>) {
        var pose = Pose()
        pose.up = Self.deep
        hold(pose)
        drift = way
    }

    // MARK: 往前走一步

    mutating func go(_ will: Will, over h: Double) {
        let rate = min(max(Self.turn(from: heading, to: will.way) * 2.6, -will.agile), will.agile)
        turning += (rate - turning) * min(h / 0.18, 1)
        heading += turning * h
        let before = ahead * speed + drift
        speed += (will.pace - speed) * min(h / will.hurry, 1)
        drift += (will.shuffle - drift) * min(h / 0.16, 1)
        let now = ahead * speed + drift
        at += Self.screen(now) * size * h

        var pose = will.pose
        flick = simd_max(flick - h, .zero)
        // 耳朵抖起来是一连串的，飞快。
        if flick.x > 0 { pose.leftEar += 0.55 + 0.55 * sin(flick.x * 48) }
        if flick.y > 0 { pose.rightEar += 0.55 + 0.55 * sin(flick.y * 48) }
        if blink < 0.11 { pose.lids = 1 }
        // 转弯时身子往里歪一点，划得快船头翘起来。
        pose.roll += turning * 0.10
        pose.pitch += min(speed, 700) * 0.00030
        var quick = SIMD16<Double>(repeating: will.quick)
        (quick[4], quick[5], quick[6], quick[7], quick[8], quick[9]) = (will.float, 22, 22, 16, 34, 34)
        joints.go(to: pose.joints, quick: quick, over: h)
        dip.velocity += (-90 * dip.value - 7 * dip.velocity) * h
        dip.value += dip.velocity * h
        carry(simd_clamp((now - before) / h, SIMD2(repeating: -900), SIMD2(repeating: 900)), over: h)
    }

    /// 头上的橘子：往前一冲它往后歪，蹦起来又落回头上。
    private mutating func carry(_ push: SIMD2<Double>, over h: Double) {
        guard fruit.place == .worn || fruit.place == .tossed else { return }
        fruit.sway += (-push * 0.045 - 70 * fruit.lean - 7 * fruit.sway) * h
        fruit.lean = simd_clamp(fruit.lean + fruit.sway * h, SIMD2(repeating: -0.42), SIMD2(repeating: 0.42))
        if fruit.place == .tossed {
            fruit.age += h
            guard fruit.age >= Self.hop else { return }
            fruit.place = .worn
            dip.velocity -= 16
        }
        guard fruit.lift > 0 || fruit.rise != 0 else { return }
        fruit.rise -= Self.gravity * h
        fruit.lift += fruit.rise * h
        guard fruit.lift <= 0 else { return }
        // 落在头上：头往下一沉，再轻轻弹一下。
        dip.velocity += fruit.rise * 0.16
        (fruit.lift, fruit.rise) = (0, fruit.rise < -70 ? -fruit.rise * 0.26 : 0)
    }

    // MARK: 橘子

    /// 花掉了：橘子留在原处，掉进水里。
    mutating func shed() {
        guard fruit.place == .worn || fruit.place == .tossed else { return }
        let top = crown
        fruit.at = at + Self.screen(top.ground) * size
        (fruit.place, fruit.lift, fruit.rise) = (.afloat, max(top.high - Self.bob, 0), 40)
    }
    /// 一上来就漂在 `spot`。
    mutating func strand(at spot: SIMD2<Double>) { (fruit.place, fruit.at, fruit.lift, fruit.rise) = (.afloat, spot, 0, 0) }
    /// 从水上跳到头上。
    mutating func don() {
        guard fruit.place == .afloat else { return }
        (fruit.place, fruit.age, fruit.high, fruit.lift, fruit.rise) = (.tossed, 0, Self.bob + fruit.lift, 0, 0)
    }
    /// 漂着的正中离水面多高。
    static let bob = 2.0

    /// 漂在水上的一小步：掉下来，沉一下，浮上来。掉进水里的那一刻给回 true。
    mutating func settle(over h: Double) -> Bool {
        guard fruit.place == .afloat, fruit.lift != 0 || fruit.rise != 0 else { return false }
        let above = fruit.lift > 0
        fruit.rise += (above ? -Self.gravity : -120 * fruit.lift - 9 * fruit.rise) * h
        fruit.lift += fruit.rise * h
        if abs(fruit.lift) < 0.05, abs(fruit.rise) < 0.5 { (fruit.lift, fruit.rise) = (0, 0) }
        let splash = above && fruit.lift <= 0 && fruit.rise < -50
        if splash { fruit.rise *= 0.45 }
        return splash
    }

    /// 头上的橘子正中在哪：离 `at` 多远（地上的），离水面多高，它自己的单位。和 `onsen.msl` 的 `pose` 一样转。
    private var crown: (ground: SIMD2<Double>, high: Double) {
        let pose = pose
        func spun(_ v: SIMD2<Double>, _ a: Double) -> SIMD2<Double> { SIMD2(cos(a) * v.x - sin(a) * v.y, sin(a) * v.x + cos(a) * v.y) }
        var p = SIMD3(14.0, 0, hat == .towel ? 38.4 : 34.4) - SIMD3(2, 0, 7)
        var v = spun(SIMD2(p.x, p.z), pose.nod)
        (p.x, p.z) = (v.x, v.y)
        v = spun(SIMD2(p.x, p.y), pose.look)
        (p.x, p.y) = (v.x, v.y)
        p += SIMD3(2, 0, 7)
        v = spun(SIMD2(p.y, p.z), pose.roll)
        (p.y, p.z) = (v.x, v.y)
        v = spun(SIMD2(p.x, p.z), pose.pitch)
        return (spun(SIMD2(v.x, p.y), heading), v.y + float + fruit.lift)
    }

    /// 这会儿的橘子，正中踩在屏幕上 `point`（漂着的那个在 `origin` 那一页上）。
    func fruits(at point: SIMD2<Double>, origin: SIMD2<Double>, seen: Double, dusk: Double, time: Double) -> [OnsenPaint.Ball] {
        guard fruit.place != .none else { return [] }
        let top = crown, worn = point + Self.screen(top.ground) * size, swell = 0.9 * sin(time * 1.7 + odd * 30)
        var spot = worn, high = top.high, off = 0.0, lean = fruit.lean
        switch fruit.place {
        case .afloat:
            // 漂着：一上一下，慢慢地晃。
            (spot, high, off) = (fruit.at + origin, Self.bob + fruit.lift + swell, 1)
            lean = SIMD2(0.10 * sin(time * 1.3 + odd * 9), 0.08 * sin(time * 1.1 + odd * 17))
        case .tossed:
            let t = eased(fruit.age / Self.hop)
            (spot, off) = (fruit.at + origin + (worn - fruit.at - origin) * t, 1 - t)
            high = fruit.high + (top.high - fruit.high) * t + 4 * 26 * t * (1 - t)
        default: break
        }
        func ball(_ at: SIMD2<Double>, _ high: Double, _ radius: Double, _ odd: Double) -> OnsenPaint.Ball {
            var ball = OnsenPaint.Ball(at: SIMD2<Float>(at), high: Float(high * size), size: Float(radius * size))
            (ball.lean, ball.turn, ball.seen, ball.dusk, ball.odd) = (SIMD2<Float>(lean), Float(fruit.turn + odd * 2), Float(seen), Float(dusk), Float(odd))
            return ball
        }
        let big = ball(spot, high, hat == .two ? 9.4 : 9, odd)
        guard hat == .two else { return [big] }
        // 小的那个：在头上叠着，漂着时在旁边。
        let aside = SIMD2(15.0, 5) * off + lean * 12 * (1 - off)
        return [big, ball(spot + Self.screen(aside) * size, high + (12.6 + fruit.lift * 0.35) * (1 - off) + 0.7 * sin(time * 1.9 + odd * 11) * off, 6, (odd * 7).truncatingRemainder(dividingBy: 1))]
    }

    // MARK: 给画的那边

    /// 画出来的样子：正中踩在屏幕上 `point`，有 `seen` 那么实，那天有多黑。
    func drawn(at point: SIMD2<Double>, seen: Double, dusk: Double, time: Double) -> OnsenPaint.Shape {
        let pose = pose, breath = sin(2 * .pi * (0.20 + 0.06 * odd) * time + odd * 40)
        var one = OnsenPaint.Shape(at: SIMD2<Float>(point), size: Float(size), heading: Float(heading))
        (one.look, one.nod, one.roll, one.pitch) = (Float(pose.look), Float(pose.nod), Float(pose.roll + 0.018 * sin(time * 0.9 + odd * 20)), Float(pose.pitch + 0.010 * breath))
        (one.up, one.leftLid, one.rightLid, one.jaw) = (Float(float + 0.9 * breath), Float(min(max(pose.left, 0), 1)), Float(min(max(pose.right, 0), 1)), Float(pose.jaw))
        (one.leftEar, one.rightEar) = (Float(pose.leftEar), Float(pose.rightEar))
        (one.towel, one.fruit) = (hat == .towel ? 1 : 0, hat != .towel && (fruit.place == .worn || fruit.place == .tossed) ? Float(max(1 - fruit.lift / 12, 0)) * (fruit.place == .tossed ? Float(eased(fruit.age / Self.hop)) : 1) : 0)
        (one.seen, one.odd, one.dusk) = (Float(seen), Float(odd), Float(dusk))
        return one
    }

    /// 鼻孔在哪：离 `at` 多远，屏幕上的点。
    var nose: SIMD2<Double> {
        let pose = pose, way = heading + pose.look
        return (Self.screen(SIMD2(cos(way), sin(way)) * 52 + SIMD2(-sin(way), cos(way)) * 5.6) - SIMD2(0, (19.6 + float + 46 * sin(pose.nod + pose.pitch)) * Ewe.upright)) * size
    }
}
