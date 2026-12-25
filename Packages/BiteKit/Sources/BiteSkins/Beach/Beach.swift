import BiteCore
import CoreGraphics
import Foundation
import Metal
import simd

/// 螃蟹的那片沙滩（`Wild`）：整块屏幕都是沙子，最上面一浪一浪的海，今天的几只横着跑来跑去，跑过的地方留下脚印；往下是同一片沙滩，存下的都在那里排好队，踩着一个拍子跳舞。
/// 花掉一只，它举起两只钳子愣一下，一溜烟横着跑出画面；放回来，再从那边横着跑回来；存下的，举着钳子跑进存放处，加进队伍里一起跳。
/// 还没轮到的那天天没亮，都埋在沙里，只露着两只眼睛；轮到时一只接一只蹦出来。
///
/// 这里只算螃蟹怎么走、镜头底下看到什么，不管画（`BeachPaint`）；该有哪几只、谁花掉了谁放回了，管账的（`Colony`）会说。
@MainActor final class Beach: Colony {
    var roster = Roster<Crab>(seed: 0xC4A8)
    let trek = 0.6
    nonisolated static let capacity = 60

    /// 一天 `count` 只时一单位几点：少的画得大。按 402 × 874 的屏幕量。
    static func size(of count: Int) -> Double { 0.80 + Double(10 - min(max(count, 3), 10)) * 0.066 }

    /// 沙上的一步脚印。过一会儿就被风吹平了。
    private struct Mark {
        var home: Wild.Home
        var at: SIMD2<Double>
        var size: Double
        var heading: Double
        var way: SIMD2<Float>
        var kind: Float
        var born: Double
    }
    /// 溅起来的一蓬沙；手指按出来的一个坑；一个泡泡。
    private struct Burst {
        var home: Wild.Home
        var at: SIMD2<Double>
        var speed: SIMD2<Double>
        var size: Double
        var born: Double
        var odd: Double
    }
    private var marks: [Mark] = []
    private var bursts: [Burst] = []
    private var pokes: [Burst] = []
    private var bubbles: [Burst] = []
    /// 脚印留多久，秒。
    private static let lasting = 14.0

    // MARK: 该有哪几只

    func brood(_ count: Int, on day: Day) -> [Crab] {
        var dice = Dice(state: UInt64(bitPattern: Int64(day.number)) &* 31 &+ UInt64(max(count, 0)))
        var made: [Crab] = []
        for slot in 0..<max(count, 0) {
            let size = Self.size(of: count) * zoom * dice.between(0.94, 1.06), at = clearing(size, among: made, on: .day(day), &dice)
            var one = Crab(home: .day(day), at: at, size: size, heading: -.pi / 2 + dice.between(-0.7, 0.7), dice: &dice)
            begin(&one, [.scuttle, .wave, .scuttle, .eat, .scuttle, .look, .scuttle, .bubble, .scuttle, .eat][slot % 10], &dice)
            one.left *= dice.between(0.3, 1)
            made.append(one)
        }
        return made
    }

    func another(among total: Int) -> Crab {
        var one = Crab(home: .store, at: .zero, size: kept(total), heading: -.pi / 2, dice: &roster.dice)
        one.pad = freePad()
        one.at = station(one, among: total)
        (one.goal, one.den) = (one.at, one.at)
        return one
    }

    /// 走了几只，外面的往里补上空出来的位置；大小也跟着变。
    func arranged() {
        let mine = ones.indices.filter { ones[$0].home == .store }, total = mine.count, size = kept(total)
        var free = Set(0..<total).subtracting(mine.compactMap { ones[$0].pad })
        for index in mine {
            roster.ones[index].whole = size
            guard ones[index].pad.map({ $0 >= total }) ?? true else { continue }
            let here = Crab.ground(ones[index].at - middle(total)) / size
            guard let pad = free.min(by: { simd_distance(camp.place($0), here) < simd_distance(camp.place($1), here) }) else { continue }
            free.remove(pad)
            roster.ones[index].pad = pad
        }
    }

    // MARK: 存放处那一群

    /// 一排一排错开站，从正中往外排。
    private var camp = Camp({
        let rows = -9...9, columns = -9...9
        let all = rows.flatMap { row in columns.map { SIMD2(Double($0) * 84 + (row % 2 == 0 ? 0 : 42), Double(row) * 56) } }
        return Array(all.sorted { simd_length(($0 - SIMD2(1, 2)) * SIMD2(1.12, 1)) < simd_length(($1 - SIMD2(1, 2)) * SIMD2(1.12, 1)) }.prefix(90))
    }())

    /// 存放处里 `count` 只时一单位几点：多了画得小，整群都要放得进空着的那一块。
    func kept(_ count: Int) -> Double {
        let high = Double(roster.layout?.clear.height ?? 262), wide = Double(roster.layout?.size.width ?? 402), spread = camp.spread(min(count, Self.capacity))
        return min(0.96 * zoom, (high - 4) / (2 * spread.y * Ewe.slant + 74), (wide - 12) / (2 * spread.x + 128))
    }
    /// 那一群的正中，脚踩着的地方，存放处那一页的坐标。
    private func middle(_ count: Int) -> SIMD2<Double> {
        let clear = roster.layout?.clear ?? CGRect(x: 0, y: 212, width: 402, height: 262)
        return SIMD2(Double(clear.midX), Double(clear.midY) + 13 * kept(count))
    }
    private func station(_ one: Crab, among total: Int) -> SIMD2<Double> { middle(total) + Crab.screen(camp.place(one.pad ?? 0) + camp.skid) * kept(total) }
    private var stored: Int { ones.count { $0.home == .store } }

    /// 还空着的头一个位置。
    private func freePad() -> Int {
        let taken = Set(ones.compactMap { $0.home == .store ? $0.pad : nil })
        return camp.places.indices.first { !taken.contains($0) } ?? 0
    }

    func tick() {
        let time = roster.time
        if let first = marks.first, time - first.born > Self.lasting { marks.removeFirst() }
        bursts.removeAll { time - $0.born > 0.8 }
        pokes.removeAll { time - $0.born > Self.lasting }
        bubbles.removeAll { time - $0.born > 1.0 + $0.odd }
        // 手机一歪，都往低的那边跑，到边上收住。
        let total = stored
        if let layout = roster.layout, total > 0 {
            let size = kept(total), spread = camp.spread(total)
            camp.slide(roster.sense.downhill, most: simd_max(SIMD2(Double(layout.size.width) / 2 / size - spread.x - 48, (Double(layout.clear.height) / size - 60) / 2 / Ewe.slant - spread.y), .zero), over: Tempo.step)
        }
        // 两只挨得近的，时不时对上：都举起钳子比一比。
        guard !roster.calm else { return }
        meeting -= Tempo.step
        guard meeting <= 0 else { return }
        meeting = roster.dice.between(0.6, 1.6)
        let idle = ones.indices.filter { ones[$0].act == .roam && ones[$0].home != .store && [.look, .eat, .scuttle].contains(ones[$0].mood) && !ones[$0].leaving && ones[$0].rethink <= 0 && sees(ones[$0].home) }
        for (turn, one) in idle.enumerated() {
            guard let two = idle[(turn + 1)...].first(where: { ones[$0].home == ones[one].home && Crab.gap(ones[$0].at - ones[one].at, ones[one].size, ones[$0].size) < 1.30 }) else { continue }
            let long = roster.dice.between(1.3, 2.2)
            for (mine, other) in [(one, two), (two, one)] {
                let way = Crab.ground(ones[other].at - ones[mine].at)
                var next = ones[mine]
                begin(&next, .spar)
                (next.left, next.flee) = (long + roster.dice.between(0, 0.3), atan2(way.y, way.x))
                roster.ones[mine] = next
            }
            return
        }
    }
    /// 再过多久看看有没有谁和谁对上了。
    private var meeting = 1.0

    // MARK: 一只螃蟹要做的几件事

    /// 换一件事做。
    private func begin(_ one: inout Crab, _ mood: Crab.Mood, _ dice: inout Dice) {
        one.mood = mood
        switch mood {
        case .scuttle: (one.left, one.cruise, one.dash, one.glance) = (dice.between(3, 7), dice.between(58, 104), dice.between(0.4, 1.1), 0)
        case .look: one.left = dice.between(0.8, 1.8)
        case .eat: one.left = dice.between(2.2, 4.2)
        case .wave: one.left = dice.between(2.0, 3.2)
        case .bubble: (one.left, one.puff) = (dice.between(1.8, 2.8), 0.3)
        case .spar: one.left = 1.6
        case .buried: one.left = .infinity
        }
    }
    private func begin(_ one: inout Crab, _ mood: Crab.Mood) { begin(&one, mood, &roster.dice) }

    /// 花掉：往近的那边横着跑出去。
    func leave(_ index: Int) {
        var one = ones[index]
        let wide = Double(roster.layout?.size.width ?? 402), x = one.at.x + origin(one.home).x
        let right = abs(x / wide - 0.5) < 0.12 ? cos(one.course) >= 0 : x > wide / 2
        // 挨着字的从旁边直着出去，别从字底下跑过去。
        let low = one.at.y > Double(roster.layout?.on(one.home).words.minY ?? .infinity) - 40, slope = low ? 0 : roster.dice.between(-0.22, 0.10)
        one.flee = right ? slope : .pi - slope
        (one.cue, one.leaving, one.duck) = (nil, false, 0)
        roster.ones[index] = one
        // 近处的几只看着它走。
        for other in ones.indices where other != index && ones[other].home == one.home && ones[other].act == .roam && [.look, .eat, .wave, .bubble].contains(ones[other].mood) {
            if simd_distance(ones[other].at, one.at) < 170 * one.size { attend(other, to: one.at) }
        }
    }

    func comeBack(_ index: Int, gone: Bool) {
        var one = ones[index]
        one.den = settled(one.den, size: one.whole, for: index)
        let wide = Double(roster.layout?.size.width ?? 402), far = 86 * one.whole, x = one.at.x + origin(one.home).x
        if gone || x < -far || x > wide + far {
            one.size = one.whole
            one.hold()
            one.at = SIMD2((cos(one.flee) >= 0 ? wide + far : -far) - origin(one.home).x, one.den.y + roster.dice.between(-14, 10))
            let way = Crab.ground(one.den - one.at)
            one.dart(atan2(way.y, way.x), 420)
            one.heading = one.sideways(one.course)
        }
        one.mood = .look
        roster.ones[index] = one
    }

    /// 新来的从近的那边跑进来。
    func enter(_ index: Int) { roster.ones[index].flee = ones[index].den.x < Double(roster.layout?.size.width ?? 402) / 2 ? .pi : 0 }

    /// 正跑着的换个地方去；站着的不用。
    func stay(_ index: Int) {
        guard ones[index].mood == .scuttle, !ones[index].leaving else { return }
        (roster.ones[index].goal, roster.ones[index].glance) = (errand(for: index, ones[index]), 0)
    }

    func setOut(_ index: Int, to spot: Crab?) {
        var one = ones[index]
        (one.cue, one.duck, one.leaving) = (nil, 0, false)
        if let spot {
            (one.goal, one.den, one.whole, one.pad) = (spot.at, spot.at, spot.size, nil)
        } else {
            // 加进队伍里：空着的位置里最靠上的。
            let total = stored, taken = Set(ones.indices.compactMap { $0 != index && ones[$0].home == .store ? ones[$0].pad : nil })
            one.pad = (0..<max(total, 1)).filter { !taken.contains($0) }.max { camp.place($0).y < camp.place($1).y } ?? freePad()
            one.whole = kept(total)
            one.goal = station(one, among: total)
        }
        one.mood = .look
        roster.ones[index] = one
    }

    func passBy(_ index: Int, order: Int) {
        guard let layout = roster.layout else { return }
        var one = ones[index]
        one.size = Self.size(of: roster.stock?.pages.first?.count ?? 6) * zoom
        one.at = SIMD2(-70 * one.size, Double(layout.size.height) * (0.26 + 0.05 * Double(order % 6))) - origin(.store)
        one.goal = station(one, among: stored)
        one.hold()
        one.dart(-0.3, 420)
        (one.act, one.age, one.heading) = (.travel, -0.09 * Double(order), one.sideways(one.course))
        roster.ones[index] = one
    }

    /// 埋进沙里。
    func doze(_ index: Int, now: Bool) {
        var one = ones[index]
        begin(&one, .buried)
        (one.leaving, one.cue) = (false, nil)
        if now {
            one.heading = -.pi / 2 + (one.odd - 0.5) * 0.9
            one.hold(Self.sunk(one))
        }
        roster.ones[index] = one
    }
    private static func sunk(_ one: Crab) -> Crab.Pose {
        var pose = Crab.Pose()
        (pose.bury, pose.look, pose.tuck) = (1, one.gaze * 0.8, 0.5)
        return pose
    }

    /// 蹦出来，醒了。
    func rouse(_ index: Int, order: Int, seen: Bool) {
        var one = ones[index]
        if seen {
            one.cue = 0.3 + 0.17 * Double(order)
        } else {
            one.hold()
            begin(&one, order % 2 == 0 ? .scuttle : .look)
        }
        roster.ones[index] = one
    }

    func freeze(_ index: Int) {
        var one = ones[index]
        let asleep = page(one.home)?.closed ?? false
        one.size = one.whole
        if one.home == .store { one.at = station(one, among: stored) }
        one.heading = -.pi / 2 + (one.odd - 0.5) * (one.home == .store ? 0.3 : 1.1)
        var pose = Crab.Pose()
        // 减弱动态效果时停在一个好看的样子上：有的举着大钳子，有的抱着。
        (pose.look, pose.left, pose.right) = (one.gaze * 0.6, one.big > 0 && one.odd > 0.4 ? 0.9 : 0, one.big < 0 && one.odd > 0.4 ? 0.9 : 0)
        one.hold(asleep ? Self.sunk(one) : pose)
        begin(&one, asleep ? .buried : .look)
        roster.ones[index] = one
        if still { (marks, bursts, pokes, bubbles, camp.skid, camp.drift) = ([], [], [], [], .zero, .zero) }
    }

    /// 眼睛转过去，往 `point` 那边看一会儿。
    private func attend(_ index: Int, to point: SIMD2<Double>) {
        let way = Crab.ground(point - ones[index].at)
        (roster.ones[index].mood, roster.ones[index].left) = (.look, roster.dice.between(0.9, 1.5))
        roster.ones[index].gaze = min(max(Crab.turn(from: ones[index].heading, to: atan2(way.y, way.x)), -1.3), 1.3)
        roster.ones[index].blink = 6
    }

    /// 点了一下沙子，按出一个小坑。存放处里从手指那里一圈一圈地钻进沙里，再一只只蹦出来；今天的几只眼睛转过来看：手指多半是想点它，没点准。
    func ripple(at point: SIMD2<Double>, in home: Wild.Home) {
        pokes.append(Burst(home: home, at: point, speed: .zero, size: zoom, born: roster.time, odd: 0))
        for index in ones.indices where ones[index].home == home && ones[index].act == .roam {
            let away = ones[index].middle - point, far = simd_length(away * SIMD2(1, 1.4))
            if home == .store {
                roster.ones[index].cue = min(ones[index].cue ?? .infinity, far / 420)
            } else if ones[index].mood == .buried {
                if far < 90 { roster.ones[index].rethink = 1.0 }
            } else if far < 210, ones[index].mood != .spar, !ones[index].leaving {
                attend(index, to: point)
            }
        }
    }

    /// 还没轮到：伸出大钳子摆两下，又埋回去了。
    func refuse(_ index: Int) { roster.ones[index].rethink = 1.5 }

    /// 手机猛地一晃：都吓得蹦起来。
    func shaken(_ kick: SIMD2<Double>) {
        for index in ones.indices where ones[index].home == .store && ones[index].act == .roam && !ones[index].aloft && ones[index].duck <= 0 {
            roster.ones[index].leap(min(simd_length(kick) * 6, 20) * roster.dice.between(0.7, 1.2))
        }
    }

    // MARK: 往前走

    /// 接着往哪儿跑：横着去的多，直着往里、往外的少。
    private func errand(for index: Int, _ one: Crab) -> SIMD2<Double> {
        spot(for: index, one) { spot in
            let way = simd_abs(spot - one.at)
            return 0.4 + 0.6 * way.x / max(simd_length(way), 1)
        }
    }

    func step(_ index: Int) {
        let h = Tempo.step
        var one = ones[index], will = Crab.Will(face: Self.front(one), way: one.course)
        defer { roster.ones[index] = one }
        let before = one.stride
        // 眼睛隔一会儿换一边看，时不时眨一下：收下去再竖起来，有时只眨一只。
        one.blink -= h
        if one.blink <= 0 {
            let luck = roster.dice.next()
            (one.gaze, one.blink) = (roster.dice.between(-1.1, 1.1), roster.dice.between(0.7, 2.4))
            if luck < 0.45, one.act == .roam { one.lids = SIMD2(luck < 0.34 ? 0.15 : 0, luck < 0.28 || luck > 0.34 ? 0.15 : 0) }
        }
        grow(&one)
        switch one.act {
        case .gone: return
        // 排着队等着走的，还和平时一样；等着进来的，在外面待着。
        case .leave where one.age < 0: roam(index, &one, &will)
        case .back where one.age < 0: return
        case .leave: runOff(&one, &will)
        case .back: runBack(&one, &will)
        case .travel where one.age >= 0: travel(&one, &will)
        case .travel: will.pose.claws = 0.8
        case .roam:
            if one.home != .store { roam(index, &one, &will) } else if lift(one) > 0.001 { visit(&one, &will) } else { rave(&one, &will) }
            if pressed(one) {
                // 手指按着：站住，两只钳子举起来投降，直直地看着你。
                will = Crab.Will(face: -.pi / 2, way: one.course, hurry: 0.05, quick: 20)
                (will.pose.claws, will.pose.open, will.pose.up, will.pose.roll) = (1.12, 0.6, -3, 0.02 * sin(roster.time * 46))
                one.lids = .zero
            }
        }
        let here = one.at
        one.go(will, over: h)
        // 露头的在哪由镜头说了算（`perched`），自己只管姿势；自己的位置照旧空着等它。
        if one.home == .store, lift(one) > 0.001 {
            one.at = here + (station(one, among: stored) - here) * min(h / 0.20, 1)
            one.goal = one.at
            return
        }
        kick(&one)
        track(one, since: before)
    }

    /// 站住了脸朝哪边：朝着看的人，各偏一点。
    private static func front(_ one: Crab) -> Double { -.pi / 2 + (one.odd - 0.5) * 0.8 }

    /// 脚印最多留几个：给今天底下那几行、每只埋着的那一圈沙留着地方。
    static let mostSteps = BeachPaint.mostPrints - 2 * (trail.count + 1) - BeachPaint.most

    /// 踩过的地方留下脚印：一次一组四只脚。
    private func track(_ one: Crab, since before: Double) {
        if marks.count > Self.mostSteps { marks.removeFirst(60) }
        let step = (one.stride / .pi).rounded(.down)
        guard step != (before / .pi).rounded(.down), one.going > 0.35, !one.aloft, one.pose.bury < 0.3, one.home != .store || one.act == .travel else { return }
        let shape = one.drawn(at: .zero, seen: 1, dusk: 0, time: roster.time)
        marks.append(Mark(home: one.home, at: one.at, size: one.size, heading: one.heading, way: shape.way * shape.going, kind: step.truncatingRemainder(dividingBy: 2) == 0 ? -1 : 1, born: roster.time))
    }

    /// 跑得急，脚底下蹬起一蓬一蓬的沙。
    private func kick(_ one: inout Crab) {
        guard one.speed > 240, one.act != .roam else { return }
        one.puff -= Tempo.step
        guard one.puff <= 0 else { return }
        one.puff = 0.075
        let back = -Crab.screen(one.ahead)
        bursts.append(Burst(home: one.home, at: one.at + back * 26 * one.size, speed: (back * 90 + SIMD2(0, -46)) * one.size, size: 0.85 * one.size, born: roster.time, odd: roster.dice.next()))
    }

    /// 钻出来、钻进去，四周溅开一圈沙。
    private func scatter(_ one: Crab, _ many: Int = 4) {
        for k in 0..<many {
            let way = Crab.screen(SIMD2(cos(Double(k) * 2 * .pi / Double(many) + one.odd * 6), sin(Double(k) * 2 * .pi / Double(many) + one.odd * 6)))
            bursts.append(Burst(home: one.home, at: one.at + way * 18 * one.size, speed: (way * 100 + SIMD2(0, -62)) * one.size, size: one.size, born: roster.time, odd: roster.dice.next()))
        }
    }

    /// 举起两只钳子愣一下，横着跑出画面。
    private func runOff(_ one: inout Crab, _ will: inout Crab.Will) {
        (will.pose.claws, will.pose.open, will.pose.look, will.quick) = (1.1 + 0.12 * sin(one.age * 30), 0.55, 0, 22)
        if one.age < Tempo.step * 1.5 { one.leap(9) }
        will.way = one.flee
        if one.age < 0.34 {
            (will.face, will.pace, will.hurry, will.pose.up) = (-.pi / 2, 0, 0.05, 5)
        } else {
            (will.face, will.agile, will.pace, will.hurry) = (one.sideways(one.flee), 9, 660, 0.30)
        }
        let x = one.at.x + origin(one.home).x, far = 72 * one.size
        if x < -far || x > Double(roster.layout?.size.width ?? 402) + far || one.age > 3.4 || !sees(one.home) { (one.act, one.seen) = (.gone, 0) }
    }

    /// 从跑出去的那边横着跑回来，停住，放下钳子。
    private func runBack(_ one: inout Crab, _ will: inout Crab.Will) {
        let away = Crab.ground(one.den - one.at) / one.size, far = simd_length(away)
        will.way = far > 2 ? atan2(away.y, away.x) : one.course
        one.course = will.way
        (will.pace, will.hurry, will.agile) = (min(620, 4 + 4.2 * far), 0.09, 9)
        if far > 30 { (will.face, will.pose.claws, will.pose.open, will.quick) = (one.sideways(will.way), 0.95 + 0.12 * sin(one.age * 30), 0.45, 20) }
        guard far < 5 || one.age > 5 else { return }
        one.act = .roam
        begin(&one, .look)
        one.goal = one.at
        one.leap(4)
    }

    /// 举着钳子跑到另一页。
    private func travel(_ one: inout Crab, _ will: inout Crab.Will) {
        if one.home == .store { one.goal = station(one, among: stored) }
        // 从屏幕底下上来的，没人看见它原来多大。
        if one.home != .store, one.at.y > Double(roster.layout?.size.height ?? 874) { one.size = one.whole }
        let away = Crab.ground(one.goal - one.at) / one.size, far = simd_length(away)
        will.way = far > 2 ? atan2(away.y, away.x) : one.course
        one.course = will.way
        (will.pace, will.hurry, will.agile) = (min(1250 * zoom / one.size, 6 + 3.9 * far), 0.10, 9)
        if far > 40 { will.face = one.sideways(will.way) }
        let swing = 0.35 * sin(one.age * 13)
        (will.pose.left, will.pose.right, will.pose.open, will.quick) = (0.85 + swing, 0.85 - swing, 0.4, 20)
        // 存放处里画得小。变小变大都在存放处那一段里：在今天这一页上就越跑越小，看着像变成了小螃蟹。
        if one.home != .store || one.at.y > -20 { one.size += (one.whole - one.size) * min(Tempo.step / 0.28, 1) }
        guard far < 7 || one.age > 3.6 else { return }
        one.act = .roam
        begin(&one, .look)
        one.goal = one.at
    }

    /// 存放处里：踩着一个拍子跳舞，两拍一秒，八拍换一个动作：左右招手，举着钳子蹦，一起横着走四步再走回来，一排一排地起人浪。从正中往外慢一点点，像水波。
    private func rave(_ one: inout Crab, _ will: inout Crab.Will) {
        let h = Tempo.step, total = stored, place = camp.place(one.pad ?? 0)
        one.size += (one.whole - one.size) * min(h / 0.6, 1)
        if let cue = one.cue {
            one.cue = cue > h ? cue - h : nil
            if one.cue == nil, one.duck <= 0 {
                one.duck = 0.95
                scatter(one, 2)
            }
        }
        var sway = SIMD2<Double>.zero
        if one.duck > 0 {
            // 一头钻进沙里，过一会儿蹦出来。
            let was = one.duck
            one.duck -= h
            (will.pose.bury, will.dig, will.pose.tuck) = (one.duck > 0.36 ? 1.55 : 0, one.duck > 0.36 ? 19 : 26, one.duck > 0.36 ? 0.7 : 0)
            if was > 0.36, one.duck <= 0.36 {
                one.leap(20)
                scatter(one, 3)
            }
            if one.duck <= 0.36 { (will.pose.claws, will.pose.open, will.quick) = (1.1, 0.6, 24) }
        } else {
            let beat = roster.time * 2.05 - simd_length(place) / 1100 + 40, bar = beat / 8, swing = sin(.pi * beat), bounce = abs(swing)
            (will.quick, will.pose.look) = (17, 0.35 * swing)
            switch Int(bar) % 4 {
            case 0:
                (will.pose.left, will.pose.right) = swing > 0 ? (1.05, 0.2) : (0.2, 1.05)
                (will.pose.roll, will.pose.up, sway.x) = (0.12 * swing, 1 + 3 * bounce, 9 * swing)
            case 1:
                (will.pose.claws, will.pose.open, will.pose.up) = (1.12, bounce > 0.7 ? 0.10 : 0.65, 8 * bounce - 1)
            case 2:
                let far = bar.truncatingRemainder(dividingBy: 1), there = 1 - abs(abs(4 * far - 2) - 1), side = far < 0.5 ? 1.0 : -1
                (sway.x, will.pose.claws, will.pose.roll, will.pose.up) = (27 * eased(there) * side, 0.78 + 0.3 * swing, 0.09 * swing, 2 * bounce)
            default:
                let wave = pow(max(sin(.pi * beat * 0.5 - place.x / 75), 0), 2)
                (will.pose.claws, will.pose.open, will.pose.up) = (0.05 + 1.15 * wave, 0.15 + 0.5 * wave, 9 * wave - 1.5)
            }
        }
        if roster.calm { sway = .zero }
        will.face = -.pi / 2 + (one.odd - 0.5) * 0.24
        // 跟着拍子挪；手机歪了就往低的那边跑。
        let away = Crab.ground(station(one, among: total) + Crab.screen(sway) * one.size - one.at) / one.size, far = simd_length(away)
        will.shuffle = away * min(10, 135 / max(far, 1))
        will.hurry = 0.05
    }

    /// 今天的几只：横着跑一阵停一阵，吃沙子，招手，吐泡泡。总有一多半在跑。
    private func roam(_ index: Int, _ one: inout Crab, _ will: inout Crab.Will) {
        let h = Tempo.step, beat = roster.time + one.odd * 20
        one.left -= h
        if one.mood == .buried { return lurk(&one, &will) }
        if roster.calm, one.mood == .scuttle || one.mood == .spar { begin(&one, .look) }
        if !roster.calm { makeWay(index, &one) { if $0.mood != .scuttle { begin(&$0, .scuttle) } } }
        // 一边做别的一边慢慢横着挪。
        let side = SIMD2(-sin(one.heading), cos(one.heading)) * (one.odd < 0.5 ? 1.0 : -1)
        will.pose.look = one.gaze
        switch one.mood {
        case .scuttle:
            if one.leaving {
                one.left = max(one.left, 1)
            } else if one.left <= 0 || simd_distance(one.goal, one.at) < 14 * one.size {
                next(index, &one)
            }
            one.glance -= h
            if one.glance <= 0 {
                let way = Crab.ground(one.goal - one.at)
                one.course = course(index, one, toward: atan2(way.y, way.x), agile: .pi)
                one.crowd = one.leaving ? 0 : crowd(index, one)
                one.glance = one.leaving ? 0.06 : roster.dice.between(0.12, 0.22)
            }
            // 跑一阵，猛地停一下。
            if one.dash > 0 {
                one.dash -= h
                if one.dash <= 0 { one.dash = -roster.dice.between(0.12, 0.5) }
            } else {
                one.dash += h
                if one.dash >= 0 { one.dash = roster.dice.between(0.35, 1.2) }
            }
            let running = one.dash > 0 || one.leaving
            (will.way, will.face) = (one.course, one.sideways(one.course))
            // 先转过身来再放开跑：螃蟹是横着走的。
            let square = abs(sin(one.course - one.heading))
            will.pace = one.leaving ? min(118, 30 + simd_length(Crab.ground(one.goal - one.at)) / one.size * 3) : running ? one.cruise * (1 - 0.85 * one.crowd) * (0.15 + 0.85 * square * square) : 0
            (will.pose.claws, will.pose.open, will.pose.up) = running ? (0.16, 0.3, 2) : (0.05, 0.18, 0)
        case .look:
            will.pose.up = 1.6 * sin(beat * 3.1)
            will.shuffle = side * 5
        case .eat:
            // 左一下右一下，夹起沙子送进嘴里。
            let k = sin(2 * .pi * 0.95 * beat)
            (will.pose.leftFeed, will.pose.rightFeed, will.pose.lean, will.quick) = (eased(k * 1.4), eased(-k * 1.4), -0.05, 15)
            (will.pose.leftOpen, will.pose.rightOpen) = (k > 0 ? 0.10 : 0.45, k > 0 ? 0.45 : 0.10)
            will.shuffle = side * 6
        case .wave:
            // 大钳子抡起来一下，慢慢放下；身子跟着往上一挺。
            let turn = (beat * 1.1).truncatingRemainder(dividingBy: 1), high = turn < 0.32 ? eased(turn / 0.32) : 1 - eased((turn - 0.32) / 0.68)
            if one.big > 0 { (will.pose.left, will.pose.leftOpen, will.pose.right) = (0.12 + 1.15 * high, 0.2 + 0.45 * high, 0.1) } else { (will.pose.right, will.pose.rightOpen, will.pose.left) = (0.12 + 1.15 * high, 0.2 + 0.45 * high, 0.1) }
            (will.pose.up, will.pose.roll, will.quick) = (6 * high, 0.05 * high * one.big, 18)
            will.shuffle = side * 4
        case .bubble:
            (will.pose.lean, will.pose.look, will.pose.up) = (0.07, one.gaze * 0.4, 1)
            will.shuffle = side * 3.5
            one.puff -= h
            if one.puff <= 0 {
                one.puff = roster.dice.between(0.07, 0.20)
                let mouth = one.at + (Crab.screen(SIMD2(cos(one.heading), sin(one.heading)) * 22) - SIMD2(0, 13 * Ewe.upright)) * one.size
                bubbles.append(Burst(home: one.home, at: mouth + SIMD2(roster.dice.between(-5, 5), roster.dice.between(-2, 2)) * one.size, speed: SIMD2(roster.dice.between(-13, 13), roster.dice.between(-46, -24)) * one.size,
                                     size: roster.dice.between(1.6, 4.6) * one.size, born: roster.time, odd: roster.dice.next()))
            }
        case .spar:
            // 转过去一点对着它，举着钳子一张一合，左挪一步右挪一步。
            will.face = -.pi / 2 + min(max(Crab.turn(from: -.pi / 2, to: one.flee), -0.75), 0.75)
            let k = sin(beat * 13)
            (will.pose.left, will.pose.right, will.pose.leftOpen, will.pose.rightOpen, will.pose.up, will.quick) = (1.0 + 0.14 * k, 1.0 - 0.14 * k, 0.35 + 0.3 * k, 0.35 - 0.3 * k, 4 + k, 22)
            will.pose.look = min(max(Crab.turn(from: one.heading, to: one.flee), -1), 1)
            will.shuffle = SIMD2(-sin(one.heading), cos(one.heading)) * 26 * sin(beat * 4.4)
        case .buried: break
        }
        if one.left <= 0, one.mood != .scuttle { next(index, &one) }
        guard !roster.calm else { return will.shuffle = .zero }
        will.shuffle += apart(index, one) * (one.mood == .spar ? 0 : 2) + inward(one)
    }

    /// 埋在沙里，两只眼睛慢慢地转，时不时眨一下。点了它，大钳子伸出来摆两下。轮到了，一下子蹦出来。
    private func lurk(_ one: inout Crab, _ will: inout Crab.Will) {
        let h = Tempo.step, beat = roster.time + one.odd * 20
        one.rethink = max(one.rethink - h, 0)
        will.face = one.heading
        will.pose = Self.sunk(one)
        (will.pose.bury, will.quick) = (1 + 0.05 * sin(beat * 1.2), 6)
        if one.rethink > 0 {
            let wag = one.rethink > 0.35 ? 1.02 + 0.32 * sin(one.rethink * 15) : 0
            if one.big > 0 { will.pose.left = wag } else { will.pose.right = wag }
            (will.pose.bury, will.pose.look, will.pose.tuck, will.quick) = (0.92, 0, 1, 17)
            one.lids = .zero
        }
        guard let cue = one.cue else { return }
        one.cue = cue > h ? cue - h : nil
        guard one.cue == nil else { return }
        one.hold(Self.sunk(one))
        one.leap(26)
        scatter(one, 5)
        begin(&one, .wave)
        one.left = roster.dice.between(0.8, 1.5)
    }

    /// 挑好去处，跑起来。
    private func set(off index: Int, _ one: inout Crab) {
        begin(&one, .scuttle)
        one.goal = errand(for: index, one)
    }

    /// 这件事做完了，接着做什么。
    private func next(_ index: Int, _ one: inout Crab) {
        let mates = ones.indices.filter { $0 != index && ones[$0].home == one.home && ones[$0].act == .roam }, busy = mates.count { ones[$0].mood == .scuttle }
        // 比完了钳子，掉头就跑。
        if one.mood == .spar { one.rethink = 3 }
        guard one.mood == .scuttle else {
            if roster.calm || roster.dice.next() < 0.18 { begin(&one, roster.dice.next() < 0.5 ? .eat : .look) } else { set(off: index, &one) }
            return
        }
        // 跑着的不到一半了，就接着跑；停下来的地方太挤，也再跑一段，不扎堆。
        let packed = mates.contains { Crab.gap(ones[$0].at - one.at, one.size, ones[$0].size) < 1.05 }
        if packed || Double(busy) < Double(mates.count) * 0.5 - 0.5 { return set(off: index, &one) }
        let luck = roster.dice.next()
        begin(&one, luck < 0.16 ? .look : luck < 0.48 ? .eat : luck < 0.80 ? .wave : .bubble)
    }

    // MARK: 露头

    /// 镜头在今天时，队伍里靠上的几只跑上来，眼睛和钳子从屏幕底边探出来；镜头往下走，它们横着跑回去。
    static let perches: [Wild.Perch] = [
        .init(x: 1, show: 28, size: 0.94), .init(x: -70, show: 25, size: 0.92), .init(x: 72, show: 26, size: 0.92), .init(x: -36, show: 45, size: 0.86), .init(x: 37, show: 46, size: 0.86),
        .init(x: -138, show: 16, size: 0.90), .init(x: 140, show: 16, size: 0.90),
    ]
    static func crown(_ size: Double) -> Double { 33 * size }
    static var fan: Double { 0.42 }
    func eager(_ one: Crab) -> Double { -one.at.y }

    /// 露头的跟着镜头横着跑；停下来就扒在那儿看着你，眼睛转来转去，过一会儿招招手。
    private func visit(_ one: inout Crab, _ will: inout Crab.Will) {
        let tread = Crab.ground(one.peek.flow) / one.size, pace = simd_length(tread), beat = roster.time * 0.9 + one.odd * 9
        (one.mood, one.duck, one.cue) = (.look, 0, nil)
        one.size += (one.whole - one.size) * min(Tempo.step / 0.6, 1)
        will.quick = 15
        guard pace > 12 else {
            will.face = -.pi / 2 - 0.55 * min(max(one.peek.nook.x / 110, -1), 1)
            // 两只钳子搭在边上，轮到它时挥一挥大的那只。
            let turn = beat.truncatingRemainder(dividingBy: 5), hello = turn < 1.6 ? 0.5 + 0.5 * sin(turn * 9 - 1.6) : 0
            (will.pose.claws, will.pose.look, will.pose.up) = (0.62, one.gaze * 0.9, 1.5 * sin(beat * 2.3))
            if one.big > 0 { will.pose.left += 0.55 * hello } else { will.pose.right += 0.55 * hello }
            return
        }
        (will.tread, will.agile) = (tread, 14)
        will.face = one.sideways(atan2(tread.y, tread.x))
        (will.pose.claws, will.pose.open) = (0.75 + 0.15 * sin(beat * 26), 0.35)
    }

    /// 今天那一页底下：一只螃蟹从右上边横着走过来，挖了个洞钻下去了。离那一页底边的正中多远。
    private static let trail: [(at: SIMD2<Double>, heading: Double, way: SIMD2<Float>, kind: Float, deep: Double)] = (0..<11).map { step in
        let far = Double(step) / 10, at = SIMD2(142 - 118 * far, -92 + 42 * far + 5 * sin(far * 5)), next = SIMD2(-118, 42 + 25 * cos(far * 5))
        let way = Crab.ground(next), heading = atan2(way.y, way.x) + .pi / 2
        return (at, heading, SIMD2(0, -1), step % 2 == 0 ? 1 : -1, 0.35 + 0.55 * far)
    }
    /// 洞口在哪。
    private static let burrow = SIMD2(-14.0, -34.0)

    // MARK: 给画的那边

    /// 这一刻镜头里看到的。
    var shot: BeachPaint.Shot {
        let size = roster.layout?.size ?? .zero, wide = Double(size.width), high = Double(size.height), view = view, time = roster.time
        var prints: [BeachPaint.Print] = [], mounds: [BeachPaint.Print] = []
        func inside(_ at: SIMD2<Double>, _ far: Double) -> Bool { at.x > -far && at.x < wide + far && at.y > -far && at.y < high + far }
        let crabs = (ones + roster.parting).flatMap { one in
            sights(one).compactMap { sight -> BeachPaint.Shape? in
                let at = sight.at
                guard sight.seen > 0.004, inside(at, 130 * sight.size) else { return nil }
                // 露着头的，和脚底下的沙一样暗。
                var dusk = sight.lift > 0 ? gloom(at: at.x) * sight.lift : 0, one = one
                if case .day(let day) = one.home { dusk = roster.dusk[day] ?? 0 }
                one.size = sight.size
                let shape = one.drawn(at: at, seen: sight.seen, dusk: dusk, time: time)
                // 埋着的，四周拱起来一圈沙。
                if shape.bury > 0.03 { mounds.append(.init(at: shape.at, size: shape.size, heading: shape.heading, way: .zero, deep: min(shape.bury * 1.3, 1) * shape.seen, kind: 0)) }
                return shape
            }
        }
        for place in thresholds {
            for step in Self.trail {
                let at = place.at + step.at * place.size
                guard inside(at, 80) else { continue }
                prints.append(.init(at: SIMD2<Float>(at), size: Float(0.8 * place.size), heading: Float(step.heading), way: step.way, deep: Float(step.deep * place.seen), kind: step.kind))
            }
            let at = place.at + Self.burrow * place.size
            if inside(at, 60) { prints.append(.init(at: SIMD2<Float>(at), size: Float(0.95 * place.size), heading: 0, way: .zero, deep: Float(place.seen), kind: 2)) }
        }
        for mark in still ? [] : marks {
            let at = mark.at + view.origin(mark.home), left = 1 - (time - mark.born) / Self.lasting
            guard left > 0.01, inside(at, 80) else { continue }
            prints.append(.init(at: SIMD2<Float>(at), size: Float(mark.size), heading: Float(mark.heading), way: mark.way, deep: Float(0.85 * min(left * 1.6, 1)), kind: mark.kind))
        }
        let pits = pokes.map { poke in
            Ground.Track(at: SIMD2<Float>(poke.at + view.origin(poke.home)), half: SIMD2<Float>(repeating: Float(9 * poke.size)), heading: 0, deep: Float(min((1 - (time - poke.born) / Self.lasting) * 1.6, 1)))
        }
        let puffs = still ? [] : bursts.map { burst in
            BeachPaint.Puff(at: SIMD2<Float>(burst.at + view.origin(burst.home)), speed: SIMD2<Float>(burst.speed), age: Float(time - burst.born), size: Float(burst.size), seen: Float(shown(burst.home)), odd: Float(burst.odd))
        }
        let foam = still ? [] : bubbles.compactMap { one -> Ground.Bubble? in
            let age = time - one.born, life = 1.0 + one.odd, slow = (1 - exp(-age * 1.6)) / 1.6
            guard age < life else { return nil }
            // 冒出来时一下鼓起来，左右飘着往上去，到时候就破了。
            let at = one.at + one.speed * slow + SIMD2(3.2 * sin(age * 5 + one.odd * 30), 0) * min(age, 1)
            return .init(at: SIMD2<Float>(at + view.origin(one.home)), size: Float(one.size * (1 - exp(-age * 9)) * (1 + 0.25 * eased((age - life + 0.08) / 0.08))), seen: Float(shown(one.home) * (1 - eased((age - life + 0.08) / 0.08))))
        }
        return BeachPaint.Shot(stage: stage, crabs: crabs, prints: prints + mounds, pits: pits, puffs: puffs, bubbles: foam)
    }

    func painter(on device: MTLDevice) async -> ((MTLTexture) -> MTLCommandBuffer?)? {
        guard let paint = await BeachPaint.make(device) else { return nil }
        return { [weak self] target in self.flatMap { paint.draw($0.shot, to: target) } }
    }
}
