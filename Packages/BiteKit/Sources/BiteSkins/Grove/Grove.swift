import BiteCore
import CoreGraphics
import Foundation
import Metal
import simd

/// 刺猬的那片落叶地（`Wild`）：整块屏幕都是金黄的银杏叶，最上面露着一截草坪，今天的几只一颠一颠地拱来拱去；往下是同一片落叶，存下的都在那里站成一群，跟着一个拍子左右晃，像合唱队。
/// 花掉一只，它吓一跳，团成一个球，扬着叶子滚出画面；放回来，再从那边滚回来，打开，晕乎乎地晃晃脑袋，把沾了一身的叶子抖掉；存下的，也是滚着去存放处。
/// 还没轮到的那天天没亮，都盖着叶子团着睡，只露一点脸；轮到时叶子飞开，一只接一只站起来。
///
/// 这里只算刺猬怎么走、叶子怎么飞、镜头底下看到什么，不管画（`GrovePaint`）；该有哪几只、谁花掉了谁放回了，管账的（`Colony`）会说。
@MainActor final class Grove: Colony {
    var roster = Roster<Hedgehog>(seed: 0x6A0E)
    let trek = 0.6
    nonisolated static let capacity = 60

    /// 一天 `count` 只时一单位几点：少的画得大。按 402 × 874 的屏幕量。
    static func size(of count: Int) -> Double { 0.84 + Double(10 - min(max(count, 3), 10)) * 0.066 }

    private var litter = Litter()
    /// 再过多久树上飘下来一片。
    private var breeze = 1.0

    /// 滚在叶子里的一颗橡果、一个小苹果：谁走过来就把它拱得滚起来。
    private struct Nut {
        var day: Day
        var at: SIMD2<Double>
        /// 地上往哪边滚，每秒几点。
        var run = SIMD2<Double>.zero
        var turn: simd_quatd
        var kind: Double
        var odd: Double
        var size: Double { kind < 0.5 ? 7.0 + 1.2 * odd : 8.2 + 1.6 * odd }
    }
    private var nuts: [Nut] = []

    /// 唱出来的一个音符，慢慢往上飘。
    private struct Note {
        var at: SIMD2<Double>
        var born: Double
        var odd: Double
        var size: Double
        static let lasting = 2.4
    }
    private var notes: [Note] = []

    // MARK: 该有哪几只

    func brood(_ count: Int, on day: Day) -> [Hedgehog] {
        var dice = Dice(state: UInt64(bitPattern: Int64(day.number)) &* 31 &+ UInt64(max(count, 0)))
        var made: [Hedgehog] = []
        for slot in 0..<max(count, 0) {
            let size = Self.size(of: count) * zoom * dice.between(0.94, 1.06), at = clearing(size, among: made, on: .day(day), &dice)
            // 一多半朝着看的人这边，看得见脸。
            var one = Hedgehog(home: .day(day), at: at, size: size, heading: -.pi / 2 + dice.between(-1.4, 1.4), dice: &dice)
            begin(&one, [.wander, .look, .wander, .sniff, .wander, .wander, .look, .wander, .sniff, .wander][slot % 10], &dice)
            one.left *= dice.between(0.3, 1)
            made.append(one)
        }
        return made
    }

    func another(among total: Int) -> Hedgehog {
        var one = Hedgehog(home: .store, at: .zero, size: kept(total), heading: -.pi / 2, dice: &roster.dice)
        one.pad = freePad()
        one.at = station(one, among: total)
        (one.goal, one.den) = (one.at, one.at)
        one.hold(.upright)
        return one
    }

    /// 走了几只，外面的往里补上空出来的位置；大小也跟着变。
    func arranged() {
        let mine = ones.indices.filter { ones[$0].home == .store }, total = mine.count, size = kept(total)
        var free = Set(0..<total).subtracting(mine.compactMap { ones[$0].pad })
        for index in mine {
            roster.ones[index].whole = size
            guard ones[index].pad.map({ $0 >= total }) ?? true else { continue }
            let here = Hedgehog.ground(ones[index].at - middle(total)) / size
            guard let pad = free.min(by: { simd_distance(camp.place($0), here) < simd_distance(camp.place($1), here) }) else { continue }
            free.remove(pad)
            roster.ones[index].pad = pad
        }
    }

    // MARK: 存放处那一群

    /// 站成几排，后排的脸从前排中间露出来。从正中往外排。
    private var camp = Camp({
        let rows = -9...9, columns = -9...9
        let all = rows.flatMap { row in columns.map { SIMD2(Double($0) * 68 + (row % 2 == 0 ? 0 : 34), Double(row) * 58) } }
        return Array(all.sorted { simd_length($0 - SIMD2(1, 2)) < simd_length($1 - SIMD2(1, 2)) }.prefix(90))
    }())

    /// 存放处里 `count` 只时一单位几点：多了画得小，整群都要放得进空着的那一块。
    func kept(_ count: Int) -> Double {
        let high = Double(roster.layout?.clear.height ?? 262), wide = Double(roster.layout?.size.width ?? 402), spread = camp.spread(min(count, Self.capacity))
        return min(0.96 * zoom, (high - 2) / (2 * spread.y * Ewe.slant + 78), (wide - 12) / (2 * spread.x + 74))
    }
    /// 那一群的正中，脚踩着的地方，存放处那一页的坐标。
    private func middle(_ count: Int) -> SIMD2<Double> {
        let clear = roster.layout?.clear ?? CGRect(x: 0, y: 212, width: 402, height: 262)
        return SIMD2(Double(clear.midX), Double(clear.midY) + 25 * kept(count))
    }
    private func station(_ one: Hedgehog, among total: Int) -> SIMD2<Double> { middle(total) + Hedgehog.screen(camp.place(one.pad ?? 0) + camp.skid) * kept(total) }
    private var stored: Int { ones.count { $0.home == .store } }

    /// 还空着的头一个位置。
    private func freePad() -> Int {
        let taken = Set(ones.compactMap { $0.home == .store ? $0.pad : nil })
        return camp.places.indices.first { !taken.contains($0) } ?? 0
    }

    func tick() {
        // 手机一歪，都团起来往低的那边滚，到边上收住。
        let total = stored
        if let layout = roster.layout, total > 0 {
            let size = kept(total), spread = camp.spread(total)
            camp.slide(roster.sense.downhill, most: simd_max(SIMD2(Double(layout.size.width) / 2 / size - spread.x - 38, (Double(layout.clear.height) / size - 72) / 2 / Ewe.slant - spread.y), .zero), over: Tempo.step)
        }
        strew()
        notes.removeAll { roster.time - $0.born > Note.lasting }
        guard !roster.calm else { return }
        // 露头的画在镜头定的地方，叶子也照那里让。
        let near = ones.filter { $0.act != .gone && sees($0.home) }.map { one in
            var one = one
            if one.home == .store, lift(one) > 0.001 { (one.at, one.size) = perched(one) }
            return one
        }
        litter.step(near, time: roster.time, &roster.dice)
        roll(near)
        breeze -= Tempo.step
        guard breeze <= 0, let layout = roster.layout else { return }
        breeze = roster.dice.between(1.1, 2.6)
        let homes = homes
        guard litter.falling < 5, !homes.isEmpty else { return }
        let home = homes[Int(roster.dice.next() * Double(homes.count))]
        litter.shed(home, onto: SIMD2(roster.dice.between(0, Double(layout.size.width)), roster.dice.between(90, Double(layout.size.height))), &roster.dice)
    }

    /// 这会儿看得见的几页，按先后排好：每次掷骰子的次序都一样。
    private var homes: [Wild.Home] {
        var some = Set<Day>()
        for one in ones { if case .day(let day) = one.home, sees(one.home) { some.insert(day) } }
        for page in roster.stock?.pages ?? [] where sees(.day(page.day)) { some.insert(page.day) }
        return some.sorted { $0.number < $1.number }.map { .day($0) } + (sees(.store) ? [.store] : [])
    }

    /// 看得见的几页撒上叶子，放上果子；看不见的收起来。
    private func strew() {
        guard let layout = roster.layout else { return }
        let homes = Set(homes)
        guard !homes.isEmpty else { return }
        litter.sow(homes, size: layout.size) { home in
            if home == .store { return [layout.clear.insetBy(dx: 0, dy: -10)] }
            let page = layout.on(home)
            return [page.words] + page.signs + page.later + page.plain
        }
        let days = Set(homes.compactMap { home -> Day? in if case .day(let day) = home { day } else { nil } })
        nuts.removeAll { !days.contains($0.day) }
        for day in days where !nuts.contains(where: { $0.day == day }) {
            var dice = Dice(state: UInt64(bitPattern: Int64(day.number)) &* 97 &+ 5)
            let yard = yard(day).insetBy(dx: 10, dy: 12)
            for kind in [0.0, 1, 0] {
                for _ in 0..<20 {
                    let at = SIMD2(dice.between(yard.minX, yard.maxX), dice.between(yard.minY, yard.maxY))
                    guard !nuts.contains(where: { $0.day == day && simd_distance($0.at, at) < 110 }) else { continue }
                    let turn = simd_quatd(angle: dice.between(0, 2 * .pi), axis: SIMD3(0, 0, 1)) * simd_quatd(angle: kind < 0.5 ? dice.between(1.1, 1.7) : dice.between(-0.4, 0.4), axis: SIMD3(0, 1, 0))
                    nuts.append(Nut(day: day, at: at, turn: turn, kind: kind, odd: dice.next()))
                    break
                }
            }
        }
    }

    /// 果子能滚到的地方：平时在草坪和数字中间，引导的时候在顶上那两行字底下；第一次设置、试份数时标题在上面，底下是板子的底边。
    private func yard(_ day: Day) -> CGRect {
        guard let layout = roster.layout else { return .zero }
        let page = layout.on(.day(day)), asked = page.floor < layout.size.height
        let told = page.signs.filter { $0.minY < page.roof && $0.width >= layout.size.width }.map(\.maxY).max() ?? 0
        let top = asked ? page.words.maxY + 24 : max(page.roof + 70, told + 16), low = asked ? page.floor - 20 : page.words.minY - 14
        return CGRect(x: 14, y: top, width: layout.size.width - 28, height: max(low - top, 40))
    }

    /// 果子：被拱着滚，慢慢停下；到了边上、字旁边弹回来。
    private func roll(_ hogs: [Hedgehog]) {
        let h = Tempo.step
        for index in nuts.indices {
            var nut = nuts[index]
            for hog in hogs where hog.home == .day(nut.day) && hog.lift * hog.size < 10 {
                let (far, way) = hog.bump(Hedgehog.ground(nut.at - hog.at) / hog.size), deep = (Hedgehog.hull.wide + 2) * hog.size + nut.size - far * hog.size
                guard deep > 0 else { continue }
                nut.at += Hedgehog.screen(way) * deep * min(h / 0.03, 1)
                nut.run += way * max(simd_dot(hog.run * hog.size, way) * 1.25 + 14 - simd_dot(nut.run, way), 0)
            }
            let yard = yard(nut.day)
            if nut.at.x < yard.minX { nut.run.x = abs(nut.run.x) + 40 * h } else if nut.at.x > yard.maxX { nut.run.x = -abs(nut.run.x) - 40 * h }
            if nut.at.y > yard.maxY { nut.run.y = abs(nut.run.y) + 40 * h } else if nut.at.y < yard.minY { nut.run.y = -abs(nut.run.y) - 40 * h }
            let fast = simd_length(nut.run)
            if fast > 0.5 {
                nut.at += Hedgehog.screen(nut.run) * h
                nut.turn = simd_normalize(simd_quatd(angle: fast * h / nut.size, axis: SIMD3(-nut.run.y, nut.run.x, 0) / fast) * nut.turn)
                nut.run *= exp(-1.7 * h)
                nut.run -= nut.run / fast * min(16 * h, fast)
            } else { nut.run = .zero }
            nuts[index] = nut
        }
    }

    // MARK: 一只刺猬要做的几件事

    /// 换一件事做。
    private func begin(_ one: inout Hedgehog, _ mood: Hedgehog.Mood, _ dice: inout Dice) {
        (one.mood, one.since) = (mood, 0)
        switch mood {
        case .wander: (one.left, one.cruise, one.dash, one.glance) = (dice.between(4, 9), dice.between(32, 56), dice.between(0.8, 2.2), 0)
        case .sniff: one.left = dice.between(1.4, 2.6)
        case .look: one.left = dice.between(1.8, 3.2)
        case .tumble: one.left = 4
        case .shake: one.left = 0.85
        case .asleep: one.left = .infinity
        }
    }
    private func begin(_ one: inout Hedgehog, _ mood: Hedgehog.Mood) { begin(&one, mood, &roster.dice) }

    /// 花掉：团成球，往近的那边滚出去。
    func leave(_ index: Int) {
        var one = ones[index]
        let wide = Double(roster.layout?.size.width ?? 402), x = one.at.x + origin(one.home).x
        let right = abs(x / wide - 0.5) < 0.12 ? cos(one.heading) >= 0 : x > wide / 2
        // 挨着字的从旁边直着出去，别从字底下滚过去。
        let low = one.at.y > Double(roster.layout?.on(one.home).words.minY ?? .infinity) - 50, slope = low ? 0 : roster.dice.between(-0.24, 0.12)
        one.flee = right ? slope : .pi - slope
        (one.cue, one.leaving, one.duck, one.churned) = (nil, false, 0, 0)
        roster.ones[index] = one
        // 近处的几只转过头看它走。
        for other in ones.indices where other != index && ones[other].home == one.home && ones[other].act == .roam && [.sniff, .look].contains(ones[other].mood) {
            if simd_distance(ones[other].at, one.at) < 180 * one.size { attend(other, to: one.at) }
        }
    }

    func comeBack(_ index: Int, gone: Bool) {
        var one = ones[index]
        one.den = settled(one.den, size: one.whole, for: index)
        let wide = Double(roster.layout?.size.width ?? 402), far = 78 * one.whole, x = one.at.x + origin(one.home).x
        if gone || x < -far || x > wide + far {
            one.size = one.whole
            one.hold(.ball)
            one.at = SIMD2((cos(one.flee) >= 0 ? wide + far : -far) - origin(one.home).x, one.den.y + roster.dice.between(-22, 10))
            let way = Hedgehog.ground(one.den - one.at)
            one.dart(atan2(way.y, way.x), 420)
            // 滚了一身的叶子。
            one.stuck = 4 + roster.dice.between(0, 1.9)
        }
        (one.mood, one.churned) = (.look, 0)
        roster.ones[index] = one
    }

    /// 新来的从近的那边滚进来。
    func enter(_ index: Int) { roster.ones[index].flee = ones[index].den.x < Double(roster.layout?.size.width ?? 402) / 2 ? .pi : 0 }

    /// 正走着的换个地方去；站着的不用。
    func stay(_ index: Int) {
        guard ones[index].mood == .wander, !ones[index].leaving else { return }
        (roster.ones[index].goal, roster.ones[index].glance) = (spot(for: index, ones[index]), 0)
    }

    func setOut(_ index: Int, to spot: Hedgehog?) {
        var one = ones[index]
        (one.cue, one.duck, one.leaving, one.churned, one.woozy) = (nil, 0, false, 0, 0)
        if let spot {
            (one.goal, one.den, one.whole, one.pad) = (spot.at, spot.at, spot.size, nil)
        } else {
            // 滚进人群里：空着的位置里最靠上的。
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
        one.at = SIMD2(-62 * one.size, Double(layout.size.height) * (0.26 + 0.05 * Double(order % 6))) - origin(.store)
        one.goal = station(one, among: stored)
        one.hold(.ball)
        one.dart(-0.3, 420)
        (one.act, one.age) = (.travel, -0.10 * Double(order))
        roster.ones[index] = one
    }

    /// 团起来，盖上叶子睡。
    func doze(_ index: Int, now: Bool) {
        var one = ones[index]
        begin(&one, .asleep)
        (one.leaving, one.cue, one.quilted, one.stuck) = (false, nil, true, 3)
        if now {
            one.heading = -.pi / 2 + (one.odd - 0.5) * 1.1
            one.hold(Self.curled(one))
        }
        roster.ones[index] = one
    }
    /// 睡着的样子：团着，脸从刺底下露出来，闭着眼。
    static func curled(_ one: Hedgehog) -> Hedgehog.Pose {
        var pose = Hedgehog.Pose()
        (pose.curl, pose.lid, pose.nod, pose.look) = (0.32, 1, -0.02, (one.odd - 0.5) * 0.4)
        return pose
    }

    /// 叶子飞开，醒了。
    func rouse(_ index: Int, order: Int, seen: Bool) {
        var one = ones[index]
        if seen {
            one.cue = 0.3 + 0.17 * Double(order)
        } else {
            one.hold()
            (one.quilted, one.stuck) = (false, one.fond)
            begin(&one, order % 2 == 0 ? .wander : .sniff)
        }
        roster.ones[index] = one
    }

    func freeze(_ index: Int) {
        var one = ones[index]
        let asleep = page(one.home)?.closed ?? false
        one.size = one.whole
        if one.home == .store { one.at = station(one, among: stored) }
        one.heading = -.pi / 2 + (one.odd - 0.5) * (one.home == .store ? 0.2 : 1.7)
        // 减弱动态效果时停在一个好看的样子上：有的站着看你，有的趴着。
        var pose = one.home == .store || one.odd > 0.62 ? Hedgehog.Pose.upright : Hedgehog.Pose()
        pose.look = one.gaze * 0.6
        if one.home != .store, one.odd > 0.62 { one.heading = -.pi / 2 + (one.odd - 0.81) }
        one.hold(asleep ? Self.curled(one) : pose)
        (one.quilted, one.stuck) = (asleep, asleep ? 3 : one.fond)
        begin(&one, asleep ? .asleep : .look)
        roster.ones[index] = one
        if still { (camp.skid, camp.drift, notes) = (.zero, .zero, []) }
    }

    /// 转过头，往 `point` 那边看一会儿。
    private func attend(_ index: Int, to point: SIMD2<Double>) {
        let way = Hedgehog.ground(point - ones[index].at)
        (roster.ones[index].mood, roster.ones[index].since, roster.ones[index].left) = (.sniff, 0, roster.dice.between(1.0, 1.7))
        roster.ones[index].gaze = min(max(Hedgehog.turn(from: ones[index].heading, to: atan2(way.y, way.x)), -0.9), 0.9)
        roster.ones[index].turn = 9
    }

    /// 点了一下叶子堆，扬起来几片。存放处里从手指那里一圈一圈地团成球，再一只只打开；今天的几只转过头来看：手指多半是想点它，没点准。
    func ripple(at point: SIMD2<Double>, in home: Wild.Home) {
        if !roster.calm { litter.burst(home, point, far: 46 * zoom, power: 190 * zoom, more: 5, &roster.dice) }
        for index in ones.indices where ones[index].home == home && ones[index].act == .roam {
            let away = ones[index].middle - point, far = simd_length(away * SIMD2(1, 1.4))
            if home == .store {
                roster.ones[index].cue = min(ones[index].cue ?? .infinity, far / 400)
            } else if ones[index].mood == .asleep {
                if far < 90 { roster.ones[index].rethink = 1.3 }
            } else if far < 210, ones[index].mood != .tumble, ones[index].mood != .shake, !ones[index].leaving {
                attend(index, to: point)
            }
        }
    }

    /// 还没轮到：睁开眼看看你，嗅两下，又睡了。
    func refuse(_ index: Int) { roster.ones[index].rethink = 1.9 }

    /// 手机猛地一晃：都吓得团成球蹦起来，叶子也扬起来。
    func shaken(_ kick: SIMD2<Double>) {
        let hard = simd_length(kick)
        for index in ones.indices where ones[index].home == .store && ones[index].act == .roam && !ones[index].aloft {
            roster.ones[index].leap(min(hard * 7, 24) * roster.dice.between(0.7, 1.2))
            roster.ones[index].duck = max(ones[index].duck, 0.9)
        }
        guard !roster.calm, let layout = roster.layout, stored > 0 else { return }
        for _ in 0..<4 {
            let at = SIMD2(roster.dice.between(30, Double(layout.size.width) - 30), Double(layout.clear.midY) + roster.dice.between(-0.5, 0.6) * Double(layout.clear.height))
            litter.burst(.store, at, far: 70 * zoom, power: min(hard * 70, 260) * zoom, more: 3, &roster.dice)
        }
    }

    // MARK: 往前走

    func step(_ index: Int) {
        let h = Tempo.step
        var one = ones[index], will = Hedgehog.Will(face: one.heading, way: one.course)
        defer { roster.ones[index] = one }
        // 隔一会儿换一边看，时不时眨一下眼。
        one.turn -= h
        if one.turn <= 0 { (one.gaze, one.turn) = (roster.dice.between(-0.6, 0.6), roster.dice.between(0.9, 2.6)) }
        one.blink -= h
        if one.blink <= 0 { one.blink = roster.dice.between(1.4, 4.5) }
        one.since += h
        grow(&one)
        switch one.act {
        case .gone: return
        // 排着队等着走的，还和平时一样；等着进来的，在外面待着。
        case .leave where one.age < 0: roam(index, &one, &will)
        case .back where one.age < 0: return
        case .leave: rollOff(&one, &will)
        case .back: rollBack(&one, &will)
        case .travel where one.age >= 0: travel(&one, &will)
        case .travel: will.pose = .ball
        case .roam:
            if one.home != .store { roam(index, &one, &will) } else if lift(one) > 0.001 { visit(&one, &will) } else { choir(&one, &will) }
            if pressed(one) {
                // 手指按着：团成一个球，刺都竖起来，微微地抖。
                will = Hedgehog.Will(face: one.heading, way: one.course, hurry: 0.05, tight: 20)
                (will.pose, one.woozy) = (.ball, 0)
                (will.pose.puff, will.pose.roll) = (1, 0.035 * sin(roster.time * 52))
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
        churn(&one)
    }

    /// 滚过的地方，叶子扬起来往后飞；自己身上也越粘越多。
    private func churn(_ one: inout Hedgehog) {
        guard one.act != .roam, one.speed > 170, one.balled, !roster.calm, one.lift * one.size < 14 else { return }
        one.churned += one.speed * Tempo.step
        guard one.churned > 34 else { return }
        one.churned = 0
        one.stuck = min(one.stuck + 0.3, 5.9)
        litter.burst(one.home, one.at - Hedgehog.screen(one.ahead) * 12 * one.size, far: 28 * one.size, power: min(one.speed * one.size * 0.50, 290), more: 3, along: one.run * one.size * 0.14, &roster.dice)
    }

    /// 站住了脸朝哪边：朝着看的人，各偏一点。
    private static func front(_ one: Hedgehog) -> Double { -.pi / 2 + (one.odd - 0.5) * 0.9 }

    /// 吓一跳，团成球，滚出画面，一路颠着。
    private func rollOff(_ one: inout Hedgehog, _ will: inout Hedgehog.Will) {
        will.pose = .ball
        (will.pose.puff, will.tight, will.way, one.woozy, one.duck) = (1, 17, one.flee, 0, 0)
        if one.age < Tempo.step * 1.5 {
            one.leap(15)
            if !roster.calm { litter.burst(one.home, one.at, far: 54 * one.size, power: 250 * one.size, more: 9, &roster.dice) }
        }
        if one.age < 0.30 {
            (will.pace, will.hurry) = (0, 0.05)
        } else {
            (will.face, will.agile, will.pace, will.hurry) = (one.rolling(one.flee), 22, 640, 0.34)
            if !one.aloft, roster.dice.next() < 0.05 { one.leap(roster.dice.between(3, 8)) }
        }
        let x = one.at.x + origin(one.home).x, far = 64 * one.size
        if x < -far || x > Double(roster.layout?.size.width ?? 402) + far || one.age > 3.4 || !sees(one.home) { (one.act, one.seen) = (.gone, 0) }
    }

    /// 从滚出去的那边滚回来，停住，打开，晕乎乎的。
    private func rollBack(_ one: inout Hedgehog, _ will: inout Hedgehog.Will) {
        let away = Hedgehog.ground(one.den - one.at) / one.size, far = simd_length(away)
        will.way = far > 2 ? atan2(away.y, away.x) : one.course
        one.course = will.way
        (will.pose, will.pace, will.hurry, will.agile, will.tight) = (.ball, min(600, 6 + 4.2 * far), 0.10, 14, 15)
        if far > 8 { will.face = one.rolling(will.way) }
        if far > 150, !one.aloft, roster.dice.next() < 0.05 { one.leap(roster.dice.between(3, 7)) }
        if far < 16 { will.pose = Hedgehog.Pose() }
        guard far < 6 || one.age > 5 else { return }
        one.act = .roam
        recover(&one)
    }

    /// 滚完了，先晕一会儿。
    private func recover(_ one: inout Hedgehog) {
        begin(&one, .sniff)
        (one.left, one.woozy, one.goal) = (1.25, 1.25, one.at)
    }

    /// 滚着去另一页。
    private func travel(_ one: inout Hedgehog, _ will: inout Hedgehog.Will) {
        if one.home == .store { one.goal = station(one, among: stored) }
        // 从屏幕底下上来的，没人看见它原来多大。
        if one.home != .store, one.at.y > Double(roster.layout?.size.height ?? 874) { one.size = one.whole }
        let away = Hedgehog.ground(one.goal - one.at) / one.size, far = simd_length(away)
        will.way = far > 2 ? atan2(away.y, away.x) : one.course
        one.course = will.way
        (will.pose, will.pace, will.hurry, will.agile, will.tight) = (.ball, min(1250 * zoom / one.size, 6 + 3.9 * far), 0.11, 18, 17)
        if far > 8 { will.face = one.rolling(will.way) }
        if one.age < Tempo.step * 1.5 { one.leap(10) }
        if far > 200, !one.aloft, roster.dice.next() < 0.04 { one.leap(roster.dice.between(3, 8)) }
        if far < 18 { will.pose = one.home == .store ? .upright : Hedgehog.Pose() }
        // 存放处里画得小。变小变大都在存放处那一段里：在今天这一页上就越滚越小，看着像变成了小刺猬。
        if one.home != .store || one.at.y > -20 { one.size += (one.whole - one.size) * min(Tempo.step / 0.28, 1) }
        guard far < 7 || one.age > 3.6 else { return }
        one.act = .roam
        recover(&one)
        guard one.home == .store else { return }
        one.stuck = one.fond
        if !roster.calm { litter.burst(.store, one.at, far: 40 * one.size, power: 170 * one.size, more: 4, &roster.dice) }
    }

    /// 存放处里：都用后腿站着，是个合唱队。跟着拍子左右晃，八秒换一个节目：闭着眼唱歌，前排后排轮着唱，再一起唱；从左到右招手；从左到右一只只团成球蹦一下又打开；一排一排地鞠躬。
    private func choir(_ one: inout Hedgehog, _ will: inout Hedgehog.Will) {
        let h = Tempo.step, total = stored, place = camp.place(one.pad ?? 0)
        one.size += (one.whole - one.size) * min(h / 0.6, 1)
        if let cue = one.cue {
            one.cue = cue > h ? cue - h : nil
            if one.cue == nil, one.duck <= 0 {
                one.duck = 1.05
                one.leap(9)
            }
        }
        let time = roster.time - simd_length(place) / 1100, bar = time / 8.0 + 20, part = bar.truncatingRemainder(dividingBy: 1) * 8, swing = sin(2 * .pi * 0.62 * time)
        var sway = SIMD2(4.5 * swing, 0)
        (will.pose, will.quick, will.agile, will.tight) = (.upright, 7, 5, 13)
        (will.pose.roll, will.pose.look) = (0.10 * swing, 0.14 * swing)
        switch Int(bar) % 4 {
        case 0:
            // 仰着脸，闭着眼，嘴张成一个小圆，唱得正投入。
            let voice = Int((place.y / 58).rounded()) & 1, turn = Int(part / 1.6), mine = turn >= 3 || turn & 1 == voice, note = (part / 0.8).truncatingRemainder(dividingBy: 1)
            (will.pose.nod, will.pose.lid) = (-0.40 + 0.07 * swing, part > 0.4 && part < 7.4 ? 1 : 0)
            guard mine, part < 7.2 else { break }
            will.pose.sing = note < 0.74 ? 1 : 0.15
            if note < h * 1.25, !roster.calm, roster.dice.next() < min(3.2 / Double(max(total, 1)), 0.55) {
                notes.append(Note(at: one.at - SIMD2(roster.dice.between(-10, 10), 66) * one.size, born: roster.time, odd: roster.dice.next(), size: max(one.size, 0.55) * roster.dice.between(8.5, 11)))
            }
        case 1:
            // 招手，从左到右传过去，再传回来。
            let hello = sin(2 * .pi * 0.25 * time - place.x / 130)
            (will.pose.look, will.pose.roll) = (0.10 * swing, 0.05 * swing)
            if hello > -0.1 { will.pose.wave(one.odd < 0.5, sin(2 * .pi * 2.2 * time + one.odd * 6)) }
        case 2:
            // 球浪：从左到右，团起来蹦一下，又打开。
            let wave = (time * 0.42 - place.x / 640).truncatingRemainder(dividingBy: 1), turn = wave < 0 ? wave + 1 : wave
            if turn < 0.36 {
                will.pose = .ball
                if turn > 0.10, turn < 0.10 + 0.42 * h * 1.5, !one.aloft { one.leap(13) }
            }
        default:
            let bow = pow(max(sin(2 * .pi * 0.36 * time - place.y / 95), 0), 2)
            (will.pose.rear, will.pose.nod, will.pose.roll, sway.x) = (1 - 0.9 * bow, -0.55 * (1 - bow) - 0.15 * bow, 0.03 * swing, 2 * swing)
        }
        // 点到了、吓着了、手机歪着：团成球。
        let slide = simd_length(camp.drift)
        if one.duck > 0 || slide > 26 {
            one.duck = max(one.duck - h, 0)
            (will.pose, will.tight, sway) = (.ball, 18, .zero)
        }
        if roster.calm { sway = .zero }
        let away = Hedgehog.ground(station(one, among: total) + Hedgehog.screen(sway) * one.size - one.at) / one.size, far = simd_length(away)
        will.shuffle = away * min(8, 260 / max(far, 1))
        will.hurry = 0.06
        if slide > 26, one.speed > 20 {
            (will.face, will.agile) = (one.rolling(atan2(one.run.y, one.run.x)), 16)
        } else {
            will.face = -.pi / 2 + (one.odd - 0.5) * 0.24
        }
    }

    /// 今天的几只：走一阵嗅一阵，站起来看看你，滚一圈。总有一多半在走。
    private func roam(_ index: Int, _ one: inout Hedgehog, _ will: inout Hedgehog.Will) {
        let h = Tempo.step, beat = roster.time + one.odd * 20
        one.left -= h
        if one.mood == .asleep { return snooze(&one, &will) }
        if roster.calm, one.mood != .look { begin(&one, .look) }
        if !roster.calm { makeWay(index, &one) { if $0.mood != .wander { begin(&$0, .wander) } } }
        will.pose.look = one.gaze
        switch one.mood {
        case .wander:
            if one.leaving {
                one.left = max(one.left, 1)
            } else if one.left <= 0 || simd_distance(one.goal, one.at) < 18 * one.size {
                next(index, &one)
                // 换了别的事，方向就是它定的，下面别再改。
                guard one.mood == .wander else { return }
            }
            one.glance -= h
            if one.glance <= 0 {
                // 走着走着来了兴致，前面又空着，就滚一圈。
                if !one.leaving, one.since > 1, roster.dice.next() < 0.06, rolled(index, &one) { return }
                let way = Hedgehog.ground(one.goal - one.at)
                one.course = course(index, one, toward: atan2(way.y, way.x), agile: one.leaving ? .pi : 1.8, shy: !one.leaving)
                one.crowd = one.leaving ? 0 : crowd(index, one)
                one.glance = one.leaving ? 0.08 : roster.dice.between(0.16, 0.30)
            }
            // 走一阵，停下来嗅一嗅。
            if one.dash > 0 {
                one.dash -= h
                if one.dash <= 0 { one.dash = -roster.dice.between(0.25, 0.7) }
            } else {
                one.dash += h
                if one.dash >= 0 { one.dash = roster.dice.between(0.9, 2.6) }
            }
            let turn = abs(Hedgehog.turn(from: one.heading, to: one.course)), walking = one.dash > 0 || one.leaving
            (will.way, will.face, will.agile) = (one.heading, one.course, one.leaving ? 6 : 2.8)
            will.pace = one.leaving ? min(120, 26 + simd_length(Hedgehog.ground(one.goal - one.at)) / one.size * 3) * max(1 - 0.4 * turn, 0.2) : walking ? one.cruise * one.climb * (1 - 0.85 * one.crowd) * max(1 - 0.5 * turn, 0.25) : 0
            // 鼻子贴着地，一左一右地嗅。
            (will.pose.nod, will.pose.sniff) = (walking ? -0.16 : -0.30, 1)
            will.pose.look = 0.20 * sin(beat * 3.4) + min(max(Hedgehog.turn(from: one.heading, to: one.course), -0.5), 0.5)
        case .sniff:
            (will.pose.nod, will.pose.sniff) = (0.16 + 0.10 * sin(beat * 2.1), 1)
            // 晕完了，把滚了一身的叶子抖掉。
            if one.left <= 0, one.stuck > one.fond + 0.5 { begin(&one, .shake) }
        case .look:
            // 站起来，朝着你，东看看西看看。
            will.pose = .upright
            (will.pose.look, will.pose.sniff, will.pose.roll) = (one.gaze * 0.9, one.since > 1.0 ? 0.6 : 0, 0.05 * sin(beat * 2.6))
            // 有的看见你了，招招手。
            if one.odd > 0.45, one.since > 0.7, one.since < 2.1 { will.pose.wave(one.odd < 0.72, sin(one.since * 14)) }
            (will.face, will.agile) = (Self.front(one), 4)
        case .tumble: tumble(&one, &will)
        case .shake:
            // 抖得飞快，叶子都甩出去。
            (will.pose.roll, will.pose.puff, will.pose.lid, will.quick) = (0.24 * sin(one.since * 58), 0.9, 1, 34)
            if one.since > 0.22, one.stuck > one.fond {
                one.stuck = one.fond
                litter.burst(one.home, one.at, far: 40 * one.size, power: 210 * one.size, more: 5, &roster.dice)
            }
        case .asleep: break
        }
        if one.left <= 0, one.mood != .wander, one.mood != .tumble { next(index, &one) }
        guard !roster.calm else { return will.shuffle = .zero }
        if one.mood != .tumble { will.shuffle += apart(index, one) * 2 + inward(one) }
    }

    /// 团起来，往前滚整整一圈，打开，晕一会儿。
    private func tumble(_ one: inout Hedgehog, _ will: inout Hedgehog.Will) {
        // 还剩多远：照挑好的那个方向量，滚过头了就是到了。旁边差一点，一路上慢慢对准。
        let away = Hedgehog.ground(one.goal - one.at) / one.size, front = SIMD2(cos(one.course), sin(one.course)), left = simd_dot(away, front), aside = away - front * left
        (will.way, will.face, will.agile, will.hurry) = (one.course, one.course, 10, 0.14)
        if left > 26 { (will.pose, will.tight) = (.ball, 15) }
        if one.since > 0.30 || left < 26 { will.pace = min(168 / one.size, 135, 3.6 * max(left, 0)) }
        will.shuffle = aside * 4
        guard left < 5 || one.since > 4 else { return }
        recover(&one)
    }

    /// 往哪边滚一圈碰不着谁、也不压着字；没有这样的地方就是 nil。
    private func lane(_ index: Int, _ one: Hedgehog) -> Double? {
        let room = room(one.size, on: one.home), bars = bars(one.size, on: one.home), long = 2 * .pi * Hedgehog.round + 14
        let mates = ones.indices.filter { $0 != index && ones[$0].home == one.home && ones[$0].alive }.map { ones[$0] }
        for turn in [0, -0.5, 0.5, -1, 1, -1.5, 1.5, -2, 2, -2.5, 2.5, 3.1] {
            let way = one.heading + turn, path = Hedgehog.screen(SIMD2(cos(way), sin(way))) * (long * one.size), end = one.at + path
            guard room.contains(CGPoint(x: end.x, y: end.y)), !bars.contains(where: { Wild.crosses($0, one.at, end) }) else { continue }
            let clear = mates.allSatisfy { mate in
                let along = simd_dot(mate.at - one.at, path) / simd_length_squared(path)
                return Hedgehog.gap(mate.at - one.at - path * min(max(along, 0), 1), one.size, mate.size) >= 1.15
            }
            if clear { return way }
        }
        return nil
    }

    /// 盖着叶子团着睡，一起一伏。点了它，睁开眼看看你，嗅两下，又闭上。轮到了，叶子飞开，站起来。
    private func snooze(_ one: inout Hedgehog, _ will: inout Hedgehog.Will) {
        let h = Tempo.step, beat = roster.time + one.odd * 20
        one.rethink = max(one.rethink - h, 0)
        will.pose = Self.curled(one)
        will.pose.curl += 0.028 * sin(2 * .pi * 0.23 * beat)
        will.quick = 5
        if one.rethink > 0 {
            (will.pose.curl, will.pose.lid, will.pose.nod, will.pose.look, will.pose.sniff, will.quick) = (0.10, one.rethink > 0.3 ? 0.12 : 1, 0.16, 0, 1, 8)
        }
        guard let cue = one.cue else { return }
        one.cue = cue > h ? cue - h : nil
        guard one.cue == nil else { return }
        // 盖着的那几片从身上飞起来。
        for leaf in Self.quilt(one) {
            var leaf = leaf
            let away = Hedgehog.ground(leaf.at - one.at), way = simd_length(away) > 1 ? simd_normalize(away) : SIMD2(1, 0)
            (leaf.up, leaf.run, leaf.flip, leaf.whirl) = (roster.dice.between(150, 260) * one.size, way * roster.dice.between(30, 90) * one.size, roster.dice.between(-14, 14), roster.dice.between(-4, 4))
            leaf.left = roster.dice.between(5, 9)
            litter.toss(leaf)
        }
        (one.quilted, one.stuck) = (false, one.fond)
        one.leap(12)
        begin(&one, .look)
        one.left = roster.dice.between(1.1, 1.9)
    }

    /// 睡着时盖在身上、堆在旁边的几片叶子，那一页的坐标。
    static func quilt(_ one: Hedgehog) -> [Litter.Leaf] {
        var dice = Dice(state: UInt64(one.odd * 1e9) &+ 77)
        return (0..<9).map { k in
            let turn = Double(k) * 2.4 + one.odd * 6, near = k < 3 ? 13.0 : dice.between(27, 35), way = SIMD2(cos(turn), sin(turn))
            var leaf = Litter.Leaf(one.home, one.at + Hedgehog.screen(way * near) * one.size, &dice)
            // 顺着身子的坡斜着搭在刺尖上。
            leaf.high = (k < 3 ? 53 - 2 * Double(k) : dice.between(1, 6)) * one.size
            (leaf.axis, leaf.lean, leaf.size) = (turn + .pi / 2 - leaf.yaw, k < 3 ? 0.42 : dice.between(-0.65, -0.25), leaf.size * 1.12)
            return leaf
        }
    }

    /// 这件事做完了，接着做什么。
    private func next(_ index: Int, _ one: inout Hedgehog) {
        func wander() {
            begin(&one, .wander)
            one.goal = spot(for: index, one)
        }
        let mates = ones.indices.filter { $0 != index && ones[$0].home == one.home && ones[$0].act == .roam }, busy = mates.count { ones[$0].mood == .wander }
        guard one.mood == .wander else {
            if roster.calm { return begin(&one, .look) }
            return roster.dice.next() < 0.15 ? begin(&one, .sniff) : wander()
        }
        // 走着的不到一半了，就接着走；停下来的地方太挤，也再走一段，不扎堆。
        let packed = mates.contains { Hedgehog.gap(ones[$0].at - one.at, one.size, ones[$0].size) < 1.0 }, luck = roster.dice.next()
        if luck < 0.30, rolled(index, &one) { return }
        if packed || Double(busy) < Double(mates.count) * 0.5 - 0.5 { return wander() }
        begin(&one, luck < 0.72 ? .look : .sniff)
    }

    /// 有地方滚一圈就团起来滚。一次只滚一只，不然满地都是球。
    private func rolled(_ index: Int, _ one: inout Hedgehog) -> Bool {
        guard !ones.contains(where: { $0.home == one.home && $0.mood == .tumble }), let way = lane(index, one) else { return false }
        begin(&one, .tumble)
        (one.course, one.goal) = (way, one.at + Hedgehog.screen(SIMD2(cos(way), sin(way))) * (2 * .pi * Hedgehog.round + 4) * one.size)
        return true
    }

    // MARK: 露头

    /// 镜头在今天时，靠上的几只跑上来，站在屏幕底边外面，探出头来看你；镜头往下走，它们跑回去。
    static let perches: [Wild.Perch] = [
        .init(x: 1, show: 36, size: 0.92), .init(x: -66, show: 33, size: 0.90), .init(x: 68, show: 34, size: 0.90), .init(x: -33, show: 53, size: 0.84), .init(x: 34, show: 54, size: 0.84),
        .init(x: -130, show: 22, size: 0.88), .init(x: 133, show: 22, size: 0.88),
    ]
    static func crown(_ size: Double) -> Double { 58 * size }
    static var fan: Double { 0.55 }
    func eager(_ one: Hedgehog) -> Double { -one.at.y }

    /// 露头的跟着镜头跑；停下来就用后腿站着看你，东看看西看看，嗅一嗅。
    private func visit(_ one: inout Hedgehog, _ will: inout Hedgehog.Will) {
        let tread = Hedgehog.ground(one.peek.flow) / one.size, pace = simd_length(tread), beat = roster.time * 0.8 + one.odd * 9
        (one.mood, one.cue, one.duck, one.woozy) = (.look, nil, 0, 0)
        one.size += (one.whole - one.size) * min(Tempo.step / 0.6, 1)
        guard pace > 14 else {
            (will.pose, will.face, will.agile) = (.upright, -.pi / 2 - 0.40 * min(max(one.peek.nook.x / 110, -1), 1), 6)
            (will.pose.look, will.pose.roll, will.pose.sniff) = (one.gaze, 0.07 * sin(beat * 2.2), 0.5 + 0.5 * sin(beat * 0.9))
            will.pose.nod = -0.44
            // 轮到它时招招手。
            let turn = (beat * 1.1).truncatingRemainder(dividingBy: 5.5)
            if turn < 1.5 { will.pose.wave(one.odd < 0.5, sin(turn * 13)) }
            return
        }
        (will.tread, will.face, will.agile, will.quick) = (tread, atan2(tread.y, tread.x), 12, 12)
        (will.pose.rear, will.pose.nod) = (0.12, -0.05)
    }

    /// 今天那一页底下滚着的几颗果子，离那一页底边的正中多远。
    private static let windfall: [(at: SIMD2<Double>, kind: Double, turn: simd_quatd, odd: Double)] = [
        (SIMD2(-92, -30), 0, simd_quatd(angle: 0.5, axis: SIMD3(0, 0, 1)) * simd_quatd(angle: 1.4, axis: SIMD3(0, 1, 0)), 0.3), (SIMD2(-70, -44), 0, simd_quatd(angle: 2.6, axis: SIMD3(0, 0, 1)) * simd_quatd(angle: 1.5, axis: SIMD3(0, 1, 0)), 0.8),
        (SIMD2(88, -38), 1, simd_quatd(angle: 0.35, axis: SIMD3(0.6, 0.8, 0)), 0.5), (SIMD2(6, -62), 0, simd_quatd(angle: 4.4, axis: SIMD3(0, 0, 1)) * simd_quatd(angle: 1.3, axis: SIMD3(0, 1, 0)), 0.1),
    ]

    // MARK: 给画的那边

    /// 这一刻镜头里看到的。
    var shot: GrovePaint.Shot {
        let size = roster.layout?.size ?? .zero, wide = Double(size.width), high = Double(size.height), view = view, time = roster.time
        var shot = GrovePaint.Shot(stage: stage, hogs: [])
        func inside(_ at: SIMD2<Double>, _ far: Double) -> Bool { at.x > -far && at.x < wide + far && at.y > -far && at.y < high + far }
        /// 那一页的天色；存放处在今天底下，跟着今天。
        func dusk(_ home: Wild.Home, at x: Double) -> Double { if case .day(let day) = home { roster.dusk[day] ?? 0 } else { gloom(at: x) * max(1 - lens.rise * 1.6, 0) } }
        func lay(_ leaf: Litter.Leaf, _ corner: SIMD2<Double>, _ seen: Double) {
            let at = leaf.at + corner
            guard seen > 0.004, at.x > -200, at.x < wide + 40, at.y > -40, at.y - leaf.high * Ewe.upright < high + 40 else { return }
            shot.leaves.append(leaf.drawn(at: at, seen: seen, dusk: dusk(leaf.home, at: at.x)))
        }
        for one in ones + roster.parting {
            for sight in sights(one) {
                guard sight.seen > 0.004, inside(sight.at, 130 * sight.size) else { continue }
                // 露着头的，和脚底下的地一样暗。
                var one = one
                let dim: Double = if case .day = one.home { dusk(one.home, at: 0) } else { sight.lift > 0 ? gloom(at: sight.at.x) * sight.lift : 0 }
                one.size = sight.size
                shot.hogs.append(one.drawn(at: sight.at, seen: sight.seen, dusk: dim, time: time))
                if one.quilted { for leaf in Self.quilt(one) { lay(leaf, sight.at - one.at, sight.seen) } }
            }
        }
        for leaf in litter.leaves { lay(leaf, view.origin(leaf.home), shown(leaf.home)) }
        // 远的先画。
        shot.leaves.sort { $0.at.y < $1.at.y }
        func drop(_ at: SIMD2<Double>, _ kind: Double, _ turn: simd_quatd, _ odd: Double, _ size: Double, _ seen: Double, _ dusk: Double) {
            guard seen > 0.004, inside(at, 20) else { return }
            shot.nuts.append(.init(at: SIMD2<Float>(at), high: Float(size * 0.86), size: Float(size), turn: simd_quatf(ix: Float(turn.imag.x), iy: Float(turn.imag.y), iz: Float(turn.imag.z), r: Float(turn.real)), kind: Float(kind), odd: Float(odd), seen: Float(seen), dusk: Float(dusk)))
        }
        for place in thresholds {
            for nut in Self.windfall {
                let at = place.at + nut.at * place.size
                drop(at, nut.kind, nut.turn, nut.odd, (nut.kind < 0.5 ? 7.6 : 9) * place.size, place.seen, gloom(at: at.x))
            }
        }
        for note in still ? [] : notes {
            let age = time - note.born, life = Note.lasting, up = 34 * age - 5 * age * age, seen = eased(age / 0.18) * (1 - eased((age - life + 0.7) / 0.7)) * shown(.store)
            guard seen > 0.01, shot.notes.count < GrovePaint.mostNotes else { continue }
            let at = note.at + SIMD2(7 * sin(age * 3.1 + note.odd * 20), -up) + view.origin(.store)
            shot.notes.append(.init(at: SIMD2<Float>(at), size: Float(note.size * (0.6 + 0.4 * eased(age / 0.3))), turn: Float(0.22 * sin(age * 3.1 + note.odd * 20 + 1.2)), kind: note.odd < 0.55 ? 0 : 1, seen: Float(seen), dusk: 0))
        }
        for nut in nuts { drop(nut.at + view.origin(.day(nut.day)), nut.kind, nut.turn, nut.odd, nut.size * zoom, shown(.day(nut.day)), roster.dusk[nut.day] ?? 0) }
        return shot
    }

    func painter(on device: MTLDevice) async -> ((MTLTexture) -> MTLCommandBuffer?)? {
        guard let paint = await GrovePaint.make(device) else { return nil }
        return { [weak self] target in self.flatMap { paint.draw($0.shot, to: target) } }
    }
}
