import BiteCore
import CoreGraphics
import Foundation
import Metal
import simd

/// 水豚的那片温泉（`Wild`）：整块屏幕都是乳白的热水，最上面一排石头岸，今天的几只顶着橘子慢慢地划；往下是同一池水，存下的都在那里挤着泡澡，一起左右晃。
/// 花掉一只，它面无表情地像汽艇一样开走，橘子留在原处漂着；放回来，水面上一串泡泡回来，从橘子底下冒出头，正好又顶上；存下的，顶着橘子开进存放处。
/// 还没轮到的那天天没亮，都睡着，只露个头顶，鼻子上一个泡泡一大一小；轮到时天上掉下来一个橘子，正好落在头上，砸醒了。
///
/// 这里只算水豚怎么动、镜头底下看到什么，不管画（`OnsenPaint`）；该有哪几只、谁花掉了谁放回了，管账的（`Colony`）会说。
@MainActor final class Onsen: Colony {
    var roster = Roster<Capybara>(seed: 0x0A5E)
    let trek = 0.6
    nonisolated static let capacity = 60

    /// 一天 `count` 只时一单位几点：少的画得大。按 402 × 874 的屏幕量。
    static func size(of count: Int) -> Double { 0.80 + Double(10 - min(max(count, 3), 10)) * 0.056 }

    /// 水上的一样东西，过一会儿就没了：荡开的一圈，一片白沫，一蓬水，一个泡泡。
    private struct Trace {
        var home: Wild.Home
        var at: SIMD2<Double>
        var speed = SIMD2<Double>.zero
        var size: Double
        /// 多浓、多高。
        var strong = 1.0
        var born: Double
        var odd = 0.0
    }
    private var waves: [Trace] = []
    private var foams: [Trace] = []
    private var bursts: [Trace] = []
    private var bubbles: [Trace] = []
    private static let lasting = (wave: 1.9, foam: 1.15, burst: 0.62)

    /// 水上漂着的柚子：每天几个，谁游过来就把它拱开，又慢慢漂回去。
    private struct Yuzu {
        var day: Day
        var base: SIMD2<Double>
        var at: SIMD2<Double>
        var speed = SIMD2<Double>.zero
        var odd: Double
    }
    private var yuzus: [Yuzu] = []

    // MARK: 该有哪几只

    func brood(_ count: Int, on day: Day) -> [Capybara] {
        var dice = Dice(state: UInt64(bitPattern: Int64(day.number)) &* 31 &+ UInt64(max(count, 0)))
        var made: [Capybara] = []
        for slot in 0..<max(count, 0) {
            let size = Self.size(of: count) * zoom * dice.between(0.94, 1.06), at = clearing(size, among: made, on: .day(day), &dice)
            // 一多半朝着看的人这边，看得见脸。
            var one = Capybara(home: .day(day), at: at, size: size, heading: -.pi / 2 + dice.between(-1.5, 1.5), dice: &dice)
            begin(&one, [.swim, .soak, .swim, .chew, .swim, .look, .swim, .sink, .swim, .soak][slot % 10], &dice)
            one.left *= dice.between(0.3, 1)
            made.append(one)
        }
        return made
    }

    func another(among total: Int) -> Capybara {
        var one = Capybara(home: .store, at: .zero, size: kept(total), heading: -.pi / 2, dice: &roster.dice)
        one.pad = freePad()
        one.at = station(one, among: total)
        (one.goal, one.den) = (one.at, one.at)
        return one
    }

    /// 花掉了、可是没人看着它走的，橘子也漂在那里。走了几只，存放处外面的往里补上空出来的位置，大小也跟着变。
    func arranged() {
        for index in ones.indices where ones[index].act == .gone && ones[index].fruit.place != .afloat && leavesFruit(ones[index]) { strand(index) }
        let mine = ones.indices.filter { ones[$0].home == .store }, total = mine.count, size = kept(total)
        var free = Set(0..<total).subtracting(mine.compactMap { ones[$0].pad })
        for index in mine {
            roster.ones[index].whole = size
            guard ones[index].pad.map({ $0 >= total }) ?? true else { continue }
            let here = Capybara.ground(ones[index].at - middle(total)) / size
            guard let pad = free.min(by: { simd_distance(camp.place($0), here) < simd_distance(camp.place($1), here) }) else { continue }
            free.remove(pad)
            roster.ones[index].pad = pad
        }
    }

    /// 走的时候橘子留下来：是这天真花掉的一份。份数改少了走掉的、存放处里的，都顶着走。
    private func leavesFruit(_ one: Capybara) -> Bool {
        guard case .day = one.home, let tag = one.tag, let page = page(one.home) else { return false }
        return tag.slot < page.count
    }
    private func strand(_ index: Int) {
        let one = ones[index]
        roster.ones[index].strand(at: one.den + Capybara.screen(one.ahead * 14) * one.size)
    }

    // MARK: 存放处那一群

    /// 一排一排错开，都朝着看的人，肩并着肩。从正中往外排。
    private var camp = Camp({
        let rows = -9...9, columns = -9...9
        let all = rows.flatMap { row in columns.map { SIMD2(Double($0) * 66 + (row % 2 == 0 ? 0 : 33), Double(row) * 66) } }
        return Array(all.sorted { simd_length($0 - SIMD2(1, 2)) < simd_length($1 - SIMD2(1, 2)) }.prefix(90))
    }())

    /// 存放处里 `count` 只时一单位几点：多了画得小，整群都要放得进空着的那一块。
    func kept(_ count: Int) -> Double {
        let high = Double(roster.layout?.clear.height ?? 262), wide = Double(roster.layout?.size.width ?? 402), spread = camp.spread(min(count, Self.capacity))
        return min(0.92 * zoom, (high + 4) / (2 * spread.y * Ewe.slant + 80), (wide - 16) / (2 * spread.x + 66))
    }
    /// 那一群的正中，存放处那一页的坐标。
    private func middle(_ count: Int) -> SIMD2<Double> {
        let clear = roster.layout?.clear ?? CGRect(x: 0, y: 212, width: 402, height: 262)
        return SIMD2(Double(clear.midX), Double(clear.midY) + 5 * kept(count))
    }
    private func station(_ one: Capybara, among total: Int) -> SIMD2<Double> { middle(total) + Capybara.screen(camp.place(one.pad ?? 0) + camp.skid) * kept(total) }
    private var stored: Int { ones.count { $0.home == .store } }

    /// 还空着的头一个位置。
    private func freePad() -> Int {
        let taken = Set(ones.compactMap { $0.home == .store ? $0.pad : nil })
        return camp.places.indices.first { !taken.contains($0) } ?? 0
    }

    func tick() {
        let time = roster.time, h = Tempo.step
        waves.removeAll { time - $0.born > Self.lasting.wave }
        foams.removeAll { time - $0.born > Self.lasting.foam }
        bursts.removeAll { time - $0.born > Self.lasting.burst }
        bubbles.removeAll { time - $0.born > 0.5 + 0.5 * $0.odd }
        // 手机一歪，一池子都慢慢往低的那边漂，到边上挤住。
        let total = stored
        if let layout = roster.layout, total > 0 {
            let size = kept(total), spread = camp.spread(total)
            camp.slide(roster.sense.downhill, most: simd_max(SIMD2(Double(layout.size.width) / 2 / size - spread.x - 26, (Double(layout.clear.height) / size - 74) / 2 / Ewe.slant - spread.y), .zero), over: h)
        }
        // 走了的那几只留下的橘子：掉进水里，漂着。
        for index in ones.indices where ones[index].fruit.place == .afloat {
            if roster.ones[index].settle(over: h) {
                let one = ones[index]
                splash(at: one.fruit.at, in: one.home, one.size * 0.55)
                wave(at: one.fruit.at, in: one.home, one.size, 0.75)
            }
        }
        drift(over: h)
    }

    /// 柚子：漂着，谁挨着就让开，过一会儿漂回去。
    private func drift(over h: Double) {
        let days = Set(ones.compactMap { one -> Day? in if case .day(let day) = one.home, sees(one.home) { day } else { nil } })
        yuzus.removeAll { yuzu in !days.contains(yuzu.day) }
        for day in days where !yuzus.contains(where: { $0.day == day }) { sow(day) }
        guard !roster.calm else { return }
        for index in yuzus.indices {
            var yuzu = yuzus[index], push = (yuzu.base - yuzu.at) * 0.35 - yuzu.speed * 0.9
            for one in ones where one.home == .day(yuzu.day) && one.act != .gone && one.float > -30 {
                for along in [44.0, 12, -22] {
                    let away = Capybara.ground(yuzu.at - one.at) / one.size - one.ahead * along, far = simd_length(away)
                    if far < 37, far > 0.01 { push += Capybara.screen(away / far) * (37 - far) * 9 * one.size }
                }
            }
            yuzu.speed += push * h
            yuzu.at += yuzu.speed * h
            yuzus[index] = yuzu
        }
    }
    private func sow(_ day: Day) {
        guard let layout = roster.layout else { return }
        var dice = Dice(state: UInt64(bitPattern: Int64(day.number)) &* 97 &+ 5)
        let page = layout.on(.day(day)), bars = ([page.words] + page.signs + page.later + page.plain).map { $0.insetBy(dx: -16, dy: -16) }, floor = min(Double(page.floor), Double(layout.size.height)) - 150
        for _ in 0..<4 {
            for _ in 0..<20 {
                let spot = SIMD2(dice.between(20, Double(layout.size.width) - 20), dice.between(Double(page.roof) + 46, floor))
                guard !bars.contains(where: { $0.contains(CGPoint(x: spot.x, y: spot.y)) }), !yuzus.contains(where: { $0.day == day && simd_distance($0.base, spot) < 90 }) else { continue }
                yuzus.append(Yuzu(day: day, base: spot, at: spot, odd: dice.next()))
                break
            }
        }
    }

    // MARK: 水上的

    private func wave(at spot: SIMD2<Double>, in home: Wild.Home, _ size: Double, _ strong: Double) { waves.append(Trace(home: home, at: spot, size: size, strong: strong, born: roster.time)) }
    private func splash(at spot: SIMD2<Double>, in home: Wild.Home, _ size: Double, _ speed: SIMD2<Double> = SIMD2(0, -78)) {
        bursts.append(Trace(home: home, at: spot, speed: speed * size, size: size, born: roster.time, odd: roster.dice.next()))
    }
    private func gurgle(_ one: Capybara) {
        let spot = one.at + Capybara.screen(one.ahead * roster.dice.between(50, 62) + SIMD2(-one.ahead.y, one.ahead.x) * roster.dice.between(-9, 9)) * one.size
        bubbles.append(Trace(home: one.home, at: spot, size: roster.dice.between(1.4, 3.6) * one.size, born: roster.time, odd: roster.dice.next()))
    }

    /// 划过的水：隔一段荡开一圈，连起来就是船头那样的两道浪；开得飞快时后面拖着白沫，两边溅水。
    private func churn(_ one: inout Capybara) {
        let h = Tempo.step, going = simd_length(one.ahead * one.speed + one.drift), under = one.float < -40
        one.wake += going * h
        one.puff -= h
        if one.wake > max(13, going * 0.075), !under {
            one.wake = 0
            wave(at: one.at + Capybara.screen(one.ahead * 38) * one.size, in: one.home, one.size, min(0.16 + going * 0.0016, 0.62))
        }
        guard one.puff <= 0 else { return }
        if under {
            // 水面上一串泡泡。
            guard going > 30 else { return }
            one.puff = 0.035
            bubbles.append(Trace(home: one.home, at: one.at + SIMD2(roster.dice.between(-9, 9), roster.dice.between(-6, 6)) * one.size, size: roster.dice.between(1.6, 4.4) * one.size, born: roster.time, odd: roster.dice.next()))
        } else if going > 170 {
            one.puff = 0.045
            let side = SIMD2(-one.ahead.y, one.ahead.x) * (roster.dice.next() < 0.5 ? 1.0 : -1), back = one.at + Capybara.screen(one.ahead * -50 + side * 9) * one.size
            foams.append(Trace(home: one.home, at: back, size: 30 * one.size, strong: min(going / 420, 1), born: roster.time))
            if going > 300 { splash(at: one.at + Capybara.screen(one.ahead * 44 + side * 13) * one.size, in: one.home, 0.8 * one.size, Capybara.screen(side * 70 - one.ahead * 40) + SIMD2(0, -48)) }
        }
    }

    // MARK: 一只水豚要做的几件事

    /// 换一件事做。
    private func begin(_ one: inout Capybara, _ mood: Capybara.Mood, _ dice: inout Dice) {
        one.mood = mood
        switch mood {
        case .swim: (one.left, one.cruise, one.glance) = (dice.between(5, 11), dice.between(19, 34), 0)
        case .soak: one.left = dice.between(2.6, 4.6)
        case .chew: one.left = dice.between(2.4, 4.4)
        case .look: one.left = dice.between(1.4, 2.4)
        case .sink: (one.left, one.puff) = (dice.between(2.8, 4.4), 0.6)
        case .asleep: one.left = .infinity
        }
    }
    private func begin(_ one: inout Capybara, _ mood: Capybara.Mood) { begin(&one, mood, &roster.dice) }

    /// 花掉：橘子留下，往近的那边直直地开出去。
    func leave(_ index: Int) {
        var one = ones[index]
        let wide = Double(roster.layout?.size.width ?? 402), x = one.at.x + origin(one.home).x
        let right = abs(x / wide - 0.5) < 0.14 ? cos(one.heading) >= 0 : x > wide / 2
        // 挨着字的从旁边直着出去，别从字底下过去。
        let low = one.at.y > Double(roster.layout?.on(one.home).words.minY ?? .infinity) - 70, slope = low ? 0.08 : roster.dice.between(-0.16, 0.20)
        one.flee = right ? slope : .pi - slope
        (one.cue, one.leaving) = (nil, false)
        one.den = one.at
        if leavesFruit(one) { one.shed() }
        roster.ones[index] = one
        // 近处的几只转过头看它走。
        for other in ones.indices where other != index && ones[other].home == one.home && ones[other].act == .roam && [.soak, .chew, .look].contains(ones[other].mood) {
            if simd_distance(ones[other].at, one.at) < 190 * one.size { attend(other, to: one.at) }
        }
    }

    func comeBack(_ index: Int, gone: Bool) {
        var one = ones[index]
        one.den = settled(one.den, size: one.whole, for: index)
        let wide = Double(roster.layout?.size.width ?? 402), far = 90 * one.whole, x = one.at.x + origin(one.home).x
        if gone || x < -far || x > wide + far {
            // 从走掉的那边，在水底下回来。
            one.size = one.whole
            one.at = SIMD2((cos(one.flee) >= 0 ? wide + far : -far) - origin(one.home).x, one.den.y + roster.dice.between(-16, 12))
            one.heading = -.pi / 2 + (one.odd - 0.5) * 1.3
            if one.fruit.place == .afloat {
                // 正好从橘子底下冒出来。
                one.den = settled(one.fruit.at - Capybara.screen(one.ahead * 14) * one.whole, size: one.whole, for: index)
            }
            one.dive(simd_normalize(Capybara.ground(one.den - one.at)) * 420)
        }
        one.mood = .look
        roster.ones[index] = one
    }

    /// 新来的从近的那边来，自己顶着橘子。
    func enter(_ index: Int) {
        roster.ones[index].flee = ones[index].den.x < Double(roster.layout?.size.width ?? 402) / 2 ? .pi : 0
        roster.ones[index].fruit = Capybara.Fruit()
    }

    /// 正划着的换个地方去；泡着的不用。
    func stay(_ index: Int) {
        guard ones[index].mood == .swim, !ones[index].leaving else { return }
        (roster.ones[index].goal, roster.ones[index].glance) = (errand(for: index, ones[index]), 0)
    }

    func setOut(_ index: Int, to spot: Capybara?) {
        var one = ones[index]
        (one.cue, one.leaving) = (nil, false)
        if one.fruit.place == .afloat || one.fruit.place == .tossed, let day = one.tag?.day {
            // 刚叫回来又存下：橘子也换成新的那一页的坐标，跳到头上一起走。
            let was = one.home == .store ? Wild.Home.day(day) : .store
            one.fruit.at += origin(was) - origin(one.home)
            one.don()
        }
        if let spot {
            (one.goal, one.den, one.whole, one.pad) = (spot.at, spot.at, spot.size, nil)
        } else {
            // 挤进去：空着的位置里最靠上的。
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
        one.at = SIMD2(-74 * one.size, Double(layout.size.height) * (0.26 + 0.05 * Double(order % 6))) - origin(.store)
        one.goal = station(one, among: stored)
        one.hold()
        one.dart(-0.3, 420)
        (one.act, one.age) = (.travel, -0.10 * Double(order))
        roster.ones[index] = one
    }

    func doze(_ index: Int, now: Bool) {
        var one = ones[index]
        begin(&one, .asleep)
        (one.leaving, one.cue) = (false, nil)
        if now {
            one.heading = -.pi / 2 + (one.odd - 0.5) * 1.5
            one.hold(Self.drowsy(one))
            one.fruit.place = .none
        }
        roster.ones[index] = one
    }
    private static func drowsy(_ one: Capybara) -> Capybara.Pose {
        var pose = Capybara.Pose()
        (pose.up, pose.lids, pose.nod, pose.look) = (-11, 1, -0.05, (one.odd - 0.5) * 0.3)
        return pose
    }

    /// 天上掉下来一个橘子，砸醒了。
    func rouse(_ index: Int, order: Int, seen: Bool) {
        var one = ones[index]
        if seen {
            one.cue = 0.25 + 0.16 * Double(order)
        } else {
            one.hold()
            one.fruit = Capybara.Fruit()
            begin(&one, order % 2 == 0 ? .swim : .soak)
        }
        roster.ones[index] = one
    }

    func freeze(_ index: Int) {
        var one = ones[index]
        let asleep = page(one.home)?.closed ?? false
        one.size = one.whole
        if one.home == .store { one.at = station(one, among: stored) }
        one.heading = -.pi / 2 + (one.odd - 0.5) * (one.home == .store ? 0.3 : 1.9)
        var pose = Capybara.Pose()
        // 减弱动态效果时停在一个好看的样子上：有的闭着眼，有的半睁着看你。
        (pose.look, pose.lids) = (one.gaze * 0.5, one.home == .store || one.odd > 0.6 ? 1 : 0.42)
        one.hold(asleep ? Self.drowsy(one) : pose)
        one.fruit = Capybara.Fruit()
        if asleep { one.fruit.place = .none }
        begin(&one, asleep ? .asleep : .soak)
        roster.ones[index] = one
        if one.act == .gone, leavesFruit(one) { strand(index) }
        if still { (waves, foams, bursts, bubbles, camp.skid, camp.drift) = ([], [], [], [], .zero, .zero) }
    }

    /// 转过头，往 `point` 那边看一会儿。
    private func attend(_ index: Int, to point: SIMD2<Double>) {
        let way = Capybara.ground(point - ones[index].at)
        (roster.ones[index].mood, roster.ones[index].left) = (.look, roster.dice.between(1.2, 2.0))
        roster.ones[index].gaze = min(max(Capybara.turn(from: ones[index].heading, to: atan2(way.y, way.x)), -0.85), 0.85)
        roster.ones[index].turn = 9
    }

    /// 点了一下水面，荡开一圈。存放处里波纹过到哪，哪只头上的橘子就跳一下；今天的几只慢慢转过头来看。
    func ripple(at point: SIMD2<Double>, in home: Wild.Home) {
        wave(at: point, in: home, 1.6 * zoom, 1.0)
        waves.append(Trace(home: home, at: point, size: 1.1 * zoom, strong: 0.8, born: roster.time + 0.16))
        for index in yuzus.indices where home == .day(yuzus[index].day) {
            let away = yuzus[index].at - point, far = simd_length(away)
            if far < 150, far > 1 { yuzus[index].speed += away / far * (150 - far) * 0.5 }
        }
        for index in ones.indices where ones[index].home == home && ones[index].act == .roam {
            let away = ones[index].middle - point, far = simd_length(away * SIMD2(1, 1.5))
            if home == .store {
                roster.ones[index].cue = min(ones[index].cue ?? .infinity, far / 330)
            } else if ones[index].mood == .asleep {
                if far < 90 { roster.ones[index].rethink = 1.2 }
            } else if far < 220, !ones[index].leaving {
                attend(index, to: point)
            }
        }
    }

    /// 还没轮到：睁开一只眼看看你，又闭上了。
    func refuse(_ index: Int) { roster.ones[index].rethink = 1.8 }

    /// 手机猛地一晃：水面一荡，橘子都蹦起来，又一个个落回头上。
    func shaken(_ kick: SIMD2<Double>) {
        for index in ones.indices where ones[index].home == .store && ones[index].act == .roam {
            roster.ones[index].shove(Capybara.ground(kick) * 22 * roster.dice.between(0.7, 1.3))
            guard ones[index].fruit.lift <= 0, ones[index].fruit.rise <= 0 else { continue }
            roster.ones[index].toss(min(simd_length(kick) * 9, 36) * roster.dice.between(0.6, 1.3))
            roster.ones[index].jolt(roster.dice.between(-34, -14))
        }
    }

    // MARK: 往前走

    /// 接着往哪儿划。
    private func errand(for index: Int, _ one: Capybara) -> SIMD2<Double> { spot(for: index, one) }

    func step(_ index: Int) {
        let h = Tempo.step
        var one = ones[index], will = Capybara.Will(way: one.heading)
        defer { roster.ones[index] = one }
        // 隔一会儿换一边看，眨一下眼，抖一下耳朵。
        one.turn -= h
        if one.turn <= 0 { (one.gaze, one.turn) = (roster.dice.between(-0.45, 0.45), roster.dice.between(1.6, 4.5)) }
        one.blink -= h
        if one.blink <= 0 {
            one.blink = roster.dice.between(1.6, 5)
            if roster.dice.next() < 0.6 { one.flick = roster.dice.next() < 0.5 ? SIMD2(0.30, 0) : SIMD2(0, 0.30) }
        }
        grow(&one)
        switch one.act {
        case .gone: return
        case .leave where one.age < 0: roam(index, &one, &will)
        case .back where one.age < 0: return
        case .leave: motorOff(&one, &will)
        case .back: surface(&one, &will)
        case .travel where one.age >= 0: travel(&one, &will)
        case .travel: break
        case .roam:
            if one.home != .store { roam(index, &one, &will) } else if lift(one) > 0.001 { visit(&one, &will) } else { soakTogether(&one, &will) }
            if pressed(one) {
                // 手指按着，像被摸头：闭上眼，头往上顶一顶，耳朵往后贴。
                will = Capybara.Will(way: one.heading, hurry: 0.15, quick: 9)
                (will.pose.lids, will.pose.nod, will.pose.up, will.pose.leftEar, will.pose.rightEar) = (1, 0.20 + 0.04 * sin(roster.time * 5), 1.5, 0.45, 0.45)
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

    /// 泡着时脸慢慢转到朝着看的人，各偏一点。
    private static func front(_ one: Capybara) -> Double { -.pi / 2 + (one.odd - 0.5) * 1.5 }

    /// 愣一下，像汽艇一样直直地开出画面。脸上什么表情都没有。
    private func motorOff(_ one: inout Capybara, _ will: inout Capybara.Will) {
        (will.way, will.agile, will.quick, will.pose.lids) = (one.flee, 7, 9, 0.38)
        if one.age > 0.18 { (will.pace, will.hurry, will.pose.pitch, will.pose.up) = (700, 0.55, 0.06, 2) }
        let x = one.at.x + origin(one.home).x, far = 76 * one.size
        if x < -far || x > Double(roster.layout?.size.width ?? 402) + far || one.age > 3.4 || !sees(one.home) { (one.act, one.seen) = (.gone, 0) }
    }

    /// 回来：没走远的倒着开回来；走没影了的从水底下回来，从橘子底下冒出头。
    private func surface(_ one: inout Capybara, _ will: inout Capybara.Will) {
        let away = Capybara.ground(one.den - one.at) / one.size, far = simd_length(away), under = one.float < -30
        (will.pose.lids, will.quick, will.hurry) = (0.40, 9, 0.12)
        will.shuffle = away * min(5.2, 520 / max(far, 1))
        will.pose.up = under && far > 9 ? Capybara.deep : 0
        will.float = 8
        // 头快顶出水面了，橘子跳上来。
        if one.fruit.place == .afloat, far < 24, one.float > -17 { one.don() }
        if under, far < 9, one.wake < 1e3 {
            wave(at: one.at, in: one.home, one.size, 0.9)
            one.wake = 1e3
        }
        guard far < 5, abs(one.float) < 3 || one.age > 5 else { return }
        one.act = .roam
        one.wake = 0
        begin(&one, .look)
        one.flick = SIMD2(0.3, 0.3)
        one.goal = one.at
    }

    /// 顶着橘子开到另一页。
    private func travel(_ one: inout Capybara, _ will: inout Capybara.Will) {
        if one.home == .store { one.goal = station(one, among: stored) }
        // 从屏幕底下上来的，没人看见它原来多大。
        if one.home != .store, one.at.y > Double(roster.layout?.size.height ?? 874) { one.size = one.whole }
        let away = Capybara.ground(one.goal - one.at) / one.size, far = simd_length(away), top = 1250 * zoom / one.size
        will.pose.lids = 0.40
        if far > 70 {
            will.way = atan2(away.y, away.x)
            // 掉头要一点时间，头一会儿先漂着走。
            let facing = max(cos(Capybara.turn(from: one.heading, to: will.way)), 0)
            (will.agile, will.pace, will.hurry) = (6.5, min(top, 3.6 * far) * facing, 0.13)
            will.shuffle = away / far * min(top, 3.6 * far) * (1 - facing)
        } else {
            // 到跟前了，转过来朝着看的人，慢慢挤进去。
            (will.way, will.agile, will.pace, will.hurry) = (one.home == .store ? -.pi / 2 : Self.front(one), 5, 0, 0.16)
            will.shuffle = away * 5.0
        }
        // 存放处里画得小。变小变大都在存放处那一段里：在今天这一页上就越划越小，看着像变成了小水豚。
        if one.home != .store || one.at.y > -20 { one.size += (one.whole - one.size) * min(Tempo.step / 0.28, 1) }
        guard far < 7 || one.age > 3.6 else { return }
        one.act = .roam
        begin(&one, .soak)
        one.goal = one.at
    }

    /// 存放处里：肩并着肩泡着，闭着眼，一起慢慢地左右晃。隔一会儿换一个花样：一排一排地沉下去再浮上来；一起转头看左边，再一起看右边；一起嚼。
    private func soakTogether(_ one: inout Capybara, _ will: inout Capybara.Will) {
        let h = Tempo.step, total = stored, place = camp.place(one.pad ?? 0)
        one.size += (one.whole - one.size) * min(h / 0.6, 1)
        if let cue = one.cue {
            one.cue = cue > h ? cue - h : nil
            if one.cue == nil {
                // 波纹过来了：身子一颠，橘子跳起来，睁开眼看看。
                one.toss(roster.dice.between(15, 24))
                one.jolt(-22)
                (one.rethink, one.flick) = (1.1, SIMD2(0.3, 0.3))
            }
        }
        one.rethink = max(one.rethink - h, 0)
        let time = roster.time - simd_length(place) / 900, bar = time / 9.5 + 20, part = bar.truncatingRemainder(dividingBy: 1) * 9.5, swing = sin(2 * .pi * 0.42 * time)
        var sway = SIMD2(5.0 * swing, 0)
        (will.agile, will.quick, will.pose.lids, will.pose.roll) = (2.4, 5, 1, 0.07 * swing)
        (will.pose.nod, will.pose.pitch) = (0.10, 0.12)
        will.pose.look = 0.10 * swing
        switch Int(bar) % 4 {
        case 0: break
        case 1:
            // 人浪：从左到右，一个个沉下去，咕噜一下，又浮上来。
            let wave = pow(max(sin(2 * .pi * 0.21 * time - place.x / 120), 0), 3)
            (will.pose.up, sway.x) = (-14 * wave, 2 * swing)
            will.pose.lids = 1 - 0.6 * wave
        case 2:
            // 一起看左边，一起看右边，半睁着眼。
            let side = sin(2 * .pi * 0.16 * time)
            (will.pose.look, will.pose.lids, sway.x) = (0.62 * min(max(side * 2.4, -1), 1), 0.42, 1.5 * swing)
            will.quick = 8
        default:
            (will.pose.jaw, will.pose.lids, sway.x) = (part > 0.6 ? sin(2 * .pi * 1.3 * time) : 0, 0.55, 3 * swing)
        }
        if one.rethink > 0 { will.pose.lids = 0.10 }
        // 手机歪着，头也往低的那边歪。
        let pull = roster.sense.downhill
        will.pose.roll += min(max(pull.x, -1), 1) * -0.16
        if roster.calm { sway = .zero }
        will.way = -.pi / 2 + (one.odd - 0.5) * 0.24
        let away = Capybara.ground(station(one, among: total) + Capybara.screen(sway) * one.size - one.at) / one.size, far = simd_length(away)
        will.shuffle = away * min(5, 130 / max(far, 1))
        will.hurry = 0.25
    }

    /// 今天的几只：慢慢地划，泡一会儿，嚼一会儿，沉下去一会儿。总有一多半在划。
    private func roam(_ index: Int, _ one: inout Capybara, _ will: inout Capybara.Will) {
        let h = Tempo.step, beat = roster.time + one.odd * 20
        one.left -= h
        if one.mood == .asleep { return snooze(&one, &will) }
        if roster.calm, one.mood == .swim { begin(&one, .soak) }
        if !roster.calm { makeWay(index, &one) { if $0.mood != .swim { begin(&$0, .swim) } } }
        // 泡着也在漂。
        let side = SIMD2(-sin(one.heading), cos(one.heading)) * (one.odd < 0.5 ? 1.0 : -1)
        (will.agile, will.quick) = (0.55, 5)
        will.pose.look = one.gaze
        switch one.mood {
        case .swim:
            if one.leaving {
                one.left = max(one.left, 1)
            } else if one.left <= 0 || simd_distance(one.goal, one.at) < 30 * one.size {
                next(index, &one)
            }
            one.glance -= h
            if one.glance <= 0 {
                let way = Capybara.ground(one.goal - one.at)
                one.course = course(index, one, toward: atan2(way.y, way.x), agile: one.leaving ? .pi : 1.6, shy: !one.leaving)
                one.crowd = one.leaving ? 0 : crowd(index, one)
                one.glance = one.leaving ? 0.08 : roster.dice.between(0.20, 0.36)
            }
            // 转得急就慢一点，转过来再划。
            let turn = abs(Capybara.turn(from: one.heading, to: one.course))
            (will.way, will.agile, will.hurry) = (one.course, one.leaving ? 3.2 : 1.05, one.leaving ? 0.25 : 0.6)
            will.pace = (one.leaving ? min(105, 24 + simd_length(Capybara.ground(one.goal - one.at)) / one.size * 2.6) : one.cruise * one.climb * (1 - 0.85 * one.crowd)) * max(1 - 0.55 * turn, 0.25)
            // 划一下，往前一送。
            will.pose.nod = 0.03 * sin(beat * 5.2)
            will.pose.look = min(max(Capybara.turn(from: one.heading, to: one.course), -0.5), 0.5) + one.gaze * 0.3
        case .soak:
            (will.way, will.pose.lids, will.pose.up, will.pose.nod) = (Self.front(one), 1, -2.5 + 1.2 * sin(beat * 1.1), 0.05)
            will.shuffle = side * 5
        case .chew:
            (will.way, will.pose.jaw, will.pose.lids) = (Self.front(one), sin(beat * 8.6) * (sin(beat * 1.1) > -0.7 ? 1 : 0), 0.42)
            will.shuffle = side * 5.5
        case .look:
            // 抬起头来，睁大了眼看你，什么也不说。
            (will.way, will.pose.pitch, will.pose.up, will.pose.lids, will.agile) = (Self.front(one), 0.16, -1, 0.06, 0.9)
            will.shuffle = side * 5
        case .sink:
            (will.way, will.pose.up, will.pose.lids, will.float) = (Self.front(one), one.left > 0.5 ? -14.5 : 0, 0.34, one.left > 0.5 ? 3.2 : 6)
            will.shuffle = side * 6
            one.puff -= h
            if one.puff <= 0, one.float < -9 {
                one.puff = roster.dice.between(0.05, 0.22)
                gurgle(one)
            }
        case .asleep: break
        }
        if one.left <= 0, one.mood != .swim { next(index, &one) }
        guard !roster.calm else { return will.shuffle = .zero }
        will.shuffle += apart(index, one) * 1.6 + inward(one)
    }

    /// 睡着：只露个头顶，跟着呼吸一浮一沉。点了它，睁开一只眼看看你，又闭上。轮到了，天上掉下来一个橘子。
    private func snooze(_ one: inout Capybara, _ will: inout Capybara.Will) {
        let h = Tempo.step, beat = roster.time + one.odd * 20
        one.rethink = max(one.rethink - h, 0)
        will.pose = Self.drowsy(one)
        will.pose.up += 1.3 * sin(2 * .pi * 0.2 * beat)
        if one.rethink > 0.2 {
            if one.odd < 0.5 { will.pose.left = 0.12 } else { will.pose.right = 0.12 }
            (will.pose.up, will.pose.nod) = (-6, 0.02)
        }
        guard let cue = one.cue else { return }
        if one.fruit.place == .none, cue <= h {
            // 从屏幕上面掉下来。
            (one.fruit, one.cue) = (Capybara.Fruit(), 0.001)
            (one.fruit.lift, one.fruit.rise) = (190, -260)
            return
        }
        if one.fruit.place == .worn, cue <= h {
            // 砸到了，醒了。
            guard one.fruit.lift <= 0.01 else { return }
            one.cue = nil
            one.jolt(-46)
            wave(at: one.at, in: one.home, one.size, 0.8)
            splash(at: one.at + SIMD2(0, -6) * one.size, in: one.home, 0.7 * one.size)
            one.flick = SIMD2(0.35, 0.35)
            begin(&one, .look)
            one.left = roster.dice.between(0.7, 1.4)
            return
        }
        one.cue = cue - h
    }

    /// 挑好去处，划起来。
    private func set(off index: Int, _ one: inout Capybara) {
        begin(&one, .swim)
        one.goal = errand(for: index, one)
    }

    /// 这件事做完了，接着做什么。
    private func next(_ index: Int, _ one: inout Capybara) {
        let mates = ones.indices.filter { $0 != index && ones[$0].home == one.home && ones[$0].act == .roam }, busy = mates.count { ones[$0].mood == .swim }
        guard one.mood == .swim else {
            if roster.calm || roster.dice.next() < 0.15 { begin(&one, roster.dice.next() < 0.5 ? .chew : .soak) } else { set(off: index, &one) }
            return
        }
        // 划着的不到一半了，就接着划；停下来的地方太挤，也再划一段，不扎堆。
        let packed = mates.contains { Capybara.gap(ones[$0].at - one.at, one.size, ones[$0].size) < 1.0 }
        if packed || Double(busy) < Double(mates.count) * 0.5 - 0.5 { return set(off: index, &one) }
        let luck = roster.dice.next()
        begin(&one, luck < 0.30 ? .soak : luck < 0.55 ? .chew : luck < 0.75 ? .look : .sink)
    }

    // MARK: 露头

    /// 镜头在今天时，靠上的几只划上来，竖着身子从屏幕底边探出头，头上顶着橘子；镜头往下走，它们划回去。
    static let perches: [Wild.Perch] = [
        .init(x: 1, show: 33, size: 0.92), .init(x: -58, show: 29, size: 0.88), .init(x: 60, show: 30, size: 0.89), .init(x: -29, show: 48, size: 0.82), .init(x: 31, show: 49, size: 0.82),
        .init(x: -113, show: 19, size: 0.86), .init(x: 115, show: 18, size: 0.86),
    ]
    static func crown(_ size: Double) -> Double { 36 * size }
    static var fan: Double { 0.5 }
    func eager(_ one: Capybara) -> Double { -one.at.y }

    /// 露头的跟着镜头划；停下来就竖着身子探着头看你，慢慢地眨眼，耳朵抖一下，偶尔歪歪头。
    private func visit(_ one: inout Capybara, _ will: inout Capybara.Will) {
        let tread = Capybara.ground(one.peek.flow) / one.size, pace = simd_length(tread), beat = roster.time * 0.8 + one.odd * 9
        (one.mood, one.cue) = (.soak, nil)
        one.size += (one.whole - one.size) * min(Tempo.step / 0.6, 1)
        guard pace > 14 else {
            (will.way, will.agile, will.quick) = (-.pi / 2 - 0.45 * min(max(one.peek.nook.x / 110, -1), 1), 5, 7)
            (will.pose.pitch, will.pose.up, will.pose.look, will.pose.lids) = (0.45, -8 + 1.6 * sin(beat * 1.7), one.gaze * 0.9, 0.36)
            will.pose.roll = 0.10 * sin(beat * 0.7)
            return
        }
        (will.way, will.agile, will.quick, will.pose.lids) = (atan2(tread.y, tread.x), 9, 9, 0.40)
        will.pose.pitch = 0.10
    }

    /// 今天那一页底下漂着的几个柚子，离那一页底边的正中多远。
    private static let buoys: [(at: SIMD2<Double>, odd: Double)] = [(SIMD2(-88, -34), 0.2), (SIMD2(-66, -52), 0.7), (SIMD2(84, -44), 0.45), (SIMD2(8, -60), 0.9)]

    // MARK: 给画的那边

    /// 这一刻镜头里看到的。
    var shot: OnsenPaint.Shot {
        let size = roster.layout?.size ?? .zero, wide = Double(size.width), high = Double(size.height), view = view, time = roster.time
        var shot = OnsenPaint.Shot(stage: stage, capys: [])
        func inside(_ at: SIMD2<Double>, _ far: Double) -> Bool { at.x > -far && at.x < wide + far && at.y > -far && at.y < high + far }
        for one in ones + roster.parting {
            let dusk: Double = if case .day(let day) = one.home { roster.dusk[day] ?? 0 } else { 0 }
            // 花掉的走了，橘子还在水上漂着。
            if one.act == .gone, one.fruit.place == .afloat {
                let spot = one.fruit.at + view.origin(one.home), seen = shown(one.home)
                if seen > 0.004, inside(spot, 40) { shot.balls += one.fruits(at: spot, origin: view.origin(one.home), seen: seen, dusk: dusk, time: time) }
            }
            for sight in sights(one) {
                guard sight.seen > 0.004, inside(sight.at, 130 * sight.size) else { continue }
                // 露着头的，和脚底下的水一样暗。
                var one = one
                let dim = sight.lift > 0 ? gloom(at: sight.at.x) * sight.lift : dusk
                one.size = sight.size
                let shape = one.drawn(at: sight.at, seen: sight.seen, dusk: dim, time: time)
                shot.balls += one.fruits(at: sight.at, origin: view.origin(one.home), seen: sight.seen, dusk: dim, time: time)
                guard one.float > -44 else { continue }
                shot.capys.append(shape)
                // 身子四周一圈一圈的小波纹。
                let calm = max(1 - simd_length(one.drift) / 200 - one.speed / 160, 0.25)
                shot.rings.append(.init(around: shape.at, half: SIMD2(53, 22) * shape.size, heading: shape.heading, wide: 11 * shape.size, amp: Float(0.30 * calm * sight.seen), beat: Float((time * 2.6 + one.odd * 9).truncatingRemainder(dividingBy: 2 * .pi))))
                // 睡着的，鼻子上一个泡泡，跟着呼吸一大一小。
                if one.mood == .asleep, one.act == .roam, one.rethink <= 0, one.cue == nil, !still {
                    let breath = 0.5 - 0.5 * cos(2 * .pi * 0.2 * (time + one.odd * 20) - 0.8)
                    shot.bubbles.append(.init(at: SIMD2<Float>(sight.at + one.nose + SIMD2(2, -1) * one.size), size: Float((1.6 + 6.4 * breath) * one.size), seen: Float(sight.seen)))
                }
            }
        }
        for place in thresholds {
            for buoy in Self.buoys {
                let at = place.at + (buoy.at + SIMD2(2 * sin(time * 0.6 + buoy.odd * 9), 0)) * place.size
                if inside(at, 30) { shot.balls.append(citrus(at, buoy.odd, place.size, seen: place.seen, dusk: gloom(at: at.x), time)) }
            }
        }
        for yuzu in yuzus {
            let at = yuzu.at + view.origin(.day(yuzu.day)), seen = shown(.day(yuzu.day))
            if seen > 0.004, inside(at, 30) { shot.balls.append(citrus(at, yuzu.odd, zoom, seen: seen, dusk: roster.dusk[yuzu.day] ?? 0, time)) }
        }
        guard !still else { return shot }
        for wave in waves {
            let age = time - wave.born, at = wave.at + view.origin(wave.home), left = 1 - age / Self.lasting.wave, front = (4 + 44 * age) * wave.size
            guard age > 0, left > 0, inside(at, front + 40) else { continue }
            shot.rings.append(.init(at: SIMD2<Float>(at), front: Float(front), wide: Float((6.5 + 4 * age) * wave.size), amp: Float(wave.strong * pow(left, 1.4) * min(age * 12, 1) * shown(wave.home))))
        }
        for foam in foams {
            let age = time - foam.born, at = foam.at + view.origin(foam.home)
            guard inside(at, 60) else { continue }
            shot.foams.append(.init(at: SIMD2<Float>(at), size: Float(foam.size * (1 + 0.8 * age)), seen: Float(foam.strong * eased(1 - age / Self.lasting.foam) * shown(foam.home))))
        }
        shot.puffs = bursts.map { burst in
            .init(at: SIMD2<Float>(burst.at + view.origin(burst.home)), speed: SIMD2<Float>(burst.speed), age: Float(time - burst.born), size: Float(burst.size), seen: Float(shown(burst.home)), odd: Float(burst.odd))
        }
        shot.bubbles += bubbles.map { one in
            let age = time - one.born, end = eased((age - 0.42 - 0.5 * one.odd) / 0.08)
            return .init(at: SIMD2<Float>(one.at + view.origin(one.home)), size: Float(one.size * (1 - exp(-age * 14)) * (1 + 0.3 * end)), seen: Float(shown(one.home) * (1 - end)))
        }
        return shot
    }

    /// 一个柚子，漂着一上一下。
    private func citrus(_ at: SIMD2<Double>, _ odd: Double, _ size: Double, seen: Double, dusk: Double, _ time: Double) -> OnsenPaint.Ball {
        let radius = (7.4 + 2.2 * odd) * size
        var ball = OnsenPaint.Ball(at: SIMD2<Float>(at), high: Float(radius * (0.18 + 0.10 * sin(time * 1.6 + odd * 40))), size: Float(radius))
        ball.lean = SIMD2(Float(0.22 * sin(time * 1.2 + odd * 23)), Float(0.18 * sin(time * 0.9 + odd * 61)))
        (ball.turn, ball.kind, ball.seen, ball.dusk, ball.odd) = (Float(odd * 6 + 0.2 * sin(time * 0.3 + odd)), 1, Float(seen), Float(dusk), Float(odd))
        return ball
    }

    func painter(on device: MTLDevice) async -> ((MTLTexture) -> MTLCommandBuffer?)? {
        guard let paint = await OnsenPaint.make(device) else { return nil }
        return { [weak self] target in self.flatMap { paint.draw($0.shot, to: target) } }
    }
}
