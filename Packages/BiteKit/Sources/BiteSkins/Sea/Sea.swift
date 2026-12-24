import BiteCore
import CoreGraphics
import Foundation
import Metal
import simd

/// 水母的那片海（`Wild`）：从旁边看过去，一份是一只水母，今天的几只一收一放地游；往下是同一片海的深处，存下的都沉在那里，聚成一群，发着光。
/// 花掉一只，它收紧一蹿，往上游出画面；放回来，再从上面游回来；存下的，掉过头往下游，到了深处再翻过来。
/// 还没轮到的那天天没亮，水母也没亮，像一片片薄玻璃漂着；轮到时一只接一只亮起来。
///
/// 这里只算水母怎么游、镜头底下看到什么，不管画（`SeaPaint`）；该有哪几只、谁花掉了谁放回了，管账的（`Colony`）会说。
@MainActor final class Sea: Colony {
    var roster = Roster<Jelly>(seed: 0x5EA)
    let trek = 0.6
    nonisolated static let capacity = 60

    /// 一天 `count` 只时伞的半径，点：少的画得大。按 402 × 874 的屏幕量。
    static func size(of count: Int) -> Double { 30.5 + Double(10 - min(max(count, 3), 10)) * 3.0 }
    /// 同一天的几只有大有小。
    private static let shares = [1.14, 0.80, 1.04, 0.72, 0.94, 1.20, 0.76, 1.0, 0.88, 0.68]

    // MARK: 该有哪几只

    func brood(_ count: Int, on day: Day) -> [Jelly] {
        var dice = Dice(state: UInt64(bitPattern: Int64(day.number)) &* 31 &+ UInt64(max(count, 0)))
        var looks = Array(0..<Jelly.looks)
        for index in looks.indices.dropFirst().reversed() { looks.swapAt(index, Int(dice.next() * Double(index + 1))) }
        let sizes = (0..<max(count, 0)).map { Self.size(of: count) * Self.shares[$0 % Self.shares.count] * zoom }
        var made: [Int: Jelly] = [:]
        // 大的先挑地方，小的好见缝插针。
        for slot in sizes.indices.sorted(by: { sizes[$0] > sizes[$1] }) {
            let size = sizes[slot], room = room(size, on: .day(day)), bars = bars(size, on: .day(day), first: true)
            var best = SIMD2(Double(room.midX), Double(room.midY)), most = -Double.infinity
            for _ in 0..<90 {
                let spot = SIMD2(dice.between(room.minX, room.maxX), dice.between(room.minY, room.maxY))
                var near = min(made.values.map { Self.gap(spot, size, $0.at, $0.size) }.min() ?? 9, 2.2)
                if bars.contains(where: { $0.contains(CGPoint(x: spot.x, y: spot.y)) }) { near *= 0.02 }
                if near > most { (best, most) = (spot, near) }
            }
            made[slot] = Jelly(home: .day(day), at: best, size: size, look: looks[slot % looks.count], dice: &dice)
        }
        // 六种颜色先各用一次；多出来的几只，用离得最远的那只的颜色，同样的不挨在一起。
        var all = sizes.indices.compactMap { made[$0] }
        for slot in all.indices.dropFirst(Jelly.looks) {
            let used = Set(all[Jelly.looks..<slot].map(\.look)), free = all.prefix(Jelly.looks).filter { !used.contains($0.look) }
            all[slot].look = free.max { simd_distance($0.at, all[slot].at) < simd_distance($1.at, all[slot].at) }?.look ?? 0
        }
        return all
    }

    func another(among total: Int) -> Jelly {
        let pad = freePad()
        // 和挨着的几只颜色不一样。
        let here = Self.place(pad), close = ones.filter { $0.home == .store }.sorted { simd_distance(Self.place($0.pad ?? 0), here) < simd_distance(Self.place($1.pad ?? 0), here) }
        let near = Set(close.prefix(3).map(\.look))
        var look = Int(roster.dice.next() * Double(Jelly.looks))
        while near.contains(look) { look = (look + 1) % Jelly.looks }
        var one = Jelly(home: .store, at: .zero, size: 10, look: look, dice: &roster.dice)
        one.pad = pad
        one.whole = kept(total) * Self.share(one)
        one.size = one.whole
        one.at = station(one, among: total)
        one.pose(turn: one.turn, bend: one.odd - 0.5)
        (one.goal, one.den) = (one.at, one.at)
        return one
    }

    /// 走了几只，外面的往里补上空出来的位置；大小也跟着变。
    func arranged() {
        let mine = ones.indices.filter { ones[$0].home == .store }, total = mine.count, size = kept(total)
        var free = Set(0..<total).subtracting(mine.compactMap { ones[$0].pad })
        for index in mine {
            roster.ones[index].whole = size * Self.share(ones[index])
            guard ones[index].pad.map({ $0 >= total }) ?? true else { continue }
            let here = Self.place(ones[index].pad ?? 0)
            guard let pad = free.min(by: { simd_distance(Self.place($0), here) < simd_distance(Self.place($1), here) }) else { continue }
            free.remove(pad)
            roster.ones[index].pad = pad
        }
    }

    // MARK: 存放处那一群

    /// 第 `index` 个位置：像葵花籽那样一圈一圈往外排，再添多少只，前面的都不用挪。
    nonisolated static func place(_ index: Int) -> SIMD2<Double> {
        let turn = Double(index) * 2.399963 + 0.6
        return SIMD2(cos(turn), sin(turn)) * (Double(index) + 0.5).squareRoot()
    }
    /// 那一群里也有大有小。
    private static func share(_ one: Jelly) -> Double { 0.80 + 0.45 * one.odd * one.odd }

    /// 存放处里 `count` 只时伞的半径，点：少的画得大，多了要在空着的那一块里都放得开。
    func kept(_ count: Int) -> Double {
        let clear = roster.layout?.clear ?? .zero, wide = Double(roster.layout?.size.width ?? 402), high = max(Double(clear.height), 120)
        let room = .pi * (wide / 2 - 24) * (high / 2 - 24) / Double(max(min(count, Self.capacity), 1))
        return min((room / 5.3).squareRoot(), 31 * zoom)
    }

    /// 那一群的正中，存放处那一页的坐标；从正中到边上最多多远；一个位置隔多远。
    private func school(_ total: Int) -> (middle: SIMD2<Double>, half: SIMD2<Double>, gap: SIMD2<Double>) {
        let clear = roster.layout?.clear ?? CGRect(x: 0, y: 212, width: 402, height: 262), size = kept(total), many = Double(max(min(total, Self.capacity), 1)).squareRoot()
        let half = SIMD2(Double(clear.width) / 2 - 1.36 * size - 6, max(Double(clear.height) / 2 - 1.45 * size, 8))
        // 触手垂在底下，伞口那一点就要往上让一让。
        return (SIMD2(Double(clear.midX), Double(clear.midY) - 0.35 * size), half, simd_min(SIMD2(1.72, 1.40) * size, half / many))
    }

    /// 它在那一群里该待在哪：绕着自己的位置慢慢地转，手机歪了跟着水漂开。
    private func station(_ one: Jelly, among total: Int) -> SIMD2<Double> {
        let (middle, half, gap) = school(total), beat = roster.calm ? 0 : roster.time * 2 * .pi / (9 + 5 * one.odd) + one.odd * 40
        var away = Self.place(one.pad ?? 0) * gap + SIMD2(cos(beat), 0.7 * sin(beat * 0.83)) * (0.42 * one.size)
        // 圆圆的一群，出了边就贴着边。
        away /= max(simd_length(away / simd_max(half, SIMD2(1, 1))), 1)
        // 往低的那边挤过去：那边的不动，离得越远的过去越多，不会都糊在边上。
        for side in 0..<2 { away[side] += (skid[side] > 0 ? half[side] - away[side] : half[side] + away[side]) * skid[side] }
        return middle + away
    }

    /// 还空着的头一个位置。
    private func freePad() -> Int {
        let taken = Set(ones.compactMap { $0.home == .store ? $0.pad : nil })
        return (0...ones.count).first { !taken.contains($0) } ?? 0
    }

    /// 手机一歪，水往低的那边一涌，整群往那边挤过去几成，每秒几成。
    private var skid = SIMD2<Double>.zero
    private var drift = SIMD2<Double>.zero
    /// 再过多久有两只换个位置。
    private var pausing = 1.0

    func tick() {
        let h = Tempo.step
        drift += (roster.sense.downhill * 3.4 - 1.5 * skid - 2.4 * drift) * h
        skid = simd_clamp(skid + drift * h, SIMD2(repeating: -0.46), SIMD2(repeating: 0.46))
        guard !roster.calm, sees(.store) else { return }
        // 一直有几只在换位置，那一群里总有谁在慢慢地穿来穿去。露着头的不换：在哪由手指说了算。
        pausing -= h
        guard pausing <= 0 else { return }
        pausing = roster.dice.between(0.5, 1.6)
        let mine = ones.indices.filter { ones[$0].home == .store && ones[$0].act == .roam && lift(ones[$0]) == 0 }
        guard mine.count > 2 else { return }
        let one = mine[Int(roster.dice.next() * Double(mine.count))], here = Self.place(ones[one].pad ?? 0)
        let near = mine.filter { $0 != one }.sorted { simd_distance(Self.place(ones[$0].pad ?? 0), here) < simd_distance(Self.place(ones[$1].pad ?? 0), here) }.prefix(6)
        let other = near[near.startIndex + Int(roster.dice.next() * Double(near.count))]
        (roster.ones[one].pad, roster.ones[other].pad) = (ones[other].pad, ones[one].pad)
    }

    // MARK: 一只水母要做的几件事

    /// 花掉：猛地一收，亮一下，往上蹿。
    func leave(_ index: Int) {
        roster.ones[index].moored = false
        roster.ones[index].flash = 0.8
        roster.ones[index].contract()
        // 挨着的几只被它带起来的水推开一点。
        for other in ones.indices where other != index && ones[other].home == ones[index].home && ones[other].act == .roam {
            let away = ones[other].at - ones[index].at, far = simd_length(away)
            if far > 1, far < 150 { roster.ones[other].speed += away / far * (1 - far / 150) * 42 }
        }
    }

    func comeBack(_ index: Int, gone: Bool) {
        var one = ones[index]
        defer { roster.ones[index] = one }
        one.den = settled(one.den, size: one.whole, on: one.home)
        guard gone else { return }
        // 从上面头朝下游回来，到了再翻过来。
        one.size = one.whole
        one.at = SIMD2(one.den.x + roster.dice.between(-40, 40), -1.2 * one.size - origin(one.home).y)
        one.pose(turn: Jelly.heading(one.den - one.at))
        one.speed = SIMD2(0, 420)
        one.contract()
    }

    /// 新来的用得最少的那种颜色；都用过了，用离得最远的那只的。
    func enter(_ index: Int) {
        let one = ones[index], mates = ones.indices.filter { $0 != index && ones[$0].home == one.home && ones[$0].act != .gone }.map { ones[$0] }
        let used = (0..<Jelly.looks).map { look -> (count: Int, near: Double) in
            let same = mates.filter { $0.look == look }
            return (same.count, same.map { simd_distance($0.act == .back ? $0.den : $0.at, one.den) }.min() ?? .infinity)
        }
        let least = used.map(\.count).min() ?? 0
        guard used[one.look].count > least else { return }
        roster.ones[index].look = used.indices.filter { used[$0].count == least }.max { used[$0].near < used[$1].near } ?? one.look
    }

    func stay(_ index: Int) { roster.ones[index].left = 0 }

    func setOut(_ index: Int, to spot: Jelly?) {
        var one = ones[index]
        defer { roster.ones[index] = one }
        (one.moored, one.cue, one.kick, one.flash) = (false, nil, .zero, 0.6)
        one.contract()
        if let spot {
            (one.goal, one.den, one.whole, one.pad) = (spot.at, spot.at, spot.size, nil)
        } else {
            let total = ones.count { $0.home == .store }
            one.pad = freePad()
            one.whole = kept(total) * Self.share(one)
            one.goal = station(one, among: total)
        }
    }

    func passBy(_ index: Int, order: Int) {
        guard let layout = roster.layout else { return }
        var one = ones[index]
        one.size = Self.size(of: roster.stock?.pages.first?.count ?? 6) * zoom
        one.at = SIMD2(-1.6 * one.size, Double(layout.size.height) * (0.2 + 0.045 * Double(order % 6))) - origin(.store)
        one.goal = station(one, among: ones.count { $0.home == .store })
        one.pose(turn: .pi / 2)
        one.speed = SIMD2(420, 0)
        (one.act, one.age) = (.travel, -0.08 * Double(order))
        roster.ones[index] = one
    }

    /// 灭着，漂在那里。
    func doze(_ index: Int, now: Bool) {
        roster.ones[index].moored = true
        roster.ones[index].den = ones[index].at
        roster.ones[index].cue = nil
        if now { freeze(index) }
    }

    /// 亮起来，收一下，往上一蹿。
    func rouse(_ index: Int, order: Int, seen: Bool) {
        if seen {
            roster.ones[index].cue = 0.35 + 0.17 * Double(order)
        } else {
            roster.ones[index].moored = false
            freeze(index)
        }
    }

    func freeze(_ index: Int) {
        var one = ones[index]
        one.size = one.whole
        if one.home == .store {
            one.at = station(one, among: ones.count { $0.home == .store })
            (one.goal, one.den) = (one.at, one.at)
        }
        one.pose(turn: 0.36 * (one.odd - 0.5), bend: 0.5 * (one.odd - 0.5))
        roster.ones[index] = one
        if still { (skid, drift) = (.zero, .zero) }
    }

    /// 点了一下。存放处里：从手指那里一圈一圈地亮出去，轮到谁，谁收一下，往外窜一截，再漂回来。今天的几只：手指多半是想点它，没点准，推开一点就好。
    func ripple(at point: SIMD2<Double>, in home: Wild.Home) {
        for index in ones.indices where ones[index].home == home && ones[index].act == .roam {
            let away = ones[index].middle - point, far = max(simd_length(away), 1)
            if home == .store {
                guard far / 300 < ones[index].cue ?? .infinity else { continue }
                (roster.ones[index].cue, roster.ones[index].kick) = (far / 300, away / far * (110 / (1 + far / 130)))
            } else if far < 190, !ones[index].moored {
                roster.ones[index].speed += away / far * (1 - far / 190) * 64
                roster.ones[index].flash = max(ones[index].flash, 0.6 * (1 - far / 190))
                if far < 110 { roster.ones[index].contract() }
            }
        }
    }

    /// 还没轮到：微微亮一下，收一收，又灭了。
    func refuse(_ index: Int) {
        roster.ones[index].flash = 0.6
        roster.ones[index].speed.y -= 30
        roster.ones[index].contract()
    }

    /// 手机猛地一晃：都收紧了亮一下。
    func shaken(_ kick: SIMD2<Double>) {
        for index in ones.indices where ones[index].home == .store && ones[index].act == .roam && ones[index].cue == nil && ones[index].flash < 0.2 {
            (roster.ones[index].cue, roster.ones[index].kick) = (roster.dice.between(0, 0.3), simd_clamp(kick, SIMD2(-1.5, -1.5), SIMD2(1.5, 1.5)) * -60)
        }
    }

    // MARK: 哪里能待

    /// 伞口正中能到的地方：左右整只都在画面里；上面让开刘海；下面触手不垂到露出来的几个伞顶上。第一次设置、试份数时下半截是按钮，只到板子底边。
    func room(_ size: Double, on home: Wild.Home) -> CGRect {
        guard let layout = roster.layout else { return .zero }
        let page = layout.on(home), side = 1.10 * size + 5, top = Double(page.roof) + 1.06 * size + 2, setup = page.floor < layout.size.height
        let low = setup ? Double(page.floor) - 2.2 * size : Double(page.words.maxY) + 40 - Jelly.foot * size
        return CGRect(x: side, y: top, width: max(Double(layout.size.width) - 2 * side, 40), height: max(low - top, 40))
    }

    /// 伞口正中在这几块里的话，伞、触手就压着字、压在按钮底下了。
    func bars(_ size: Double, on home: Wild.Home, first: Bool = false) -> [CGRect] {
        blocks(on: home, first: first).map { block in
            CGRect(x: Double(block.minX) - 0.96 * size, y: Double(block.minY) - Jelly.foot * size,
                   width: Double(block.width) + 1.92 * size, height: Double(block.height) + (Jelly.foot + 1.0) * size)
        }
    }

    static func gap(_ at: SIMD2<Double>, _ size: Double, _ mate: SIMD2<Double>, _ other: Double) -> Double { simd_length(Jelly.gap(at, size, mate, other)) }

    /// 离 `spot` 最近的空地方。
    private func settled(_ spot: SIMD2<Double>, size: Double, on home: Wild.Home) -> SIMD2<Double> {
        let room = room(size, on: home), bars = bars(size, on: home)
        func clear(_ at: SIMD2<Double>) -> Bool { !bars.contains { $0.contains(CGPoint(x: at.x, y: at.y)) } }
        let inside = SIMD2(min(max(spot.x, Double(room.minX)), Double(room.maxX)), min(max(spot.y, Double(room.minY)), Double(room.maxY)))
        if clear(inside) { return inside }
        // 从压着的那几块的边上出去。
        let ways = bars.flatMap { bar in
            [SIMD2(Double(bar.minX) - 1, inside.y), SIMD2(Double(bar.maxX) + 1, inside.y), SIMD2(inside.x, Double(bar.minY) - 1), SIMD2(inside.x, Double(bar.maxY) + 1)]
        }
        let open = ways.filter { room.insetBy(dx: -1, dy: -1).contains(CGPoint(x: $0.x, y: $0.y)) && clear($0) }
        return open.min { simd_distance($0, inside) < simd_distance($1, inside) } ?? inside
    }

    /// 接着往哪儿游：随便挑几处，取离别的最远的。路上要穿过字、按钮的不去。
    private func spot(for index: Int, _ one: Jelly) -> SIMD2<Double> {
        let room = room(one.size, on: one.home), bars = bars(one.size, on: one.home).filter { !$0.contains(CGPoint(x: one.at.x, y: one.at.y)) }
        var best = one.at, most = -Double.infinity, tries = 0
        for _ in 0..<60 where tries < 7 {
            let spot = SIMD2(roster.dice.between(room.minX, room.maxX), roster.dice.between(room.minY, room.maxY))
            guard !bars.contains(where: { Wild.crosses($0, one.at, spot) }) else { continue }
            tries += 1
            var near = min(simd_distance(one.at, spot) / (2.4 * one.size), 2)
            for other in ones.indices where other != index && ones[other].home == one.home && ones[other].alive {
                near = min(near, Self.gap(spot, one.size, ones[other].at, ones[other].size), 1.2 * Self.gap(spot, one.size, ones[other].goal, ones[other].size))
            }
            if near > most { (best, most) = (spot, near) }
        }
        return best
    }

    /// 挨得太近的互相让开，每秒几点。
    private func elbow(_ index: Int, _ one: Jelly) -> SIMD2<Double> {
        var push = SIMD2<Double>.zero
        for other in ones.indices where other != index && ones[other].home == one.home && ones[other].alive {
            let gap = Jelly.gap(one.at, one.size, ones[other].at, ones[other].size), far = simd_length(gap)
            if far < 1.2, far > 0.001 { push += gap / far * (1.2 - far) * 60 }
        }
        return push
    }

    // MARK: 往前走

    func step(_ index: Int) {
        var one = ones[index], will = Jelly.Will()
        defer { roster.ones[index] = one }
        // 排着队等着走的，还和平时一样游着。
        guard one.age >= 0 || one.act == .leave else { return }
        grow(&one)
        switch one.act {
        case .gone: return
        case .leave where one.age < 0: roam(index, &one, &will)
        case .leave: dart(&one, &will)
        case .back: arrive(&one, &will, at: one.den, fast: 640, done: 8)
        case .travel:
            if one.home == .store { one.goal = station(one, among: ones.count { $0.home == .store }) }
            arrive(&one, &will, at: one.goal, fast: 1050 * zoom, done: one.home == .store ? 16 : 8)
            // 存放处里画得小。变小变大都在存放处那一段里：在今天这一页上就越游越小，看着像漏了气。
            if one.home != .store || one.at.y > -20 { one.size += (one.whole - one.size) * min(Tempo.step / 0.30, 1) }
        case .roam: one.home == .store ? hover(&one, &will) : roam(index, &one, &will)
        }
        one.go(will, over: Tempo.step)
    }

    /// 花掉的：先收紧，往上一蹿一蹿，越游越快，出了画面就不见了。
    private func dart(_ one: inout Jelly, _ will: inout Jelly.Will) {
        will.aim = one.odd < 0.5 ? -0.14 : 0.14
        will.way = one.up * min(30 + 520 * max(one.age - 0.10, 0), 1000) * zoom
        (will.slack, will.tempo, will.gush, will.agile, will.vigor) = (0.12, 0.52, 0.55, 2, 1.25)
        if one.at.y + origin(one.home).y < -Jelly.long * one.size || one.age > 3.2 || !sees(one.home) { (one.act, one.seen) = (.gone, 0) }
    }

    /// 朝着要去的地方游，伞顶在前；快到了慢下来，翻正。
    private func arrive(_ one: inout Jelly, _ will: inout Jelly.Will, at goal: SIMD2<Double>, fast: Double, done: Double) {
        let away = goal - one.at, far = simd_length(away), near = 2.6 * one.size
        // 快到了才翻过来，触手跟着甩一个弯。
        will.aim = far > near ? Jelly.heading(away) : 0
        (will.slack, will.tempo, will.gush, will.agile, will.vigor) = (0.16, far > near ? 0.62 : 1.6, 0.45, 2.6, far > near ? 1 : 0.5)
        will.way = homing(one.at, speed: one.speed, to: goal, fast: fast, slack: will.slack)
        guard landed(one.at, speed: one.speed, on: goal, within: done) && abs(Jelly.swing(from: one.turn, to: 0)) < 0.7 || one.age > 3.4 else { return }
        one.act = .roam
        (one.goal, one.left) = (one.at, roster.dice.between(0.5, 2))
    }

    /// 今天的几只：慢慢往 `goal` 游，一收一放。
    private func roam(_ index: Int, _ one: inout Jelly, _ will: inout Jelly.Will) {
        let h = Tempo.step, slow = roster.time * 2 * .pi / (10 + 5 * one.odd) + one.odd * 40
        one.left -= h
        if let cue = one.cue {
            one.cue = cue > h ? cue - h : nil
            if one.cue == nil {
                // 轮到了：亮起来，往上一蹿。
                (one.moored, one.flash) = (false, 1)
                one.speed.y -= 46
                one.contract()
                (one.goal, one.left) = (one.at - SIMD2(0, 0.4 * one.size), 2.2)
            }
        }
        // 大的收放得慢。
        will.tempo = 2.3 + one.size / 42 + 0.5 * one.odd
        will.aim = 0.13 * sin(slow) + 0.06 * sin(slow * 2.3 + 1)
        if one.moored || roster.calm {
            // 灭着漂在那里；UI 测试时也都待在原处。
            let away = one.den - one.at
            will.way = away * min(24 / max(simd_length(away), 1), 0.9)
            if one.moored { (will.tempo, will.vigor) = (5.5, 0.35) }
        } else if pressed(one) {
            // 手指按着：停下来，收成一团，亮着。
            (will.held, will.slack) = (true, 0.15)
            one.flash = max(one.flash, 0.45)
        } else {
            if one.left <= 0 || simd_distance(one.goal, one.at) < 9 {
                one.goal = spot(for: index, one)
                one.left = roster.dice.between(12, 24)
                one.cruise = roster.dice.between(9, 17) * (0.6 + one.size / 90)
            }
            let away = one.goal - one.at, far = simd_length(away)
            will.way = away / max(far, 1) * one.cruise * min(far / 26, 1) + elbow(index, one)
            let room = room(one.size, on: one.home), bars = bars(one.size, on: one.home), here = CGPoint(x: one.at.x, y: one.at.y)
            if bars.contains(where: { $0.contains(here) }) {
                // 按钮刚出来，正挡在它底下：让到最近的空地方。
                let out = settled(one.at, size: one.size, on: one.home) - one.at, far = simd_length(out)
                will.way = out / max(far, 0.5) * min(70, 24 + 2 * far)
                (will.slack, will.tempo) = (0.35, 1.2)
                if far > 24 { (one.goal, one.left) = (one.at + out * 1.1, 4) }
            }
            // 出了边，慢慢推回来。
            will.way.x += 2.2 * (min(max(one.at.x, Double(room.minX)), Double(room.maxX)) - one.at.x)
            will.way.y += 2.2 * (min(max(one.at.y, Double(room.minY)), Double(room.maxY)) - one.at.y)
            // 往哪边游，伞顶就往哪边歪一点；往上去的收得勤。
            will.aim += min(max(will.way.x * 0.016, -0.42), 0.42)
            will.tempo *= will.way.y < 0 ? max(1 + will.way.y * 0.02, 0.6) : 1 + min(will.way.y * 0.012, 0.25)
        }
    }

    /// 存放处里的：待在那一群里自己的位置上，慢慢地转；手指点一下，轮到它就亮一下、窜开一截。
    private func hover(_ one: inout Jelly, _ will: inout Jelly.Will) {
        let h = Tempo.step, slow = roster.time * 2 * .pi / (8 + 5 * one.odd) + one.odd * 40
        if let cue = one.cue {
            one.cue = cue > h ? cue - h : nil
            if one.cue == nil {
                one.flash = 1
                one.speed += one.kick
                one.kick = .zero
                one.contract()
            }
        }
        one.size += (one.whole - one.size) * min(h / 0.6, 1)
        let away = station(one, among: ones.count { $0.home == .store }) - one.at, far = simd_length(away)
        let tide = drift * 150 * zoom
        will.way = away / max(far, 0.5) * min(far * 1.5, 44 * zoom + simd_length(tide))
        (will.slack, will.gush) = (0.55, 0.7)
        will.tempo = 2.1 + one.size / 30 + 0.6 * one.odd
        will.aim = 0.16 * sin(slow) + min(max(will.way.x * 0.016, -0.6), 0.6)
        // 水比水母漂得快，触手被带到前头去。
        will.flow = tide * 0.8 + roster.sense.downhill * 60
        // 露头的跟着镜头走：触手拖在后面；往上来是游上来的，一下一下收得勤。
        let flow = one.peek.flow, fast = simd_length(flow)
        guard fast > 1 else { return }
        will.flow -= flow * min(0.35, 120 / fast)
        will.rush = max(-flow.y, abs(flow.x) * 0.5)
        will.aim += min(max(flow.x * 0.0011, -0.5), 0.5)
        if flow.y < -40 { will.tempo = max(will.tempo * 40 / -flow.y, 0.62) }
    }

    // MARK: 露头

    /// 镜头在今天时，那一群里靠上的几只浮上来，伞顶从屏幕底边露出来；镜头往下走，它们慢慢沉回去。
    static let perches: [Wild.Perch] = [
        .init(x: 11, show: 36, size: 38), .init(x: -61, show: 15, size: 31), .init(x: 81, show: 14, size: 32), .init(x: -113, show: -8, size: 24), .init(x: 135, show: -9, size: 25),
    ]
    static func crown(_ size: Double) -> Double { 0.92 * size }
    /// 在上面的先去，近。
    func eager(_ one: Jelly) -> Double { -Self.place(one.pad ?? 0).y }

    // MARK: 给画的那边

    /// 这一刻镜头里看到的。
    var shot: SeaPaint.Shot {
        let size = roster.layout?.size ?? .zero, wide = Double(size.width), high = Double(size.height), sides = horizon
        let fleet = (ones + roster.parting).flatMap { one in
            sights(one).compactMap { sight -> SeaPaint.Bell? in
                // 露着头的轻轻地一蹿一沉：自己的位置上的那一下，挪到这里就看不见了。
                let at = sight.at - SIMD2(0, 5 * one.pulse * sight.lift), far = Jelly.long * sight.size
                guard sight.seen > 0.004, at.x > -far, at.x < wide + far, at.y > -far, at.y < high + far else { return nil }
                var bell = SeaPaint.Bell(at: SIMD2<Float>(at), size: Float(sight.size), turn: Float(one.turn), look: Int32(one.look), tail: one.tail * Float(sight.size / one.size))
                (bell.pulse, bell.taut, bell.lit, bell.flash, bell.seen, bell.odd) = (Float(one.pulse), Float(one.taut), Float(one.lit), Float(one.flash), Float(sight.seen), Float(one.odd))
                return bell
            }
        }
        let rings = still ? [] : roster.rings.map { SeaPaint.Puff(at: SIMD2<Float>($0.at + origin($0.home)), age: Float(roster.time - $0.born), odd: Float($0.born.truncatingRemainder(dividingBy: 61))) }
        // 底下一串接一串地往上冒，从正中那只的左边。
        let streams = thresholds.flatMap { place in
            (0..<3).map { k in
                let turn = roster.time / 1.8 + Double(k) / 3, round = turn.rounded(.down), odd = (round * 3 + Double(k)).truncatingRemainder(dividingBy: 61)
                return SeaPaint.Puff(at: SIMD2<Float>(place.at + SIMD2(6 * sin(odd * 2.4) - 26, 34) * place.size), age: Float((turn - round) * 1.8), size: Float(1.35 * place.size), seen: Float(place.seen), odd: Float(odd))
            }
        }
        let puffs = streams + rings
        return SeaPaint.Shot(size: size, scroll: scroll, dusk: sides.dusk, turned: sides.turned, first: sides.first, fold: lens.flat ? lens.rise : nil, time: roster.time, night: night, fleet: fleet, puffs: puffs)
    }

    func painter(on device: MTLDevice) async -> ((MTLTexture) -> MTLCommandBuffer?)? {
        guard let paint = await SeaPaint.make(device) else { return nil }
        return { [weak self] target in self.flatMap { paint.draw($0.shot, to: target) } }
    }
}
