import BiteCore
import CoreGraphics
import Foundation
import Metal
import simd

/// 企鹅的那片雪地（`Wild`）：整块屏幕都是雪，今天的几只摇摇摆摆地走来走去，走过的地方留下脚印；往下是同一片雪地，存下的都在那里挤成一团取暖。
/// 花掉一只，它跳一下，扑倒，肚皮贴着雪滑出画面；放回来，再从那边滑回来站起来；存下的，自己往下滑进存放处，挤进那一团里。
/// 还没轮到的那天下着大雪，都低着头站着睡，头上落了一层雪；轮到时一只接一只抖掉。
///
/// 这里只算企鹅怎么走、镜头底下看到什么，不管画（`SnowPaint`）；该有哪几只、谁花掉了谁放回了，管账的（`Colony`）会说。
@MainActor final class Snow: Colony {
    var roster = Roster<Penguin>(seed: 0xF0E)
    let trek = 0.6
    nonisolated static let capacity = 60

    /// 一天 `count` 只时一单位几点：少的画得大。按 402 × 874 的屏幕量。
    static func size(of count: Int) -> Double { 0.96 + Double(10 - min(max(count, 3), 10)) * 0.075 }

    /// 雪上的一个印子：脚印、滑痕、手指按出来的坑。过一会儿就被雪盖住。
    private struct Mark {
        var home: Wild.Home
        var at: SIMD2<Double>
        var half: SIMD2<Double>
        var heading: Double
        /// 前头、后头各多深。
        var deep: Double
        var tail: Double?
        var groove = false
        var born: Double
    }
    /// 溅起来的一团雪末。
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
    /// 印子留多久，秒。
    private static let lasting = 15.0

    // MARK: 该有哪几只

    func brood(_ count: Int, on day: Day) -> [Penguin] {
        var dice = Dice(state: UInt64(bitPattern: Int64(day.number)) &* 31 &+ UInt64(max(count, 0)))
        var made: [Penguin] = []
        for slot in 0..<max(count, 0) {
            let size = Self.size(of: count) * zoom * dice.between(0.95, 1.05), room = room(size, on: .day(day)), bars = bars(size, on: .day(day), first: true)
            var best = SIMD2(Double(room.midX), Double(room.midY)), most = -Double.infinity
            for _ in 0..<90 {
                let spot = SIMD2(dice.between(room.minX, room.maxX), dice.between(room.minY, room.maxY))
                var near = min(made.map { Self.gap(spot, size, $0.at, $0.size) }.min() ?? 9, 3)
                if bars.contains(where: { $0.contains(CGPoint(x: spot.x, y: spot.y)) }) { near *= 0.02 }
                if near > most { (best, most) = (spot, near) }
            }
            // 多半朝着看的人，露出白肚子；大致往里面走，不会一动就冲着边去。
            let inward = best.x < Double(room.midX) ? 0.45 : -0.45, heading = slot % 4 == 3 ? dice.between(0.5, 2.6) : -.pi / 2 + inward + dice.between(-1.0, 1.0)
            var one = Penguin(home: .day(day), at: best, size: size, heading: heading, dice: &dice)
            begin(&one, [.walk, .look, .walk, .preen, .walk, .look, .walk, .walk, .stretch, .look][slot % 10], &dice)
            one.left *= dice.between(0.3, 1)
            one.goal = best + Penguin.screen(one.ahead) * 40 * size
            made.append(one)
        }
        return made
    }

    func another(among total: Int) -> Penguin {
        let size = kept(total)
        var one = Penguin(home: .store, at: .zero, size: size, heading: 0, dice: &roster.dice)
        one.pad = freePad()
        one.at = station(one, among: total)
        one.heading = Self.place(one.pad ?? 0).facing
        (one.goal, one.den) = (one.at, one.at)
        one.left = roster.dice.between(0.5, 4)
        return one
    }

    /// 走了几只，外面的往里挤，补上空出来的位置；大小也跟着变。
    func arranged() {
        let mine = ones.indices.filter { ones[$0].home == .store }, total = mine.count, size = kept(total)
        var free = Set(0..<total).subtracting(mine.compactMap { ones[$0].pad })
        for index in mine {
            roster.ones[index].whole = size
            guard ones[index].pad.map({ $0 >= total }) ?? true else { continue }
            let here = Penguin.ground(ones[index].at - middle(total)) / size
            guard let pad = free.min(by: { simd_distance(Self.place($0).at, here) < simd_distance(Self.place($1).at, here) }) else { continue }
            free.remove(pad)
            roster.ones[index].pad = pad
        }
    }

    // MARK: 存放处那一团

    /// 第 `index` 个位置：离正中多远（地上的单位），朝哪边。像葵花籽那样一圈一圈往外排，再添多少只，前面的都不用挪。
    /// 靠近看的人那边的多半转过来，露出白肚子；别的朝着里面。
    nonisolated static func place(_ index: Int) -> (at: SIMD2<Double>, facing: Double) { places[min(max(index, 0), places.count - 1)] }
    private nonisolated static let places: [(at: SIMD2<Double>, facing: Double)] = {
        var dice = Dice(state: 0x5E1)
        return (0..<120).map { index in
            let turn = Double(index) * 2.399963 + 0.9, far = 21.5 * (Double(index) + 0.55).squareRoot() + dice.between(-2.5, 2.5), luck = dice.next(), lean = dice.between(-0.5, 0.5)
            return (SIMD2(cos(turn), sin(turn)) * far, sin(turn) < 0.25 && luck > 0.30 ? -.pi / 2 + lean * 1.6 : turn + .pi + lean)
        }
    }()
    /// 只有几只时站得松一点。
    private static func loose(_ count: Int) -> Double { 1 + 0.55 * (1 - eased(Double(count) / 14)) }
    /// 那一团从正中到边上多宽，地上的单位。
    private static func girth(_ count: Int) -> Double { 21.5 * Double(max(count, 1)).squareRoot() * loose(count) }

    /// 存放处里 `count` 只时一单位几点：多了画得小。整团（连外面溜达的一圈）都要放得进空着的那一块。
    func kept(_ count: Int) -> Double {
        let high = Double(roster.layout?.clear.height ?? 262), wide = Double(roster.layout?.size.width ?? 402), girth = Self.girth(min(count, Self.capacity))
        return min((1.10 - 0.44 * eased(Double(min(count, Self.capacity)) / 52)) * zoom, (high - 6) / (2 * girth * Penguin.slant + 100), (wide - 40) / (2 * girth + 110))
    }

    /// 那一团的正中，脚踩着的地方，存放处那一页的坐标。
    private func middle(_ count: Int) -> SIMD2<Double> {
        let clear = roster.layout?.clear ?? CGRect(x: 0, y: 212, width: 402, height: 262)
        return SIMD2(Double(clear.midX), Double(clear.midY) + 37 * kept(count))
    }
    /// 整团滑开了多远（手机一歪，脚底打滑），正往哪边滑；地上的单位。
    private var skid = SIMD2<Double>.zero
    private var drift = SIMD2<Double>.zero

    /// 它在那一团里该站在哪。整团慢慢地转过来、转过去。
    private func station(_ one: Penguin, among total: Int) -> SIMD2<Double> {
        let place = Self.place(one.pad ?? 0), size = kept(total), turn = roster.calm ? 0 : 0.055 * sin(roster.time * .pi / 11 + simd_length(place.at) * 0.012)
        let c = cos(turn), s = sin(turn), at = SIMD2(c * place.at.x - s * place.at.y, s * place.at.x + c * place.at.y) * Self.loose(total)
        return middle(total) + Penguin.screen(at + skid) * size
    }

    /// 还空着的头一个位置。
    private func freePad() -> Int {
        let taken = Set(ones.compactMap { $0.home == .store ? $0.pad : nil })
        return (0..<Self.places.count).first { !taken.contains($0) } ?? 0
    }

    func tick() {
        if let first = marks.first, roster.time - first.born > Self.lasting { marks.removeFirst() }
        bursts.removeAll { roster.time - $0.born > 0.8 }
        let h = Tempo.step, pull = roster.sense.downhill, steep = simd_length(pull) > Sense.footing, total = ones.count { $0.home == .store }
        drift += ((steep ? SIMD2(pull.x, -pull.y) * 560 : -1.5 * skid) - 2.8 * drift) * h
        skid += drift * h
        // 滑到边上就收住。
        if let layout = roster.layout {
            let size = kept(total), girth = Self.girth(total), side = max(Double(layout.size.width) / 2 / size - girth - 30, 0), deep = max((Double(layout.clear.height) / size - 84) / 2 / Penguin.slant - girth, 0)
            for (axis, most) in [side, deep].enumerated() where abs(skid[axis]) > most {
                skid[axis] = min(max(skid[axis], -most), most)
                if drift[axis] * skid[axis] > 0 { drift[axis] = 0 }
            }
        }
        // 总有一两只离开那一团，绕着外面走走。
        guard !roster.calm, sees(.store), total > 0 else { return }
        pausing -= h
        if pausing <= 0 {
            pausing = roster.dice.between(1.5, 4)
            let mine = ones.indices.filter { ones[$0].home == .store && ones[$0].act == .roam }
            guard mine.count(where: { ones[$0].outing > 0 }) < min(max(total / 9, 1), 3) else { return }
            let rim = mine.filter { ones[$0].outing <= 0 && ones[$0].cue == nil && (ones[$0].pad ?? 0) >= total * 6 / 10 }
            guard !rim.isEmpty else { return }
            let pick = rim[Int(roster.dice.next() * Double(rim.count))], away = Penguin.ground(ones[pick].at - middle(total))
            roster.ones[pick].outing = roster.dice.between(9, 17)
            roster.ones[pick].bearing = atan2(away.y, away.x)
            roster.ones[pick].cruise = roster.dice.between(16, 24) * (roster.dice.next() < 0.5 ? -1 : 1)
        }
    }
    /// 再过多久看看有没有谁想出去走走。
    private var pausing = 1.0

    // MARK: 一只企鹅要做的几件事

    /// 换一件事做。
    private func begin(_ one: inout Penguin, _ mood: Penguin.Mood, _ dice: inout Dice) {
        one.mood = mood
        switch mood {
        case .walk: (one.left, one.cruise, one.glance) = (dice.between(5, 10), dice.next() < 0.15 ? dice.between(24, 30) : dice.between(12, 18), 0)
        case .look: one.left = dice.between(1.6, 3.4)
        case .preen: (one.left, one.gaze) = (dice.between(2.4, 4.2), dice.next() < 0.5 ? -1 : 1)
        case .stretch: one.left = dice.between(1.5, 2.1)
        case .glide: one.left = Self.gliding
        case .sleep: one.left = .infinity
        }
    }
    private func begin(_ one: inout Penguin, _ mood: Penguin.Mood) { begin(&one, mood, &roster.dice) }
    /// 滑着玩一次多久：蹲一下，扑倒，滑，站起来。
    private static let gliding = 2.7

    /// 花掉：往近的那边滑出去，稍稍朝着看的人，看得见脸。
    func leave(_ index: Int) {
        var one = ones[index]
        let wide = Double(roster.layout?.size.width ?? 402), x = one.at.x + origin(one.home).x
        var right = cos(one.heading) >= 0
        if right ? x < wide * 0.30 : x > wide * 0.70 { right.toggle() }
        // 挨着字的从旁边直着出去，别从字底下滑过去。
        let low = one.at.y > Double(roster.layout?.on(one.home).words.minY ?? .infinity) - 40, slope = low ? roster.dice.between(-0.08, 0.06) : roster.dice.between(-0.62, -0.20)
        one.flee = right ? slope : -.pi - slope
        (one.hops, one.cue, one.shake, one.leaving) = (1, nil, 0, false)
        roster.ones[index] = one
        // 近处的几只看着它走。
        for other in ones.indices where other != index && ones[other].home == one.home && ones[other].act == .roam && ones[other].mood != .sleep && ones[other].mood != .glide {
            if simd_distance(ones[other].at, one.at) < 150 * one.size { attend(other, to: one.at) }
        }
    }

    func comeBack(_ index: Int, gone: Bool) {
        var one = ones[index]
        one.den = settled(one.den, size: one.whole, for: index)
        let wide = Double(roster.layout?.size.width ?? 402), far = 64 * one.whole, x = one.at.x + origin(one.home).x
        if gone || x < -far || x > wide + far {
            one.size = one.whole
            let right = cos(one.flee) >= 0
            one.at = SIMD2((right ? wide + far : -far) - origin(one.home).x, one.den.y - roster.dice.between(-6, 26))
            let way = Penguin.ground(one.den - one.at)
            one.pose(slide: 1)
            (one.heading, one.speed) = (atan2(way.y, way.x), 420)
        }
        (one.mood, one.course) = (.look, one.heading)
        roster.ones[index] = one
    }

    /// 新来的从近的那边滑进来。
    func enter(_ index: Int) {
        roster.ones[index].flee = ones[index].den.x < Double(roster.layout?.size.width ?? 402) / 2 ? .pi : 0
    }

    /// 正走着的换个地方去；站着的不用。
    func stay(_ index: Int) {
        guard ones[index].mood == .walk, !ones[index].leaving else { return }
        (roster.ones[index].goal, roster.ones[index].glance) = (spot(for: index, ones[index]), 0)
    }

    func setOut(_ index: Int, to spot: Penguin?) {
        var one = ones[index]
        (one.hops, one.cue, one.outing, one.leaving, one.trail) = (1, nil, 0, false, nil)
        if let spot {
            (one.goal, one.den, one.whole, one.pad) = (spot.at, spot.at, spot.size, nil)
        } else {
            // 从上面过来，挤进离得最近的空位。
            let total = ones.count { $0.home == .store }, taken = Set(ones.compactMap { $0.home == .store ? $0.pad : nil })
            one.pad = (0..<max(total, 1)).filter { !taken.contains($0) }.max { Self.place($0).at.y < Self.place($1).at.y } ?? freePad()
            one.whole = kept(total)
            one.goal = station(one, among: total)
            one.snow = 0
        }
        one.mood = .look
        roster.ones[index] = one
    }

    func passBy(_ index: Int, order: Int) {
        guard let layout = roster.layout else { return }
        var one = ones[index]
        one.size = Self.size(of: roster.stock?.pages.first?.count ?? 6) * zoom
        one.at = SIMD2(-64 * one.size, Double(layout.size.height) * (0.26 + 0.05 * Double(order % 6))) - origin(.store)
        one.goal = station(one, among: ones.count { $0.home == .store })
        one.pose(slide: 1)
        (one.heading, one.speed) = (-0.3, 420)
        (one.act, one.age, one.outing, one.hops) = (.travel, -0.09 * Double(order), 0, 0)
        roster.ones[index] = one
    }

    /// 低着头睡。早就睡着的，头上已经积了雪。
    func doze(_ index: Int, now: Bool) {
        var one = ones[index]
        begin(&one, .sleep)
        (one.leaving, one.cue) = (false, nil)
        if now {
            // 风从左上来，都背着风。
            one.heading = -1.15 + (one.odd - 0.5) * 1.5
            one.pose(look: 0.5 * (one.odd - 0.5), nod: Self.bowed)
            one.snow = 0.86 + 0.14 * one.odd
        }
        roster.ones[index] = one
    }
    private static let bowed = 0.62

    /// 抖掉雪，醒过来。
    func rouse(_ index: Int, order: Int, seen: Bool) {
        var one = ones[index]
        if seen {
            one.cue = 0.3 + 0.17 * Double(order)
        } else {
            one.snow = 0
            one.pose(look: 0.8 * (one.odd - 0.5))
            begin(&one, order % 2 == 0 ? .walk : .look)
        }
        roster.ones[index] = one
    }

    func freeze(_ index: Int) {
        var one = ones[index]
        let asleep = page(one.home)?.closed ?? false
        one.size = one.whole
        one.outing = 0
        if one.home == .store {
            one.at = station(one, among: ones.count { $0.home == .store })
            one.heading = Self.place(one.pad ?? 0).facing
        } else if abs(sin(one.heading)) < 0.2 || one.prone {
            one.heading = -.pi / 2 + (one.odd - 0.5) * 2
        }
        one.pose(look: (asleep ? 0.5 : 0.9) * (one.odd - 0.5), nod: asleep ? Self.bowed : 0)
        one.snow = asleep ? 0.86 + 0.14 * one.odd : 0
        one.mood = asleep ? .sleep : .look
        one.left = 1
        roster.ones[index] = one
        if still { (marks, bursts, skid, drift) = ([], [], .zero, .zero) }
    }

    /// 扭头往 `point` 那边看一会儿。
    private func attend(_ index: Int, to point: SIMD2<Double>) {
        let way = Penguin.ground(point - ones[index].at)
        (roster.ones[index].mood, roster.ones[index].left) = (.look, roster.dice.between(1.0, 1.7))
        roster.ones[index].gaze = min(max(Penguin.turn(from: ones[index].heading, to: atan2(way.y, way.x)), -1.25), 1.25)
        roster.ones[index].blink = 9
    }

    /// 点了一下雪地，按出一个小坑。存放处里从手指那里一圈一圈地蹦开；今天的几只扭头看过来：手指多半是想点它，没点准。
    func ripple(at point: SIMD2<Double>, in home: Wild.Home) {
        marks.append(Mark(home: home, at: point, half: SIMD2(9, 9) * zoom, heading: 0, deep: 1, born: roster.time))
        for index in ones.indices where ones[index].home == home && ones[index].act == .roam {
            let away = ones[index].middle - point, far = simd_length(away * SIMD2(1, 1.4))
            if home == .store {
                roster.ones[index].cue = min(ones[index].cue ?? .infinity, far / 380)
            } else if ones[index].mood == .sleep {
                if far < 90 { roster.ones[index].rethink = 1.2 }
            } else if far < 210, ones[index].mood != .glide, !ones[index].leaving {
                attend(index, to: point)
            }
        }
    }

    /// 还没轮到：抬起头，摇一摇，抖下来一点雪，又睡了。
    func refuse(_ index: Int) {
        var one = ones[index]
        (one.shake, one.rethink) = (0.6, 1.4)
        shed(&one, leaving: 0.45)
        roster.ones[index] = one
    }

    /// 手机猛地一晃：都吓得蹦起来。
    func shaken(_ kick: SIMD2<Double>) {
        for index in ones.indices where ones[index].home == .store && ones[index].act == .roam && ones[index].cue == nil && !ones[index].aloft { roster.ones[index].cue = roster.dice.between(0, 0.25) }
    }

    /// 身上的雪抖下来，剩 `leaving` 那么多。
    private func shed(_ one: inout Penguin, leaving: Double) {
        guard one.snow > leaving + 0.05 else { return }
        let top = one.at - SIMD2(0, 74 * one.size)
        for side in [-1.0, 1] { bursts.append(Burst(home: one.home, at: top + SIMD2(side * 7, side * 2) * one.size, speed: SIMD2(side * 34, -46) * one.size, size: one.size, born: roster.time, odd: roster.dice.next())) }
        one.snow = leaving
    }

    // MARK: 哪里能站

    /// 脚能踩到的地方：左右整只都在画面里；上面让开刘海，头也要露得全；下面只到字的旁边，屏幕底下那一截留给露出来的几个脑袋。
    /// 第一次设置、试份数时下半截是按钮，只到板子底边。
    func room(_ size: Double, on home: Wild.Home) -> CGRect {
        guard let layout = roster.layout else { return .zero }
        let page = layout.on(home), side = 29 * size + 2, top = Double(page.roof) + Penguin.tall * size + 2, low = Double(page.floor < layout.size.height ? page.floor - 6 : page.words.maxY + 12)
        return CGRect(x: side, y: top, width: max(Double(layout.size.width) - 2 * side, 40), height: max(low - top, 40))
    }

    /// 脚踩在这几块里，身子就压着字、压在按钮底下了。
    func bars(_ size: Double, on home: Wild.Home, first: Bool = false) -> [CGRect] {
        blocks(on: home, first: first).map { block in
            CGRect(x: Double(block.minX) - Penguin.half * size, y: Double(block.minY) - 4 * size, width: Double(block.width) + 2 * Penguin.half * size, height: Double(block.height) + (Penguin.tall + 6) * size)
        }
    }

    static func gap(_ at: SIMD2<Double>, _ size: Double, _ mate: SIMD2<Double>, _ other: Double) -> Double { Penguin.gap(mate - at, size, other) }

    /// 离 `spot` 最近的空地方；别的正站着、正要去的，让给它。
    private func settled(_ spot: SIMD2<Double>, size: Double, for mine: Int) -> SIMD2<Double> {
        let home = ones[mine].home, room = room(size, on: home), bars = bars(size, on: home).map { $0.insetBy(dx: -4, dy: -4) }
        let others = ones.indices.filter { $0 != mine && ones[$0].home == home && ones[$0].alive }.flatMap { ones[$0].leaving ? [ones[$0].goal] : [ones[$0].at] }
        var best = spot, least = Double.infinity
        func consider(_ at: SIMD2<Double>) {
            let far = simd_distance(at, spot)
            guard far < least, !bars.contains(where: { $0.contains(CGPoint(x: at.x, y: at.y)) }) else { return }
            let taken = others.contains { Penguin.gap($0 - at, size, size) < 0.8 } ? 90.0 : 0
            if far + taken < least { (best, least) = (at, far + taken) }
        }
        consider(SIMD2(min(max(spot.x, Double(room.minX)), Double(room.maxX)), min(max(spot.y, Double(room.minY)), Double(room.maxY))))
        if least < 1 { return best }
        for x in stride(from: Double(room.minX), through: Double(room.maxX), by: 8) { for y in stride(from: Double(room.minY), through: Double(room.maxY), by: 8) { consider(SIMD2(x, y)) } }
        return best
    }

    /// 接着往哪儿走：随便挑几处，取离别的最远的。路上要穿过字、按钮的不去。
    private func spot(for index: Int, _ one: Penguin) -> SIMD2<Double> {
        let room = room(one.size, on: one.home), bars = bars(one.size, on: one.home).filter { !$0.contains(CGPoint(x: one.at.x, y: one.at.y)) }
        var best = one.at, most = -Double.infinity, tries = 0
        for _ in 0..<60 where tries < 8 {
            let spot = SIMD2(roster.dice.between(room.minX, room.maxX), roster.dice.between(room.minY, room.maxY))
            guard !bars.contains(where: { Wild.crosses($0, one.at, spot) }) else { continue }
            tries += 1
            var near = min(simd_distance(one.at, spot) / (60 * one.size), 2.4)
            for other in ones.indices where other != index && ones[other].home == one.home && ones[other].alive {
                near = min(near, Self.gap(spot, one.size, ones[other].at, ones[other].size), 1.2 * Self.gap(spot, one.size, ones[other].goal, ones[other].size))
            }
            if near > most { (best, most) = (spot, near) }
        }
        return best
    }

    /// 往 `want`（朝向）那边去，照着它左右各试几个方向，挑往前一两秒里最空的。
    private func course(_ index: Int, _ one: Penguin, toward want: Double) -> Double {
        let toward = one.heading + min(max(Penguin.turn(from: one.heading, to: want), -1.6), 1.6), room = room(one.size, on: one.home), bars = one.leaving ? [] : bars(one.size, on: one.home), far = simd_length(Penguin.ground(one.goal - one.at)) / one.size
        var best = toward, least = Double.infinity
        for side in -5...5 {
            let way = toward + Double(side) * 0.30, ahead = Penguin.screen(SIMD2(cos(way), sin(way))) * one.size
            var cost = abs(Double(side)) * 0.12
            for later in [0.9, 2.4] {
                let there = one.at + ahead * min(8 + max(one.speed, 12) * later, far)
                for other in ones.indices where other != index && ones[other].home == one.home && ones[other].alive {
                    let mate = ones[other], gap = Penguin.gap(there - mate.at - Penguin.screen(mate.ahead) * (mate.speed * mate.size * later), one.size, mate.size)
                    if gap < 1.25 { cost += (1.25 - gap) * 2.2 }
                }
                cost += (max(Double(room.minX) - there.x, there.x - Double(room.maxX), 0) + max(Double(room.minY) - there.y, there.y - Double(room.maxY), 0) * 1.6) / (9 * one.size)
                if bars.contains(where: { $0.contains(CGPoint(x: there.x, y: there.y)) }) { cost += 1.8 }
            }
            if cost < least { (best, least) = (way, cost) }
        }
        return best
    }

    /// 正前面堵不堵，0 到 1：堵着就慢下来，让前面的先过去。
    private func crowd(_ index: Int, _ one: Penguin) -> Double {
        let here = one.at + Penguin.screen(one.ahead) * (16 + one.speed * 0.5) * one.size
        return min(max(ones.indices.filter { $0 != index && ones[$0].home == one.home && ones[$0].alive }.map { (0.9 - Penguin.gap(ones[$0].at - here, one.size, ones[$0].size)) * 2 }.max() ?? 0, 0), 1)
    }

    /// 挨得太近的互相让开，往旁边挪几小步；每秒几单位，地上的。
    private func apart(_ index: Int, _ one: Penguin) -> SIMD2<Double> {
        var push = SIMD2<Double>.zero
        for other in ones.indices where other != index && ones[other].home == one.home && ones[other].act == .roam {
            let away = one.at - ones[other].at, gap = Penguin.gap(away, one.size, ones[other].size)
            if gap < 0.92, gap > 0.001 { push += simd_normalize(Penguin.ground(away)) * (0.92 - gap) * 34 }
        }
        return push
    }

    /// 前面有没有一长条空地可以滑一段：朝哪边。
    private func runway(_ index: Int, _ one: Penguin) -> Double? {
        let room = room(one.size, on: one.home).insetBy(dx: 8, dy: 0), bars = bars(one.size, on: one.home)
        let ways = (0..<8).map { _ in one.heading + roster.dice.between(-1.2, 1.2) }
        return ways.first { way in
            let there = one.at + Penguin.screen(SIMD2(cos(way), sin(way))) * 135 * one.size
            guard room.contains(CGPoint(x: there.x, y: there.y)), !bars.contains(where: { Wild.crosses($0, one.at, there) }) else { return false }
            return !ones.indices.contains { other in
                guard other != index, ones[other].home == one.home, ones[other].alive else { return false }
                return [0.35, 0.7, 1.0].contains { Penguin.gap(one.at + (there - one.at) * $0 - ones[other].at, one.size, ones[other].size) < 1.15 }
            }
        }
    }

    // MARK: 往前走

    func step(_ index: Int) {
        let h = Tempo.step
        var one = ones[index], will = Penguin.Will(way: one.heading)
        defer { roster.ones[index] = one }
        let before = one.stride
        // 看别处：隔一会儿换一边。
        one.blink -= h
        if one.blink <= 0 { (one.gaze, one.blink) = (roster.dice.between(-0.95, 0.95), roster.dice.between(0.9, 2.8)) }
        grow(&one)
        switch one.act {
        case .gone: return
        // 排着队等着走的，还和平时一样；等着进来的，在外面趴着。
        case .leave where one.age < 0: roam(index, &one, &will)
        case .back where one.age < 0: return
        case .leave: slideOff(&one, &will)
        case .back: slideBack(&one, &will)
        case .travel where one.age >= 0: travel(&one, &will)
        case .travel: will.look = one.gaze * 0.6
        case .roam:
            if one.home != .store { roam(index, &one, &will) } else if lift(one) > 0.001 { visit(&one, &will) } else { huddle(&one, &will) }
            if let cue = one.cue, one.mood != .sleep {
                one.cue = cue > h ? cue - h : nil
                if one.cue == nil { (one.hops, one.left) = (2, max(one.left, 1)) }
            }
            if one.hops > 0, !one.aloft, one.mood != .glide {
                one.leap(one.hops > 1 ? 17 : 8)
                one.hops -= 1
            }
            if one.aloft { (will.flap, will.quick) = (0.85, 14) }
            if pressed(one) {
                // 手指按着：停下来，蹲一蹲，转过脸来看着你。
                will = Penguin.Will(way: one.heading, hurry: 0.06, look: min(max(Penguin.turn(from: one.heading, to: -.pi / 2), -1.2), 1.2), flap: 0.22, squat: 1, quick: 14)
            }
        }
        let up = one.aloft, here = one.at
        one.go(will, over: h)
        // 露头的在哪由镜头说了算（`perched`），自己只管姿势；自己的位置照旧空着等它。刚才在外面溜达的，慢慢归到那里。
        if lift(one) > 0.001 {
            one.at = here + (station(one, among: ones.count { $0.home == .store }) - here) * min(h / 0.20, 1)
            (one.goal, one.trail) = (one.at, nil)
            return
        }
        if up, !one.aloft, one.prone { splash(one) }
        track(&one, since: before)
    }

    /// 走出来的印子最多留几个。给今天底下那几行留着地方，左右两天各一份：挤掉了，那片景就没了。
    static let mostSteps = SnowPaint.mostTracks - 2 * trail.count - 10

    /// 走过、滑过的地方留下印子。
    private func track(_ one: inout Penguin, since before: Double) {
        if marks.count > Self.mostSteps { marks.removeFirst(60) }
        if one.slide.value > 0.55, one.lift < 3 {
            guard let last = one.trail else { return (one.trail, one.pressed) = (one.at, 0) }
            let way = Penguin.ground(one.at - last), far = simd_length(way)
            guard far > max(7, one.speed * one.size * 0.045) else { return }
            // 快停住时又浅下去。
            let deep = min(one.pressed + far / (70 * one.size), 0.8, one.speed / 50)
            marks.append(Mark(home: one.home, at: (one.at + last) / 2, half: SIMD2(far / 2, 13 * one.size), heading: atan2(way.y, way.x), deep: deep, tail: one.pressed, groove: true, born: roster.time))
            (one.trail, one.pressed) = (one.at, deep)
        } else {
            // 站起来了：最后一截浅下去。齐齐地断在那里的话，像贴了一条蓝纸。
            if let last = one.trail, one.pressed > 0.02 {
                let far = 40 * one.size
                marks.append(Mark(home: one.home, at: last + Penguin.screen(one.ahead) * (far / 2), half: SIMD2(far / 2, 13 * one.size), heading: one.heading, deep: 0, tail: one.pressed, groove: true, born: roster.time))
            }
            one.trail = nil
            let foot = (one.stride / .pi).rounded(.down)
            guard foot != (before / .pi).rounded(.down), one.going > 0.4, !one.aloft, one.home != .store || one.outing > 0 || one.mood == .walk else { return }
            let side = foot.truncatingRemainder(dividingBy: 2) == 0 ? 1.0 : -1, ahead = one.ahead
            marks.append(Mark(home: one.home, at: one.at + Penguin.screen(ahead * 7 + SIMD2(-ahead.y, ahead.x) * 7 * side) * one.size, half: SIMD2(5.4, 3.3) * one.size, heading: one.heading, deep: 1, born: roster.time))
        }
    }

    /// 蹲一下，跳起来，在半空往前扑，肚皮着地就越滑越快，出了画面就不见了。
    private func slideOff(_ one: inout Penguin, _ will: inout Penguin.Will) {
        will.way = one.flee
        plunge(&one, &will, high: 24)
        if one.age > 0.5 { (will.pace, will.hurry) = (900, 1.1) }
        let x = one.at.x + origin(one.home).x, far = 66 * one.size
        if x < -far || x > Double(roster.layout?.size.width ?? 402) + far || one.age > 3.4 || !sees(one.home) { (one.act, one.seen) = (.gone, 0) }
    }

    /// 扑倒：蹲，跳，在半空放平。从 `age` 是 0 的时候算起。
    private func plunge(_ one: inout Penguin, _ will: inout Penguin.Will, high: Double) {
        if one.prone, one.hops == 0, !one.aloft { return (will.slide, will.flap, will.quick) = (1, 0.55, 12) }
        // 一边蹲一边转过去。
        one.heading += Penguin.turn(from: one.heading, to: will.way) * min(Tempo.step / 0.09, 1)
        if one.age < 0.11 {
            (will.squat, will.pace, will.quick) = (1, one.speed, 16)
        } else {
            if one.hops > 0 {
                one.hops = 0
                one.leap(high)
                one.speed = max(one.speed, 62)
            }
            (will.slide, will.drop, will.flap, will.pace, will.hurry, will.quick) = (one.age > 0.20 ? 1 : 0, 13, 0.9, max(one.speed, 90), 0.3, 14)
        }
    }

    /// 肚皮着地，雪往胸口两边溅开，跟着一起往前飞一段。
    private func splash(_ one: Penguin) {
        for (side, far) in [(-1.0, 1.0), (1, 1), (-0.45, 1.35), (0.45, 1.35)] {
            let way = Penguin.screen(SIMD2(cos(one.heading + side * 1.1), sin(one.heading + side * 1.1)))
            bursts.append(Burst(home: one.home, at: one.at + (Penguin.screen(one.ahead) * 16 + way * 20) * one.size, speed: ((Penguin.screen(one.ahead) * one.speed * 0.9 + way * 95) * far + SIMD2(0, -30)) * one.size, size: one.size, born: roster.time, odd: roster.dice.next()))
        }
    }

    /// 从滑出去的那边滑回来，快到了站起来，走两步站到原处。
    private func slideBack(_ one: inout Penguin, _ will: inout Penguin.Will) {
        let away = Penguin.ground(one.den - one.at) / one.size, far = simd_length(away), way = far > 3 ? atan2(away.y, away.x) : one.heading, facing = cos(Penguin.turn(from: one.heading, to: way))
        will.way = way
        if one.prone, far > 58, facing > 0.6 {
            (will.slide, will.pace, will.hurry, will.flap) = (1, min(520, 40 + 3.4 * (far - 46)), 0.10, 0.55)
        } else {
            (will.pace, will.hurry, will.agile) = (one.slide.value > 0.4 ? 0 : min(90, 12 + far * 1.5) * max(facing, 0.1), 0.14, 6)
        }
        guard far < 7 && one.slide.value < 0.25 || one.age > 5 else { return }
        one.act = .roam
        begin(&one, .look)
        (one.shake, one.goal) = (0.45, one.at)
    }

    /// 扑倒，一路滑到另一页，站起来。
    private func travel(_ one: inout Penguin, _ will: inout Penguin.Will) {
        if one.home == .store { one.goal = station(one, among: ones.count { $0.home == .store }) }
        let away = Penguin.ground(one.goal - one.at) / one.size, far = simd_length(away), high = Double(roster.layout?.size.height ?? 874)
        will.way = far > 2 ? atan2(away.y, away.x) : one.heading
        if one.home != .store, one.at.y > high {
            // 从屏幕底下上来的，一上来就趴着滑。
            one.pose(slide: 1)
            (one.heading, one.speed, one.size) = (will.way, 700, one.whole)
        }
        if far > 62 {
            plunge(&one, &will, high: 12)
            if one.prone { (will.pace, will.hurry, will.agile) = (min(1400 * zoom / one.size, 70 + 3.0 * (far - 40)), 0.16, 8) }
        } else {
            // 站起来，往前走几步停住。
            (will.pace, will.hurry, will.agile) = (one.slide.value > 0.4 ? 26 : min(46, 8 + far * 1.4), 0.10, 7)
        }
        // 存放处里画得小。变小变大都在存放处那一段里：在今天这一页上就越滑越小，看着像变成了小企鹅。
        if one.home != .store || one.at.y > -20 { one.size += (one.whole - one.size) * min(Tempo.step / 0.28, 1) }
        guard far < (one.home == .store ? 40 : 8) && one.slide.value < 0.3 || one.age > 3.6 else { return }
        one.act = .roam
        begin(&one, .look)
        (one.goal, one.shake) = (one.at, one.home == .store ? 0 : 0.45)
    }

    /// 存放处里：站在那一团里自己的位置上，跟着大家慢慢地挪；外面有一两只在溜达。
    private func huddle(_ one: inout Penguin, _ will: inout Penguin.Will) {
        let h = Tempo.step, total = ones.count { $0.home == .store }, beat = roster.time + one.odd * 20, slipping = min(simd_length(drift) / 70, 1)
        one.size += (one.whole - one.size) * min(h / 0.6, 1)
        var spot = station(one, among: total)
        if one.outing > 0 {
            one.outing -= h
            // 绕着那一团走一段。
            let far = Self.girth(total) + 34
            one.bearing += one.cruise / far * h
            let ahead = one.bearing + (one.cruise > 0 ? 0.24 : -0.24)
            spot = middle(total) + Penguin.screen(SIMD2(cos(ahead), sin(ahead)) * far + skid) * one.size
        }
        let away = Penguin.ground(spot - one.at) / one.size, far = simd_length(away)
        if one.outing > 0 || far > (one.mood == .walk ? 6 : 20) {
            one.mood = .walk
            will.way = atan2(away.y, away.x)
            will.pace = min(one.outing > 0 ? 24 : 34, 6 + far) * max(cos(Penguin.turn(from: one.heading, to: will.way)), 0.15)
            will.agile = 3.2
            will.look = 0.4 * sin(beat * 0.8)
        } else {
            one.mood = .look
            will.way = Self.place(one.pad ?? 0).facing + 0.12 * sin(beat * 0.23)
            will.shuffle = away * min(1.8, 16 / max(far, 1))
            will.agile = 1.6
            (will.look, will.nod) = (one.gaze * 0.75, 0.06 + 0.08 * sin(beat * 0.6))
            // 隔一阵扇两下翅膀。
            will.flap = 0.02 + 0.5 * pow(max(sin(beat * 0.31), 0), 24) * (0.6 + 0.4 * sin(beat * 17))
        }
        if slipping > 0.05 {
            // 脚底打滑：张着翅膀，往后仰着稳住，滑到哪算哪。
            will.shuffle += drift * (0.9 + 0.2 * one.odd)
            will.flap = max(will.flap, 0.75 * slipping)
            will.lean = -0.14 * slipping * cos(atan2(drift.y, drift.x) - one.heading)
        }
    }

    /// 今天的几只：走一段，停下来张望，理理毛，扇扇翅膀，偶尔扑倒滑一段。总有一多半在走。
    private func roam(_ index: Int, _ one: inout Penguin, _ will: inout Penguin.Will) {
        let h = Tempo.step, beat = roster.time + one.odd * 20
        one.left -= h
        if one.mood == .sleep { return slumber(&one, &will) }
        if roster.calm, one.mood == .walk || one.mood == .glide { begin(&one, .look) }
        if !roster.calm, one.mood != .glide { makeWay(index, &one) }
        switch one.mood {
        case .walk:
            if one.leaving {
                one.left = max(one.left, 1)
            } else if one.left <= 0 || simd_distance(one.goal, one.at) < 12 * one.size {
                next(index, &one)
                if one.mood == .walk { one.goal = spot(for: index, one) }
            }
            one.glance -= h
            if one.glance <= 0 {
                let way = Penguin.ground(one.goal - one.at)
                one.course = course(index, one, toward: atan2(way.y, way.x))
                one.crowd = one.leaving ? 0 : crowd(index, one)
                one.glance = one.leaving ? 0.06 : roster.dice.between(0.14, 0.24)
            }
            will.way = one.course
            let facing = max(cos(Penguin.turn(from: one.heading, to: one.course)), 0)
            will.pace = one.leaving ? min(62, 16 + simd_length(Penguin.ground(one.goal - one.at)) / one.size * 2.4) * max(facing, 0.25) : one.cruise * (1 - 0.8 * one.crowd) * (0.2 + 0.8 * facing)
            will.agile = one.leaving ? 5 : 1.9
            (will.look, will.nod) = (0.42 * sin(beat * 0.9) * sin(beat * 0.37), 0.05 * sin(beat * 0.6))
        case .look:
            will.way = Self.aside(one)
            (will.look, will.nod, will.agile) = (one.gaze, -0.05 + 0.07 * sin(beat * 0.7), 1.3)
        case .preen:
            will.way = Self.aside(one)
            will.agile = 1.3
            // 嘴伸到胸口，一下一下地啄。
            will.nod = 0.66 + 0.10 * sin(2 * .pi * 2.7 * beat) * (0.55 + 0.45 * sin(beat * 2.3))
            will.look = one.gaze * (0.55 + 0.14 * sin(beat * 1.6))
            will.flap = 0.05
        case .stretch:
            let full = eased(min(one.left, 0.45) / 0.45)
            (will.flap, will.nod, will.lean, will.squat, will.quick) = (0.02 + (0.95 + 0.42 * sin(2 * .pi * 3.4 * beat)) * full, -0.22 * full, -0.05 * full, -0.25 * full, 14)
        case .glide:
            let t = Self.gliding - one.left
            will.way = one.flee
            if t < 1.75 {
                one.age = t
                plunge(&one, &will, high: 11)
                if t > 0.12, one.speed < 80, t < 0.3 { one.speed = 165 }
                if t > 0.3 { (will.pace, will.hurry) = (0, 0.72) }
            } else {
                (will.pace, will.hurry) = (0, 0.12)
            }
        case .sleep: break
        }
        if one.left <= 0, one.mood != .walk { next(index, &one) }
        guard !roster.calm else { return }
        will.shuffle = apart(index, one)
        // 出了边，慢慢挪回来。
        let room = room(one.size, on: one.home), inside = SIMD2(min(max(one.at.x, Double(room.minX)), Double(room.maxX)), min(max(one.at.y, Double(room.minY)), Double(room.maxY)))
        will.shuffle += Penguin.ground(inside - one.at) / one.size * 1.6
    }

    /// 站住了就转过来一点，露出侧脸、白肚子，别老拿背对着人。
    private static func aside(_ one: Penguin) -> Double {
        guard sin(one.heading) > -0.15 else { return one.heading }
        return cos(one.heading) >= 0 ? -0.25 : .pi + 0.25
    }

    /// 按钮刚出来，正在底下：手里的事都放下，快步让到最近的空地方。走路时擦到一点边不算，慢慢就绕开了。
    private func makeWay(_ index: Int, _ one: inout Penguin) {
        let bars = bars(one.size, on: one.home), here = CGPoint(x: one.at.x, y: one.at.y), under = bars.contains { $0.insetBy(dx: one.leaving ? 0 : 3, dy: one.leaving ? 0 : 3).contains(here) }
        one.rethink -= Tempo.step
        if under, !one.leaving || simd_distance(one.goal, one.at) < 6 || one.rethink <= 0 {
            if one.mood != .walk { begin(&one, .walk) }
            one.goal = settled(one.at, size: one.size, for: index)
            (one.leaving, one.glance, one.rethink) = (true, 0, 1)
        } else if !under {
            one.leaving = false
        }
    }

    /// 低着头站着睡，身子慢慢地晃；雪一点一点落在头上。轮到了，抖一抖。
    private func slumber(_ one: inout Penguin, _ will: inout Penguin.Will) {
        let h = Tempo.step, beat = roster.time + one.odd * 20
        one.rethink = max(one.rethink - h, 0)
        (will.nod, will.look, will.quick) = (Self.bowed + 0.03 * sin(beat * 1.3), 0.5 * (one.odd - 0.5) + 0.04 * sin(beat * 0.5), 3.5)
        one.snow = min(one.snow + h / 7, 0.86 + 0.14 * one.odd)
        if one.rethink > 0 { (will.nod, will.look, will.quick) = (0, min(max(Penguin.turn(from: one.heading, to: -.pi / 2), -0.8), 0.8), 9) }
        guard let cue = one.cue else { return }
        one.cue = cue > h ? cue - h : nil
        guard one.cue == nil else { return }
        one.shake = 0.85
        shed(&one, leaving: 0)
        one.leap(5)
        begin(&one, .look)
        one.left = roster.dice.between(0.9, 1.6)
    }

    /// 这件事做完了，接着做什么。
    private func next(_ index: Int, _ one: inout Penguin) {
        let mates = ones.indices.filter { $0 != index && ones[$0].home == one.home && ones[$0].act == .roam }, busy = mates.count { ones[$0].mood == .walk || ones[$0].mood == .glide }
        guard one.mood == .walk else { return begin(&one, roster.calm || roster.dice.next() < 0.16 ? (roster.dice.next() < 0.5 ? .preen : .look) : .walk) }
        // 走着的不到一半了，就接着走；停下来的地方太挤，也再走一段，不扎堆。
        let packed = mates.contains { Penguin.gap(ones[$0].at - one.at, one.size, ones[$0].size) < 1.05 }
        let luck = roster.dice.next()
        if luck < 0.24, !mates.contains(where: { ones[$0].mood == .glide }), let way = runway(index, one) {
            begin(&one, .glide)
            (one.flee, one.hops) = (way, 1)
            return
        }
        if packed || Double(busy) < Double(mates.count) * 0.5 - 0.5 { return begin(&one, .walk) }
        begin(&one, luck < 0.60 ? .look : luck < 0.84 ? .preen : .stretch)
    }

    // MARK: 露头

    /// 镜头在今天时，那一团里靠上的几只跑上来，脑袋从屏幕底边探出来；镜头往下走，它们肚皮贴着雪滑回去。
    static let perches: [Wild.Perch] = [
        .init(x: 3, show: 30, size: 1.0), .init(x: -43, show: 32, size: 0.96), .init(x: 51, show: 32, size: 0.98), .init(x: -19, show: 38, size: 0.92), .init(x: 28, show: 39, size: 0.92),
        .init(x: -83, show: 18, size: 0.92), .init(x: 91, show: 18, size: 0.94),
    ]
    static func crown(_ size: Double) -> Double { 82 * size }
    static var fan: Double { 0.75 }
    /// 在上面的先去，近，也不用从别的中间穿过去。
    func eager(_ one: Penguin) -> Double { -one.at.y }

    /// 露头的跟着镜头走：走得急，扑倒了肚皮贴着雪滑；慢慢拖就迈着小步跟；停下来站直了，转过脸来看着你。
    private func visit(_ one: inout Penguin, _ will: inout Penguin.Will) {
        let way = Penguin.ground(one.peek.flow) / one.size, pace = simd_length(way), beat = roster.time + one.odd * 20
        (one.mood, one.outing) = (.look, 0)
        one.size += (one.whole - one.size) * min(Tempo.step / 0.6, 1)
        guard pace > 14 else {
            // 站成一排，都朝着看的人，两边的往中间转一点；时不时看看左右。
            let turn = min(max(one.peek.nook.x / 90, -1), 1)
            (will.way, will.agile) = (-.pi / 2 - 0.75 * turn, 6)
            (will.look, will.nod) = (one.gaze * 0.62, -0.10 + 0.05 * sin(beat * 1.1))
            return
        }
        // 翻到隔壁那天，它们也跟着往那边赶：站着快步走，不趴下，脑袋还露着。
        let fast = abs(way.y) > abs(way.x) && pace > (one.prone ? 60 : 130)
        one.heading += Penguin.turn(from: one.heading, to: atan2(way.y, way.x)) * min(Tempo.step / (fast ? 0.07 : 0.14), 1)
        will.way = one.heading
        if fast {
            (will.slide, will.drop, will.flap, will.quick) = (1, 17, 0.55, 14)
        } else {
            (will.pace, will.hurry, will.flap, will.quick) = (min(pace, 95), 0.06, 0.10 + 0.4 * min(pace / 130, 1), 12)
        }
    }

    /// 今天那一页底下的印子：有两只走到这儿，扑倒，肚皮贴着雪滑下去了。离那一页底边的正中多远；远处那头被雪盖住了，慢慢浅下去。
    private static let trail: [Mark] = [(-25.0, 0.0, 0.4), (24, 17, 1.5)].flatMap { side, late, bend -> [Mark] in
        // 路不直，左右弯一点。
        func path(_ y: Double) -> SIMD2<Double> { SIMD2(side * (1 - 0.18 * eased((y + 60) / 260)) + 10 * sin(y / 74 + bend) + 2 * sin(y / 31 + bend), y) }
        func way(_ a: SIMD2<Double>, _ b: SIMD2<Double>) -> (heading: Double, far: Double) {
            let gap = Penguin.ground(b - a)
            return (atan2(gap.y, gap.x), simd_length(gap))
        }
        let feet = (0..<5).map { step in
            let y = Double(step) * 13 - 104 + late, foot = step % 2 == 0 ? 1.0 : -1.0, heading = way(path(y - 4), path(y + 4)).heading
            return Mark(home: .store, at: path(y) + Penguin.screen(SIMD2(-sin(heading), cos(heading)) * 8 * foot), half: SIMD2(7.2, 4.8), heading: heading + 0.14 * foot, deep: 0.6 + 0.1 * Double(step), born: 0)
        }
        func deep(_ y: Double) -> Double { 0.95 * eased((y + 42 - late) / 26) * eased((260 - y) / 150) }
        let slide = (0..<30).map { k in
            let from = Double(k) * 10 - 42 + late, a = path(from), b = path(from + 10), way = way(a, b)
            return Mark(home: .store, at: (a + b) / 2, half: SIMD2(way.far / 2, 14), heading: way.heading, deep: deep(from + 10), tail: deep(from), groove: true, born: 0)
        }
        return feet + slide
    }

    // MARK: 给画的那边

    /// 这一刻镜头里看到的。
    var shot: SnowPaint.Shot {
        let size = roster.layout?.size ?? .zero, wide = Double(size.width), high = Double(size.height), view = view, time = roster.time, sides = horizon
        let birds = (ones + roster.parting).flatMap { one in
            sights(one).compactMap { sight -> SnowPaint.Bird? in
                let at = sight.at, far = 70 * sight.size
                guard sight.seen > 0.004, at.x > -far * 1.9, at.x < wide + far, at.y > -far, at.y < high + 1.9 * far else { return nil }
                // 露着头的，和脚底下的雪一样暗。
                var dusk = sight.lift > 0 ? gloom(at: at.x) * sight.lift : 0, one = one
                if case .day(let day) = one.home { dusk = roster.dusk[day] ?? 0 }
                one.size = sight.size
                return one.drawn(at: at, seen: sight.seen, dusk: dusk, time: time)
            }
        }
        // 今天底下的两行脚印、两道滑痕。
        let steps = thresholds.flatMap { place in
            Self.trail.compactMap { mark -> SnowPaint.Track? in
                let at = place.at + mark.at * place.size
                guard at.y > -30, at.y < high + 30, at.x > -30, at.x < wide + 30 else { return nil }
                return SnowPaint.Track(at: SIMD2<Float>(at), half: SIMD2<Float>(mark.half * place.size), heading: Float(mark.heading), deep: Float(mark.deep * place.seen), tail: Float((mark.tail ?? mark.deep) * place.seen), groove: mark.groove)
            }
        }
        let tracks = steps + (still ? [] : marks).compactMap { mark -> SnowPaint.Track? in
            let at = mark.at + view.origin(mark.home), left = 1 - (time - mark.born) / Self.lasting, far = mark.half.x + 30
            guard left > 0.01, at.x > -far, at.x < wide + far, at.y > -far, at.y < high + far else { return nil }
            let seen = min(left * 1.6, 1)
            return SnowPaint.Track(at: SIMD2<Float>(at), half: SIMD2<Float>(mark.half), heading: Float(mark.heading), deep: Float(mark.deep * seen), tail: Float((mark.tail ?? mark.deep) * seen), groove: mark.groove)
        }
        let puffs = still ? [] : bursts.map { burst in
            SnowPaint.Puff(at: SIMD2<Float>(burst.at + view.origin(burst.home)), speed: SIMD2<Float>(burst.speed), age: Float(time - burst.born), size: Float(burst.size), seen: Float(shown(burst.home)), odd: Float(burst.odd))
        }
        let clear = roster.layout?.clear ?? .zero
        return SnowPaint.Shot(size: size, scroll: scroll, words: roster.layout?.daily.words ?? .zero, clear: Double(clear.minY)...Double(clear.maxY), dusk: sides.dusk, turned: sides.turned, first: sides.first,
                              time: time, night: night, birds: birds, tracks: tracks, puffs: puffs)
    }

    func painter(on device: MTLDevice) async -> ((MTLTexture) -> MTLCommandBuffer?)? {
        guard let paint = await SnowPaint.make(device) else { return nil }
        return { [weak self] target in self.flatMap { paint.draw($0.shot, to: target) } }
    }
}
