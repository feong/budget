import BiteCore
import CoreGraphics
import Foundation
import Metal
import simd
import Testing
@testable import BiteSkins

/// 锦鲤那片水：鱼怎么游，花掉、放回、存下、取回时去哪。
@MainActor struct LagoonTests {
    static let today = Day(2026, 12, 24)
    static let size = CGSize(width: 402, height: 874)
    static let words = CGRect(x: 90, y: 560, width: 222, height: 130)
    /// 数字右边的回退、右上角的「提前存下」。
    static let signs = [CGRect(x: 321, y: 588, width: 48, height: 48), CGRect(x: 272, y: 105, width: 130, height: 36)]

    /// 屏幕上的钟：一帧一帧往前走。
    @MainActor final class Watch {
        var now = 0.0
        func run(_ lagoon: Lagoon, _ seconds: Double, each: () -> Void = {}) {
            let end = now + seconds
            while now < end {
                now += 1 / 60
                lagoon.advance(to: now)
                each()
            }
        }
    }

    static func lagoon(count: Int = 6, gone: Set<Int> = [], stored: Int = 0) -> Lagoon {
        let lagoon = Lagoon()
        lagoon.arrange(.init(size: size, leaf: CGPoint(x: 201, y: 340), leafRadius: 165, words: words, signs: signs,
                             clear: CGRect(x: 0, y: 200, width: 402, height: 330), floor: size.height))
        lagoon.lens.along = Double(today.number)
        lagoon.fill(stock(count: count, gone: gone, stored: stored))
        return lagoon
    }

    static func stock(count: Int = 6, gone: Set<Int> = [], stowed: Bool = false, stored: Int = 0, tomorrow closed: Bool = true) -> Lagoon.Stock {
        .init(pages: [.init(day: today, count: count, gone: gone, stowed: stowed), .init(day: today + 1, count: count, gone: [], closed: closed)], stored: stored)
    }

    /// 今天那一页上，还能花的几条。
    static func here(_ lagoon: Lagoon) -> [Carp] { lagoon.fish.filter { $0.home == .day(today) && $0.alive } }

    @Test(arguments: [3, 6, 10]) func swimsAllOverThePage(count: Int) {
        let lagoon = Self.lagoon(count: count), watch = Watch()
        var tangled = 0.0, looks = 0.0, under = 0.0, hidden = 0.0, cells = Set<Int>()
        #expect(Self.here(lagoon).count == count)
        for _ in 0..<360 {
            watch.run(lagoon, 0.5)
            looks += 1
            let fish = lagoon.fish
            for (index, one) in fish.enumerated() {
                let spine = one.spine
                for other in fish[(index + 1)...] where spine.contains(where: { other.distance(to: $0) < 22 * one.unit }) { tangled += 1 }
                if Self.words.contains(CGPoint(x: one.at.x, y: one.at.y)) { under += 1 }
                if Self.signs.contains(where: { $0.contains(CGPoint(x: one.at.x, y: one.at.y)) }) { hidden += 1 }
                cells.insert(Int(one.at.x / 402 * 4) * 10 + Int(one.at.y / 874 * 8))
                // 肩膀一直在画面里，手指点得到。
                #expect(one.at.x > 0 && one.at.x < 402 && one.at.y > 20 && one.at.y < 810, "\(one.at)")
            }
        }
        // 三分钟里，画面分成 32 格，差不多哪一格都去过。
        #expect(cells.count >= 26, "\(cells.count)")
        // 叠在一起的不多：平均每条鱼不到五分之一的时候。数字底下（占一成的地方）只是路过。
        #expect(tangled / looks < Double(count) * 0.2, "\(tangled / looks)")
        #expect(under / looks / Double(count) < 0.15, "\(under / looks / Double(count))")
        // 按钮底下几乎不去：想点鱼会点到按钮上。
        #expect(hidden / looks / Double(count) < 0.01, "\(hidden / looks / Double(count))")
    }

    /// 花完以后那一排标签的地方。
    static let strip = CGRect(x: 0, y: 725, width: 402, height: 34)

    static func tagged(_ count: Int, on day: Day, shown: Bool = false) -> Lagoon {
        let lagoon = Lagoon()
        lagoon.arrange(tags(shown))
        lagoon.lens.along = Double(day.number)
        lagoon.fill(.init(pages: [.init(day: day, count: count, gone: [])], stored: 0))
        return lagoon
    }

    static func tags(_ shown: Bool) -> Lagoon.Layout {
        .init(size: size, leaf: CGPoint(x: 201, y: 340), leafRadius: 165, words: words, signs: signs + (shown ? [strip] : []), later: [strip],
              clear: CGRect(x: 0, y: 200, width: 402, height: 330), floor: size.height)
    }

    /// 刚打开时不把鱼摆在会出来标签的地方：减弱动态效果时鱼不动，盖住了就点不到。
    @Test(arguments: 3...10) func startsClearOfTheTags(count: Int) {
        for ahead in 0..<12 {
            // 点得到的是脊背旁边 26 点以内：正中那一节不在标签底下就行。
            for one in Self.tagged(count, on: Self.today + ahead).fish {
                #expect(!Self.strip.insetBy(dx: 0, dy: -10).contains(CGPoint(x: one.at.x, y: one.at.y)), "\(ahead) \(one.at)")
            }
        }
    }

    /// 标签出来几秒以后，鱼几乎不在底下：偶尔有一条横穿过去，各种份数合起来不到百分之一的时候。没有标签时是 2% 左右。
    @Test func leavesTheTagsAlone() {
        var under = 0.0, looks = 0.0
        for count in 3...10 {
            let lagoon = Self.tagged(count, on: Self.today), watch = Watch()
            watch.run(lagoon, 20)
            lagoon.arrange(Self.tags(true))
            watch.run(lagoon, 5)
            watch.run(lagoon, 25) {
                looks += Double(count)
                under += Double(lagoon.fish.count { Self.strip.contains(CGPoint(x: $0.at.x, y: $0.at.y)) })
            }
        }
        #expect(under / looks < 0.01, "\(under / looks)")
    }

    @Test func bodyFollowsTheHeadWithoutKinks() {
        let lagoon = Self.lagoon(), watch = Watch()
        var last = lagoon.fish.map(\.spine)
        watch.run(lagoon, 60) {
            let now = lagoon.fish.map(\.spine)
            for (one, (before, after)) in zip(lagoon.fish, zip(last, now)) {
                for (a, b) in zip(before, after) where simd_distance(a, b) > one.length * 0.06 { Issue.record("jumped \(simd_distance(a, b))") }
                // 每一节都差不多长，拐弯也不会折过去。
                let steps = zip(after, after.dropFirst()).map { $1 - $0 }
                for (a, b) in zip(steps, steps.dropFirst()) {
                    if simd_dot(simd_normalize(a), simd_normalize(b)) < 0.6 { Issue.record("kinked") }
                }
                if abs(steps.map(simd_length).reduce(0, +) / one.length - 1) > 0.12 { Issue.record("stretched") }
            }
            last = now
        }
    }

    @Test func spentFishDivesAndComesBack() throws {
        let lagoon = Self.lagoon(), watch = Watch()
        watch.run(lagoon, 2)
        lagoon.fill(Self.stock(gone: [2]))
        // 一花掉就点不到了，过一会儿看不见。
        #expect(Self.here(lagoon).count == 5)
        watch.run(lagoon, 1)
        let gone = try #require(lagoon.fish.first { $0.tag?.slot == 2 })
        #expect(gone.act == .under && gone.seen == 0)
        lagoon.fill(Self.stock())
        watch.run(lagoon, 0.5)
        let back = try #require(lagoon.fish.first { $0.tag?.slot == 2 })
        #expect(back.alive && back.seen > 0.9)
        #expect(simd_distance(back.at, gone.at) < 200)
        watch.run(lagoon, 1)
        #expect(lagoon.fish.first { $0.tag?.slot == 2 }?.act == .swim)
    }

    @Test func touchFindsTheFishUnderTheFinger() throws {
        let lagoon = Self.lagoon(count: 3), watch = Watch()
        watch.run(lagoon, 3)
        for slot in 0..<3 {
            let place = try #require(lagoon.place(of: slot, on: Self.today))
            #expect(lagoon.touch(place, on: Self.today) == slot)
        }
        // 离哪条都远的水面上什么都没有；花掉的也点不到。
        let spots = (0..<400).map { SIMD2(Double($0 % 20) * 20, Double($0 / 20) * 40) }
        let calm = try #require(spots.first { spot in lagoon.fish.allSatisfy { $0.distance(to: spot) > 40 } })
        let empty = CGPoint(x: calm.x, y: calm.y)
        #expect(lagoon.touch(empty, on: Self.today) == nil)
        let place = try #require(lagoon.place(of: 1, on: Self.today))
        lagoon.fill(Self.stock(count: 3, gone: [1]))
        #expect(lagoon.touch(place, on: Self.today) != 1)
        // 镜头挪开半个屏幕，点的地方跟着挪。
        lagoon.lens.along += 0.5
        let moved = try #require(lagoon.place(of: 0, on: Self.today))
        #expect(lagoon.touch(moved, on: Self.today) == 0)
    }

    @Test func heldFishStaysUnderTheFinger() throws {
        let lagoon = Self.lagoon(), watch = Watch()
        watch.run(lagoon, 2)
        lagoon.held = [0]
        watch.run(lagoon, 0.5)
        let before = try #require(lagoon.place(of: 0, on: Self.today))
        watch.run(lagoon, 2)
        let after = try #require(lagoon.place(of: 0, on: Self.today))
        #expect(hypot(after.x - before.x, after.y - before.y) < 20)
    }

    @Test func savedFishSwimDownIntoTheStoreAndBack() {
        let lagoon = Self.lagoon(gone: [0], stored: 10), watch = Watch()
        watch.run(lagoon, 2)
        lagoon.fill(Self.stock(gone: [0], stowed: true, stored: 15))
        #expect(lagoon.fish.filter { $0.home == .store }.count == 15)
        // 屏幕上看着的位置先不变，再自己往下游，不到两秒全到了，也变成存放处里的大小。
        watch.run(lagoon, 2.2)
        let saved = lagoon.fish.filter { $0.home == .store && $0.tag != nil }
        #expect(saved.count == 5)
        for one in saved {
            #expect(one.at.y > 0 && one.at.y < 874 && abs(one.length - Lagoon.kept) < 1)
        }
        lagoon.fill(Self.stock(gone: [0], stored: 10))
        #expect(lagoon.fish.filter { $0.home == .store }.count == 10)
        watch.run(lagoon, 2.2)
        #expect(Self.here(lagoon).count == 5)
        for one in Self.here(lagoon) { #expect(one.at.y > 0 && one.at.y < 874 && one.length > 120) }
    }

    /// 引导练完，换回真的账：练的时候今天的全存下了，真的账上有两条早就花掉了。它们不留在存放处，退回来照样浮上来。
    @Test func fishAlreadySpentDoNotStayInTheStore() {
        let lagoon = Self.lagoon(stored: 10), watch = Watch()
        watch.run(lagoon, 1)
        lagoon.fill(Self.stock(stowed: true, stored: 16))
        watch.run(lagoon, 2.2)
        lagoon.fill(Self.stock(gone: [0, 3], stored: 10))
        watch.run(lagoon, 2.2)
        #expect(lagoon.fish.filter { $0.home == .store && $0.alive }.count == 10)
        #expect(Set(Self.here(lagoon).compactMap(\.tag?.slot)) == [1, 2, 4, 5])
        lagoon.fill(Self.stock(gone: [0], stored: 10))
        watch.run(lagoon, 2.2)
        #expect(Set(Self.here(lagoon).compactMap(\.tag?.slot)) == [1, 2, 3, 4, 5])
    }

    @Test func fishTakenBackAfterRelaunchComeFromTheStore() {
        // 存下以后重开过 App：不知道是哪几条，随便领几条上来，存放处里的数不变多也不变少。
        let lagoon = Lagoon(), watch = Watch()
        lagoon.arrange(.init(size: Self.size, leaf: CGPoint(x: 201, y: 340), leafRadius: 165, words: Self.words, clear: .init(x: 0, y: 200, width: 402, height: 330), floor: 874))
        lagoon.lens.along = Double(Self.today.number)
        lagoon.fill(Self.stock(gone: [0], stowed: true, stored: 15))
        #expect(Self.here(lagoon).isEmpty)
        watch.run(lagoon, 1)
        lagoon.fill(Self.stock(gone: [0], stored: 10))
        #expect(lagoon.fish.filter { $0.home == .store }.count == 10)
        #expect(lagoon.fish.filter { $0.home == .day(Self.today) && $0.act == .rush }.count == 5)
    }

    @Test func tomorrowsFishHideUntilTheLeafDriftsAway() {
        let lagoon = Self.lagoon(), watch = Watch(), tomorrow = Self.today + 1
        #expect(!lagoon.fish.contains { $0.home == .day(tomorrow) })
        lagoon.lens.along += 1
        lagoon.fill(Self.stock(tomorrow: false))
        let fresh = lagoon.fish.filter { $0.home == .day(tomorrow) }
        #expect(fresh.count == 6)
        // 都从荷叶底下出来，一条接一条。
        for one in fresh {
            #expect(one.seen == 0 && simd_distance(one.at, SIMD2(201, 340)) < 165)
        }
        watch.run(lagoon, 2)
        #expect(lagoon.fish.filter { $0.home == .day(tomorrow) && $0.act == .swim && $0.seen == 1 }.count == 6)
        // 没人看着时打开的，直接都在水里。
        let other = Self.lagoon()
        other.fill(Self.stock(tomorrow: false))
        #expect(other.fish.filter { $0.home == .day(tomorrow) }.allSatisfy { $0.act == .swim && $0.seen == 1 })
    }

    @Test func aDayCoveredBackUpHidesItsFish() {
        // 看着的时候盖回去：鱼往荷叶底下潜。
        let lagoon = Self.lagoon(), watch = Watch(), tomorrow = Self.today + 1
        lagoon.fill(Self.stock(tomorrow: false))
        lagoon.lens.along += 1
        watch.run(lagoon, 1)
        lagoon.fill(Self.stock())
        #expect(lagoon.fish.filter { $0.home == .day(tomorrow) && $0.act == .dive }.count == 6)
        watch.run(lagoon, 1.5)
        #expect(lagoon.fish.filter { $0.home == .day(tomorrow) }.allSatisfy { $0.seen == 0 })
        // 没人看着时盖回去：直接没有，不会一回头看见一群鱼正往下潜。
        let other = Self.lagoon()
        other.fill(Self.stock(tomorrow: false))
        watch.run(other, 1)
        other.fill(Self.stock())
        #expect(!other.fish.contains { $0.home == .day(tomorrow) })
    }

    @Test func tappingTheStoreScattersOnlyTheFishNearby() throws {
        let lagoon = Self.lagoon(stored: 20), watch = Watch()
        lagoon.lens.rise = 1
        watch.run(lagoon, 3)
        let spot = try #require(lagoon.fish.first { $0.home == .store }).at
        let far = lagoon.fish.map { simd_distance($0.at, spot) }
        lagoon.stir(at: CGPoint(x: spot.x, y: spot.y), on: nil)
        #expect(lagoon.shot.rings.count == 1)
        for (one, far) in zip(lagoon.fish, far) { #expect((one.fright > 0) == (one.home == .store && far < 105), "\(far)") }
        watch.run(lagoon, 1)
        #expect(lagoon.fish.allSatisfy { $0.fright == 0 })
        // 今天的不躲：多半是想点它，没点准。
        lagoon.lens.rise = 0
        let mine = try #require(Self.here(lagoon).first)
        lagoon.stir(at: CGPoint(x: mine.at.x + 60, y: mine.at.y), on: Self.today)
        #expect(lagoon.fish.allSatisfy { $0.fright == 0 })
    }

    @Test func fishSinkUnderTheWords() {
        // 存放处：空着的那一块里浮着，字底下的潜深一点，露出头尾也算。
        let lagoon = Self.lagoon(stored: 40), watch = Watch()
        lagoon.lens.rise = 1
        watch.run(lagoon, 6)
        for one in lagoon.fish where one.home == .store && one.act == .swim {
            let inside = one.spine.allSatisfy { $0.y > 215 && $0.y < 515 }, below = one.spine.allSatisfy { $0.y > 640 }
            if inside { #expect(one.deep < 0.2, "\(one.at) \(one.deep)") }
            if below { #expect(one.deep > 0.3, "\(one.at) \(one.deep)") }
        }
    }

    @Test func crossingMidnightDoesNotMoveTheFish() {
        let lagoon = Self.lagoon(stored: 4), watch = Watch()
        watch.run(lagoon, 1)
        let before = Dictionary(uniqueKeysWithValues: Self.here(lagoon).map { ($0.tag!, $0.at) })
        let scroll = lagoon.shot.scroll
        // 过了零点：昨天剩下的存下，新的一天在右边，镜头还停在昨天。
        lagoon.fill(.init(pages: [.init(day: Self.today, count: 6, gone: [], stowed: true), .init(day: Self.today + 1, count: 6, gone: [], closed: true)], stored: 10))
        #expect(lagoon.shot.scroll == scroll)
        for one in lagoon.fish where one.tag != nil {
            let seen = one.at + lagoon.origin(one.home)
            #expect(simd_distance(seen, before[one.tag!]!) < 0.01)
        }
    }

    @Test func storeNeverOverflowsAndKeepsItsSize() {
        let lagoon = Self.lagoon(stored: 500), watch = Watch()
        #expect(lagoon.fish.filter { $0.home == .store }.count == Lagoon.capacity)
        lagoon.lens.rise = 1
        watch.run(lagoon, 5)
        #expect(lagoon.fish.filter { $0.home == .store }.allSatisfy { $0.length == Lagoon.kept })
        lagoon.fill(Self.stock(stored: 3))
        #expect(lagoon.fish.filter { $0.home == .store }.count == 3)
    }

    @Test func shakingThePhoneScattersTheStoredFish() {
        let lagoon = Self.lagoon(stored: 12), watch = Watch()
        lagoon.lens.rise = 1
        watch.run(lagoon, 3) { lagoon.feel(pull: CGVector(dx: 0, dy: 1), shake: .zero, over: 1 / 60) }
        let calm = lagoon.fish.filter { $0.home == .store }.map(\.speed).max() ?? 0
        lagoon.feel(pull: CGVector(dx: 2, dy: 1), shake: CGVector(dx: 2, dy: 0), over: 1 / 60)
        watch.run(lagoon, 0.4)
        let wild = lagoon.fish.filter { $0.home == .store }.map(\.speed)
        #expect(wild.reduce(0, +) / 12 > calm * 1.8)
        // 今天的几条听不见。
        #expect(lagoon.fish.filter { $0.home == .day(Self.today) }.allSatisfy { $0.fright == 0 })
    }

    /// 手机刚一歪，水一涌，存下的都往低的那边去；一直歪着拿（侧躺着看）就惯了，又散开到处游，不会一直挤在一条边上。
    @Test func tiltingThePhoneSweepsTheFishOnlyForAMoment() {
        let lagoon = Self.lagoon(stored: 30), watch = Watch()
        lagoon.lens.rise = 1
        func middle() -> Double { lagoon.fish.filter { $0.home == .store }.map(\.at.x).reduce(0, +) / 30 }
        /// 横着分成三条，每条里几只。
        func thirds() -> [Int] {
            lagoon.fish.filter { $0.home == .store }.reduce(into: [0, 0, 0]) { $0[min(max(Int($1.at.x / Double(Self.size.width) * 3), 0), 2)] += 1 }
        }
        watch.run(lagoon, 3) { lagoon.feel(pull: CGVector(dx: 0, dy: 1), shake: .zero, over: 1 / 60) }
        let before = middle()
        watch.run(lagoon, 3) { lagoon.feel(pull: CGVector(dx: 0.8, dy: 0.6), shake: .zero, over: 1 / 60) }
        #expect(middle() > before + 40, "\(before) \(middle())")
        watch.run(lagoon, 25) { lagoon.feel(pull: CGVector(dx: 0.8, dy: 0.6), shake: .zero, over: 1 / 60) }
        #expect(thirds().allSatisfy { $0 >= 5 }, "\(thirds())")
        // 手机正过来，往回涌一下。
        let settled = middle()
        watch.run(lagoon, 3) { lagoon.feel(pull: CGVector(dx: 0, dy: 1), shake: .zero, over: 1 / 60) }
        #expect(middle() < settled - 40, "\(settled) \(middle())")
    }

    @Test func reduceMotionHoldsEverythingStill() throws {
        let lagoon = Self.lagoon(stored: 5), watch = Watch()
        lagoon.hush(true)
        watch.run(lagoon, 0.5)
        let before = lagoon.fish.map(\.spine), ripples = lagoon.shot
        watch.run(lagoon, 2)
        #expect(lagoon.fish.map(\.spine) == before && lagoon.shot.time == ripples.time && lagoon.shot.rings.isEmpty)
        // 花掉只是淡出，存下的直接在存放处，明天打开直接都在。
        lagoon.fill(Self.stock(gone: [1]))
        watch.run(lagoon, 0.06)
        let fading = try #require(lagoon.fish.first { $0.tag?.slot == 1 })
        #expect(fading.seen < 1 && fading.seen > 0)
        watch.run(lagoon, 1)
        #expect(lagoon.fish.first { $0.tag?.slot == 1 }?.seen == 0)
        lagoon.fill(Self.stock(gone: [1], stowed: true, stored: 10))
        #expect(lagoon.fish.filter { $0.home == .store }.allSatisfy { $0.at.y > 0 && $0.length == Lagoon.kept })
    }

    @Test func fewerPortionsMeanBiggerFish() {
        #expect((3..<10).allSatisfy { Lagoon.length(of: $0, in: Self.size) > Lagoon.length(of: $0 + 1, in: Self.size) })
        // 正看着的时候改份数，多的几条从底下浮上来，原来的慢慢变小。
        let lagoon = Self.lagoon(count: 3), watch = Watch()
        lagoon.fill(Self.stock(count: 8))
        #expect(Self.here(lagoon).count == 3)
        watch.run(lagoon, 4)
        #expect(Self.here(lagoon).count == 8)
        #expect(Self.here(lagoon).allSatisfy { abs($0.length / Lagoon.length(of: 8, in: Self.size) - 1) < 0.01 })
    }

    /// 着色器编译得过，几遍都画得出来：水底是浅的，鱼在那里就不是水的颜色。
    @Test func paints() async throws {
        guard let device = MTLCreateSystemDefaultDevice() else { return }
        let paint = try #require(await LagoonPaint.make(device))
        #expect(MemoryLayout<LagoonPaint.Fish>.stride == 120 && MemoryLayout<LagoonPaint.Water>.stride == 32 && MemoryLayout<LagoonPaint.Ring>.stride == 16)
        let lagoon = Self.lagoon(count: 3), watch = Watch()
        watch.run(lagoon, 1)
        for night in [0.0, 1.0] {
            lagoon.night = night
            let image = try #require(paint.picture(lagoon.shot, scale: 1))
            #expect(image.width == 402 && image.height == 874)
            let data = try #require(image.dataProvider?.data), bytes = try #require(CFDataGetBytePtr(data))
            func color(_ x: Double, _ y: Double) -> SIMD3<Double> {
                let at = Int(y) * image.bytesPerRow + Int(x) * 4
                return SIMD3(Double(bytes[at + 2]), Double(bytes[at + 1]), Double(bytes[at])) / 255
            }
            var water = SIMD3<Double>.zero, count = 0.0
            for y in stride(from: 5.0, to: 874, by: 9) {
                for x in stride(from: 5.0, to: 402, by: 9) where lagoon.fish.allSatisfy({ $0.distance(to: SIMD2(x, y)) > 90 }) {
                    water += color(x, y)
                    count += 1
                }
            }
            water /= count
            #expect(night == 0 ? water.min() > 0.75 : water.max() < 0.24, "\(water)")
            // 白鱼在白天的浅水里也认得出，夜里就更清楚。
            for one in lagoon.fish { #expect(simd_distance(color(one.at.x, one.at.y), water) > (night == 0 ? 0.04 : 0.3)) }
        }
    }

    /// 水底的光网是细线：照手机屏幕的像素画一张，一行行扫过去，亮起来的每一道到半高处有多宽。
    /// 原来先画在只有屏幕一半细的小图上，再抹开 2 点，最细的也有十几个像素，在真机上看着是虚的（12-23 Feong 看出来的）。
    @Test func linesOfLightAreThin() async throws {
        guard let device = MTLCreateSystemDefaultDevice() else { return }
        let paint = try #require(await LagoonPaint.make(device)), lagoon = Lagoon()
        lagoon.arrange(.init(size: Self.size, leaf: .zero, leafRadius: 0, words: .zero, clear: .zero, floor: Self.size.height))
        lagoon.fill(.init(pages: [], stored: 0))
        lagoon.night = 1
        Watch().run(lagoon, 4)
        let image = try #require(paint.picture(lagoon.shot, scale: 3))
        let data = try #require(image.dataProvider?.data), bytes = try #require(CFDataGetBytePtr(data))
        let near = 40
        var widths: [Int] = []
        for y in stride(from: 6, to: image.height, by: 12) {
            let row = (0..<image.width).map { Int(bytes[y * image.bytesPerRow + $0 * 4 + 1]) }
            for x in near..<(row.count - near) where row[x] > row[x + 1] && row[x] >= row[x - 1] {
                let left = row[(x - near)...x], right = row[x...(x + near)]
                guard let low = [left.min() ?? 0, right.min() ?? 0].max(), row[x] - low >= 24, left.max() == row[x], right.max() == row[x] else { continue }
                let half = (row[x] + low) / 2
                if let from = left.lastIndex(where: { $0 <= half }), let to = right.firstIndex(where: { $0 <= half }) { widths.append(to - from - 1) }
            }
        }
        widths.sort()
        try #require(widths.count > 60)
        // 斜着穿过去的看着宽，所以看最细的那四分之一。
        #expect(widths[widths.count / 4] < 12, "\(widths[widths.count / 4])")
    }
}
