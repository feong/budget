import BiteCore
import CoreGraphics
import Foundation
import Metal
import simd
import Testing
@testable import BiteSkins

/// 水豚那池温泉自己的规矩：怎么划，花掉时橘子怎么留下，存放处里怎么挨着泡、怎么应手指和手机，没轮到时怎么睡。和别的地方一样的规矩在 `ColonyTests`。
@MainActor struct OnsenTests {
    typealias Scene = ColonyTests.Scene
    static let today = ColonyTests.today

    static func capys(_ scene: Scene, _ home: Wild.Home = .day(today)) -> [Capybara] { scene.alive(home).compactMap { $0 as? Capybara } }

    /// 露在水上的那一块：头顶的橘子不算。
    static func body(_ one: Capybara) -> CGRect {
        CGRect(x: one.at.x - Capybara.body.half * one.size, y: one.at.y - Capybara.body.tall * one.size, width: 2 * Capybara.body.half * one.size, height: (Capybara.body.tall + Capybara.body.down) * one.size)
    }

    /// 整只都在画面里，不挡着数字、按钮；谁也不把谁整个挡住。换着日子跑。
    @Test(arguments: [3, 6, 10]) func swimsClearOfTheTextAndEachOther(count: Int) {
        var looks = 0.0, over = 0.0, hidden = 0.0, moving = 0.0
        for later in 0..<4 {
            let day = Self.today + later, scene = Scene(.onsen, .init(pages: [.init(day: day, count: count, gone: [])], stored: 0), at: day)
            for _ in 0..<40 {
                scene.run(0.75)
                let all = Self.capys(scene, .day(day))
                for one in all {
                    let body = Self.body(one)
                    looks += 1
                    #expect(body.minX > -12 && body.maxX < 414 && body.minY > 50 && body.maxY < 810, "\(body)")
                    if ([ColonyTests.words] + ColonyTests.signs).contains(where: { $0.intersects(body.insetBy(dx: 12, dy: 12)) }) { over += 1 }
                    if all.contains(where: { $0.at.y > one.at.y && Capybara.gap($0.at - one.at, $0.size, one.size) < 0.45 }) { hidden += 1 }
                    if one.mood == .swim { moving += 1 }
                }
            }
        }
        #expect(over / looks < 0.01 && hidden / looks < 0.01, "\(over / looks) \(hidden / looks)")
        // 总在动：一多半在划。
        #expect(moving / looks > 0.4, "\(moving / looks)")
    }

    @Test func fewerPortionsMeanBiggerCapybaras() {
        #expect((3..<10).allSatisfy { Onsen.size(of: $0) > Onsen.size(of: $0 + 1) })
    }

    /// 花掉的开出近的那边，橘子留在原处漂着；放回来从水底下钻回来，正好从橘子底下冒头，橘子又跳上去。
    @Test func aSpentCapybaraLeavesItsFruitBehind() throws {
        let scene = Scene(.onsen)
        scene.run(2)
        for slot in 0..<6 {
            let before = try #require(scene.one(slot) as? Capybara)
            #expect(before.fruit.place == .worn)
            scene.place.fill(ColonyTests.stock(gone: [slot]))
            var fast = 0.0
            scene.run(3.4) {
                guard let one = scene.one(slot) as? Capybara, one.act == .leave else { return }
                fast = max(fast, one.speed)
            }
            let out = try #require(scene.one(slot) as? Capybara)
            #expect(out.act == .gone && fast > 300 && out.fruit.place == .afloat && abs(out.fruit.lift) < 1 && simd_distance(out.fruit.at, before.at) < 50 * before.size, "\(slot) \(fast) \(out.fruit)")
            scene.place.fill(ColonyTests.stock())
            var deep = 0.0
            scene.run(3.4) {
                guard let one = scene.one(slot) as? Capybara, one.act == .back else { return }
                deep = min(deep, one.float)
            }
            let back = try #require(scene.one(slot) as? Capybara)
            #expect(back.act == .roam && deep < -40 && back.fruit.place == .worn && abs(back.float) < 20, "\(slot) \(deep) \(back.fruit.place)")
        }
        // 份数改少了走掉的、存下的，橘子顶着走。
        scene.place.fill(ColonyTests.stock(stowed: true, stored: 6))
        scene.run(3.4)
        #expect(Self.capys(scene, .store).allSatisfy { $0.fruit.place == .worn })
    }

    /// 泡在一起的都在空着的那一块里，谁也不占别人的位置；再来一只，前面的都不用挪；走了一只，外面的补进来。
    @Test func theSoakHasRoomForEveryone() {
        for (size, clear) in [(CGSize(width: 402, height: 874), 262.0), (CGSize(width: 375, height: 667), 233), (CGSize(width: 440, height: 956), 280)] {
            let place = Onsen(), top = size.height * 0.24
            place.arrange(.init(size: size, leaf: .zero, leafRadius: 160, words: ColonyTests.words, signs: [], clear: CGRect(x: 0, y: top, width: size.width, height: clear), roof: 40, floor: size.height))
            place.lens.along = Double(Self.today.number)
            for stored in [1, 5, 20, Onsen.capacity] {
                place.fill(ColonyTests.stock(stored: stored))
                let all = place.ones.filter { $0.home == .store }
                #expect(Set(all.map(\.pad)).count == stored)
                for one in all {
                    // 都朝着看的人：横着只有肩膀那么宽。
                    let body = Self.body(one).insetBy(dx: 26 * one.size, dy: 0), room = CGRect(x: 0, y: top, width: size.width, height: clear)
                    #expect(room.insetBy(dx: -2, dy: -10).contains(body), "\(size) \(stored) \(body)")
                }
            }
        }
        let scene = Scene(.onsen, stored: 40), before = Self.capys(scene, .store).map(\.pad)
        scene.place.fill(ColonyTests.stock(stored: 41))
        #expect(Self.capys(scene, .store).map(\.pad).prefix(40) == before.prefix(40))
        scene.place.fill(ColonyTests.stock(stored: 30))
        #expect(Set(Self.capys(scene, .store).compactMap(\.pad)) == Set(0..<30))
    }

    /// 点一下水面，波纹过到哪，哪只头上的橘子就跳一下：近的先跳，远的后跳，几秒以后都又落回头上。
    @Test func tappingTheSpringTossesTheFruitInTurn() {
        let scene = Scene(.onsen, stored: 40), spot = SIMD2(150.0, 380.0)
        scene.place.lens.rise = 1
        scene.place.calm = true
        scene.run(4)
        let spots = Dictionary(uniqueKeysWithValues: Self.capys(scene, .store).map { ($0.pad!, $0.at) })
        scene.place.stir(at: CGPoint(x: spot.x, y: spot.y), on: nil)
        var up: [Int: Double] = [:]
        let start = scene.now
        scene.run(2) {
            for one in Self.capys(scene, .store) where one.fruit.lift > 3 && up[one.pad!] == nil { up[one.pad!] = scene.now - start }
        }
        #expect(up.count == 40)
        let order = up.sorted { $0.value < $1.value }.map { simd_distance(spots[$0.key]!, spot) }
        #expect(order.prefix(8).reduce(0, +) < 0.7 * order.suffix(8).reduce(0, +))
        scene.run(3)
        #expect(Self.capys(scene, .store).allSatisfy { $0.fruit.place == .worn && $0.fruit.lift == 0 && $0.cue == nil })
    }

    /// 手机往哪边歪，整群就往哪边漂，都留在画面里；扶正了再慢慢漂回来。
    @Test func tiltingThePhoneMakesThemDrift() {
        let scene = Scene(.onsen, stored: 12)
        scene.place.lens.rise = 1
        func middle(_ x: Double, _ seconds: Double) -> Double {
            scene.run(seconds) { scene.place.feel(pull: CGVector(dx: x, dy: 0.6), shake: .zero, over: 1 / 60) }
            let all = Self.capys(scene, .store)
            #expect(all.allSatisfy { $0.at.x > 8 && $0.at.x < 394 })
            return all.map(\.at.x).reduce(0, +) / 12
        }
        let start = middle(0, 4), right = middle(0.8, 2), left = middle(-0.8, 3.5), back = middle(0, 8)
        #expect(right > start + 20 && left < start - 20 && abs(back - start) < 14, "\(start) \(right) \(left) \(back)")
    }

    /// 还没轮到的闭着眼睡，头上没有橘子；点一只，睁开一只眼又闭上；轮到了，橘子一个接一个从天上掉到头上，砸醒了。
    @Test func fruitFallsOnTheSleepers() throws {
        let scene = Scene(.onsen), home = Wild.Home.day(ColonyTests.tomorrow)
        #expect(Self.capys(scene, home).allSatisfy { $0.mood == .asleep && $0.fruit.place == .none && $0.pose.lids > 0.9 } && Self.capys(scene).allSatisfy { $0.fruit.place == .worn && $0.mood != .asleep })
        scene.place.lens.along += 1
        scene.run(1)
        scene.place.refuse(3, on: ColonyTests.tomorrow)
        scene.run(0.6)
        let poked = try #require(scene.one(3, on: ColonyTests.tomorrow) as? Capybara)
        #expect(min(poked.pose.left, poked.pose.right) < 0.3 && poked.pose.lids > 0.9 && poked.mood == .asleep)
        scene.run(3)
        #expect(try #require(scene.one(3, on: ColonyTests.tomorrow) as? Capybara).pose.left > 0.9)
        scene.place.fill(ColonyTests.stock(tomorrow: false))
        var seen = Set<Int>(), high = 0.0
        scene.run(3.5) {
            seen.insert(Self.capys(scene, home).count { $0.mood != .asleep })
            high = max(high, Self.capys(scene, home).map(\.fruit.lift).max() ?? 0)
        }
        #expect(seen.count >= 5 && high > 150 && Self.capys(scene, home).allSatisfy { $0.fruit.place == .worn && $0.mood != .asleep }, "\(seen) \(high)")
    }

    /// 一圈一圈的波纹、水花、泡泡不会越积越多。
    @Test func ripplesNeverPileUp() throws {
        let scene = Scene(.onsen, count: 10, stored: 60), onsen = try #require(scene.place as? Onsen)
        var rings = 0, foams = 0, puffs = 0, bubbles = 0
        for round in 0..<20 {
            scene.place.fill(ColonyTests.stock(count: 10, gone: round % 2 == 0 ? Set(0..<10) : [], stored: 60))
            scene.run(1.5) {
                let shot = onsen.shot
                (rings, foams, puffs, bubbles) = (max(rings, shot.rings.count), max(foams, shot.foams.count), max(puffs, shot.puffs.count), max(bubbles, shot.bubbles.count))
            }
        }
        #expect(rings > 20 && rings <= OnsenPaint.mostRings && foams <= OnsenPaint.mostFoams && puffs <= OnsenPaint.mostPuffs && bubbles <= OnsenPaint.mostBubbles, "\(rings) \(foams) \(puffs) \(bubbles)")
        scene.place.fill(ColonyTests.stock(count: 10, stored: 60))
        scene.place.hush(true)
        #expect(onsen.shot.foams.isEmpty && onsen.shot.puffs.isEmpty && onsen.shot.bubbles.isEmpty)
    }

    /// 和着色器里的一一对得上；单独一只的照片底下是透明的，水纹、倒影不碰到边。
    @Test func paintsPortraits() async throws {
        #expect(MemoryLayout<OnsenPaint.Shape>.stride == 80 && MemoryLayout<OnsenPaint.Ball>.stride == 48 && MemoryLayout<OnsenPaint.Ring>.stride == 48 && MemoryLayout<OnsenPaint.Puff>.stride == 32 && MemoryLayout<OnsenPaint.Foam>.stride == 16)
        guard let device = MTLCreateSystemDefaultDevice() else { return }
        let paint = try #require(await OnsenPaint.make(device)), wide = 150, high = 100
        let frame = CGRect(x: -72, y: -54, width: Double(wide), height: Double(high))
        for asleep in [false, true] {
            for (index, stance) in CapybaraSkin.stances.enumerated() {
                let image = try #require(paint.portrait(stance, asleep: asleep, order: index, in: frame, size: 1, scale: 1))
                #expect(image.width == wide && image.height == high)
                let data = try #require(image.dataProvider?.data), bytes = try #require(CFDataGetBytePtr(data))
                func alpha(_ x: Int, _ y: Int) -> UInt8 { bytes[y * image.bytesPerRow + x * 4 + 3] }
                #expect(alpha(72, 42) > 200, "\(index) \(alpha(72, 42))")
                for x in 0..<wide { #expect(alpha(x, 0) <= 3 && alpha(x, high - 1) <= 3, "\(index) \(x) \(alpha(x, 0)) \(alpha(x, high - 1))") }
                for y in 0..<high { #expect(alpha(0, y) <= 3 && alpha(wide - 1, y) <= 3, "\(index) \(y) \(alpha(0, y)) \(alpha(wide - 1, y))") }
            }
        }
    }
}
