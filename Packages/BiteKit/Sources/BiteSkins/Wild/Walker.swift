import BiteCore
import CoreGraphics
import Foundation
import simd

/// 在平地上走来走去的一只：企鹅、螃蟹、水豚、刺猬。往哪走、怎么绕开字和按钮、怎么互相让，都是一个路数（下面 `Colony` 那一段）；姿势各管各的。
///
/// `at` 是踩着地的那一点。朝向 0 是朝右，往画面深处（屏幕上往上）转为正。镜头从斜上方看，往深处走 1，屏幕上只往上走 `Ewe.slant`；高 1，屏幕上高 `Ewe.upright`。
/// 走多快、离多远都按它自己的单位算，乘上 `size` 才是点。
protocol Walker: Dweller {
    var heading: Double { get }
    /// 正往哪边走（地上的方向，长 1），每秒几单位。
    var ahead: SIMD2<Double> { get }
    var speed: Double { get }
    /// 看好的方向：往要去的地方，绕开别的。再过多久重新看一遍。正前面堵不堵，0 到 1。
    var course: Double { get set }
    var glance: Double { get set }
    var crowd: Double { get set }
    /// 正从字、按钮底下让出来。过这么久还没出去，就再挑一处。
    var leaving: Bool { get set }
    var rethink: Double { get set }

    /// 身子在屏幕上占多大，从 `at` 量起：左右各多宽，上面多高，下面多低。
    static var body: (half: Double, tall: Double, down: Double) { get }
    /// 两只刚好挨着时，横着、竖着各隔开多少的一半，屏幕上的单位。
    static var berth: SIMD2<Double> { get }
}

extension Walker {
    /// 两只隔几个「刚好挨着」，照屏幕上看的算：前面的挡住后面的太多，看不清，也点不着。
    static func gap(_ away: SIMD2<Double>, _ one: Double, _ other: Double) -> Double { simd_length(away / ((one + other) * berth)) }
    /// 屏幕上隔这么多点，地上隔几点；反过来。
    static func ground(_ gap: SIMD2<Double>) -> SIMD2<Double> { Ewe.ground(gap) }
    static func screen(_ gap: SIMD2<Double>) -> SIMD2<Double> { Ewe.screen(gap) }
    static func turn(from: Double, to: Double) -> Double { Ewe.turn(from: from, to: to) }
    /// 往画面深处走时快几倍：斜着上去（`course` 的 `shy`）绕远，不快一点，慢慢都挤到下面来。
    var climb: Double { 1 + max(sin(heading), 0) }
}

extension Colony where One: Walker {
    /// 脚能踩到的地方：左右整只都在画面里；上面让开刘海，头也要露得全；下面只到字的旁边，屏幕底下那一截留给露出来的几个脑袋。
    /// 第一次设置、试份数时下半截是按钮，只到板子底边。
    func room(_ size: Double, on home: Wild.Home) -> CGRect {
        guard let layout = roster.layout else { return .zero }
        let page = layout.on(home), body = One.body, side = (body.half + 6) * size + 2, top = Double(page.roof) + body.tall * size + 2
        let low = Double(page.floor < layout.size.height ? page.floor - 6 - body.down * size : page.words.maxY + 12)
        return CGRect(x: side, y: top, width: max(Double(layout.size.width) - 2 * side, 40), height: max(low - top, 40))
    }

    /// 脚踩在这几块里，身子就压着字、压在按钮底下了。
    func bars(_ size: Double, on home: Wild.Home, first: Bool = false) -> [CGRect] {
        let body = One.body
        return blocks(on: home, first: first).map { block in
            CGRect(x: Double(block.minX) - body.half * size, y: Double(block.minY) - (body.down + 4) * size, width: Double(block.width) + 2 * body.half * size, height: Double(block.height) + (body.tall + body.down + 6) * size)
        }
    }

    static func gap(_ at: SIMD2<Double>, _ size: Double, _ mate: SIMD2<Double>, _ other: Double) -> Double { One.gap(mate - at, size, other) }

    /// 刚打开时摆在哪：离已经摆好的（`made`）都远，不压着字和按钮。
    func clearing(_ size: Double, among made: [One], on home: Wild.Home, _ dice: inout Dice) -> SIMD2<Double> {
        let room = room(size, on: home), bars = bars(size, on: home, first: true)
        var best = SIMD2(Double(room.midX), Double(room.midY)), most = -Double.infinity
        for _ in 0..<90 {
            let spot = SIMD2(dice.between(room.minX, room.maxX), dice.between(room.minY, room.maxY))
            var near = min(made.map { Self.gap(spot, size, $0.at, $0.size) }.min() ?? 9, 3)
            if bars.contains(where: { $0.contains(CGPoint(x: spot.x, y: spot.y)) }) { near *= 0.02 }
            if near > most { (best, most) = (spot, near) }
        }
        return best
    }

    /// 占着哪儿：正回来的算它要站的地方，走着的算它要去的地方，站着的就是脚下。
    private func stand(_ one: One) -> SIMD2<Double> {
        switch one.act {
        case .back: one.den
        case .travel: one.goal
        default: one.leaving || one.speed > 20 ? one.goal : one.at
        }
    }

    /// 离 `spot` 最近的空地方；别的正站着、正要去的，让给它。
    func settled(_ spot: SIMD2<Double>, size: Double, for mine: Int) -> SIMD2<Double> {
        let home = ones[mine].home, room = room(size, on: home), bars = bars(size, on: home).map { $0.insetBy(dx: -4, dy: -4) }
        let others = ones.indices.filter { $0 != mine && ones[$0].home == home && ones[$0].alive }.map { stand(ones[$0]) }
        var best = spot, least = Double.infinity
        func consider(_ at: SIMD2<Double>) {
            let far = simd_distance(at, spot)
            guard far < least, !bars.contains(where: { $0.contains(CGPoint(x: at.x, y: at.y)) }) else { return }
            let taken = others.contains { One.gap($0 - at, size, size) < 0.8 } ? 90.0 : 0
            if far + taken < least { (best, least) = (at, far + taken) }
        }
        consider(SIMD2(min(max(spot.x, Double(room.minX)), Double(room.maxX)), min(max(spot.y, Double(room.minY)), Double(room.maxY))))
        if least < 1 { return best }
        for x in stride(from: Double(room.minX), through: Double(room.maxX), by: 8) { for y in stride(from: Double(room.minY), through: Double(room.maxY), by: 8) { consider(SIMD2(x, y)) } }
        return best
    }

    /// 站在 `bar` 里面时，退到最近的那条边外面是哪里；本来就在外面的不动。
    private static func beside(_ bar: CGRect, _ at: SIMD2<Double>) -> SIMD2<Double> {
        guard bar.contains(CGPoint(x: at.x, y: at.y)) else { return at }
        let edges = [SIMD2(Double(bar.minX) - 1, at.y), SIMD2(Double(bar.maxX) + 1, at.y), SIMD2(at.x, Double(bar.minY) - 1), SIMD2(at.x, Double(bar.maxY) + 1)]
        return edges.min { simd_distance($0, at) < simd_distance($1, at) } ?? at
    }

    /// 接着往哪儿走：随便挑几处，取离别的最远的。路上要穿过字、按钮的不去。`liking` 是喜不喜欢去那儿，越大越想去。
    func spot(for index: Int, _ one: One, liking: (SIMD2<Double>) -> Double = { _ in 1 }) -> SIMD2<Double> {
        // 正踩着边的，当它先退出来了，再看路上穿不穿过去。
        let room = room(one.size, on: one.home), bars = bars(one.size, on: one.home).map { (block: $0, from: Self.beside($0, one.at)) }
        var best = one.at, most = -Double.infinity, tries = 0
        for _ in 0..<60 where tries < 8 {
            let spot = SIMD2(roster.dice.between(room.minX, room.maxX), roster.dice.between(room.minY, room.maxY))
            guard !bars.contains(where: { Wild.crosses($0.block, $0.from, spot) }) else { continue }
            tries += 1
            var near = min(simd_distance(one.at, spot) / (60 * one.size), 2.4)
            for other in ones.indices where other != index && ones[other].home == one.home && ones[other].alive {
                near = min(near, Self.gap(spot, one.size, ones[other].at, ones[other].size), 1.2 * Self.gap(spot, one.size, ones[other].goal, ones[other].size))
            }
            near *= liking(spot)
            if near > most { (best, most) = (spot, near) }
        }
        return best
    }

    /// 往 `want` 那边去，照着它左右各试几个方向，挑往前一两秒里最空的。`agile` 是一次最多离这会儿的朝向拐多少。
    /// 正让开字和按钮的（`leaving`），先出去再说，同伴自己会躲。
    /// `shy` 是不愿意背对着人：直着往画面深处走只看得见背，要上去就斜着走之字形，脸才露得出来。
    func course(_ index: Int, _ one: One, toward want: Double, agile: Double = 1.6, shy: Bool = false) -> Double {
        let toward = one.heading + min(max(One.turn(from: one.heading, to: want), -agile), agile), room = room(one.size, on: one.home), bars = bars(one.size, on: one.home), far = simd_length(One.ground(one.goal - one.at)) / one.size
        var best = toward, least = Double.infinity
        for side in -5...5 {
            let way = toward + Double(side) * 0.30, ahead = One.screen(SIMD2(cos(way), sin(way))) * one.size
            var cost = abs(Double(side)) * 0.12
            // 已经斜着往哪边走，就接着往哪边，不来回扭。
            if shy { cost += 1.5 * Ewe.smooth((sin(way) - 0.25) / 0.55) + 0.15 * abs(One.turn(from: one.heading, to: way)) }
            for later in [0.9, 2.4] {
                let there = one.at + ahead * min(8 + max(one.speed, 12) * later, far)
                for other in ones.indices where other != index && ones[other].home == one.home && ones[other].alive {
                    let mate = ones[other], gap = One.gap(there - mate.at - One.screen(mate.ahead) * (mate.speed * mate.size * later), one.size, mate.size)
                    if gap < 1.25 { cost += (1.25 - gap) * (one.leaving ? 0.8 : 2.2) }
                }
                cost += (max(Double(room.minX) - there.x, there.x - Double(room.maxX), 0) + max(Double(room.minY) - there.y, there.y - Double(room.maxY), 0) * 1.6) / (9 * one.size)
                if !one.leaving || later > 1, bars.contains(where: { $0.contains(CGPoint(x: there.x, y: there.y)) }) { cost += 1.8 }
            }
            if cost < least { (best, least) = (way, cost) }
        }
        return best
    }

    /// 正前面堵不堵，0 到 1：堵着就慢下来，让前面的先过去。
    func crowd(_ index: Int, _ one: One) -> Double {
        let here = one.at + One.screen(one.ahead) * (16 + one.speed * 0.5) * one.size
        return min(max(ones.indices.filter { $0 != index && ones[$0].home == one.home && ones[$0].alive }.map { (0.9 - One.gap(ones[$0].at - here, one.size, ones[$0].size)) * 2 }.max() ?? 0, 0), 1)
    }

    /// 挨得太近的互相让开，往旁边挪几小步；每秒几单位，地上的。
    func apart(_ index: Int, _ one: One) -> SIMD2<Double> {
        var push = SIMD2<Double>.zero
        for other in ones.indices where other != index && ones[other].home == one.home && ones[other].act == .roam {
            let away = one.at - ones[other].at, gap = One.gap(away, one.size, ones[other].size)
            if gap < 0.92, gap > 0.001 { push += simd_normalize(One.ground(away)) * (0.92 - gap) * 34 }
        }
        return push
    }

    /// 出了边，慢慢挪回来；每秒几单位，地上的。
    func inward(_ one: One) -> SIMD2<Double> {
        let room = room(one.size, on: one.home), inside = SIMD2(min(max(one.at.x, Double(room.minX)), Double(room.maxX)), min(max(one.at.y, Double(room.minY)), Double(room.maxY)))
        return One.ground(inside - one.at) / one.size * 1.6
    }

    /// 按钮刚出来，正在底下：手里的事都放下（`walk` 是走起来），快步让到最近的空地方。走路时擦到一点边不算，慢慢就绕开了。
    func makeWay(_ index: Int, _ one: inout One, walk: (inout One) -> Void) {
        let bars = bars(one.size, on: one.home), here = CGPoint(x: one.at.x, y: one.at.y), under = bars.contains { $0.insetBy(dx: one.leaving ? 0 : 3, dy: one.leaving ? 0 : 3).contains(here) }
        one.rethink -= Tempo.step
        if under, !one.leaving || simd_distance(one.goal, one.at) < 6 || one.rethink <= 0 {
            walk(&one)
            one.goal = settled(one.at, size: one.size, for: index)
            (one.leaving, one.glance, one.rethink) = (true, 0, 1)
        } else if !under {
            one.leaving = false
        }
    }
}

/// 一身的关节：每一处都是一根不来回晃的弹簧（同 `Ewe.Spring`），一次一起算。各是什么，用它的自己说。
struct Joints {
    var at: SIMD16<Double>
    private var speed = SIMD16<Double>.zero

    init(_ at: SIMD16<Double>) { self.at = at }

    /// `quick` 越大到得越快，差不多 4 / quick 秒到。
    mutating func go(to goal: SIMD16<Double>, quick: SIMD16<Double>, over h: Double) {
        speed += (quick * quick * (goal - at) - 2 * quick * speed) * h
        at += speed * h
    }
}

/// 存放处里聚在一起的一群：第几只站在哪。从正中往外一圈一圈地排，再添多少只，前面的都不用挪。手机一歪，整群往低的那边滑过去一点。地上的单位。
struct Camp {
    let places: [SIMD2<Double>]
    /// 前几个位置从正中往左右、往前后各占多远。
    private let reach: [SIMD2<Double>]
    /// 滑开了多远，正往哪边滑。
    var skid = SIMD2<Double>.zero
    var drift = SIMD2<Double>.zero

    /// `places` 按从里到外排好。
    init(_ places: [SIMD2<Double>]) {
        self.places = places
        var most = SIMD2<Double>.zero
        reach = places.map { place in
            most = simd_max(most, simd_abs(place))
            return most
        }
    }

    /// 前 `count` 个位置占的一块，从正中量起的一半。
    func spread(_ count: Int) -> SIMD2<Double> { reach[min(max(count, 1), reach.count) - 1] }
    func place(_ index: Int) -> SIMD2<Double> { places[min(max(index, 0), places.count - 1)] }

    /// 往低的那边（`pull`，屏幕上的方向，g）滑一小步，最远滑到 `most`。站平了慢慢挪回来。
    mutating func slide(_ pull: SIMD2<Double>, most: SIMD2<Double>, over h: Double) {
        drift += ((simd_length(pull) > Sense.footing ? SIMD2(pull.x, -pull.y) * 560 : -1.5 * skid) - 2.8 * drift) * h
        skid += drift * h
        for axis in 0..<2 where abs(skid[axis]) > most[axis] {
            skid[axis] = min(max(skid[axis], -most[axis]), most[axis])
            if drift[axis] * skid[axis] > 0 { drift[axis] = 0 }
        }
    }
}
