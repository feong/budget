import BiteCore
import CoreGraphics
import Foundation
import Metal
import simd
import Testing
@testable import BiteSkins

/// 水母那片海自己的规矩：怎么游，花掉时怎么蹿出去，触手怎么拖着，存放处里怎么聚成一群、怎么应手指和手机。和别的地方一样的规矩在 `ColonyTests`。
@MainActor struct SeaTests {
    typealias Scene = ColonyTests.Scene
    static let today = ColonyTests.today

    static func jellies(_ scene: Scene, _ home: Wild.Home = .day(today)) -> [Jelly] { scene.alive(home).compactMap { $0 as? Jelly } }

    /// 伞占的一块：触手不算，那是半透明的细线。
    static func bell(_ one: Jelly) -> CGRect { CGRect(x: one.middle.x - one.size, y: one.middle.y - 0.8 * one.size, width: 2 * one.size, height: 1.6 * one.size) }

    /// 伞整个在画面里，不压着数字、按钮；谁的伞也不把谁的挡住一半。换着日子跑。
    @Test(arguments: [3, 6, 10]) func swimsClearOfTheTextAndEachOther(count: Int) {
        var looks = 0.0, over = 0.0, hidden = 0.0
        for later in 0..<4 {
            let day = Self.today + later, scene = Scene(.sea, .init(pages: [.init(day: day, count: count, gone: [])], stored: 0), at: day)
            for _ in 0..<40 {
                scene.run(0.75)
                let all = Self.jellies(scene, .day(day))
                for one in all {
                    let bell = Self.bell(one)
                    looks += 1
                    #expect(bell.minX > -10 && bell.maxX < 412 && bell.minY > 40 && bell.maxY < 800, "\(bell)")
                    if ([ColonyTests.words] + ColonyTests.signs).contains(where: { $0.intersects(bell.insetBy(dx: 8, dy: 8)) }) { over += 1 }
                    if all.contains(where: { $0.tag != one.tag && $0.size > one.size && simd_distance($0.middle, one.middle) < 0.8 * $0.size }) { hidden += 1 }
                }
            }
        }
        #expect(over / looks < 0.01 && hidden / looks < 0.01, "\(over / looks) \(hidden / looks)")
    }

    @Test func fewerPortionsMeanBiggerJellyfish() {
        #expect((3..<10).allSatisfy { Sea.size(of: $0) > Sea.size(of: $0 + 1) })
    }

    /// 一天里每种颜色最多两只，刚摆出来时同样颜色的不挨在一起。
    @Test(arguments: [7, 10]) func neighboursAreOfDifferentColours(count: Int) {
        for later in 0..<30 {
            let day = Self.today + later, scene = Scene(.sea, .init(pages: [.init(day: day, count: count, gone: [])], stored: 0), at: day)
            let all = Self.jellies(scene, .day(day))
            #expect(Set(all.map(\.look)).count == Jelly.looks)
            for (index, one) in all.enumerated() {
                for other in all[(index + 1)...] where other.look == one.look { #expect(simd_distance(one.at, other.at) > 110, "\(day) \(simd_distance(one.at, other.at))") }
            }
        }
    }

    /// 花掉的先收紧，往上一蹿一蹿出了画面；放回来头朝下从上面游回来，到了再翻正。
    @Test func aSpentJellyfishShootsUpAndOut() throws {
        let scene = Scene(.sea)
        scene.run(2)
        scene.place.fill(ColonyTests.stock(gone: [2]))
        var last: Jelly?, tight = 0.0, fast = 0.0
        scene.run(3.4) {
            guard let one = scene.one(2) as? Jelly, one.act == .leave else { return }
            (last, tight, fast) = (one, max(tight, one.pulse), max(fast, -one.speed.y))
        }
        let out = try #require(last)
        #expect(out.at.y < -out.size && tight > 0.9 && fast > 400, "\(out.at) \(tight) \(fast)")
        scene.place.fill(ColonyTests.stock())
        scene.run(0.1)
        #expect(cos(try #require(scene.one(2) as? Jelly).turn) < -0.8)
        scene.run(3.4)
        #expect(cos(try #require(scene.one(2) as? Jelly).turn) > 0.7)
    }

    /// 触手一直连成一条软软的线：一节接一节，长短差不多，哪一节都不对折回去。翻着身游的时候也是。
    @Test func tentaclesTrailWithoutFolding() {
        let scene = Scene(.sea, stored: 12)
        scene.run(1)
        func check() {
            for one in scene.ones.compactMap({ $0 as? Jelly }) where one.act != .gone {
                let link = Jelly.long * one.size / Double(Jelly.knots - 1)
                var last = SIMD2<Double>.zero, way: SIMD2<Double>?
                #expect(one.tail[0] == 0 && one.tail[1] == 0)
                for k in 1..<Jelly.knots {
                    let spot = SIMD2(Double(one.tail[2 * k]), Double(one.tail[2 * k + 1])), step = spot - last, far = simd_length(step)
                    // 去存放处的路上越变越小，那几步还没缩完。
                    if one.act == .roam { #expect(far > 0.78 * link && far < 1.06 * link, "\(k) \(far / link)") }
                    if let way { #expect(simd_dot(way, step / far) > 0.86, "\(k)") }
                    (last, way) = (spot, step / far)
                }
            }
        }
        scene.place.fill(ColonyTests.stock(gone: [0, 1], stored: 12))
        scene.run(1.5, each: check)
        scene.place.fill(ColonyTests.stock(stored: 12))
        scene.run(3, each: check)
        scene.place.fill(ColonyTests.stock(stowed: true, stored: 18))
        scene.run(3.4, each: check)
    }

    /// 聚成的一群都在空着的那一块里，各有各的位置；再来一只，前面的都不用挪；走了几只，外面的补进来。
    @Test func theSchoolHasRoomForEveryone() {
        for (size, clear) in [(CGSize(width: 402, height: 874), 262.0), (CGSize(width: 375, height: 667), 233), (CGSize(width: 440, height: 956), 280)] {
            let place = Sea(), top = size.height * 0.24
            place.arrange(.init(size: size, leaf: .zero, leafRadius: 160, words: ColonyTests.words, signs: [], clear: CGRect(x: 0, y: top, width: size.width, height: clear), roof: 40, floor: size.height))
            place.lens.along = Double(Self.today.number)
            for stored in [1, 5, 20, Sea.capacity] {
                place.fill(ColonyTests.stock(stored: stored))
                let all = place.ones.filter { $0.home == .store }
                #expect(Set(all.map(\.pad)).count == stored)
                for one in all {
                    let bell = Self.bell(one), room = CGRect(x: 0, y: top, width: size.width, height: clear)
                    #expect(room.insetBy(dx: -4, dy: -8).contains(bell), "\(size) \(stored) \(bell)")
                }
            }
        }
        let scene = Scene(.sea, stored: 40), before = Self.jellies(scene, .store).map(\.pad)
        scene.place.fill(ColonyTests.stock(stored: 41))
        #expect(Self.jellies(scene, .store).map(\.pad).prefix(40) == before.prefix(40))
        scene.place.fill(ColonyTests.stock(stored: 30))
        #expect(Set(Self.jellies(scene, .store).compactMap(\.pad)) == Set(0..<30))
    }

    /// 点一下，光从手指那里一圈一圈传出去：近的先亮，远的后亮，都窜开一截；几秒以后又聚回来。
    @Test func tappingTheSchoolSendsLightOutInRings() {
        let scene = Scene(.sea, stored: 40), spot = SIMD2(201.0, 340.0)
        scene.place.lens.rise = 1
        scene.place.calm = true
        scene.run(4)
        let spots = Dictionary(uniqueKeysWithValues: Self.jellies(scene, .store).map { ($0.pad!, $0.at) })
        func spread() -> Double { Self.jellies(scene, .store).map { simd_distance($0.at, spot) }.reduce(0, +) / 40 }
        let before = spread()
        scene.place.stir(at: CGPoint(x: spot.x, y: spot.y), on: nil)
        var lit: [Int: Double] = [:], widest = 0.0
        let start = scene.now
        scene.run(1.6) {
            for one in Self.jellies(scene, .store) where one.flash > 0.5 && lit[one.pad!] == nil { lit[one.pad!] = scene.now - start }
            widest = max(widest, spread())
        }
        #expect(lit.count == 40 && widest > before + 8, "\(lit.count) \(before) \(widest)")
        let order = lit.sorted { $0.value < $1.value }.map { simd_distance(spots[$0.key]!, spot) }
        #expect(order.prefix(8).reduce(0, +) < 0.6 * order.suffix(8).reduce(0, +))
        scene.run(5)
        #expect(abs(spread() - before) < 5 && Self.jellies(scene, .store).allSatisfy { $0.flash < 0.05 && $0.cue == nil }, "\(before) \(spread())")
    }

    /// 手机往哪边歪，水就往哪边涌：整群漂过去，停下来了触手还被水带到前头；扶正了再慢慢漂回来。
    @Test func tiltingThePhoneSetsUpACurrent() {
        let scene = Scene(.sea, stored: 30)
        scene.place.lens.rise = 1
        func hold(_ x: Double, _ seconds: Double) -> (middle: Double, lean: Double) {
            scene.run(seconds) { scene.place.feel(pull: CGVector(dx: x, dy: 0.6), shake: .zero, over: 1 / 60) }
            let all = Self.jellies(scene, .store)
            #expect(all.allSatisfy { $0.at.x > 8 && $0.at.x < 394 })
            return (all.map(\.at.x).reduce(0, +) / 30, all.map { Double($0.tail[2 * Jelly.knots - 2]) / $0.size }.reduce(0, +) / 30)
        }
        // 先整群漂过去；停下来以后，触手还被水带着。
        let start = hold(0, 4), right = hold(0.8, 2.5), after = hold(0.8, 2.5), left = hold(-0.8, 3.5), then = hold(-0.8, 2), back = hold(0, 10)
        #expect(right.middle > start.middle + 25 && left.middle < start.middle - 25 && abs(back.middle - start.middle) < 14, "\(start) \(right) \(left) \(back)")
        #expect(after.lean > start.lean + 0.3 && then.lean < start.lean - 0.3, "\(start) \(after) \(then)")
    }

    /// 还没轮到的不亮；点一只，微微亮一下又灭了；轮到了一只接一只亮起来。
    @Test func theyLightUpOneByOne() throws {
        let scene = Scene(.sea), home = Wild.Home.day(ColonyTests.tomorrow)
        #expect(Self.jellies(scene, home).allSatisfy { $0.lit == 0 && $0.moored } && Self.jellies(scene).allSatisfy { $0.lit == 1 && !$0.moored })
        scene.place.lens.along += 1
        scene.run(1)
        scene.place.refuse(3, on: ColonyTests.tomorrow)
        scene.run(0.1)
        #expect(try #require(scene.one(3, on: ColonyTests.tomorrow) as? Jelly).flash > 0.3)
        scene.run(3)
        #expect(try #require(scene.one(3, on: ColonyTests.tomorrow) as? Jelly).flash < 0.05)
        scene.place.fill(ColonyTests.stock(tomorrow: false))
        var seen = Set<Int>()
        scene.run(3) { seen.insert(Self.jellies(scene, home).count { $0.lit > 0.5 }) }
        #expect(seen.count >= 5 && Self.jellies(scene, home).allSatisfy { $0.lit > 0.9 && !$0.moored })
    }

    /// 和着色器里的一一对得上；单独一只的照片四边是透明的，伞那里不是。
    @Test(arguments: [false, true]) func paintsPortraits(night: Bool) async throws {
        #expect(MemoryLayout<SeaPaint.Deep>.stride == 56 && MemoryLayout<SeaPaint.Bell>.stride == 112 && MemoryLayout<SeaPaint.Puff>.stride == 16)
        guard let device = MTLCreateSystemDefaultDevice() else { return }
        let paint = try #require(await SeaPaint.make(device)), wide = 65, high = 90
        let frame = CGRect(x: -32.5, y: -31, width: 65, height: 90)
        for asleep in [false, true] {
            let image = try #require(paint.portrait(JellyfishSkin.stances[1], night: night, asleep: asleep, order: 1, in: frame, size: 20, scale: 1))
            #expect(image.width == wide && image.height == high)
            let data = try #require(image.dataProvider?.data), bytes = try #require(CFDataGetBytePtr(data))
            func alpha(_ x: Int, _ y: Int) -> UInt8 { bytes[y * image.bytesPerRow + x * 4 + 3] }
            #expect(alpha(32, 24) > 70, "\(alpha(32, 24))")
            for x in 0..<wide { #expect(alpha(x, 0) <= 4 && alpha(x, high - 1) <= 4, "\(x) \(alpha(x, 0)) \(alpha(x, high - 1))") }
            for y in 0..<high { #expect(alpha(0, y) <= 4 && alpha(wide - 1, y) <= 4, "\(y) \(alpha(0, y)) \(alpha(wide - 1, y))") }
        }
    }
}
