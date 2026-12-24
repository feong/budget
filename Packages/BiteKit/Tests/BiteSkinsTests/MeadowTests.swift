import BiteCore
import CoreGraphics
import Foundation
import Metal
import simd
import Testing
@testable import BiteSkins

/// 小羊那片草地：羊怎么走，花掉、放回、存下、取回时去哪，天没亮时怎么睡。
@MainActor struct MeadowTests {
    static let today = Day(2026, 12, 24), tomorrow = today + 1
    static let size = CGSize(width: 402, height: 874)
    static let words = CGRect(x: 90, y: 560, width: 222, height: 130)
    /// 数字右边的回退、右上角的「提前存下」。
    static let signs = [CGRect(x: 321, y: 588, width: 48, height: 48), CGRect(x: 272, y: 105, width: 130, height: 36)]
    /// 花完以后那一排标签的地方。
    static let strip = CGRect(x: 0, y: 725, width: 402, height: 34)

    /// 屏幕上的钟：一帧一帧往前走。
    @MainActor final class Watch {
        var now = 0.0
        func run(_ meadow: Meadow, _ seconds: Double, each: () -> Void = {}) {
            let end = now + seconds
            while now < end {
                now += 1 / 60
                meadow.advance(to: now)
                each()
            }
        }
    }

    static func layout(tags shown: Bool = false) -> Wild.Layout {
        .init(size: size, leaf: CGPoint(x: 201, y: 340), leafRadius: 165, words: words, signs: signs + (shown ? [strip] : []), later: [strip],
              clear: CGRect(x: 0, y: 200, width: 402, height: 330), floor: size.height)
    }

    static func stock(count: Int = 6, gone: Set<Int> = [], stowed: Bool = false, stored: Int = 0, tomorrow closed: Bool = true) -> Wild.Stock {
        .init(pages: [.init(day: today, count: count, gone: gone, stowed: stowed), .init(day: tomorrow, count: count, gone: [], closed: closed)], stored: stored)
    }

    static func meadow(count: Int = 6, gone: Set<Int> = [], stored: Int = 0) -> Meadow {
        let meadow = Meadow()
        meadow.arrange(layout())
        meadow.lens.along = Double(today.number)
        meadow.fill(stock(count: count, gone: gone, stored: stored))
        return meadow
    }

    /// 某一页上，还能花的（存放处里是存下的）几只。
    static func sheep(_ meadow: Meadow, _ home: Wild.Home = .day(today)) -> [Ewe] { meadow.flock.filter { $0.home == home && $0.alive } }

    /// 身子在画面上占的一块：不算头和腿。
    static func body(_ one: Ewe) -> CGRect {
        CGRect(x: one.middle.x - 20 * one.size, y: one.middle.y - 14 * one.size, width: 40 * one.size, height: 28 * one.size)
    }

    /// 前面有没有哪只把它挡住了大半：看不清，也点不着。
    static func hidden(_ one: Ewe, in flock: [Ewe]) -> Bool {
        let mine = body(one)
        return flock.contains { other in
            let shared = body(other).intersection(mine)
            return other.at.y > one.at.y && shared.width * shared.height > 0.45 * mine.width * mine.height
        }
    }

    // MARK: 平时

    @Test(arguments: [3, 6, 10]) func wandersAllOverThePage(count: Int) {
        let meadow = Self.meadow(count: count), watch = Watch()
        var cells = Set<Int>(), looks = 0.0, onWords = 0.0, onSigns = 0.0, onClump = 0.0, hidden = 0.0
        #expect(Self.sheep(meadow).count == count)
        for _ in 0..<360 {
            watch.run(meadow, 0.5)
            looks += Double(count)
            let flock = Self.sheep(meadow)
            for one in flock {
                let middle = CGPoint(x: one.middle.x, y: one.middle.y)
                cells.insert(Int(one.at.x / 402 * 4) * 10 + Int(one.at.y / 874 * 8))
                if Self.words.contains(middle) { onWords += 1 }
                if Self.signs.contains(where: { $0.contains(middle) }) { onSigns += 1 }
                if one.at.y > 874 - Wild.gate.height / 2, abs(one.at.x - 201) < Wild.gate.width / 2 { onClump += 1 }
                if Self.hidden(one, in: flock) { hidden += 1 }
                // 身子一直在画面里，手指点得到。
                #expect(middle.x > 20 && middle.x < 382 && middle.y > 40 && middle.y < 840, "\(middle)")
            }
        }
        // 三分钟里，画面分成 32 格，除了最上面、最下面和数字那几格，差不多都去过。换着日子跑 24 遍，3 只的去过 19 到 26 格，6 只以上的 21 格往上。
        #expect(cells.count >= (count < 6 ? 18 : 21), "\(cells.count)")
        // 不压着数字，不躲在按钮底下，不踩那丛高草，也不会谁把谁挡住。
        #expect(onWords / looks < 0.01 && onSigns / looks < 0.01 && onClump / looks < 0.01 && hidden / looks < 0.02, "\(onWords / looks) \(onSigns / looks) \(onClump / looks) \(hidden / looks)")
    }

    /// 从字底下让开时，要去的那条窄缝里正好有别的羊走过来，也不会在字底下一直绕圈。挑的是以前真的绕了十来秒的两天。
    @Test(arguments: [10, 12]) func neverCirclesUnderTheText(later: Int) {
        let meadow = Meadow(), day = Self.today + later, watch = Watch()
        meadow.arrange(Self.layout())
        meadow.lens.along = Double(day.number)
        meadow.fill(.init(pages: [.init(day: day, count: 9, gone: []), .init(day: day + 1, count: 9, gone: [], closed: true)], stored: 0))
        var under: [Int: Double] = [:], longest = 0.0
        for _ in 0..<1800 {
            watch.run(meadow, 0.1)
            for one in Self.sheep(meadow, .day(day)) {
                guard let slot = one.tag?.slot else { continue }
                under[slot] = Self.words.contains(CGPoint(x: one.middle.x, y: one.middle.y)) ? under[slot, default: 0] + 0.1 : 0
                longest = max(longest, under[slot]!)
            }
        }
        #expect(longest < 4, "\(longest)")
    }

    /// 一直在活动：什么时候看都有一半以上正走着，没有哪一只站着发呆超过几秒。
    @Test(arguments: [3, 6, 10]) func isAlwaysOnTheMove(count: Int) {
        let meadow = Self.meadow(count: count), watch = Watch()
        var busy = 0.0, looks = 0.0, since = [Double](repeating: 0, count: count), longest = 0.0, before = Self.sheep(meadow)
        watch.run(meadow, 1)
        watch.run(meadow, 90) {
            let flock = Self.sheep(meadow), walking = flock.filter { $0.speed > 5 || $0.aloft }
            looks += 1
            busy += Double(walking.count) / Double(count)
            #expect(walking.count * 2 >= count, "\(watch.now)")
            for (index, one) in flock.enumerated() {
                if one.speed > 5 || one.aloft { since[index] = watch.now }
                longest = max(longest, watch.now - max(since[index], 1))
                // 站着的也没闲着：头、身子、耳朵、尾巴，总有一处和上一帧不一样。
                let was = before[index].drawn(at: .zero, seen: 1, time: watch.now - 1.0 / 60), now = one.drawn(at: .zero, seen: 1, time: watch.now)
                #expect(was.nod != now.nod || was.turn != now.turn || was.puff != now.puff || was.ears != now.ears || was.wag != now.wag)
            }
            before = flock
        }
        #expect(busy / looks > 0.7, "\(busy / looks)")
        #expect(longest < 8, "\(longest)")
    }

    @Test(arguments: [3, 6, 10]) func movesWithoutJumps(count: Int) {
        let meadow = Self.meadow(count: count), watch = Watch()
        var last = Self.sheep(meadow), cut = 0.0, looks = 0.0
        watch.run(meadow, 60) {
            let now = Self.sheep(meadow)
            for (a, b) in zip(last, now) {
                #expect(simd_distance(a.at, b.at) * 60 < 90 * b.size, "跳了一下")
                #expect(abs(b.heading - a.heading) * 60 < 6, "转得太急")
                // 鼻子、屁股不伸到隔壁那天去，头不会被屏幕的边切掉。转身的那一下擦着边算不了什么。
                for along in [33.0, -23] {
                    let x = b.at.x + cos(b.heading + (along > 0 ? b.turn.value : 0)) * along * b.size
                    #expect(x > -20 && x < 422, "\(x)")
                    looks += 1
                    if x < -3 || x > 405 { cut += 1 }
                }
            }
            last = now
        }
        #expect(cut / looks < 0.005, "\(cut / looks)")
    }

    /// 刚打开时不把羊摆在会出来标签的地方：减弱动态效果时羊不动，盖住了就点不到。标签出来几秒以后，几乎没有谁在底下。
    @Test func keepsClearOfTheTags() {
        for count in 3...10 {
            for ahead in 0..<12 {
                let meadow = Meadow(), day = Self.today + ahead
                meadow.arrange(Self.layout())
                meadow.lens.along = Double(day.number)
                meadow.fill(.init(pages: [.init(day: day, count: count, gone: [])], stored: 0))
                for one in meadow.flock { #expect(!Self.strip.insetBy(dx: 0, dy: -4).contains(CGPoint(x: one.middle.x, y: one.middle.y)), "\(count) \(ahead) \(one.middle)") }
            }
        }
        var under = 0.0, looks = 0.0
        for count in 3...10 {
            let meadow = Self.meadow(count: count), watch = Watch()
            watch.run(meadow, 20)
            meadow.arrange(Self.layout(tags: true))
            watch.run(meadow, 5)
            watch.run(meadow, 20) {
                looks += Double(count)
                under += Double(Self.sheep(meadow).count { Self.strip.contains(CGPoint(x: $0.middle.x, y: $0.middle.y)) })
            }
        }
        #expect(under / looks < 0.02, "\(under / looks)")
    }

    @Test(arguments: [5, 30, 60]) func storedSheepStayInTheOpen(stored: Int) {
        let meadow = Self.meadow(stored: stored), watch = Watch()
        meadow.lens.rise = 1
        var busy = 0.0, hidden = 0.0
        for _ in 0..<60 {
            watch.run(meadow, 0.5)
            let flock = Self.sheep(meadow, .store)
            #expect(flock.count == stored)
            busy += Double(flock.count { $0.speed > 5 || $0.aloft }) / Double(stored) / 60
            hidden += Double(flock.count { Self.hidden($0, in: flock) }) / Double(stored) / 60
            // 都在空着的那一块里，不挡着上面的数字、下面的字。
            for one in flock { #expect(one.middle.y - 14 * one.size > 195 && one.at.y < 540 && one.middle.x > 5 && one.middle.x < 397, "\(one.at)") }
        }
        #expect(busy > 0.6 && hidden < 0.03, "\(busy) \(hidden)")
    }

    @Test func storeNeverOverflows() {
        let meadow = Self.meadow(stored: 500), watch = Watch()
        #expect(Self.sheep(meadow, .store).count == Meadow.capacity)
        // 存得多画得小；少了慢慢又大回来。
        #expect(Meadow.kept(60, in: Self.size) < Meadow.kept(5, in: Self.size))
        meadow.lens.rise = 1
        watch.run(meadow, 2)
        meadow.fill(Self.stock(stored: 3))
        #expect(Self.sheep(meadow, .store).count == 3)
        watch.run(meadow, 5)
        #expect(Self.sheep(meadow, .store).allSatisfy { abs($0.size - Meadow.kept(3, in: Self.size)) < 0.01 })
    }

    @Test func fewerPortionsMeanBiggerSheep() {
        #expect((3..<10).allSatisfy { Meadow.size(of: $0, in: Self.size) > Meadow.size(of: $0 + 1, in: Self.size) })
        // 正看着的时候改份数，多的几只从边上跑进来，原来的慢慢变小。
        let meadow = Self.meadow(count: 3), watch = Watch()
        meadow.fill(Self.stock(count: 8))
        #expect(Self.sheep(meadow).count == 8)
        watch.run(meadow, 4)
        #expect(Self.sheep(meadow).count == 8)
        #expect(Self.sheep(meadow).allSatisfy { abs($0.size / Meadow.size(of: 8, in: Self.size) - 1) < 0.01 })
    }

    // MARK: 花掉、放回

    @Test func spentSheepRunsOffAndComesBack() throws {
        let meadow = Self.meadow(), watch = Watch()
        watch.run(meadow, 2)
        let home = try #require(meadow.flock.first { $0.tag?.slot == 2 }).at
        meadow.fill(Self.stock(gone: [2]))
        // 一花掉就点不到了；先一跃而起，两三秒里跑出画面。
        #expect(Self.sheep(meadow).count == 5 && meadow.place(of: 2, on: Self.today) == nil)
        var highest = 0.0
        watch.run(meadow, 1) { highest = max(highest, meadow.flock.first { $0.tag?.slot == 2 }?.lift ?? 0) }
        #expect(highest > 15, "\(highest)")
        watch.run(meadow, 2.4)
        let gone = try #require(meadow.flock.first { $0.tag?.slot == 2 })
        #expect(gone.act == .gone && gone.seen == 0)
        // 放回来：从那边跑回原来站的地方。
        meadow.fill(Self.stock())
        #expect(Self.sheep(meadow).count == 6)
        // 量的是它跑到、停下的那一刻，接着它又到处走了。
        var landed: SIMD2<Double>?
        watch.run(meadow, 3.2) {
            guard landed == nil, let now = meadow.flock.first(where: { $0.tag?.slot == 2 }), now.act == .roam else { return }
            landed = now.at
        }
        let back = try #require(meadow.flock.first { $0.tag?.slot == 2 }), there = try #require(landed)
        #expect(back.act == .roam && back.seen == 1)
        #expect(simd_distance(there, home) < 30, "\(there) \(home)")
    }

    /// 刚跑两步就后悔了：不等它跑出去，掉头就回来，中间不闪一下。
    @Test func aSheepCanTurnBackHalfway() throws {
        let meadow = Self.meadow(), watch = Watch()
        watch.run(meadow, 2)
        meadow.fill(Self.stock(gone: [0]))
        watch.run(meadow, 0.45)
        var last = try #require(meadow.flock.first { $0.tag?.slot == 0 })
        #expect(last.act == .bolt)
        meadow.fill(Self.stock())
        watch.run(meadow, 3.2) {
            guard let now = meadow.flock.first(where: { $0.tag?.slot == 0 }) else { return }
            #expect(simd_distance(now.at, last.at) < 10 && now.seen == 1)
            last = now
        }
        #expect(last.act == .roam)
    }

    // MARK: 手指

    @Test func touchFindsTheSheepUnderTheFinger() throws {
        let meadow = Self.meadow(count: 3), watch = Watch()
        watch.run(meadow, 3)
        for slot in 0..<3 {
            let place = try #require(meadow.place(of: slot, on: Self.today))
            #expect(meadow.touch(place, on: Self.today) == slot)
        }
        // 离哪只都远的草地上什么都没有；花掉的也点不到。
        let spots = (0..<400).map { SIMD2(Double($0 % 20) * 20, Double($0 / 20) * 40) }
        let empty = try #require(spots.first { spot in Self.sheep(meadow).allSatisfy { $0.reach(to: spot) > 1.6 } })
        #expect(meadow.touch(CGPoint(x: empty.x, y: empty.y), on: Self.today) == nil)
        let place = try #require(meadow.place(of: 1, on: Self.today))
        meadow.fill(Self.stock(count: 3, gone: [1]))
        #expect(meadow.touch(place, on: Self.today) != 1)
        // 镜头挪开半个屏幕，点的地方跟着挪。
        meadow.lens.along += 0.5
        let moved = try #require(meadow.place(of: 0, on: Self.today))
        #expect(meadow.touch(moved, on: Self.today) == 0)
    }

    /// 走着的时候点它正在的地方也点得中：每一只，随时。
    @Test(arguments: [3, 10]) func everySheepCanAlwaysBeTapped(count: Int) {
        let meadow = Self.meadow(count: count), watch = Watch()
        var missed = 0.0, looks = 0.0
        for _ in 0..<120 {
            watch.run(meadow, 0.5)
            for slot in 0..<count {
                guard let place = meadow.place(of: slot, on: Self.today) else { continue }
                looks += 1
                if meadow.touch(place, on: Self.today) != slot { missed += 1 }
            }
        }
        // 前面的正好走过去，点中的是前面那只：看着也是它。
        #expect(looks == Double(count * 120) && missed / looks < 0.03, "\(missed / looks)")
    }

    @Test func heldSheepStaysUnderTheFinger() throws {
        let meadow = Self.meadow(), watch = Watch()
        watch.run(meadow, 2)
        meadow.held = [0]
        watch.run(meadow, 0.5)
        let before = try #require(meadow.place(of: 0, on: Self.today))
        watch.run(meadow, 2)
        let after = try #require(meadow.place(of: 0, on: Self.today))
        #expect(hypot(after.x - before.x, after.y - before.y) < 20)
        meadow.held = []
        watch.run(meadow, 6)
        let later = try #require(meadow.place(of: 0, on: Self.today))
        #expect(hypot(later.x - after.x, later.y - after.y) > 20)
    }

    @Test func tappingTheStoreScattersOnlyTheSheepNearby() throws {
        let meadow = Self.meadow(stored: 20), watch = Watch()
        meadow.lens.rise = 1
        watch.run(meadow, 3)
        let spot = try #require(Self.sheep(meadow, .store).first).at
        let far = meadow.flock.map { simd_length(Ewe.ground($0.at - spot)) }
        meadow.stir(at: CGPoint(x: spot.x, y: spot.y), on: nil)
        #expect(meadow.shot.rings.count == 1)
        for (one, far) in zip(meadow.flock, far) { #expect((one.fright > 0) == (one.home == .store && far < 120), "\(far)") }
        watch.run(meadow, 1.2)
        #expect(meadow.flock.allSatisfy { $0.fright == 0 })
        // 今天的不躲：多半是想点它，没点准。它抬头看过来。
        meadow.lens.rise = 0
        let mine = try #require(Self.sheep(meadow).first)
        meadow.stir(at: CGPoint(x: mine.at.x + 60, y: mine.at.y), on: Self.today)
        #expect(meadow.flock.allSatisfy { $0.fright == 0 })
        #expect(Self.sheep(meadow).first?.mood == .look)
    }

    // MARK: 存下、取回

    @Test func savedSheepRunIntoTheStoreAndBack() {
        let meadow = Self.meadow(gone: [0], stored: 10), watch = Watch()
        watch.run(meadow, 2)
        let before = Dictionary(uniqueKeysWithValues: Self.sheep(meadow).map { ($0.tag!, $0.at) })
        meadow.fill(Self.stock(gone: [0], stowed: true, stored: 15))
        #expect(Self.sheep(meadow, .store).count == 15)
        // 屏幕上看着的位置先不变，再自己往下跑，三秒全到了，也变成存放处里的大小。
        for one in meadow.flock where one.home == .store && one.tag != nil { #expect(simd_distance(one.at + meadow.origin(.store), before[one.tag!]!) < 0.01) }
        watch.run(meadow, 3.2)
        let saved = Self.sheep(meadow, .store).filter { $0.tag != nil }
        #expect(saved.count == 5)
        for one in saved { #expect(one.at.y > 195 && one.at.y < 560 && one.size < 1.3 && one.act == .roam, "\(one.at) \(one.size)") }
        // 取回来：原来的那几只跑回今天，又变回原来的大小。
        meadow.fill(Self.stock(gone: [0], stored: 10))
        #expect(Self.sheep(meadow, .store).count == 10)
        watch.run(meadow, 3.2)
        #expect(Set(Self.sheep(meadow).compactMap(\.tag?.slot)) == [1, 2, 3, 4, 5])
        for one in Self.sheep(meadow) { #expect(one.at.y > 40 && one.at.y < 874 && abs(one.size - Meadow.size(of: 6, in: Self.size)) < 0.05, "\(one.at) \(one.size)") }
    }

    /// 刚存下就反悔：还在路上的几只从半路掉头跑回来，不是一下跳到屏幕底边再上来。
    @Test(arguments: [0.25, 0.6, 1.0]) func sheepCalledBackHalfWayTurnAround(after wait: Double) {
        let meadow = Self.meadow(stored: 3), watch = Watch()
        watch.run(meadow, 1)
        meadow.fill(Self.stock(stowed: true, stored: 9))
        watch.run(meadow, wait)
        func places() -> [Int: SIMD2<Double>] {
            Dictionary(uniqueKeysWithValues: meadow.flock.filter { $0.tag?.day == Self.today }.map { ($0.tag!.slot, $0.at + meadow.origin($0.home)) })
        }
        var last = places()
        func check() {
            let now = places()
            for (slot, was) in last where was.y < 874 { #expect(simd_distance(now[slot]!, was) < 30, "\(slot) \(was) \(now[slot]!)") }
            last = now
        }
        meadow.fill(Self.stock(stored: 3))
        check()
        watch.run(meadow, 4, each: check)
        #expect(Set(Self.sheep(meadow).compactMap(\.tag?.slot)) == [0, 1, 2, 3, 4, 5])
    }

    /// 引导练完，换回真的账：练的时候今天的全存下了，真的账上有两只早就花掉了。它们不留在存放处，退回来照样跑回来。
    @Test func sheepAlreadySpentDoNotStayInTheStore() {
        let meadow = Self.meadow(stored: 10), watch = Watch()
        watch.run(meadow, 1)
        meadow.fill(Self.stock(stowed: true, stored: 16))
        watch.run(meadow, 3.2)
        meadow.fill(Self.stock(gone: [0, 3], stored: 10))
        watch.run(meadow, 3.2)
        #expect(Self.sheep(meadow, .store).count == 10)
        #expect(Set(Self.sheep(meadow).compactMap(\.tag?.slot)) == [1, 2, 4, 5])
        meadow.fill(Self.stock(gone: [0], stored: 10))
        watch.run(meadow, 3.2)
        #expect(Set(Self.sheep(meadow).compactMap(\.tag?.slot)) == [1, 2, 3, 4, 5])
    }

    @Test func sheepTakenBackAfterRelaunchComeFromTheStore() {
        // 存下以后重开过 App：不知道是哪几只，随便领几只上来，存放处里的数不变多也不变少。
        let meadow = Meadow(), watch = Watch()
        meadow.arrange(Self.layout())
        meadow.lens.along = Double(Self.today.number)
        meadow.fill(Self.stock(gone: [0], stowed: true, stored: 15))
        #expect(Self.sheep(meadow).isEmpty)
        watch.run(meadow, 1)
        meadow.fill(Self.stock(gone: [0], stored: 10))
        #expect(Self.sheep(meadow, .store).count == 10)
        #expect(Self.sheep(meadow).count { $0.act == .rush } == 5)
    }

    @Test func crossingMidnightDoesNotMoveTheSheep() {
        let meadow = Self.meadow(stored: 4), watch = Watch()
        watch.run(meadow, 1)
        let before = Dictionary(uniqueKeysWithValues: Self.sheep(meadow).map { ($0.tag!, $0.at) })
        let scroll = meadow.shot.scroll
        // 过了零点：昨天剩下的存下，新的一天在右边，镜头还停在昨天。
        meadow.fill(.init(pages: [.init(day: Self.today, count: 6, gone: [], stowed: true), .init(day: Self.tomorrow, count: 6, gone: [], closed: true)], stored: 10))
        #expect(meadow.shot.scroll == scroll)
        for one in meadow.flock where one.tag?.day == Self.today { #expect(simd_distance(one.at + meadow.origin(one.home), before[one.tag!]!) < 0.01) }
    }

    /// 隔了几天才打开：早先存下的几只从左边跑进来，再往下去存放处。
    @Test func sheepSavedWhileAwayRunIn() {
        let meadow = Self.meadow(stored: 2), watch = Watch()
        watch.run(meadow, 1)
        var next = Self.stock(stored: 9)
        next.passing = 7
        meadow.fill(next)
        let running = Self.sheep(meadow, .store).filter { $0.act == .rush }
        #expect(running.count == 7)
        #expect(running.allSatisfy { ($0.at + meadow.origin(.store)).x < 0 })
        watch.run(meadow, 4)
        #expect(Self.sheep(meadow, .store).allSatisfy { $0.act == .roam && $0.at.y > 195 && $0.at.y < 540 })
    }

    // MARK: 天没亮、天亮

    @Test func tomorrowsSheepSleepUntilDawn() throws {
        let meadow = Self.meadow(), watch = Watch(), home = Wild.Home.day(Self.tomorrow)
        // 都在，点得到，只是趴着睡；总有一两只醒着走走。
        #expect(Self.sheep(meadow, home).count == 6 && meadow.dusk[Self.tomorrow] == 1 && meadow.dusk[Self.today] == 0)
        meadow.lens.along += 1
        for _ in 0..<60 {
            watch.run(meadow, 1)
            let asleep = Self.sheep(meadow, home).count { $0.mood == .nap }
            #expect((3...5).contains(asleep), "\(asleep)")
        }
        let sleeper = try #require(Self.sheep(meadow, home).first { $0.mood == .nap && $0.lying.value > 0.9 }), slot = try #require(sleeper.tag?.slot)
        let place = try #require(meadow.place(of: slot, on: Self.tomorrow))
        #expect(meadow.touch(place, on: Self.tomorrow) == slot)
        // 点它：抬起头摇一摇，又睡了，不站起来，也不走开。
        meadow.refuse(slot, on: Self.tomorrow)
        watch.run(meadow, 0.7)
        #expect(try #require(meadow.flock.first { $0.home == home && $0.tag?.slot == slot }).nod.value < sleeper.nod.value - 0.2)
        watch.run(meadow, 2.5)
        let again = try #require(meadow.flock.first { $0.home == home && $0.tag?.slot == slot })
        #expect(again.nod.value > 0.3 && again.lying.value > 0.9 && simd_distance(again.at, sleeper.at) < 12)
        // 天亮了：天色慢慢变，一只接一只站起来，三四秒以后都在走动。
        meadow.fill(Self.stock(tomorrow: false))
        watch.run(meadow, 0.3)
        #expect(try #require(meadow.dusk[Self.tomorrow]) > 0.3)
        watch.run(meadow, 3.7)
        #expect(meadow.dusk[Self.tomorrow] == 0)
        #expect(Self.sheep(meadow, home).allSatisfy { $0.mood != .nap && $0.lying.value < 0.05 })
    }

    /// 睡着的好一阵都不动：头不能伸到字、按钮上。
    @Test(arguments: [3, 6, 10]) func sleepingHeadsStayOffTheText(count: Int) {
        for later in 0..<40 {
            let meadow = Meadow(), day = Self.today + later
            meadow.arrange(Self.layout())
            meadow.lens.along = Double(day.number)
            meadow.fill(.init(pages: [.init(day: day, count: count, gone: [], closed: true)], stored: 0))
            for one in meadow.flock {
                let face = one.at + Ewe.screen(one.ahead) * 26 * one.size
                for high in [3.0, 20] {
                    let point = CGPoint(x: face.x, y: face.y - high * one.size)
                    #expect(!([Self.words, Self.strip] + Self.signs).contains { $0.contains(point) }, "\(day) \(point)")
                }
            }
        }
    }

    /// 没人看着时天亮的，一翻过去就都醒着、在走了。
    @Test func dawnOutOfSightIsAlreadyOver() {
        let meadow = Self.meadow()
        meadow.fill(Self.stock(tomorrow: false))
        #expect(meadow.dusk[Self.tomorrow] == 0)
        #expect(Self.sheep(meadow, .day(Self.tomorrow)).allSatisfy { $0.mood != .nap && $0.lying.value == 0 })
    }

    @Test func aDayClosedAgainLiesBackDown() throws {
        let meadow = Self.meadow(), watch = Watch(), home = Wild.Home.day(Self.tomorrow)
        meadow.fill(Self.stock(tomorrow: false))
        meadow.lens.along += 1
        watch.run(meadow, 1)
        meadow.fill(Self.stock())
        watch.run(meadow, 3)
        #expect(try #require(meadow.dusk[Self.tomorrow]) > 0.99)
        #expect(Self.sheep(meadow, home).count { $0.mood == .nap && $0.lying.value > 0.9 } >= 4)
    }

    // MARK: 手机

    @Test func shakingThePhoneScattersTheStoredSheep() {
        let meadow = Self.meadow(stored: 12), watch = Watch()
        meadow.lens.rise = 1
        watch.run(meadow, 3) { meadow.feel(pull: CGVector(dx: 0, dy: 1), shake: .zero, over: 1 / 60) }
        let calm = Self.sheep(meadow, .store).map(\.speed).reduce(0, +) / 12
        meadow.feel(pull: CGVector(dx: 2, dy: 1), shake: CGVector(dx: 2, dy: 0), over: 1 / 60)
        // 先蹦起来，落了地再撒腿跑：看这一下里最快的时候。
        var peak = 0.0
        watch.run(meadow, 0.9) { peak = max(peak, Self.sheep(meadow, .store).map(\.speed).reduce(0, +) / 12) }
        #expect(peak > calm * 2, "\(peak) \(calm)")
        // 今天的几只听不见。
        #expect(Self.sheep(meadow).allSatisfy { $0.fright == 0 && $0.startle == nil })
    }

    /// 手机刚一歪，存下的都往低的那边小跑；一直歪着拿就惯了，又散开到处走，不会一直挤在一条边上。
    @Test func tiltingThePhoneSweepsTheSheepOnlyForAMoment() {
        let meadow = Self.meadow(stored: 30), watch = Watch()
        meadow.lens.rise = 1
        func middle() -> Double { Self.sheep(meadow, .store).map(\.at.x).reduce(0, +) / 30 }
        /// 横着分成三条，每条里几只。
        func thirds() -> [Int] { Self.sheep(meadow, .store).reduce(into: [0, 0, 0]) { $0[min(max(Int($1.at.x / 402 * 3), 0), 2)] += 1 } }
        watch.run(meadow, 3) { meadow.feel(pull: CGVector(dx: 0, dy: 1), shake: .zero, over: 1 / 60) }
        let before = middle()
        watch.run(meadow, 3) { meadow.feel(pull: CGVector(dx: 0.8, dy: 0.6), shake: .zero, over: 1 / 60) }
        #expect(middle() > before + 30, "\(before) \(middle())")
        watch.run(meadow, 25) { meadow.feel(pull: CGVector(dx: 0.8, dy: 0.6), shake: .zero, over: 1 / 60) }
        #expect(thirds().allSatisfy { $0 >= 5 }, "\(thirds())")
    }

    /// 猛地一歪、倒过来、使劲摇，都跑到边上就收住脚：身子不冲出屏幕，也不跑到上面的字里去。
    @Test(arguments: [12, 30, 56]) func theyPullUpAtTheEdge(stored: Int) {
        let meadow = Self.meadow(stored: stored), watch = Watch(), roof = Self.layout().clear.minY
        meadow.lens.rise = 1
        var out = -Double.infinity, up = -Double.infinity
        func hold(_ seconds: Double, _ x: Double, _ y: Double, shaking: Bool = false) {
            watch.run(meadow, seconds) {
                let shake = shaking ? CGVector(dx: 3 * sin(watch.now * 28), dy: 2 * sin(watch.now * 22)) : .zero
                meadow.feel(pull: CGVector(dx: x + shake.dx, dy: y + shake.dy), shake: shake, over: 1 / 60)
                for one in Self.sheep(meadow, .store) {
                    let wide = (12 + 8 * abs(cos(one.heading))) * one.size
                    out = max(out, one.at.x + wide - 402, wide - one.at.x)
                    up = max(up, roof - (one.at.y - 34 * one.size))
                }
            }
        }
        hold(2, 0, 1)
        hold(3, 1, 0)
        hold(3, -1, 0)
        hold(3, 0, -1)
        hold(2, 0, 1)
        hold(3, 0, 1, shaking: true)
        #expect(out < 1 && up < 1, "\(out) \(up)")
    }

    // MARK: 减弱动态效果

    @Test func reduceMotionHoldsEverythingStill() throws {
        let meadow = Self.meadow(stored: 5), watch = Watch()
        meadow.hush(true)
        watch.run(meadow, 0.5)
        let before = meadow.shot
        watch.run(meadow, 2)
        let after = meadow.shot
        #expect(after.time == before.time && after.rings.isEmpty && !meadow.fading)
        #expect(zip(before.sheep, after.sheep).allSatisfy { $0.at == $1.at && $0.heading == $1.heading && $0.nod == $1.nod && $0.swing == $1.swing })
        // 花掉只是淡出，存下的直接在存放处，明天天亮直接都站着。
        meadow.fill(Self.stock(gone: [1]))
        watch.run(meadow, 0.06)
        let fading = try #require(meadow.flock.first { $0.tag?.slot == 1 && $0.tag?.day == Self.today })
        #expect(fading.seen < 1 && fading.seen > 0 && meadow.fading)
        watch.run(meadow, 1)
        #expect(meadow.flock.first { $0.tag?.slot == 1 && $0.tag?.day == Self.today }?.seen == 0)
        meadow.fill(Self.stock(gone: [1], stowed: true, stored: 10))
        #expect(Self.sheep(meadow, .store).count == 10)
        #expect(Self.sheep(meadow, .store).allSatisfy { $0.at.y > 195 && $0.at.y < 540 && $0.act == .roam })
        meadow.fill(Self.stock(gone: [1], stowed: true, stored: 10, tomorrow: false))
        #expect(Self.sheep(meadow, .day(Self.tomorrow)).allSatisfy { $0.lying.value == 0 })
        // 又取回来：直接站在那里，各朝各的，多半侧着，不是齐刷刷地背对着人。
        meadow.fill(Self.stock(gone: [1], stored: 5))
        let back = Self.sheep(meadow)
        #expect(back.count == 5 && back.allSatisfy { $0.act == .roam && abs(cos($0.heading)) > 0.7 })
        #expect(Set(back.map { ($0.heading * 10).rounded() }).count > 3)
    }

    /// 屏幕刷一次走的步数一样多，不会一帧不动、下一帧跳两步：真机的时钟只准到几十纳秒。
    @Test(arguments: [(30.0, 2), (60, 1)]) func everyFrameMovesTheSame(rate: Double, steps: Int) {
        var beat = Beat(), last = 1234.5678
        for frame in 1...3600 {
            let now = ((1234.5678 + Double(frame) / rate) * 24e6).rounded() / 24e6
            #expect(beat.steps(of: Meadow.step, over: now - last) == steps)
            last = now
        }
    }

    // MARK: 画出来

    /// 着色器编译得过，几遍都画得出来：草地是绿的，羊在那里是白的，夜里都暗下来。没有羊的照片底下是透明的。
    @Test func paints() async throws {
        guard let device = MTLCreateSystemDefaultDevice() else { return }
        let paint = try #require(await MeadowPaint.make(device))
        #expect(MemoryLayout<MeadowPaint.Sheep>.stride == 96 && MemoryLayout<MeadowPaint.Field>.stride == 160 && MemoryLayout<MeadowPaint.Ring>.stride == 16)
        let meadow = Self.meadow(count: 3), watch = Watch()
        watch.run(meadow, 1)
        for night in [0.0, 1.0] {
            meadow.night = night
            let image = try #require(Easel.picture(Self.size, scale: 1, device) { paint.draw(meadow.shot, to: $0) })
            #expect(image.width == 402 && image.height == 874)
            let data = try #require(image.dataProvider?.data), bytes = try #require(CFDataGetBytePtr(data))
            func color(_ x: Double, _ y: Double) -> SIMD3<Double> {
                let at = Int(y) * image.bytesPerRow + Int(x) * 4
                return SIMD3(Double(bytes[at + 2]), Double(bytes[at + 1]), Double(bytes[at])) / 255
            }
            var grass = SIMD3<Double>.zero, count = 0.0
            for y in stride(from: 5.0, to: 780, by: 9) {
                for x in stride(from: 5.0, to: 402, by: 9) where Self.sheep(meadow).allSatisfy({ $0.reach(to: SIMD2(x, y)) > 2 }) {
                    grass += color(x, y)
                    count += 1
                }
            }
            grass /= count
            #expect(grass.y > grass.x && grass.y > grass.z, "\(grass)")
            #expect(night == 0 ? grass.y > 0.7 : grass.max() < 0.25, "\(grass)")
            for one in Self.sheep(meadow) {
                let wool = color(one.middle.x, one.middle.y - 6 * one.size)
                #expect(night == 0 ? wool.min() > 0.75 : wool.min() > grass.max() + 0.25, "\(wool)")
            }
        }
        let alone = try #require(paint.portrait(SheepSkin.stances[0], order: 0, in: CGRect(x: -40, y: -40, width: 80, height: 80), size: 1, scale: 1))
        let data = try #require(alone.dataProvider?.data), bytes = try #require(CFDataGetBytePtr(data))
        #expect(bytes[3] == 0 && bytes[38 * alone.bytesPerRow + 38 * 4 + 3] == 255)
    }
}
