import BiteCore
import CoreGraphics
import Foundation
import Metal
import simd
import Testing
@testable import BiteSkins

/// 螃蟹那片沙滩自己的规矩：怎么横着跑，花掉时怎么跑出去，存放处里怎么站队、怎么应手指和手机，没轮到时怎么埋着。和别的地方一样的规矩在 `ColonyTests`。
@MainActor struct BeachTests {
    typealias Scene = ColonyTests.Scene
    static let today = ColonyTests.today

    static func crabs(_ scene: Scene, _ home: Wild.Home = .day(today)) -> [Crab] { scene.alive(home).compactMap { $0 as? Crab } }

    /// 从眼睛到脚尖占的一块。
    static func body(_ one: Crab) -> CGRect {
        CGRect(x: one.at.x - Crab.body.half * one.size, y: one.at.y - Crab.body.tall * one.size, width: 2 * Crab.body.half * one.size, height: (Crab.body.tall + Crab.body.down) * one.size)
    }

    /// 整只都在画面里，不踩到数字、按钮上；谁也不把谁整个挡住。换着日子跑。
    @Test(arguments: [3, 6, 10]) func scuttlesClearOfTheTextAndEachOther(count: Int) {
        var looks = 0.0, over = 0.0, hidden = 0.0, moving = 0.0, forward = 0.0, runs = 0.0
        for later in 0..<4 {
            let day = Self.today + later, scene = Scene(.beach, .init(pages: [.init(day: day, count: count, gone: [])], stored: 0), at: day)
            for _ in 0..<40 {
                scene.run(0.75)
                let all = Self.crabs(scene, .day(day))
                for one in all {
                    let body = Self.body(one)
                    looks += 1
                    #expect(body.minX > -8 && body.maxX < 410 && body.minY > 56 && body.maxY < 800, "\(body)")
                    if ([ColonyTests.words] + ColonyTests.signs).contains(where: { $0.intersects(body.insetBy(dx: 8, dy: 8)) }) { over += 1 }
                    if all.contains(where: { $0.at.y > one.at.y && Crab.gap($0.at - one.at, $0.size, one.size) < 0.45 }) { hidden += 1 }
                    if one.mood == .scuttle { moving += 1 }
                    // 螃蟹横着走：跑起来脸朝着的方向和去的方向差不多是直角。
                    if one.speed > 40 {
                        runs += 1
                        if abs(cos(atan2(one.run.y, one.run.x) - one.heading)) > 0.62 { forward += 1 }
                    }
                }
            }
        }
        #expect(over / looks < 0.01 && hidden / looks < 0.01, "\(over / looks) \(hidden / looks)")
        // 总在动：一多半在跑。
        #expect(moving / looks > 0.4, "\(moving / looks)")
        #expect(runs > 40 && forward / runs < 0.05, "\(forward / runs) \(runs)")
    }

    @Test func fewerPortionsMeanBiggerCrabs() {
        #expect((3..<10).allSatisfy { Beach.size(of: $0) > Beach.size(of: $0 + 1) })
    }

    /// 花掉的蹦一下，举着两只钳子横着跑出近的那边；放回来也从那边跑回来，停住，放下钳子。
    @Test func aSpentCrabRunsOffWithItsClawsUp() throws {
        let scene = Scene(.beach)
        scene.run(2)
        scene.place.fill(ColonyTests.stock(gone: [2]))
        var last: Crab?, high = 0.0
        scene.run(3.4) {
            guard let one = scene.one(2) as? Crab, one.act == .leave else { return }
            (last, high) = (one, max(high, one.lift))
        }
        let out = try #require(last)
        #expect(min(out.pose.left, out.pose.right) > 0.8 && out.speed > 300 && high > 5 && (out.at.x < -40 || out.at.x > 442), "\(out.at) \(out.speed) \(high)")
        scene.place.fill(ColonyTests.stock())
        scene.run(0.1)
        let back = try #require(scene.one(2) as? Crab)
        #expect(back.pose.claws > 0.6 && (back.at.x < 0) == (out.at.x < 0))
        scene.run(3)
        #expect((try #require(scene.one(2) as? Crab)).act == .roam)
    }

    /// 站的队都在空着的那一块里，谁也不占别人的位置；再来一只，前面的都不用挪；走了一只，外面的补进来。
    @Test func theParadeHasRoomForEveryone() {
        for (size, clear) in [(CGSize(width: 402, height: 874), 262.0), (CGSize(width: 375, height: 667), 233), (CGSize(width: 440, height: 956), 280)] {
            let place = Beach(), top = size.height * 0.24
            place.arrange(.init(size: size, leaf: .zero, leafRadius: 160, words: ColonyTests.words, signs: [], clear: CGRect(x: 0, y: top, width: size.width, height: clear), roof: 40, floor: size.height))
            place.lens.along = Double(Self.today.number)
            for stored in [1, 5, 20, Beach.capacity] {
                place.fill(ColonyTests.stock(stored: stored))
                let all = place.ones.filter { $0.home == .store }
                #expect(Set(all.map(\.pad)).count == stored)
                for one in all {
                    let body = Self.body(one), room = CGRect(x: 0, y: top, width: size.width, height: clear)
                    #expect(room.insetBy(dx: -2, dy: -8).contains(body), "\(size) \(stored) \(body)")
                }
            }
        }
        let scene = Scene(.beach, stored: 40), before = Self.crabs(scene, .store).map(\.pad)
        scene.place.fill(ColonyTests.stock(stored: 41))
        #expect(Self.crabs(scene, .store).map(\.pad).prefix(40) == before.prefix(40))
        scene.place.fill(ColonyTests.stock(stored: 30))
        #expect(Set(Self.crabs(scene, .store).compactMap(\.pad)) == Set(0..<30))
    }

    /// 点一下沙子，从手指那里一圈一圈地钻进沙里：近的先钻，远的后钻，几秒以后都又站好了。
    @Test func tappingTheParadeSendsThemUnderInTurn() {
        let scene = Scene(.beach, stored: 40), spot = SIMD2(150.0, 380.0)
        scene.place.lens.rise = 1
        scene.place.calm = true
        scene.run(4)
        let spots = Dictionary(uniqueKeysWithValues: Self.crabs(scene, .store).map { ($0.pad!, $0.at) })
        scene.place.stir(at: CGPoint(x: spot.x, y: spot.y), on: nil)
        var under: [Int: Double] = [:]
        let start = scene.now
        scene.run(2) {
            for one in Self.crabs(scene, .store) where one.pose.bury > 0.5 && under[one.pad!] == nil { under[one.pad!] = scene.now - start }
        }
        #expect(under.count == 40)
        let order = under.sorted { $0.value < $1.value }.map { simd_distance(spots[$0.key]!, spot) }
        #expect(order.prefix(8).reduce(0, +) < 0.7 * order.suffix(8).reduce(0, +))
        scene.run(3)
        #expect(Self.crabs(scene, .store).allSatisfy { !$0.aloft && $0.cue == nil && $0.pose.bury < 0.05 })
    }

    /// 手机往哪边歪，整队就往哪边跑，都留在画面里；扶正了再慢慢挪回来。
    @Test func tiltingThePhoneMakesThemRun() {
        let scene = Scene(.beach, stored: 12)
        scene.place.lens.rise = 1
        func middle(_ x: Double, _ seconds: Double) -> Double {
            scene.run(seconds) { scene.place.feel(pull: CGVector(dx: x, dy: 0.6), shake: .zero, over: 1 / 60) }
            let all = Self.crabs(scene, .store)
            #expect(all.allSatisfy { $0.at.x > 8 && $0.at.x < 394 })
            return all.map(\.at.x).reduce(0, +) / 12
        }
        let start = middle(0, 4), right = middle(0.8, 1.6), left = middle(-0.8, 3), back = middle(0, 8)
        #expect(right > start + 20 && left < start - 20 && abs(back - start) < 14, "\(start) \(right) \(left) \(back)")
    }

    /// 还没轮到的都埋在沙里，只露着眼睛；点一只，伸出钳子摆两下又埋回去；轮到了一只接一只蹦出来。
    @Test func sleepersShowOnlyTheirEyes() throws {
        let scene = Scene(.beach), home = Wild.Home.day(ColonyTests.tomorrow)
        #expect(Self.crabs(scene, home).allSatisfy { $0.mood == .buried && $0.pose.bury > 0.95 && $0.pose.leftEye > 0.9 && $0.pose.rightEye > 0.9 } && Self.crabs(scene).allSatisfy { $0.pose.bury < 0.05 && $0.mood != .buried })
        scene.place.lens.along += 1
        scene.run(1)
        scene.place.refuse(3, on: ColonyTests.tomorrow)
        var claw = 0.0
        scene.run(1.5) { claw = max(claw, (scene.one(3, on: ColonyTests.tomorrow) as? Crab)?.pose.claws ?? 0) }
        #expect(claw > 0.6, "\(claw)")
        scene.run(1.5)
        let poked = try #require(scene.one(3, on: ColonyTests.tomorrow) as? Crab)
        #expect(poked.pose.bury > 0.9 && poked.mood == .buried)
        scene.place.fill(ColonyTests.stock(tomorrow: false))
        var seen = Set<Int>(), high = 0.0
        scene.run(3) {
            seen.insert(Self.crabs(scene, home).count { $0.mood != .buried })
            high = max(high, Self.crabs(scene, home).map(\.lift).max() ?? 0)
        }
        #expect(seen.count >= 5 && high > 5 && Self.crabs(scene, home).allSatisfy { $0.pose.bury < 0.05 && $0.mood != .buried }, "\(seen) \(high)")
    }

    /// 跑过的地方有脚印，过一会儿就被风吹平：不会越积越多。
    @Test func tracksFadeAndNeverPileUp() throws {
        let scene = Scene(.beach, count: 10, stored: 60), beach = try #require(scene.place as? Beach)
        var most = 0
        for _ in 0..<40 {
            scene.run(1)
            most = max(most, beach.shot.prints.count)
        }
        #expect(most > 20 && most <= BeachPaint.mostPrints, "\(most)")
        // 翻页时左右两天的景都在：跑出来的脚印再多，也不把它们挤掉。
        let both = try #require(Scene(.beach).place as? Beach)
        (both.lens.rise, both.lens.along) = (0.35, both.lens.along + 0.5)
        let scenery = both.shot.prints.count
        #expect(scenery > 10 && scenery + Beach.mostSteps <= BeachPaint.mostPrints, "\(scenery)")
        scene.place.hush(true)
        let untrodden = try #require(Scene(.beach).place as? Beach)
        #expect(beach.shot.prints.count == untrodden.shot.prints.count && beach.shot.puffs.isEmpty && beach.shot.bubbles.isEmpty)
    }

    /// 和着色器里的一一对得上；单独一只的照片底下是透明的，影子不碰到边。
    @Test func paintsPortraits() async throws {
        #expect(MemoryLayout<BeachPaint.Shape>.stride == 112 && MemoryLayout<BeachPaint.Print>.stride == 32 && MemoryLayout<BeachPaint.Puff>.stride == 32 && MemoryLayout<Ground.Bubble>.stride == 16)
        guard let device = MTLCreateSystemDefaultDevice() else { return }
        let paint = try #require(await BeachPaint.make(device)), wide = 150, high = 100
        let frame = CGRect(x: -65, y: -57, width: Double(wide), height: Double(high))
        for asleep in [false, true] {
            for (index, stance) in CrabSkin.stances.enumerated() {
                let image = try #require(paint.portrait(stance, asleep: asleep, order: index, in: frame, size: 1, scale: 1))
                #expect(image.width == wide && image.height == high)
                let data = try #require(image.dataProvider?.data), bytes = try #require(CFDataGetBytePtr(data))
                func alpha(_ x: Int, _ y: Int) -> UInt8 { bytes[y * image.bytesPerRow + x * 4 + 3] }
                if !asleep { #expect(alpha(65, 47) == 255, "\(index)") }
                for x in 0..<wide { #expect(alpha(x, 0) <= 2 && alpha(x, high - 1) <= 2, "\(index) \(x) \(alpha(x, 0)) \(alpha(x, high - 1))") }
                for y in 0..<high { #expect(alpha(0, y) <= 2 && alpha(wide - 1, y) <= 2, "\(index) \(y) \(alpha(0, y)) \(alpha(wide - 1, y))") }
            }
        }
    }
}
