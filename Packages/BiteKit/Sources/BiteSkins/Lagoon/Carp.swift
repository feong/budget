import BiteCore
import CoreGraphics
import Foundation
import simd

/// 水里的一条锦鲤。头往哪边去，身子就顺着头游过的路跟过来，拐弯时自己就弯了；尾巴一路摆，使劲时摆得又大又勤，滑行时几乎不动。
///
/// 位置记的是肩膀（身长三成的地方，身子最宽，转弯绕着它），用它住的那一页自己的坐标：左上角是原点，y 往下，和手指的坐标一样。
/// 朝向 0 是朝右，顺时针为正。
struct Carp {
    /// 住在哪一页：某一天（能花的），或者存放处（存下的）。
    enum Home: Hashable {
        case day(Day)
        case store
    }

    /// 是哪天的第几份。存下以后还记着，取回来时认得出是它。存放处里早先存下的没有。
    struct Tag: Hashable {
        var day: Day
        var slot: Int
    }

    enum Act: Equatable {
        /// 自在地游。
        case swim
        /// 花掉了：往前一蹿，潜下去。
        case dive
        /// 在深处，看不见。放回来时从这里浮上来。
        case under
        /// 浮上来。前面可能先等一会儿：荷叶漂开时一条接一条地出来。
        case rise
        /// 换一页：存下的往下游进存放处，取回来的游回那一天。
        case rush
    }

    var home: Home
    var tag: Tag?
    /// 第几种花纹。
    var coat: Int
    /// 叠在一起时谁在上面，大的在上。
    var layer: Double
    /// 从嘴尖到尾巴尖，点。
    var length: Double
    /// 肩膀在哪，头朝哪边。
    var at: SIMD2<Double>
    var heading: Double
    /// 每秒往前几点，每秒转几弧度。
    var speed = 0.0
    var turning = 0.0
    /// 肩膀往后的身子，一节一节连到尾巴尖。
    private(set) var trail: [SIMD2<Double>]
    /// 尾巴摆了几个来回，这会儿摆多大（1 是使足了劲）。
    var beat: Double
    var sway = 0.0
    /// 左右两片胸鳍张开多少，从贴着身子量起（弧度）。
    var fins = SIMD2(0.8, 0.8)

    var act = Act.swim
    /// 这件事做了几秒，负的是还要等几秒才开始。
    var age = 0.0
    /// 沉下去多少：0 是平时，1 是沉到底，负的是浮近水面一点。有多实：0 是看不见。
    var deep = 0.0
    var seen = 1.0

    /// 想去哪，再过多久不管到没到都换个地方。
    var goal: SIMD2<Double>
    var patience = 0.0
    /// 看好的方向：往要去的地方，绕开前面的鱼。再过多久重新看一遍。
    var course: Double
    var look = 0.0
    /// 正前面堵不堵，0 到 1。
    var crowd = 0.0
    /// 平时一秒游身长的几成；这会儿是在使劲还是滑行，还有几秒。
    var cruise = 0.25
    var pushing = true
    var phase = 0.0
    /// 吓着了还有几秒的劲，往哪边窜；再过多久才吓着。
    var fright = 0.0
    var flee = 0.0
    var startle: Double?

    /// 身长按 100 算（`Specimen`）时，肩膀在哪，后面分几节、一节多长。
    static let shoulder = 30.0, joints = 8, joint = 70.0 / 8
    /// 一节最多比前一节多弯多少，弧度。
    static let supple = 0.24

    init(home: Home, tag: Tag?, coat: Int, layer: Double, length: Double, at: SIMD2<Double>, heading: Double, beat: Double) {
        self.home = home
        self.tag = tag
        self.coat = coat
        self.layer = layer
        self.length = length
        self.at = at
        self.heading = heading
        self.beat = beat
        goal = at
        course = heading
        let back = SIMD2(cos(heading), sin(heading)) * (-length / 100 * Self.joint)
        trail = (0...Self.joints).map { at + back * Double($0) }
    }

    /// 身长按 100 算时的 1 是几点。
    var unit: Double { length / 100 }
    var ahead: SIMD2<Double> { SIMD2(cos(heading), sin(heading)) }
    /// 手指点得到：还在水面上，没被花掉。
    var alive: Bool { act == .swim || act == .rise && age > 0 || act == .rush }

    /// 整条搬到别处，姿势不变。
    mutating func move(by shift: SIMD2<Double>) {
        at += shift
        goal += shift
        for index in trail.indices { trail[index] += shift }
    }

    /// 放到 `at`，身子直直地拖在后面。
    mutating func place(at: SIMD2<Double>, heading: Double) {
        self.at = at
        self.heading = heading
        course = heading
        look = 0
        let back = SIMD2(cos(heading), sin(heading)) * (-unit * Self.joint)
        trail = (0...Self.joints).map { at + back * Double($0) }
    }

    /// 肩膀挪过以后，后面的身子一节一节跟上来：每一节都走前一节走过的地方，慢慢自己伸直。
    mutating func follow(over h: Double) {
        let gap = unit * Self.joint
        var before = -ahead
        trail[0] = at
        for index in 1..<trail.count {
            var way = trail[index] - trail[index - 1]
            let far = simd_length(way)
            way = far > 1e-6 ? way / far : before
            way = simd_normalize(way + before * min(h * 1.4, 1))
            // 弯得太过的一节掰回来一点。
            let bend = atan2(before.x * way.y - before.y * way.x, simd_dot(before, way))
            if abs(bend) > Self.supple {
                let turn = bend > 0 ? Self.supple : -Self.supple, c = cos(turn), s = sin(turn)
                way = SIMD2(before.x * c - before.y * s, before.x * s + before.y * c)
            }
            trail[index] = trail[index - 1] + way * gap
            before = way
        }
    }

    /// 画的时候脊背上的点，从嘴尖到尾巴尖，隔得一样远：顺着身子，加上这一刻的摆动。
    /// 摆动从头一路传到尾巴，头几乎不动，越往后摆得越开。
    var spine: [SIMD2<Double>] {
        let nodes = LagoonPaint.Fish.nodes, ahead = ahead
        let line = (0..<nodes).map { index -> SIMD2<Double> in
            let x = 100 * Double(index) / Double(nodes - 1)
            if x <= Self.shoulder { return at + ahead * ((Self.shoulder - x) * unit) }
            let t = (x - Self.shoulder) / Self.joint, i = min(Int(t), Self.joints - 1)
            return trail[i] + (trail[i + 1] - trail[i]) * (t - Double(i))
        }
        guard sway > 0 else { return line }
        return line.enumerated().map { index, point in
            let x = Double(index) / Double(nodes - 1)
            let way = line[min(index + 1, nodes - 1)] - line[max(index - 1, 0)], far = simd_length(way)
            guard far > 1e-6 else { return point }
            let wide = (0.018 - 0.080 * x + 0.170 * x * x) * length * sway
            return point + SIMD2(-way.y, way.x) / far * (wide * sin(2 * .pi * (beat - 0.92 * x)))
        }
    }

    /// `point` 离脊背多远。
    func distance(to point: SIMD2<Double>) -> Double {
        let spine = spine
        return zip(spine, spine.dropFirst()).map { a, b in
            let along = b - a, t = min(max(simd_dot(point - a, along) / max(simd_length_squared(along), 1e-9), 0), 1)
            return simd_distance(point, a + along * t)
        }.min() ?? .infinity
    }

    /// 肩膀往后第 `index` 节在哪。
    func trailing(_ index: Int) -> SIMD2<Double> { trail[index] }

    /// 从朝着 `from` 转到朝着 `to`，近的那边要转多少。
    static func turn(from: Double, to: Double) -> Double {
        let turn = (to - from).truncatingRemainder(dividingBy: 2 * .pi)
        return turn > .pi ? turn - 2 * .pi : turn < -.pi ? turn + 2 * .pi : turn
    }
}
