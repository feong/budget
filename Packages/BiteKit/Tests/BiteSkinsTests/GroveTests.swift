import BiteCore
import CoreGraphics
import Foundation
import Metal
import simd
import Testing
@testable import BiteSkins

/// 刺猬那地落叶自己的规矩：怎么走、怎么滚，花掉时怎么滚出去，存放处里怎么站成合唱队、怎么应手指和手机，没轮到时怎么盖着叶子睡。和别的地方一样的规矩在 `ColonyTests`。
@MainActor struct GroveTests {
    typealias Scene = ColonyTests.Scene
    static let today = ColonyTests.today

    static func hogs(_ scene: Scene, _ home: Wild.Home = .day(today)) -> [Hedgehog] { scene.alive(home).compactMap { $0 as? Hedgehog } }

    /// 从头到脚占的一块。
    static func body(_ one: Hedgehog) -> CGRect {
        CGRect(x: one.at.x - Hedgehog.body.half * one.size, y: one.at.y - Hedgehog.body.tall * one.size, width: 2 * Hedgehog.body.half * one.size, height: (Hedgehog.body.tall + Hedgehog.body.down) * one.size)
    }

    /// 整只都在画面里，不踩到数字、按钮上；谁也不把谁整个挡住。换着日子跑。
    @Test(arguments: [3, 6, 10]) func wandersClearOfTheTextAndEachOther(count: Int) {
        var looks = 0.0, over = 0.0, hidden = 0.0, moving = 0.0, moods = Set<String>()
        for later in 0..<4 {
            let day = Self.today + later, scene = Scene(.grove, .init(pages: [.init(day: day, count: count, gone: [])], stored: 0), at: day)
            for _ in 0..<40 {
                scene.run(0.75)
                let all = Self.hogs(scene, .day(day))
                for one in all {
                    let body = Self.body(one)
                    looks += 1
                    moods.insert("\(one.mood)")
                    #expect(body.minX > -10 && body.maxX < 412 && body.minY > 50 && body.maxY < 800, "\(body)")
                    if ([ColonyTests.words] + ColonyTests.signs).contains(where: { $0.intersects(body.insetBy(dx: 8, dy: 8)) }) { over += 1 }
                    if all.contains(where: { $0.at.y > one.at.y && Hedgehog.gap($0.at - one.at, $0.size, one.size) < 0.45 }) { hidden += 1 }
                    if one.mood == .wander || one.mood == .tumble { moving += 1 }
                }
            }
        }
        #expect(over / looks < 0.01 && hidden / looks < 0.01, "\(over / looks) \(hidden / looks)")
        // 总在动：一多半在走。走一走，嗅一嗅，站起来看看，滚一圈，都有。
        #expect(moving / looks > 0.4 && moods.isSuperset(of: ["wander", "sniff", "look", "tumble"]), "\(moving / looks) \(moods)")
    }

    @Test func fewerPortionsMeanBiggerHedgehogs() {
        #expect((3..<10).allSatisfy { Grove.size(of: $0) > Grove.size(of: $0 + 1) })
    }

    /// 自己玩的时候滚的是正好一圈：打开时头朝上，走了一圈那么远；没滚出画面，也没停在半路。
    @Test func aTumbleIsOneWholeTurn() {
        var tumbles = 0
        for later in 0..<8 {
            let day = Self.today + later, scene = Scene(.grove, .init(pages: [.init(day: day, count: 4, gone: [])], stored: 0), at: day)
            var from: [Int: Hedgehog] = [:], most: [Int: Double] = [:]
            scene.run(30) {
                for one in Self.hogs(scene, .day(day)) {
                    let slot = one.tag!.slot
                    if one.mood == .tumble {
                        if from[slot] == nil { (from[slot], most[slot]) = (one, 0) }
                        most[slot] = max(most[slot]!, abs(one.spin))
                    } else if let start = from[slot] {
                        let far = simd_length(Hedgehog.ground(one.at - start.at)) / one.size
                        tumbles += 1
                        #expect(far > 0.9 * 2 * .pi * Hedgehog.round && far < 1.15 * 2 * .pi * Hedgehog.round, "\(day) \(slot) \(far)")
                        #expect(most[slot]! > 0.72 * 2 * .pi, "\(day) \(slot) \(most[slot]!)")
                        from[slot] = nil
                    }
                }
            }
        }
        #expect(tumbles > 8, "\(tumbles)")
    }

    /// 花掉的团成球，蹦一下，滚出近的那边，一路扬起叶子；放回来也从那边滚回来，打开。
    @Test func aSpentHedgehogRollsAway() throws {
        let scene = Scene(.grove), grove = try #require(scene.place as? Grove)
        scene.run(2)
        let calm = grove.shot.leaves.count
        scene.place.fill(ColonyTests.stock(gone: [2]))
        var last: Hedgehog?, high = 0.0, most = 0
        scene.run(3.4) {
            most = max(most, grove.shot.leaves.count)
            guard let one = scene.one(2) as? Hedgehog, one.act == .leave else { return }
            (last, high) = (one, max(high, one.lift))
        }
        let out = try #require(last)
        #expect(out.balled && abs(out.spin) > .pi && out.speed > 300 && high > 9 && (out.at.x < -40 || out.at.x > 442), "\(out.at) \(out.speed) \(high) \(out.spin)")
        #expect(most > calm + 10, "\(calm) \(most)")
        scene.place.fill(ColonyTests.stock())
        scene.run(0.1)
        let back = try #require(scene.one(2) as? Hedgehog)
        #expect(back.balled && (back.at.x < 0) == (out.at.x < 0))
        scene.run(3)
        let home = try #require(scene.one(2) as? Hedgehog)
        #expect(home.act == .roam && home.pose.curl < 0.1 && home.spin == 0)
    }

    /// 站成几排的都在空着的那一块里，谁也不占别人的位置；再来一只，前面的都不用挪；走了一只，外面的补进来。
    @Test func theChoirHasRoomForEveryone() {
        for (size, clear) in [(CGSize(width: 402, height: 874), 262.0), (CGSize(width: 375, height: 667), 233), (CGSize(width: 440, height: 956), 280)] {
            let place = Grove(), top = size.height * 0.24
            place.arrange(.init(size: size, leaf: .zero, leafRadius: 160, words: ColonyTests.words, signs: [], clear: CGRect(x: 0, y: top, width: size.width, height: clear), roof: 40, floor: size.height))
            place.lens.along = Double(Self.today.number)
            for stored in [1, 5, 20, Grove.capacity] {
                place.fill(ColonyTests.stock(stored: stored))
                let all = place.ones.filter { $0.home == .store }
                #expect(Set(all.map(\.pad)).count == stored)
                for one in all {
                    // 站着的：窄，头顶高。
                    let body = CGRect(x: one.at.x - 34 * one.size, y: one.at.y - 62 * one.size, width: 68 * one.size, height: 72 * one.size), room = CGRect(x: 0, y: top, width: size.width, height: clear)
                    #expect(room.insetBy(dx: -2, dy: -8).contains(body), "\(size) \(stored) \(body)")
                }
            }
        }
        let scene = Scene(.grove, stored: 40), before = Self.hogs(scene, .store).map(\.pad)
        scene.place.fill(ColonyTests.stock(stored: 41))
        #expect(Self.hogs(scene, .store).map(\.pad).prefix(40) == before.prefix(40))
        scene.place.fill(ColonyTests.stock(stored: 30))
        #expect(Set(Self.hogs(scene, .store).compactMap(\.pad)) == Set(0..<30))
    }

    /// 合唱队都站着，脸朝着看的人；唱着唱着有音符飘上来，不会越积越多。
    @Test func theChoirStandsUpAndSings() throws {
        let scene = Scene(.grove, stored: 24), grove = try #require(scene.place as? Grove)
        scene.place.lens.rise = 1
        scene.run(3)
        var up = 0.0, looks = 0.0, notes = 0, sang = Set<Int>()
        for _ in 0..<160 {
            scene.run(0.25)
            for one in Self.hogs(scene, .store) {
                looks += 1
                if one.pose.rear > 0.6 { up += 1 }
                if one.pose.sing > 0.5 { sang.insert(one.pad!) }
                #expect(abs(Hedgehog.turn(from: -.pi / 2, to: one.heading)) < 0.5, "\(one.heading)")
            }
            notes = max(notes, grove.shot.notes.count)
        }
        #expect(up / looks > 0.6 && sang.count == 24 && notes > 2 && notes <= GrovePaint.mostNotes, "\(up / looks) \(sang.count) \(notes)")
    }

    /// 点一下叶子堆，从手指那里一圈一圈地团成球：近的先团，远的后团，几秒以后都又站好了。
    @Test func tappingTheChoirMakesThemCurlUpInTurn() {
        let scene = Scene(.grove, stored: 40), spot = SIMD2(150.0, 380.0)
        scene.place.lens.rise = 1
        scene.place.calm = true
        scene.run(4)
        let spots = Dictionary(uniqueKeysWithValues: Self.hogs(scene, .store).map { ($0.pad!, $0.at) })
        scene.place.stir(at: CGPoint(x: spot.x, y: spot.y), on: nil)
        var tight: [Int: Double] = [:]
        let start = scene.now
        scene.run(2) {
            for one in Self.hogs(scene, .store) where one.lift > 2 && tight[one.pad!] == nil { tight[one.pad!] = scene.now - start }
        }
        #expect(tight.count == 40)
        let order = tight.sorted { $0.value < $1.value }.map { simd_distance(spots[$0.key]!, spot) }
        #expect(order.prefix(8).reduce(0, +) < 0.7 * order.suffix(8).reduce(0, +))
        scene.run(3)
        #expect(Self.hogs(scene, .store).allSatisfy { !$0.aloft && $0.cue == nil && $0.duck == 0 })
    }

    /// 手机往哪边歪，整队就团起来往哪边滚，都留在画面里；扶正了再慢慢挪回来。
    @Test func tiltingThePhoneMakesThemRoll() {
        let scene = Scene(.grove, stored: 12)
        scene.place.lens.rise = 1
        var balls = 0
        func middle(_ x: Double, _ seconds: Double) -> Double {
            scene.run(seconds) {
                scene.place.feel(pull: CGVector(dx: x, dy: 0.6), shake: .zero, over: 1 / 60)
                balls = max(balls, Self.hogs(scene, .store).count(where: \.balled))
            }
            let all = Self.hogs(scene, .store)
            #expect(all.allSatisfy { $0.at.x > 8 && $0.at.x < 394 })
            return all.map(\.at.x).reduce(0, +) / 12
        }
        let start = middle(0, 4), right = middle(0.8, 1.6), left = middle(-0.8, 3), back = middle(0, 8)
        #expect(right > start + 20 && left < start - 20 && abs(back - start) < 14 && balls == 12, "\(start) \(right) \(left) \(back) \(balls)")
    }

    /// 还没轮到的盖着叶子闭着眼睡；点一只，睁开眼又睡了；轮到了，叶子一只接一只飞开。
    @Test func leavesCoverTheSleepersAndFlyOff() throws {
        let scene = Scene(.grove), home = Wild.Home.day(ColonyTests.tomorrow)
        #expect(Self.hogs(scene, home).allSatisfy { $0.mood == .asleep && $0.quilted && $0.pose.lid > 0.9 } && Self.hogs(scene).allSatisfy { !$0.quilted && $0.mood != .asleep })
        scene.place.lens.along += 1
        scene.run(1)
        scene.place.refuse(3, on: ColonyTests.tomorrow)
        scene.run(0.8)
        let poked = try #require(scene.one(3, on: ColonyTests.tomorrow) as? Hedgehog)
        #expect(poked.pose.lid < 0.4 && poked.mood == .asleep && poked.quilted)
        scene.run(3)
        #expect(try #require(scene.one(3, on: ColonyTests.tomorrow) as? Hedgehog).pose.lid > 0.9)
        scene.place.fill(ColonyTests.stock(tomorrow: false))
        var seen = Set<Int>()
        scene.run(3) { seen.insert(Self.hogs(scene, home).count { !$0.quilted }) }
        #expect(seen.count >= 5 && Self.hogs(scene, home).allSatisfy { !$0.quilted && $0.mood != .asleep }, "\(seen)")
    }

    /// 果子被拱着滚来滚去，一直在刺猬中间：不滚到数字上，试份数时也不滚到标题上。
    @Test func nutsStayAmongTheHedgehogs() throws {
        func watch(_ place: any Habitat, clearOf words: CGRect, _ run: (Double) -> Void) throws {
            let grove = try #require(place as? Grove)
            var looks = 0, low = Float.infinity, high = -Float.infinity
            for _ in 0..<60 {
                run(1)
                for nut in grove.shot.nuts where nut.at.y < 700 {
                    looks += 1
                    (low, high) = (min(low, nut.at.y), max(high, nut.at.y))
                    #expect(!words.insetBy(dx: -4, dy: -6).contains(CGPoint(x: Double(nut.at.x), y: Double(nut.at.y))), "\(nut.at)")
                }
            }
            #expect(looks > 100 && high - low > 60, "\(looks) \(low) \(high)")
        }
        let daily = Scene(.grove, count: 8), trial = TrialTests.Scene(.grove, count: 8)
        try watch(daily.place, clearOf: ColonyTests.words) { daily.run($0) }
        try watch(trial.place, clearOf: TrialTests.page.words) { trial.run($0) }
    }

    /// 扬起来的叶子会化进地里：花掉、放回、点来点去，怎么折腾都不会越积越多。减弱动态效果时一片都不动。
    @Test func leavesNeverPileUp() throws {
        let scene = Scene(.grove, count: 10, stored: 60), grove = try #require(scene.place as? Grove)
        var most = 0
        for round in 0..<16 {
            scene.place.fill(ColonyTests.stock(count: 10, gone: round % 2 == 0 ? Set(0..<10) : [], stored: 60))
            scene.place.stir(at: CGPoint(x: 60 + 20 * Double(round), y: 420), on: Self.today)
            scene.run(1.5) { most = max(most, grove.shot.leaves.count) }
        }
        #expect(most > 60 && most <= GrovePaint.mostLeaves, "\(most)")
        scene.place.fill(ColonyTests.stock(count: 10, stored: 60))
        scene.place.hush(true)
        scene.run(0.5)
        let before = grove.shot.leaves.map(\.at)
        scene.run(2)
        #expect(grove.shot.leaves.map(\.at) == before && grove.shot.notes.isEmpty)
    }

    /// 和着色器里的一一对得上；单独一只的照片底下是透明的，影子不碰到边。
    @Test func paintsPortraits() async throws {
        #expect(MemoryLayout<GrovePaint.Shape>.stride == 96 && MemoryLayout<GrovePaint.Leaf>.stride == 48 && MemoryLayout<GrovePaint.Nut>.stride == 48 && MemoryLayout<GrovePaint.Note>.stride == 32)
        guard let device = MTLCreateSystemDefaultDevice() else { return }
        let paint = try #require(await GrovePaint.make(device)), wide = 130, high = 104
        let frame = CGRect(x: -58, y: -66, width: Double(wide), height: Double(high))
        for asleep in [false, true] {
            for (index, stance) in HedgehogSkin.stances.enumerated() {
                let image = try #require(paint.portrait(stance, asleep: asleep, order: index, in: frame, size: 1, scale: 1))
                #expect(image.width == wide && image.height == high)
                let data = try #require(image.dataProvider?.data), bytes = try #require(CFDataGetBytePtr(data))
                func alpha(_ x: Int, _ y: Int) -> UInt8 { bytes[y * image.bytesPerRow + x * 4 + 3] }
                #expect(alpha(58, 48) == 255, "\(index)")
                for x in 0..<wide { #expect(alpha(x, 0) <= 2 && alpha(x, high - 1) <= 2, "\(index) \(x) \(alpha(x, 0)) \(alpha(x, high - 1))") }
                for y in 0..<high { #expect(alpha(0, y) <= 2 && alpha(wide - 1, y) <= 2, "\(index) \(y) \(alpha(0, y)) \(alpha(wide - 1, y))") }
            }
        }
    }
}
