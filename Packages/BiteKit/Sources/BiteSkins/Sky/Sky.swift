import BiteCore
import CoreGraphics
import Foundation
import Metal
import simd

/// 热气球的那片天（`Wild`）：清晨的天空，一份是一只热气球，今天的几只在天上慢慢地飘；往下是一片谷地，存下的都落在那里。
/// 花掉一只，它喷一大口火，升出画面；放回来，再从上面落回来；存下的，自己往下落进谷地。
/// 还没轮到的那天是一片云海，只露出伞顶；轮到时云散开，一只接一只点着火升起来。
///
/// 这里只算球怎么飘、镜头底下看到什么，不管画（`SkyPaint`）；该有哪几只、谁花掉了谁放回了，管账的（`Colony`）会说。
@MainActor final class Sky: Colony {
    var roster = Roster<Balloon>(seed: 0xBA1)
    let trek = 0.6
    nonisolated static let capacity = 60

    /// 一天 `count` 只时球伞的半径，点：少的画得大。按 402 × 874 的屏幕量。
    static func size(of count: Int) -> Double { 35.5 + Double(10 - min(max(count, 3), 10)) * 3.4 }
    /// 同一天的几只有近有远：近的大，远的小，颜色也淡。
    private static let shares = [1.16, 0.80, 1.04, 0.70, 0.94, 1.22, 0.75, 1.0, 0.87, 0.67]
    /// 存放处里 `count` 只时画大几成：少的画得大。
    private static func share(among count: Int) -> Double { 1.42 - 0.50 * eased(Double(min(count, capacity)) / 44) }

    // MARK: 该有哪几只

    func brood(_ count: Int, on day: Day) -> [Balloon] {
        var dice = Dice(state: UInt64(bitPattern: Int64(day.number)) &* 31 &+ UInt64(max(count, 0)))
        let looks = Livery.deal(&dice), sizes = (0..<max(count, 0)).map { Self.size(of: count) * Self.shares[$0 % Self.shares.count] * zoom }
        var made: [Int: Balloon] = [:]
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
            made[slot] = Balloon(home: .day(day), at: best, size: size, look: looks[slot % looks.count], dice: &dice)
        }
        return sizes.indices.compactMap { made[$0] }
    }

    func another(among total: Int) -> Balloon {
        let pad = freePad(), valley = valley
        // 和挨着的几只花样不一样。
        let close = ones.filter { $0.home == .store }.sorted { simd_distance(valley.pads[$0.pad ?? 0], valley.pads[pad]) < simd_distance(valley.pads[$1.pad ?? 0], valley.pads[pad]) }
        let near = Set(close.prefix(4).map(\.look))
        var look = Int(roster.dice.next() * Double(Livery.count))
        while near.contains(look) { look = (look + 5) % Livery.count }
        let size = valley.size(at: valley.pads[pad].y) * Self.share(among: total)
        var one = Balloon(home: .store, at: .zero, size: size, look: look, dice: &roster.dice)
        one.pad = pad
        one.left = roster.dice.between(0, 5)
        // 打开时就有几只升着。
        if !still, !calm, one.odd < 0.24 { (one.aim, one.high) = (one.odd * 7 * size, one.odd * 7 * size) }
        rest(&one)
        return one
    }

    /// 存下的多了少了，慢慢变小变大。
    func arranged() {
        let valley = valley, total = ones.count { $0.home == .store }
        for index in ones.indices where ones[index].home == .store {
            guard let pad = ones[index].pad else { continue }
            roster.ones[index].whole = valley.size(at: valley.pads[pad].y) * Self.share(among: total)
        }
    }

    // MARK: 一只球要做的几件事

    /// 花掉：先坠一下，喷一大口火，越升越快，出了画面就不见了。
    func leave(_ index: Int) {
        roster.ones[index].burn = 2.6
        roster.ones[index].moored = false
    }

    func comeBack(_ index: Int, gone: Bool) {
        let spot = settled(ones[index].den, size: ones[index].whole, on: ones[index].home)
        roster.ones[index].den = spot
        guard gone else { return }
        // 从上面落回来。
        roster.ones[index].size = ones[index].whole
        roster.ones[index].at = SIMD2(spot.x + roster.dice.between(-26, 26), -(Balloon.foot + 0.2) * ones[index].size) - SIMD2(0, origin(ones[index].home).y)
        roster.ones[index].speed = SIMD2(0, 320)
        (roster.ones[index].sway, roster.ones[index].swing, roster.ones[index].fire, roster.ones[index].burn) = (0, 0, 0, 0)
    }

    /// 新来的花样不和天上的重。
    func enter(_ index: Int) {
        let used = Set(ones.indices.filter { $0 != index && ones[$0].home == ones[index].home && ones[$0].act != .gone }.map { ones[$0].look })
        let free = (0..<Livery.count).filter { !used.contains($0) }
        guard used.contains(ones[index].look), !free.isEmpty else { return }
        roster.ones[index].look = free[Int(roster.dice.next() * Double(free.count))]
    }

    func stay(_ index: Int) { roster.ones[index].left = 0 }

    func setOut(_ index: Int, to spot: Balloon?) {
        var one = ones[index]
        defer { roster.ones[index] = one }
        (one.moored, one.cue, one.aim) = (false, nil, 0)
        if let spot {
            (one.goal, one.den, one.whole) = (spot.at, spot.at, spot.size)
            (one.pad, one.high, one.climb, one.slip) = (nil, 0, 0, .zero)
            one.burn = 1.6
        } else {
            let valley = valley, pad = freePad()
            one.pad = pad
            one.whole = valley.size(at: valley.pads[pad].y) * Self.share(among: ones.count { $0.home == .store })
            one.goal = valley.pads[pad] - SIMD2(0, Balloon.foot * one.whole)
            (one.high, one.climb, one.burn) = (0, 0, 0)
        }
    }

    func passBy(_ index: Int, order: Int) {
        guard let layout = roster.layout, let pad = ones[index].pad else { return }
        roster.ones[index].size = Self.size(of: roster.stock?.pages.first?.count ?? 6) * zoom
        roster.ones[index].at = SIMD2(-1.6 * ones[index].size, Double(layout.size.height) * (0.2 + 0.045 * Double(order % 6))) - origin(.store)
        roster.ones[index].goal = valley.pads[pad] - SIMD2(0, Balloon.foot * ones[index].whole)
        roster.ones[index].speed = SIMD2(420, 0)
        (roster.ones[index].act, roster.ones[index].age) = (.travel, -0.08 * Double(order))
    }

    /// 停在云里，没点火。
    func doze(_ index: Int, now: Bool) {
        roster.ones[index].moored = true
        roster.ones[index].den = ones[index].at
        roster.ones[index].cue = nil
        if now { freeze(index) }
    }

    /// 云散了：点着火，升起来一点。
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
        (one.speed, one.sway, one.swing, one.fire, one.burn, one.cue) = (.zero, 0, 0, 0, 0, nil)
        (one.high, one.climb, one.aim, one.slip) = (0, 0, 0, .zero)
        (one.size, one.lit) = (one.whole, one.moored ? 0 : 1)
        if one.home == .store { rest(&one) }
        roster.ones[index] = one
    }

    /// 点了一下。谷地里：从手指那里一圈一圈地传开，轮到谁，谁喷一口火、升起来一下。天上：手指多半是想点它，没点准，吹开一点就好。
    func ripple(at point: SIMD2<Double>, in home: Wild.Home) {
        for index in ones.indices where ones[index].home == home && ones[index].act == .roam {
            let away = ones[index].middle - point, far = simd_length(away)
            if home == .store {
                roster.ones[index].cue = min(ones[index].cue ?? .infinity, far / 420)
            } else if far < 190, far > 1 {
                roster.ones[index].speed += away / far * (1 - far / 190) * 46
                roster.ones[index].swing -= away.x / far * (1 - far / 190) * 0.35
            }
        }
    }

    /// 云还没散：点着火探出来看看，又落回去。
    func refuse(_ index: Int) {
        roster.ones[index].burn = 0.6
        roster.ones[index].speed.y = -44
    }

    /// 手机猛地一晃：吹得都升起来。
    func shaken(_ kick: SIMD2<Double>) {
        for index in ones.indices where ones[index].home == .store && ones[index].act == .roam && ones[index].cue == nil && ones[index].aim < 0.3 * ones[index].size {
            roster.ones[index].cue = roster.dice.between(0, 0.3)
            roster.ones[index].swing -= min(max(kick.x, -1.5), 1.5) * 0.8
        }
    }

    // MARK: 哪里能待

    /// 球伞正中能到的地方：左右整只都在画面里；上面让开刘海；下面吊篮不垂到字下面去，屏幕底下那一截留给露出来的几个伞顶。
    /// 第一次设置、试份数时下半截是按钮，只到板子底边。
    func room(_ size: Double, on home: Wild.Home) -> CGRect {
        guard let layout = roster.layout else { return .zero }
        let page = layout.on(home), top = Double(page.roof) + 1.04 * size + 2, low = Double(page.floor < layout.size.height ? page.floor : page.words.maxY + 12)
        return CGRect(x: size + 5, y: top, width: max(Double(layout.size.width) - 2 * size - 10, 40), height: max(low - Balloon.foot * size - top, 40))
    }

    /// 球伞正中在这几块里的话，伞、吊篮就压着字、压在按钮底下了。
    func bars(_ size: Double, on home: Wild.Home, first: Bool = false) -> [CGRect] {
        blocks(on: home, first: first).map { block in
            CGRect(x: Double(block.minX) - 0.98 * size, y: Double(block.minY) - Balloon.foot * size - 3,
                   width: Double(block.width) + 1.96 * size, height: Double(block.height) + (Balloon.foot + 0.98) * size + 6)
        }
    }

    static func gap(_ at: SIMD2<Double>, _ size: Double, _ mate: SIMD2<Double>, _ other: Double) -> Double { simd_length(Balloon.gap(at, size, mate, other)) }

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

    /// 接着往哪儿飘：随便挑几处，取离别的球最远的。路上要穿过字、按钮的不去。
    private func spot(for index: Int, _ one: Balloon) -> SIMD2<Double> {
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

    // MARK: 谷地

    /// 存放处那一页的下半截：地平线在哪，哪一处的球多大，落脚的几处。
    struct Valley: Equatable {
        /// 地平线离页顶多远；照 402 × 874 的屏幕放大缩小几倍。
        var horizon: Double
        var unit: Double
        var pads: [SIMD2<Double>]

        /// 脚踩在 `y` 那里的球，半径几点：近的大，远的小。
        func size(at y: Double) -> Double { (5 + 0.087 * (y - horizon) / unit) * unit }

        init(size: CGSize, clear: CGRect) {
            unit = min(Double(clear.height) / 330, Double(size.width) / 402 * 1.15)
            horizon = Double(clear.minY) + 18 * unit
            pads = []
            // 头几只落在近处、中间，多了往两边、往远处添：随便挑几百处，每次取离已经落下的最远的，离得够远的里面取最靠中间的。
            var dice = Dice(state: 0x5EED)
            let wide = Double(size.width), far = horizon + 52 * unit, close = max(Double(clear.maxY) - 4, far + 40)
            /// `near` 是离已经落下的最近的有多远，`off` 是离中间有多远。
            var field = (0..<900).map { _ -> (spot: SIMD2<Double>, size: Double, near: Double, off: Double) in
                // 地上一样宽的一条，远的在屏幕上窄：远处的点多挑一些。
                let y = far + (close - far) * pow(dice.next(), 1.35), edge = 0.86 * (5 + 0.087 * (y - horizon) / unit) * unit + 4, x = dice.between(edge, wide - edge)
                return (SIMD2(x, y), (5 + 0.087 * (y - horizon) / unit) * unit, 2.3, 0.55 * hypot(0.8 * (x / (wide * 0.5) - 1), (y - far) / (close - far) - 0.62))
            }
            for _ in 0..<Sky.capacity {
                var best = 0
                for index in field.indices where field[index].near - field[index].off > field[best].near - field[best].off { best = index }
                let (pad, size, _, _) = field[best]
                pads.append(pad)
                for index in field.indices {
                    let wide = size + field[index].size
                    field[index].near = min(field[index].near, hypot((field[index].spot.x - pad.x) / wide, (field[index].spot.y - pad.y) / (1.05 * wide)))
                }
            }
        }
    }

    private var made: (size: CGSize, clear: CGRect, valley: Valley)?
    var valley: Valley {
        let size = roster.layout?.size ?? CGSize(width: 402, height: 874), clear = roster.layout?.clear ?? .zero
        if let made, made.size == size, made.clear == clear { return made.valley }
        let fresh = Valley(size: size, clear: clear.height > 40 ? clear : CGRect(x: 0, y: 200, width: 402, height: 330))
        made = (size, clear, fresh)
        return fresh
    }

    /// 还空着的头一处。
    private func freePad() -> Int {
        let taken = Set(ones.compactMap { $0.home == .store ? $0.pad : nil })
        return (0..<Self.capacity).first { !taken.contains($0) } ?? Int(roster.dice.next() * Double(Self.capacity))
    }

    /// 落在自己那一处：吊篮挨着地，伞跟着风歪。
    private func rest(_ one: inout Balloon) {
        guard let pad = one.pad else { return }
        one.at = valley.pads[pad] + one.slip - SIMD2(sin(one.sway), cos(one.sway)) * (Balloon.foot * one.size) - SIMD2(0, one.high)
        (one.goal, one.den) = (one.at, one.at)
    }

    // MARK: 露头

    /// 镜头在今天时，谷地里近处的几只升上来，伞顶从屏幕底边露出来；镜头往下走，它们慢慢降回谷地。
    static let perches: [Wild.Perch] = [
        .init(x: 13, show: 37, size: 47), .init(x: -58, show: 18, size: 40), .init(x: 83, show: 15, size: 43), .init(x: -109, show: -12, size: 30), .init(x: 133, show: -12, size: 32),
    ]
    static func crown(_ size: Double) -> Double { size }
    /// 近处的先去：降回来时从远处的前面过，不会从谁身后钻出来。
    func eager(_ one: Balloon) -> Double { one.pad.map { valley.pads[$0].y } ?? 0 }
    /// 越近的越靠中间，中间的挡在两边的前面，和谷地里谁挡着谁一样；一左一右的两处照左右分。
    func seats(_ chosen: [Int], in spots: [Int]) -> [Int: Int] {
        var left = chosen.sorted { eager(ones[$0]) > eager(ones[$1]) }, seats: [Int: Int] = [:]
        for ring in [[0], [1, 2], [3, 4]] {
            let open = ring.filter(spots.contains).sorted { Self.perches[$0].x < Self.perches[$1].x }
            for (index, spot) in zip(left.prefix(open.count).sorted { ones[$0].at.x < ones[$1].at.x }, open) { seats[index] = spot }
            left.removeFirst(min(open.count, left.count))
        }
        return seats
    }

    // MARK: 往前走

    func step(_ index: Int) {
        let h = Tempo.step
        var one = ones[index]
        defer { roster.ones[index] = one }
        // 排着队等着走的，还和平时一样飘着。
        guard one.age >= 0 || one.act == .leave else { return }
        one.pause -= h
        one.left -= h
        grow(&one)
        switch one.act {
        case .gone: return
        case .roam: one.home == .store ? tether(&one) : drift(index, &one)
        case .leave where one.age < 0: drift(index, &one)
        case .leave:
            // 坠一下，再越升越快。
            if one.age < 0.28 {
                one.go(SIMD2(0, 34), slack: 0.10, wind: 0, over: h)
            } else {
                one.go(SIMD2(one.odd < 0.5 ? -16 : 16, max(one.speed.y - 640 * zoom * h, -1000)), slack: h, wind: 0, over: h)
            }
            if one.at.y + origin(one.home).y < -(Balloon.foot + 0.1) * one.size || one.age > 3.2 || !sees(one.home) { (one.act, one.seen) = (.gone, 0) }
        case .back:
            one.go(homing(one.at, speed: one.speed, to: one.den, fast: 520, slack: 0.16), slack: 0.16, wind: 0, over: h)
            // 快到了喷一口火，稳住。
            if simd_distance(one.den, one.at) < 90, one.speed.y > 60, one.burn <= 0 { one.burn = 0.7 }
            if landed(one.at, speed: one.speed, on: one.den, within: 6) || one.age > 3.4 {
                one.act = .roam
                (one.goal, one.left, one.pause) = (one.at, roster.dice.between(1, 2.5), 2)
            }
        case .travel:
            one.go(homing(one.at, speed: one.speed, to: one.goal, fast: 980 * zoom, slack: 0.20), slack: 0.20, wind: 0, over: h)
            if one.home == .store {
                // 飞到谷地那边去，越远越小。小下去都在存放处那一段里：在今天这一页上就小下去，看着像漏了气。
                if one.at.y > -20 { one.size += (one.whole - one.size) * min(h / 0.34, 1) }
                if simd_distance(one.goal, one.at) < 170, one.speed.y > 80, one.burn <= 0 { one.burn = 0.8 }
            } else {
                one.size += (one.whole - one.size) * min(h / 0.2, 1)
            }
            guard landed(one.at, speed: one.speed, on: one.goal, within: 6) || one.age > 3.4 else { break }
            one.act = .roam
            if one.home == .store, let pad = one.pad {
                one.slip = one.foot - valley.pads[pad]
                (one.left, one.high) = (roster.dice.between(3, 8), 0)
            } else {
                (one.goal, one.left) = (one.at, roster.dice.between(0.5, 2))
            }
        }
        one.breathe(over: h)
    }

    /// 天上的：慢慢往 `goal` 飘，一上一下；要往上去，就喷一口火。
    private func drift(_ index: Int, _ one: inout Balloon) {
        let h = Tempo.step, beat = roster.time * 2 * .pi / (5.6 + 2 * one.odd) + one.odd * 40
        var want = SIMD2(0, 3.4 * cos(beat)), slack = 1.0
        if let cue = one.cue {
            one.cue = cue > h ? cue - h : nil
            if one.cue == nil {
                // 轮到了：点着火，从云里升起来。
                (one.moored, one.burn, one.pause) = (false, 1.0, 3)
                one.speed.y = -34
                (one.goal, one.left) = (one.at - SIMD2(0, 0.35 * one.size), 2.4)
            }
        }
        if one.moored || roster.calm {
            // 停在云里；UI 测试时也都待在原处。
            let away = one.den - one.at
            want += away * min(24 / max(simd_length(away), 1), 0.9)
        } else if pressed(one) {
            // 手指按着：停下来，火苗点着。
            (want, slack) = (.zero, 0.25)
            one.burn = max(one.burn, 0.12)
        } else {
            if one.left <= 0 || simd_distance(one.goal, one.at) < 9 {
                one.goal = spot(for: index, one)
                one.left = roster.dice.between(12, 24)
                one.cruise = roster.dice.between(8, 15) * (0.6 + one.size / 90)
            }
            let away = one.goal - one.at, far = simd_length(away)
            want += away / max(far, 1) * one.cruise * min(far / 26, 1)
            want += elbow(index, one)
            let room = room(one.size, on: one.home), bars = bars(one.size, on: one.home), here = CGPoint(x: one.at.x, y: one.at.y)
            if bars.contains(where: { $0.contains(here) }) {
                // 按钮刚出来，正挡在它底下：让到最近的空地方。
                let out = settled(one.at, size: one.size, on: one.home) - one.at, far = simd_length(out)
                want = out / max(far, 0.5) * min(70, 24 + 2 * far)
                slack = 0.35
                if far > 24 { (one.goal, one.left) = (one.at + out * 1.1, 4) }
            }
            // 出了边，慢慢推回来。
            want.x += 2.2 * (min(max(one.at.x, Double(room.minX)), Double(room.maxX)) - one.at.x)
            want.y += 2.2 * (min(max(one.at.y, Double(room.minY)), Double(room.maxY)) - one.at.y)
            if one.burn <= 0, one.pause <= 0 {
                // 往上去的喷得勤；别的隔一阵也喷一小口，不然就慢慢掉下去了。
                let up = want.y < -4
                one.burn = up ? roster.dice.between(0.6, 1.3) : roster.dice.between(0.3, 0.6)
                one.pause = one.burn + (up ? roster.dice.between(1.6, 3) : roster.dice.between(5, 11))
            }
            // 有火才升得快，没火升不动。
            if want.y < 0 { want.y *= 0.55 + 0.95 * one.fire }
        }
        one.go(want, slack: slack, wind: 0.016 * sin(beat * 1.7), over: h)
    }

    /// 挨得太近的互相让开，每秒几点。
    private func elbow(_ index: Int, _ one: Balloon) -> SIMD2<Double> {
        var push = SIMD2<Double>.zero
        for other in ones.indices where other != index && ones[other].home == one.home && ones[other].alive {
            let gap = Balloon.gap(one.at, one.size, ones[other].at, ones[other].size), far = simd_length(gap)
            if far < 1.3, far > 0.001 { push += gap / far * (1.3 - far) * 64 }
        }
        return push
    }

    /// 落在谷地里的：吊篮挨着地，伞跟着风晃；时不时有一只系着绳子升起来一会儿。
    private func tether(_ one: inout Balloon) {
        let h = Tempo.step
        if let cue = one.cue {
            one.cue = cue > h ? cue - h : nil
            if one.cue == nil {
                one.burn = roster.dice.between(0.9, 1.3)
                (one.aim, one.left) = (roster.dice.between(0.8, 1.3) * one.size, roster.dice.between(1.2, 1.8))
                one.climb = max(one.climb, 26)
            }
        }
        // 露着头的不自己往上升：在哪由手指说了算，回来时吊篮正好挨着地。
        if lift(one) > 0 { (one.aim, one.left) = (0, max(one.left, 1)) }
        if one.left <= 0 {
            if one.aim > 0 {
                (one.aim, one.left) = (0, roster.dice.between(4, 12))
            } else if !roster.calm, roster.dice.next() < 0.5 {
                (one.aim, one.left) = (roster.dice.between(0.6, 2.2) * one.size, roster.dice.between(5, 10))
            } else {
                one.left = roster.dice.between(2, 6)
            }
        }
        let far = one.aim - one.high
        if far > 0.25 * one.size, one.burn <= 0, one.pause <= 0 { (one.burn, one.pause) = (roster.dice.between(0.5, 1.0), roster.dice.between(1.4, 2.4)) }
        let want = far > 0 ? min(far * 1.6, 30 * zoom) : max(far * 1.4, -20 * zoom)
        one.climb += (want - one.climb) * min(h / 0.30, 1)
        one.high += one.climb * h
        if one.high <= 0 {
            // 轻轻碰一下地，伞跟着晃一晃。
            if one.climb < -4 { one.swing += (one.odd - 0.5) * 0.02 * -one.climb }
            (one.high, one.climb) = (0, max(one.climb, 0))
        }
        // 露头的跟着镜头走：升上去要一直喷火，快落地了也喷一口稳住；走得急，吊篮拖在后面。
        let flow = one.peek.flow, push = (flow.x - one.speed.x) / h
        one.speed = flow
        if flow.y < -70 || flow.y > 90 && lift(one) < 0.35 { one.burn = max(one.burn, 0.1) }
        // 刚落下时不在正中，慢慢挪过去；存下的多了少了，慢慢变小变大。
        one.slip *= 1 - h / 0.5
        one.size += (one.whole - one.size) * min(h / 0.6, 1)
        // 风一阵阵从左往右扫过谷地，伞往右边歪，吊篮就在左边；手机往哪边歪，就往哪边吹。
        let foot = one.pad.map { valley.pads[$0].x } ?? one.at.x, gust = 0.026 + 0.034 * sin(roster.time * 0.9 - foot * 0.016) + 0.012 * sin(roster.time * 1.9 + one.odd * 40)
        let blown = roster.sense.downhill.x * 0.55
        one.rock(push, wind: -(gust + min(max(blown, -0.42), 0.42)), over: h)
        // 挨着屏幕边的，再大的风也不歪出去。
        let wide = Double(roster.layout?.size.width ?? 402), reach = Balloon.foot * one.size, inside = 0.6 * one.size
        let lean = min(max(one.sway, asin(min(max((foot + one.slip.x - wide + inside) / reach, -1), 1))), asin(min(max((foot + one.slip.x - inside) / reach, -1), 1)))
        if lean != one.sway { (one.sway, one.swing) = (lean, 0) }
        rest(&one)
    }

    /// 今天那一页底下停着的几朵云，球就从它们前面升上来：离那一页底边的正中多远，多大，哪一朵。
    private static let bank: [(x: Double, y: Double, size: Double, odd: Double)] = [(-76, -4, 1.45, 0.13), (80, -2, 1.4, 0.61), (4, -13, 1.95, 0.37)]

    // MARK: 给画的那边

    /// 这一刻镜头里看到的。
    var shot: SkyPaint.Shot {
        let size = roster.layout?.size ?? .zero, wide = Double(size.width), high = Double(size.height), valley = valley, corner = origin(.store)
        let cast = (ones.filter { $0.act != .gone || $0.seen > 0 } + roster.parting).sorted { ($0.home == .store ? 1 : 0, $0.near) < ($1.home == .store ? 1 : 0, $1.near) }
        let fleet = cast.flatMap { one in
            sights(one).compactMap { sight -> SkyPaint.Basket? in
                let at = sight.at, far = 2.4 * sight.size
                guard sight.seen > 0.004, at.x > -far, at.x < wide + far, at.y > -far, at.y < high + far else { return nil }
                var basket = SkyPaint.Basket(at: SIMD2<Float>(at), size: Float(sight.size), sway: Float(one.sway), yaw: Float(one.yaw), look: Int32(one.look))
                (basket.fire, basket.lit, basket.seen, basket.odd) = (Float(one.fire), Float(one.lit), Float(sight.seen), Float(one.odd))
                /// 天上的，小的远，淡一点。
                let haze = 0.42 * min(max((44 * zoom - sight.size) / (44 * zoom), 0), 1)
                if one.home == .store {
                    // 从今天往下去的，一路上慢慢地从平着看变成从上往下看；露着头的也是。
                    let foot = one.foot.y, deep = (foot - valley.horizon) / valley.unit, down = 1 - sight.lift
                    basket.tilt = Float((deep < 0 ? 0.03 + 0.07 * eased((foot + 200) / (valley.horizon + 200)) : 0.10 + 0.30 * min(deep / 330, 1)) * down + 0.12 * sight.lift)
                    // 地上的，落脚的地方离地平线越近越淡。往下飞的，从天上那样慢慢变过来；照它这会儿飞到哪算的话，经过地平线时谁都要先淡掉一下。
                    let deepest = max((one.pad.map { valley.pads[$0].y } ?? foot) - valley.horizon, 0) / valley.unit, land = 0.55 * exp(-deepest / 60)
                    basket.fog = Float((one.act == .travel ? haze + (land - haze) * eased(1.6 * foot / valley.horizon - 0.6) : land) * down)
                    basket.ground = Float(one.act == .roam && !(lens.flat && sight.lift > 0) ? foot + corner.y : -9999)
                } else {
                    basket.tilt = Float(-0.07 + 0.10 * one.at.y / max(high, 1))
                    basket.fog = Float(haze)
                    if case .day(let day) = one.home { basket.cloud = Float(roster.dusk[day] ?? 0) }
                }
                return basket
            }
        }
        let sides = horizon
        // 点一下天，冒出一小朵云。谷地里有球应着，不用。
        let puffs = roster.rings.filter { $0.home != .store }.map { ring in
            SkyPaint.Puff(at: SIMD2<Float>(ring.at + origin(ring.home)), age: Float(roster.time - ring.born), size: 1, odd: Float((ring.at.x * 0.013 + ring.at.y * 0.007).truncatingRemainder(dividingBy: 1)))
        }
        let banks = thresholds.flatMap { place in
            Self.bank.map { SkyPaint.Puff(at: SIMD2<Float>(place.at + SIMD2($0.x, $0.y) * place.size), age: 0.5, size: Float($0.size * place.size), seen: Float(place.seen), odd: Float($0.odd)) }
        }
        return SkyPaint.Shot(size: size, scroll: scroll, horizon: valley.horizon, unit: valley.unit, dusk: sides.dusk, turned: sides.turned, first: sides.first, fold: lens.flat ? lens.rise : nil,
                             time: roster.time, night: night, fleet: fleet, puffs: puffs, banks: banks)
    }

    func painter(on device: MTLDevice) async -> ((MTLTexture) -> MTLCommandBuffer?)? {
        guard let paint = await SkyPaint.make(device) else { return nil }
        return { [weak self] target in self.flatMap { paint.draw($0.shot, to: target) } }
    }
}
