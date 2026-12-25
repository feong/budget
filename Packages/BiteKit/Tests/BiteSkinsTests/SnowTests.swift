import BiteCore
import CoreGraphics
import Foundation
import Metal
import simd
import Synchronization
import Testing
@testable import BiteSkins

/// 企鹅那片雪地自己的规矩：怎么走，花掉时怎么滑出去，存放处里怎么挤成一团、怎么应手指和手机。和别的地方一样的规矩在 `ColonyTests`。
@MainActor struct SnowTests {
    typealias Scene = ColonyTests.Scene
    static let today = ColonyTests.today

    static func penguins(_ scene: Scene, _ home: Wild.Home = .day(today)) -> [Penguin] { scene.alive(home).compactMap { $0 as? Penguin } }

    /// 从头到脚占的一块。趴着滑的矮，也照站着的算。
    static func body(_ one: Penguin) -> CGRect { CGRect(x: one.at.x - Penguin.half * one.size, y: one.at.y - Penguin.tall * one.size, width: 2 * Penguin.half * one.size, height: Penguin.tall * one.size) }

    /// 整只都在画面里，不踩到数字、按钮上；谁也不把谁整个挡住。换着日子跑。
    @Test(arguments: [3, 6, 10]) func walksClearOfTheTextAndEachOther(count: Int) {
        var looks = 0.0, over = 0.0, hidden = 0.0, moving = 0.0
        for later in 0..<4 {
            let day = Self.today + later, scene = Scene(.snow, .init(pages: [.init(day: day, count: count, gone: [])], stored: 0), at: day)
            for _ in 0..<40 {
                scene.run(0.75)
                let all = Self.penguins(scene, .day(day))
                for one in all {
                    let body = Self.body(one)
                    looks += 1
                    #expect(body.minX > -8 && body.maxX < 410 && body.minY > 56 && body.maxY < 760, "\(body)")
                    if ([ColonyTests.words] + ColonyTests.signs).contains(where: { $0.intersects(body.insetBy(dx: 8, dy: 8)) }) { over += 1 }
                    if all.contains(where: { $0.at.y > one.at.y && Penguin.gap($0.at - one.at, $0.size, one.size) < 0.45 }) { hidden += 1 }
                    if one.mood == .walk || one.mood == .glide { moving += 1 }
                }
            }
        }
        #expect(over / looks < 0.01 && hidden / looks < 0.01, "\(over / looks) \(hidden / looks)")
        // 总在动：一多半在走。
        #expect(moving / looks > 0.4, "\(moving / looks)")
    }

    @Test func fewerPortionsMeanBiggerPenguins() {
        #expect((3..<10).allSatisfy { Snow.size(of: $0) > Snow.size(of: $0 + 1) })
    }

    /// 花掉的跳一下，扑倒，肚皮贴着雪从近的那边出去；放回来也从那边滑回来，站起来。
    @Test func aSpentPenguinSlidesOutOnItsBelly() throws {
        let scene = Scene(.snow)
        scene.run(2)
        scene.place.fill(ColonyTests.stock(gone: [2]))
        var last: Penguin?, high = 0.0
        scene.run(3.4) {
            guard let one = scene.one(2) as? Penguin, one.act == .leave else { return }
            (last, high) = (one, max(high, one.lift))
        }
        let out = try #require(last)
        #expect(out.prone && out.speed > 200 && high > 12 && (out.at.x < -40 || out.at.x > 442), "\(out.at) \(out.speed) \(high)")
        scene.place.fill(ColonyTests.stock())
        scene.run(0.2)
        let back = try #require(scene.one(2) as? Penguin)
        #expect(back.prone && (back.at.x < 0) == (out.at.x < 0))
        scene.run(3)
        #expect(!(try #require(scene.one(2) as? Penguin)).prone)
    }

    /// 挤成一团的都在空着的那一块里，谁也不占别人的位置；再来一只，前面的都不用挪；走了一只，外面的补进来。
    @Test func theHuddleHasRoomForEveryone() {
        for (size, clear) in [(CGSize(width: 402, height: 874), 262.0), (CGSize(width: 375, height: 667), 233), (CGSize(width: 440, height: 956), 280)] {
            let place = Snow(), top = size.height * 0.24
            place.arrange(.init(size: size, leaf: .zero, leafRadius: 160, words: ColonyTests.words, signs: [], clear: CGRect(x: 0, y: top, width: size.width, height: clear), roof: 40, floor: size.height))
            place.lens.along = Double(Self.today.number)
            for stored in [1, 5, 20, Snow.capacity] {
                place.fill(ColonyTests.stock(stored: stored))
                let all = place.ones.filter { $0.home == .store }
                #expect(Set(all.map(\.pad)).count == stored)
                for one in all {
                    let body = Self.body(one), room = CGRect(x: 0, y: top, width: size.width, height: clear)
                    #expect(room.insetBy(dx: -2, dy: -4).contains(body), "\(size) \(stored) \(body)")
                }
            }
        }
        let scene = Scene(.snow, stored: 40), before = Self.penguins(scene, .store).map(\.pad)
        scene.place.fill(ColonyTests.stock(stored: 41))
        #expect(Self.penguins(scene, .store).map(\.pad).prefix(40) == before.prefix(40))
        scene.place.fill(ColonyTests.stock(stored: 30))
        #expect(Set(Self.penguins(scene, .store).compactMap(\.pad)) == Set(0..<30))
    }

    /// 点一下雪地，从手指那里一圈一圈蹦开：近的先蹦，远的后蹦，几秒以后都站好了。
    @Test func tappingTheHuddleMakesThemHopInTurn() {
        let scene = Scene(.snow, stored: 40), spot = SIMD2(150.0, 380.0)
        scene.place.lens.rise = 1
        scene.place.calm = true
        scene.run(4)
        let spots = Dictionary(uniqueKeysWithValues: Self.penguins(scene, .store).map { ($0.pad!, $0.at) })
        scene.place.stir(at: CGPoint(x: spot.x, y: spot.y), on: nil)
        var up: [Int: Double] = [:]
        let start = scene.now
        scene.run(1.6) {
            for one in Self.penguins(scene, .store) where one.lift > 3 && up[one.pad!] == nil { up[one.pad!] = scene.now - start }
        }
        #expect(up.count == 40)
        let order = up.sorted { $0.value < $1.value }.map { simd_distance(spots[$0.key]!, spot) }
        #expect(order.prefix(8).reduce(0, +) < 0.7 * order.suffix(8).reduce(0, +))
        scene.run(2)
        #expect(Self.penguins(scene, .store).allSatisfy { !$0.aloft && $0.cue == nil })
    }

    /// 手机往哪边歪，整团就往哪边滑，都留在画面里；扶正了再慢慢挪回来。
    @Test func tiltingThePhoneMakesThemSlip() {
        let scene = Scene(.snow, stored: 12)
        scene.place.lens.rise = 1
        func middle(_ x: Double, _ seconds: Double) -> Double {
            scene.run(seconds) { scene.place.feel(pull: CGVector(dx: x, dy: 0.6), shake: .zero, over: 1 / 60) }
            let all = Self.penguins(scene, .store)
            #expect(all.allSatisfy { $0.at.x > 8 && $0.at.x < 394 })
            return all.map(\.at.x).reduce(0, +) / 12
        }
        let start = middle(0, 4), right = middle(0.8, 1.2), left = middle(-0.8, 2.4), back = middle(0, 8)
        #expect(right > start + 30 && left < start - 30 && abs(back - start) < 14, "\(start) \(right) \(left) \(back)")
    }

    /// 还没轮到的低着头，头上落着雪；点一只，抖掉一半又睡了；轮到了一只接一只抖干净。
    @Test func snowSettlesOnSleepersAndIsShakenOff() throws {
        let scene = Scene(.snow), home = Wild.Home.day(ColonyTests.tomorrow)
        #expect(Self.penguins(scene, home).allSatisfy { $0.mood == .sleep && $0.snow > 0.8 } && Self.penguins(scene).allSatisfy { $0.snow == 0 && $0.mood != .sleep })
        scene.place.lens.along += 1
        scene.run(1)
        scene.place.refuse(3, on: ColonyTests.tomorrow)
        scene.run(0.1)
        let poked = try #require(scene.one(3, on: ColonyTests.tomorrow) as? Penguin)
        #expect(poked.snow < 0.6 && poked.mood == .sleep)
        scene.place.fill(ColonyTests.stock(tomorrow: false))
        var seen = Set<Int>()
        scene.run(3) { seen.insert(Self.penguins(scene, home).count { $0.snow == 0 }) }
        #expect(seen.count >= 5 && Self.penguins(scene, home).allSatisfy { $0.snow == 0 && $0.mood != .sleep })
    }

    /// 走过的地方有脚印，过一会儿就被雪盖住：不会越积越多。去存放处的那几行印子是景，一直在。
    @Test func tracksFadeAndNeverPileUp() throws {
        let scene = Scene(.snow, count: 10, stored: 60), snow = try #require(scene.place as? Snow)
        var most = 0
        for _ in 0..<40 {
            scene.run(1)
            most = max(most, snow.shot.tracks.count)
        }
        #expect(most > 20 && most <= SnowPaint.mostTracks, "\(most)")
        // 翻页时左右两天的景都在：走出来的印子再多，也不把它们挤掉。
        let both = try #require(Scene(.snow).place as? Snow)
        (both.lens.rise, both.lens.along) = (0.35, both.lens.along + 0.5)
        let scenery = both.shot.tracks.count
        #expect(scenery > 100 && scenery + Snow.mostSteps < SnowPaint.mostTracks, "\(scenery)")
        scene.place.hush(true)
        let untrodden = try #require(Scene(.snow).place as? Snow)
        #expect(snow.shot.tracks.count == untrodden.shot.tracks.count && snow.shot.puffs.isEmpty)
    }

    /// 有一帧多得显卡一遍装不下以后，四倍细的那两张换成占内存的；画出来一点不差，一样大的接着用，不会每帧新做。
    @Test func aFrameTooBigForTheChipMovesToRoomierSheets() async throws {
        guard let device = MTLCreateSystemDefaultDevice(), device.supportsFamily(.apple1) else { return }
        let scene = Scene(.snow, stored: 40), draw = try #require(await scene.place.painter(on: device))
        scene.place.lens.rise = 1
        scene.run(1)
        func look() throws -> Data { try #require(Easel.picture(ColonyTests.size, scale: 1, device, draw)?.dataProvider?.data) as Data }
        let plan = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: Easel.format, width: 402, height: 874, mipmapped: false)
        let target = try #require(device.makeTexture(descriptor: plan)), first = try #require(Ground.Sheets.fit(target, share: 2, device, old: nil)), before = try look()
        #expect(first.fine.storageMode == .memoryless && first.depth.storageMode == .memoryless)
        Reel.overflowed.store(true, ordering: .relaxed)
        defer { Reel.overflowed.store(false, ordering: .relaxed) }
        let next = try #require(Ground.Sheets.fit(target, share: 2, device, old: first))
        #expect(next.fine.storageMode == .private && next.depth.storageMode == .private && Ground.Sheets.fit(target, share: 2, device, old: next)?.fine === next.fine)
        #expect(try look() == before)
    }

    /// 和着色器里的一一对得上；单独一只的照片底下是透明的，影子不碰到边。
    @Test func paintsPortraits() async throws {
        #expect(MemoryLayout<Ground.Field>.stride == 160 && MemoryLayout<SnowPaint.Bird>.stride == 80 && MemoryLayout<Ground.Track>.stride == 32 && MemoryLayout<SnowPaint.Puff>.stride == 32)
        guard let device = MTLCreateSystemDefaultDevice() else { return }
        let paint = try #require(await SnowPaint.make(device)), frame = CGRect(x: -46, y: -92, width: 146, height: 110)
        for asleep in [false, true] {
            let image = try #require(paint.portrait(PenguinSkin.stances[1], asleep: asleep, order: 1, in: frame, size: 1, scale: 1))
            let data = try #require(image.dataProvider?.data), bytes = try #require(CFDataGetBytePtr(data))
            func alpha(_ x: Int, _ y: Int) -> UInt8 { bytes[y * image.bytesPerRow + x * 4 + 3] }
            #expect(alpha(46, 62) == 255)
            for x in 0..<146 { #expect(alpha(x, 0) <= 2 && alpha(x, 109) <= 2) }
            for y in 0..<110 { #expect(alpha(0, y) <= 2 && alpha(145, y) <= 2) }
        }
    }
}
