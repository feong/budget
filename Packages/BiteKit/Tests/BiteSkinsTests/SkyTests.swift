import BiteCore
import CoreGraphics
import Foundation
import Metal
import simd
import Testing
@testable import BiteSkins

/// 热气球那片天自己的规矩：怎么飘，花掉时往哪去，谷地里怎么落、怎么应手指和手机。和别的地方一样的规矩在 `ColonyTests`。
@MainActor struct SkyTests {
    typealias Scene = ColonyTests.Scene
    static let today = ColonyTests.today

    static func balloons(_ scene: Scene, _ home: Wild.Home = .day(today)) -> [Balloon] { scene.alive(home).compactMap { $0 as? Balloon } }

    /// 伞占的一块、整只（连吊篮）占的一块。
    static func body(_ one: Balloon) -> CGRect { CGRect(x: one.at.x - one.size, y: one.at.y - one.size, width: 2 * one.size, height: 3.19 * one.size) }

    /// 整只都在画面里，吊篮也不垂到数字上、按钮底下；伞不把别的伞整个挡住。换着日子跑。
    @Test(arguments: [3, 6, 10]) func floatsClearOfTheTextAndEachOther(count: Int) {
        var looks = 0.0, over = 0.0, hidden = 0.0
        for later in 0..<4 {
            let day = Self.today + later, scene = Scene(.sky, .init(pages: [.init(day: day, count: count, gone: [])], stored: 0), at: day)
            for _ in 0..<40 {
                scene.run(0.75)
                let all = Self.balloons(scene, .day(day))
                for one in all {
                    let body = Self.body(one)
                    looks += 1
                    #expect(body.minX > -5 && body.maxX < 407 && body.minY > 50, "\(body)")
                    if ([ColonyTests.words] + ColonyTests.signs).contains(where: { $0.intersects(body.insetBy(dx: 2, dy: 2)) }) { over += 1 }
                    if all.contains(where: { $0.size > one.size && simd_distance($0.at, one.at) < 0.8 * $0.size }) { hidden += 1 }
                }
            }
        }
        #expect(over / looks < 0.005 && hidden / looks < 0.005, "\(over / looks) \(hidden / looks)")
    }

    /// 份数少的画得大；同一天的有近有远；挨着的花样都不一样。
    @Test func fewerPortionsMeanBiggerBalloons() {
        #expect((3..<10).allSatisfy { Sky.size(of: $0) > Sky.size(of: $0 + 1) })
        for count in 3...10 {
            let all = Self.balloons(Scene(.sky, count: count))
            #expect(Set(all.map(\.look)).count == count)
            #expect(all.map(\.size).max()! > 1.3 * all.map(\.size).min()!)
        }
    }

    /// 花掉的喷着火往上去，从屏幕顶上出去；放回来也从上面下来。
    @Test func aSpentBalloonRisesOutOfTheTop() throws {
        let scene = Scene(.sky)
        scene.run(2)
        scene.place.fill(ColonyTests.stock(gone: [2]))
        var last = SIMD2<Double>.zero, hot = 0.0
        scene.run(3.4) {
            guard let one = scene.one(2) as? Balloon, one.act == .leave else { return }
            (last, hot) = (one.at, max(hot, one.fire))
        }
        #expect(last.y < -80 && last.x > 0 && last.x < 402 && hot > 0.9, "\(last) \(hot)")
        scene.place.fill(ColonyTests.stock())
        scene.run(1.0 / 60)
        #expect(try #require(scene.one(2)).at.y < 0)
    }

    /// 存下就跟下去看：飞去谷地的一路上不会先淡掉再变清楚，经过地平线时也不会；颜色是一点点变的，不是一下子变的。
    @Test func savedOnesStayClearAllTheWayDown() throws {
        let scene = Scene(.sky, stored: 9), sky = try #require(scene.place as? Sky)
        scene.run(1)
        func fogs() -> [Float: Float] { Dictionary(uniqueKeysWithValues: sky.shot.fleet.map { ($0.odd, $0.fog) }) }
        let mine = Set(Self.balloons(scene).map { Float($0.odd) }), start = fogs()
        scene.place.fill(ColonyTests.stock(stowed: true, stored: 15))
        var last = start, most: [Float: Float] = [:]
        scene.run(4) {
            sky.lens.rise = eased((scene.now - 1.3) / 0.5)
            let now = fogs()
            for (odd, fog) in now {
                if let was = last[odd] { #expect(abs(fog - was) < 0.05, "\(was) \(fog)") }
                most[odd] = max(most[odd] ?? 0, fog)
            }
            last = now
        }
        #expect(mine.count == 6 && mine.isSubset(of: last.keys))
        for odd in mine { #expect(most[odd]! < max(start[odd]!, last[odd]!) + 0.03, "\(start[odd]!) \(most[odd]!) \(last[odd]!)") }
    }

    /// 落在谷地里的，吊篮都在地平线下面的地上；远的小，近的大；谁也不落在别人那一处。
    @Test func theValleyHasRoomForEveryone() {
        for size in [CGSize(width: 402, height: 874), CGSize(width: 375, height: 667), CGSize(width: 440, height: 956)] {
            let clear = CGRect(x: 0, y: size.height * 0.24, width: size.width, height: size.height * 0.30), valley = Sky.Valley(size: size, clear: clear)
            #expect(valley.pads.count == Sky.capacity && Set(valley.pads.map { "\($0)" }).count == Sky.capacity)
            for pad in valley.pads { #expect(pad.y > valley.horizon && pad.y <= Double(clear.maxY) && pad.x > 0 && pad.x < Double(size.width), "\(size) \(pad)") }
            #expect(valley.size(at: Double(clear.maxY)) > 2 * valley.size(at: valley.horizon + 52 * valley.unit))
        }
        let scene = Scene(.sky, stored: 40)
        #expect(Set(Self.balloons(scene, .store).map(\.pad)).count == 40)
        // 再存一只，前面的都待在原处。
        let before = Self.balloons(scene, .store).map(\.pad)
        scene.place.fill(ColonyTests.stock(stored: 41))
        #expect(Self.balloons(scene, .store).map(\.pad).prefix(40) == before.prefix(40))
    }

    /// 点一下谷地，从手指那里一圈一圈传开：近的先喷火、先升起来，远的后来；几秒以后都落回去。点天上只吹开近处的。
    @Test func tappingTheValleyLiftsThemInTurn() throws {
        let scene = Scene(.sky, stored: 40), spot = SIMD2(201.0, 400.0)
        scene.place.lens.rise = 1
        // 待在原处，只看手指带起来的。
        scene.place.calm = true
        scene.run(12)
        scene.place.stir(at: CGPoint(x: spot.x, y: spot.y), on: nil)
        var lit: [Int: Double] = [:]
        let start = scene.now
        scene.run(1.6) {
            for one in Self.balloons(scene, .store) where one.fire > 0.5 && lit[one.pad!] == nil { lit[one.pad!] = scene.now - start }
        }
        #expect(lit.count == 40)
        let sky = try #require(scene.place as? Sky), order = lit.sorted { $0.value < $1.value }.map { simd_distance(sky.valley.pads[$0.key], spot) }
        #expect(order.prefix(8).reduce(0, +) < order.suffix(8).reduce(0, +))
        #expect(Self.balloons(scene, .store).contains { $0.high > 0.5 * $0.size })
        scene.run(6)
        #expect(Self.balloons(scene, .store).allSatisfy { $0.high < 0.05 * $0.size })
    }

    /// 手机往哪边歪，伞就往哪边倒：吊篮挨着地，留在后头。
    @Test func tiltingThePhoneIsWind() {
        let scene = Scene(.sky, stored: 30)
        scene.place.lens.rise = 1
        func lean(_ x: Double) -> Double {
            // 先竖着拿一会儿，再歪过去。
            for (seconds, x) in [(4.0, 0.0), (1.0, x)] { scene.run(seconds) { scene.place.feel(pull: CGVector(dx: x, dy: 0.6), shake: .zero, over: 1 / 60) } }
            return Self.balloons(scene, .store).map(\.sway).reduce(0, +) / 30
        }
        let right = lean(0.8), left = lean(-0.8)
        #expect(right < -0.15 && left > 0.15, "\(right) \(left)")
    }

    /// 还没轮到的停在云里，没点火；轮到了一只接一只亮起来。
    @Test func lanternsLightOneAfterAnother() {
        let scene = Scene(.sky), home = Wild.Home.day(ColonyTests.tomorrow)
        #expect(Self.balloons(scene, home).allSatisfy { $0.lit == 0 && $0.moored } && Self.balloons(scene).allSatisfy { $0.lit == 1 && !$0.moored })
        scene.place.lens.along += 1
        scene.run(1)
        scene.place.fill(ColonyTests.stock(tomorrow: false))
        var seen = Set<Int>()
        scene.run(3) { seen.insert(Self.balloons(scene, home).count { $0.lit > 0.5 }) }
        #expect(seen.count >= 5 && Self.balloons(scene, home).allSatisfy { $0.lit > 0.9 && !$0.moored })
    }

    @Test func liveryIsTheSameForeverAndLooksDiffer() {
        let coats = (0..<Livery.count).map { look in (0..<Livery.rows).flatMap { row in (0..<Livery.gores).map { Livery.color(look, gore: $0, row: row) } } }
        #expect(Set(coats).count == Livery.count)
    }

    /// 和着色器里的一一对得上；单独一只的照片底下是透明的，夜里的光晕不碰到边。
    @Test func paintsPortraits() async throws {
        #expect(MemoryLayout<SkyPaint.Air>.stride == 64 && MemoryLayout<SkyPaint.Basket>.stride == 56 && MemoryLayout<SkyPaint.Puff>.stride == 24)
        guard let device = MTLCreateSystemDefaultDevice() else { return }
        let paint = try #require(await SkyPaint.make(device)), frame = CGRect(x: -64, y: -88, width: 128, height: 164)
        for night in [false, true] {
            let image = try #require(paint.portrait(BalloonSkin.stances[1], night: night, cloud: false, in: frame, size: 40, scale: 1))
            let data = try #require(image.dataProvider?.data), bytes = try #require(CFDataGetBytePtr(data))
            func alpha(_ x: Int, _ y: Int) -> UInt8 { bytes[y * image.bytesPerRow + x * 4 + 3] }
            #expect(alpha(64, 64) == 255)
            for x in 0..<128 { #expect(alpha(x, 0) <= 2 && alpha(x, 163) <= 2) }
            for y in 0..<164 { #expect(alpha(0, y) <= 2 && alpha(127, y) <= 2) }
        }
    }
}
