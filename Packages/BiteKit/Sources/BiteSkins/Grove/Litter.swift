import BiteCore
import CoreGraphics
import Foundation
import simd

/// 落叶地上单独的一片片叶子，盖在画好的那一层上面。平时躺着；谁走过就拱到一边；滚过去、跳起来就扬到半空，荡来荡去地再落下。树上也隔一会儿飘下来一片。
struct Litter {
    struct Leaf {
        var home: Wild.Home
        /// 正下方的地，那一页的坐标；离地多高，点。
        var at: SIMD2<Double>
        var high = 0.0
        /// 在地上往哪边挪（地上的方向），往上多快，每秒几点。
        var run = SIMD2<Double>.zero
        var up = 0.0
        /// 平着转到哪；往 `axis` 那边斜了多少，躺着时斜多少；转得多快。
        var yaw: Double
        var axis: Double
        var lean: Double
        var flat: Double
        var whirl = 0.0
        var flip = 0.0
        var size: Double
        var bend: Double
        var tone: Double
        var odd: Double
        /// 还有多久化进地里。一直在那儿的是无穷。
        var left = Double.infinity

        init(_ home: Wild.Home, _ at: SIMD2<Double>, _ dice: inout Dice) {
            (self.home, self.at) = (home, at)
            (yaw, axis, flat, size) = (dice.between(0, 2 * .pi), dice.between(0, 2 * .pi), dice.between(-0.20, 0.20), dice.between(11.5, 16.5))
            (bend, tone, odd, lean) = (dice.between(-0.75, 0.75), dice.next(), dice.next(), 0)
            lean = flat
        }

        var aloft: Bool { high > 0 || up > 0 }
        /// 有多实：快没了的时候慢慢化进地里。
        var seen: Double { min(left / 1.6, 1) }
        var turn: simd_quatf {
            let q = simd_quatd(angle: yaw, axis: SIMD3(0, 0, 1)) * simd_quatd(angle: lean, axis: SIMD3(cos(axis), sin(axis), 0))
            return simd_quatf(ix: Float(q.imag.x), iy: Float(q.imag.y), iz: Float(q.imag.z), r: Float(q.real))
        }

        /// 画出来的样子：正下方的地在屏幕上 `point`，有 `seen` 那么实，那天有多黑。
        func drawn(at point: SIMD2<Double>, seen: Double, dusk: Double) -> GrovePaint.Leaf {
            .init(at: SIMD2<Float>(point), high: Float(high), size: Float(size), turn: turn, bend: Float(bend), tone: Float(tone), seen: Float(self.seen * seen), dusk: Float(dusk))
        }
    }

    private(set) var leaves: [Leaf] = []
    /// 撒好了的几页。
    private var sown: Set<Wild.Home> = []
    /// 临时扬起来的最多几片。
    private static let most = 130

    /// 这几页都撒上叶子，别的收起来。`plan` 给回那一页多大、哪几块少撒一点。
    mutating func sow(_ homes: Set<Wild.Home>, size: CGSize, bare: (Wild.Home) -> [CGRect]) {
        guard homes != sown else { return }
        leaves.removeAll { !homes.contains($0.home) }
        for home in homes.subtracting(sown) {
            let seed: Int = if case .day(let day) = home { day.number } else { 7 }
            var dice = Dice(state: UInt64(bitPattern: Int64(seed)) &* 131 &+ 9)
            let bare = bare(home)
            for _ in 0..<96 {
                let at = SIMD2(dice.between(-6, Double(size.width) + 6), dice.between(20, Double(size.height)))
                if bare.contains(where: { $0.contains(CGPoint(x: at.x, y: at.y)) }), dice.next() < 0.72 { continue }
                leaves.append(Leaf(home, at, &dice))
            }
        }
        sown = homes
    }

    /// 扬起来：`at` 四周 `far` 点以内躺着的，再添 `more` 片新的。`power` 是往上多快，每秒几点。
    mutating func burst(_ home: Wild.Home, _ at: SIMD2<Double>, far: Double, power: Double, more: Int, along: SIMD2<Double> = .zero, _ dice: inout Dice) {
        for index in leaves.indices where leaves[index].home == home && leaves[index].high < 30 {
            let away = Ewe.ground(leaves[index].at - at), near = 1 - simd_length(away) / far
            guard near > 0 else { continue }
            leaves[index].fling(way: simd_length(away) > 0.1 ? simd_normalize(away) : .zero, power * (0.35 + 0.65 * near), along: along, &dice)
        }
        let spare = Self.most - leaves.count { $0.left < .infinity }
        for _ in 0..<max(min(more, spare), 0) {
            let turn = dice.between(0, 2 * .pi), way = SIMD2(cos(turn), sin(turn))
            var leaf = Leaf(home, at + Ewe.screen(way * dice.between(0, 0.45) * far), &dice)
            leaf.left = dice.between(3.5, 8)
            leaf.fling(way: way, power, along: along, &dice)
            leaves.append(leaf)
        }
    }

    /// 树上飘下来一片：从屏幕上面进来，落在 `at`。
    mutating func shed(_ home: Wild.Home, onto at: SIMD2<Double>, _ dice: inout Dice) {
        var leaf = Leaf(home, at, &dice)
        (leaf.high, leaf.left, leaf.whirl) = ((at.y + 40) / Ewe.upright, 60, dice.between(-1, 1))
        leaves.append(leaf)
    }
    /// 正从树上往下飘的有几片。
    var falling: Int { leaves.count { $0.high > 60 } }

    /// 放一片盖着刺猬的叶子到半空：醒的那一下，叶子从它身上飞起来。
    mutating func toss(_ leaf: Leaf) { leaves.append(leaf) }

    /// 走一小步。`hogs` 是看得见的刺猬。
    mutating func step(_ hogs: [Hedgehog], time: Double, _ dice: inout Dice) {
        let h = Tempo.step
        leaves.removeAll { $0.left <= 0 }
        for index in leaves.indices {
            leaves[index].left -= h
            if leaves[index].high < 14 {
                for hog in hogs where hog.home == leaves[index].home {
                    let gap = leaves[index].at - hog.at, near = 60 * hog.size
                    guard abs(gap.x) < near, abs(gap.y) < near, hog.lift * hog.size < 12 else { continue }
                    let (far, way) = hog.bump(Ewe.ground(gap) / hog.size), deep = Hedgehog.hull.wide - far
                    guard deep > 0 else { continue }
                    if hog.speed > 190, !leaves[index].aloft {
                        // 滚着碾过去：扬起来。
                        leaves[index].fling(way: way, hog.speed * hog.size * 0.42, along: hog.run * hog.size * 0.30, &dice)
                    } else {
                        // 走过去：拱到一边。
                        leaves[index].at += Ewe.screen(way) * deep * hog.size * min(h / 0.06, 1)
                        leaves[index].yaw += deep * 0.05 * (leaves[index].odd - 0.5)
                        leaves[index].lean += (leaves[index].flat + 0.35 * (leaves[index].odd - 0.5) - leaves[index].lean) * 0.2
                    }
                }
            }
            leaves[index].fly(time, over: h)
        }
    }
}

extension Litter.Leaf {
    /// 往上一扬，翻着跟头。
    fileprivate mutating func fling(way: SIMD2<Double>, _ power: Double, along: SIMD2<Double>, _ dice: inout Dice) {
        up = max(up, power * dice.between(0.55, 1.15))
        run = way * power * dice.between(0.15, 0.5) + along * dice.between(0.4, 1.1)
        (flip, whirl) = (dice.between(6, 16) * (dice.next() < 0.5 ? 1 : -1), dice.between(-5, 5))
    }

    /// 在半空：掉到一定快就不再快了，一荡一荡地飘；落到地上，摊平。
    fileprivate mutating func fly(_ time: Double, over h: Double) {
        guard aloft else {
            guard run != .zero || abs(lean - flat) > 0.002 else { return }
            run *= exp(-9 * h)
            if simd_length(run) < 1 { run = .zero }
            at += Ewe.screen(run) * h
            // 翻过去的就背朝上躺着。
            let rest = flat + ((lean - flat) / .pi).rounded() * .pi
            lean += (rest - lean) * min(h / 0.10, 1)
            return
        }
        let fall = -(58 + 34 * odd), swing = sin(time * (2.6 + 1.5 * odd) + odd * 40)
        up -= 620 * h
        if up < fall { up += (fall - up) * min(h / 0.07, 1) }
        run += (SIMD2(cos(axis + yaw), sin(axis + yaw)) * swing * 95 - run * 1.9) * h
        at += Ewe.screen(run) * h
        high += up * h
        flip *= exp(-1.5 * h)
        whirl *= exp(-0.5 * h)
        lean += flip * h
        yaw += whirl * h
        // 翻得慢下来以后，跟着荡：往哪边荡就往哪边斜。
        if abs(flip) < 3 {
            let want = 0.8 * swing + ((lean - 0.8 * swing) / .pi).rounded() * .pi
            lean += (want - lean) * min(h * 4, 1)
        }
        if high <= 0 { (high, up, flip, whirl, run) = (0, 0, 0, 0, run * 0.25) }
    }
}
