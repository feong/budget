import BiteCore
import CoreGraphics
import Foundation
import simd
import Testing
@testable import BiteSkins

/// 今天底下露着头的，是真存下的那几只（`Wild.Peek`）：往上拖，它们跟着手指升上来，回到那一群里；往回拖，再跟着上来。
/// 从头到尾一直看得见，不淡掉，也不凭空冒出来。热气球、企鹅、水母、螃蟹、水豚、刺猬都守这几条。
@MainActor struct PeekTests {
    typealias Scene = ColonyTests.Scene
    nonisolated static let kinds = ColonyTests.kinds
    static let high = Double(ColonyTests.size.height)

    /// 存放处里的一只，这会儿画在屏幕上哪里。`odd` 每只都不一样，拿来认是哪一只。
    struct Look {
        var at: SIMD2<Double>
        var size: Double
        var seen: Double
        /// 头顶在屏幕上多高；露着头的第几处，自己的位置在屏幕上哪里。
        var top: Double
        var spot: Int?
        var own: SIMD2<Double>
    }

    static func looks(_ scene: Scene, parting: Bool = false) -> [Double: [Look]] {
        func all<Place: Colony>(_ place: Place) -> [Double: [Look]] {
            let ones = parting ? place.roster.parting : place.ones.filter { $0.home == .store }
            return Dictionary(uniqueKeysWithValues: ones.map { one in
                (one.odd, place.sights(one).map { Look(at: $0.at, size: $0.size, seen: $0.seen, top: $0.at.y - Place.crown($0.size), spot: one.peek.spot, own: one.at + place.origin(.store)) })
            })
        }
        return all(scene.place)
    }
    /// 今天的和存放处的，这会儿都画在哪里。
    static func everywhere(_ scene: Scene) -> [Double: Look] {
        func all<Place: Colony>(_ place: Place) -> [Double: Look] {
            Dictionary(uniqueKeysWithValues: place.ones.filter { $0.home == .store || $0.home == .day(ColonyTests.today) }.map { one in
                let sight = place.sights(one)[0]
                return (one.odd, Look(at: sight.at, size: sight.size, seen: sight.seen, top: 0, spot: one.peek.spot, own: .zero))
            })
        }
        return all(scene.place)
    }
    /// 真正交给画笔的：画在哪里，有多实。
    static func drawn(_ scene: Scene) -> [(at: SIMD2<Double>, seen: Double)] {
        switch scene.place {
        case let sky as Sky: sky.shot.fleet.map { (SIMD2<Double>($0.at), Double($0.seen)) }
        case let snow as Snow: snow.shot.birds.map { (SIMD2<Double>($0.at), Double($0.seen)) }
        case let sea as Sea: sea.shot.fleet.map { (SIMD2<Double>($0.at), Double($0.seen)) }
        case let beach as Beach: beach.shot.crabs.map { (SIMD2<Double>($0.at), Double($0.seen)) }
        case let onsen as Onsen: onsen.shot.capys.map { (SIMD2<Double>($0.at), Double($0.seen)) }
        case let grove as Grove: grove.shot.hogs.map { (SIMD2<Double>($0.at), Double($0.seen)) }
        default: []
        }
    }
    static func perches(_ scene: Scene) -> [Wild.Perch] { type(of: scene.place).perches }
    static func peeking(_ scene: Scene) -> [Look] { looks(scene).values.joined().filter { $0.spot != nil }.sorted { $0.spot! < $1.spot! } }

    /// 镜头 `seconds` 秒里从这儿走到 `rise`，两头慢中间快，每一帧叫一次 `each`。
    static func glide(_ scene: Scene, to rise: Double, in seconds: Double, each: () -> Void = {}) {
        let from = scene.place.lens.rise, start = scene.now
        scene.run(seconds) {
            scene.place.lens.rise = from + (rise - from) * eased((scene.now - start) / seconds)
            each()
        }
        scene.place.lens.rise = rise
    }

    /// 存了几只露几只，存得多也只露那几处；露在该露的地方。一只都没存，就谁也没有。
    @Test(arguments: kinds, [0, 1, 2, 4, 12, 60]) func asManyPeekAsAreSaved(kind: Wild.Kind, stored: Int) {
        let scene = Scene(kind, stored: stored), perches = Self.perches(scene)
        for wait in [0.0, 1.5] {
            scene.run(wait)
            let peeking = Self.peeking(scene)
            #expect(peeking.map(\.spot) == Array(0..<min(stored, perches.count)))
            for look in peeking {
                let perch = perches[look.spot!]
                #expect(look.seen == 1 && abs(look.at.x - 201 - perch.x) < 1 && abs(Self.high - look.top - perch.show) < 1 && abs(look.size - perch.size) < 0.01, "\(look)")
            }
            // 别的都在底下，一点都看不见。
            #expect(Self.looks(scene).values.joined().allSatisfy { $0.spot != nil || $0.top > Self.high + 60 })
        }
    }

    /// 拖上去、停一停、再拖回来，快慢都试：谁都一直是实的，露头的一直在画面里，每一帧只挪一点点，个头也只变一点点。
    @Test(arguments: kinds, [0.35, 0.8, 4]) func noOneEverVanishes(kind: Wild.Kind, seconds: Double) {
        for stored in [1, 3, 12, 40] {
            let scene = Scene(kind, stored: stored)
            scene.run(2)
            let first = Set(Self.looks(scene).filter { $0.value[0].spot != nil }.keys), fast = Self.high * 1.5 / (seconds * 60)
            var last = Self.looks(scene), rise = 0.0
            func check() {
                let now = Self.looks(scene), moved = Self.high * abs(scene.place.lens.rise - rise), drawn = Self.drawn(scene)
                #expect(now.count == stored)
                for (odd, looks) in now {
                    let look = looks[0], before = last[odd]![0]
                    #expect(looks.count == 1 && look.seen == 1)
                    // 跟着镜头走，自己再往别处去一点，都不会比镜头快出多少。
                    #expect(simd_distance(look.at, before.at) < 1.1 * moved + 0.16 * fast + 2.5, "\(kind) \(stored) \(scene.place.lens.rise) \(look.at) \(before.at)")
                    #expect(abs(look.size / before.size - 1) < 3.2 * moved / Self.high + 0.012, "\(look.size) \(before.size)")
                    if look.spot != nil {
                        #expect(look.top < Self.high + 14 && look.at.y > 60 && look.at.x > 10 && look.at.x < 392, "\(look)")
                        #expect(drawn.contains { $0.seen == 1 && simd_distance($0.at, look.at) < 8 }, "没画出来 \(look)")
                    }
                }
                (last, rise) = (now, scene.place.lens.rise)
            }
            Self.glide(scene, to: 1, in: seconds, each: check)
            // 都回到自己的位置上了。
            for (odd, looks) in Self.looks(scene) { #expect(simd_distance(looks[0].at, looks[0].own) < 0.01, "\(odd)") }
            scene.run(1.2, each: check)
            Self.glide(scene, to: 0, in: seconds, each: check)
            scene.run(1, each: check)
            #expect(Self.peeking(scene).count == first.count)
        }
    }

    /// 都照手指走到哪算：停在半路它们就停在半路，往回一点它们就往回一点。
    @Test(arguments: kinds) func theyStopWhereTheFingerStops(kind: Wild.Kind) {
        let scene = Scene(kind, stored: 12)
        scene.run(2)
        Self.glide(scene, to: 0.45, in: 0.5)
        scene.run(1)
        let here = Self.looks(scene)
        scene.run(2) {
            for (odd, looks) in Self.looks(scene) where looks[0].spot != nil { #expect(simd_distance(looks[0].at, here[odd]![0].at) < 14, "\(looks[0].at) \(here[odd]![0].at)") }
        }
        // 路上：离开了底边，还没回到那一群里。
        for looks in here.values where looks[0].spot != nil { #expect(looks[0].at.y < Self.high - 60 && simd_distance(looks[0].at, looks[0].own) > 40) }
    }

    /// 存下的先下去，再探出头来；取回时露着头的从露头的地方动身，不闪也不跳。
    @Test(arguments: kinds) func savedOnesComeUpToPeekAndGoHomeFromThere(kind: Wild.Kind) throws {
        let scene = Scene(kind), perches = Self.perches(scene)
        scene.run(1)
        #expect(Self.peeking(scene).isEmpty)
        scene.place.fill(ColonyTests.stock(stowed: true, stored: 6))
        scene.run(6)
        #expect(Self.peeking(scene).count == min(6, perches.count))
        func screen<Place: Colony>(_ place: Place) -> [Int: Look] {
            Dictionary(uniqueKeysWithValues: place.ones.compactMap { one in
                guard let slot = one.tag?.slot, one.tag?.day == ColonyTests.today, let sight = place.sights(one).first else { return nil }
                return (slot, Look(at: sight.at, size: sight.size, seen: sight.seen, top: 0, spot: one.peek.spot, own: .zero))
            })
        }
        var last = screen(scene.place)
        let peeked = last.filter { $0.value.spot != nil }.keys
        scene.place.fill(ColonyTests.stock())
        #expect(Self.peeking(scene).isEmpty)
        for slot in peeked {
            let now = try #require(screen(scene.place)[slot]), before = last[slot]!
            #expect(simd_distance(now.at, before.at) < 0.01 && abs(now.size - before.size) < 0.01, "\(slot) \(now.at) \(before.at)")
        }
        scene.run(4) {
            let now = screen(scene.place)
            for slot in peeked { #expect(now[slot]!.seen == 1 && simd_distance(now[slot]!.at, last[slot]!.at) < 30, "\(slot)") }
            last = now
        }
        #expect(scene.alive().count { $0.act == .roam } == 6)
    }

    /// 刚存下就反悔：还在路上的几只从半路掉头，不闪也不跳，都回到今天。
    @Test(arguments: kinds, [0.25, 0.6, 1.0]) func calledBackHalfWayTheyTurnAround(kind: Wild.Kind, after wait: Double) {
        let scene = Scene(kind, stored: 3)
        scene.run(1)
        scene.place.fill(ColonyTests.stock(stowed: true, stored: 9))
        scene.run(wait)
        func check(_ last: inout [Double: Look]) {
            let now = Self.everywhere(scene)
            for (odd, was) in last where was.at.y < Self.high {
                #expect(now[odd]!.seen == 1 && simd_distance(now[odd]!.at, was.at) < 30, "\(was.at) \(now[odd]!.at)")
            }
            last = now
        }
        var last = Self.everywhere(scene)
        scene.place.fill(ColonyTests.stock(stored: 3))
        check(&last)
        scene.run(5) { check(&last) }
        #expect(scene.alive().count { $0.act == .roam } == 6)
    }

    /// 停在明天，把今天提前存下的叫回来：露着头的往左边的今天去，出了画面以前一直看得见。
    @Test(arguments: kinds) func calledBackFromNextDoorTheyStayInSight(kind: Wild.Kind) {
        let scene = Scene(kind)
        scene.run(1)
        scene.place.fill(ColonyTests.stock(stowed: true, stored: 6))
        scene.run(6)
        scene.place.lens.along += 1
        scene.run(1)
        let peeked = Self.everywhere(scene).filter { $0.value.spot != nil }
        #expect(peeked.count >= 5)
        scene.place.fill(ColonyTests.stock())
        for _ in 0..<90 {
            for (odd, look) in Self.everywhere(scene) where peeked[odd] != nil && look.at.x > -10 { #expect(look.seen == 1, "\(look)") }
            scene.run(1.0 / 60)
        }
        // 是往左走的，不是留在原处。
        #expect(Self.everywhere(scene).filter { peeked[$0.key] != nil }.allSatisfy { $0.value.at.x < 0 })
    }

    /// 换了月，存放处清空：露着头的沉下去，看不见了才没；少了几只，边上的往中间补。
    @Test(arguments: kinds) func theySinkOutOfSightWhenTheStoreEmpties(kind: Wild.Kind) {
        let scene = Scene(kind, stored: 12), places = Self.perches(scene).count
        scene.run(2)
        var last = Self.looks(scene)
        scene.place.fill(ColonyTests.stock(stored: 2))
        #expect(Self.looks(scene, parting: true).count == places - 2)
        scene.run(1.5) {
            for (odd, looks) in Self.looks(scene, parting: true).merging(Self.looks(scene), uniquingKeysWith: { a, _ in a }) {
                #expect(looks[0].seen == 1 && simd_distance(looks[0].at, last[odd]![0].at) < 22, "\(looks[0].at) \(last[odd]![0].at)")
                last[odd] = looks
            }
        }
        #expect(Self.looks(scene, parting: true).isEmpty && Self.peeking(scene).map(\.spot) == [0, 1])
        #expect(last.values.allSatisfy { $0[0].spot == 0 || $0[0].spot == 1 || $0[0].top > Self.high })
        scene.place.fill(ColonyTests.stock(stored: 0))
        scene.run(1)
        #expect(Self.looks(scene).isEmpty && Self.looks(scene, parting: true).isEmpty)
    }

    /// 底下那片景：第一次设置时没有，设好了才出来；一直跟着那一页走，不淡掉。翻到隔壁那天，那天也有。
    @Test(arguments: kinds) func theWayDownIsPartOfTheGround(kind: Wild.Kind) {
        func spots<Place: Colony>(_ place: Place) -> [Wild.Sight] { place.thresholds }
        let scene = Scene(kind)
        #expect(spots(scene.place).map(\.at) == [SIMD2(201, Self.high)])
        for rise in [0.2, 0.6, 1] {
            scene.place.lens.rise = rise
            #expect(spots(scene.place).allSatisfy { $0.seen == 1 && abs($0.at.y - (1 - rise) * Self.high) < 0.01 })
        }
        scene.place.lens.rise = 0
        scene.place.lens.along += 0.25
        #expect(spots(scene.place).map(\.at.x) == [100.5, 502.5])
        var setup = ColonyTests.layout()
        setup.daily.floor = 500
        scene.place.arrange(setup)
        scene.run(1)
        #expect(spots(scene.place).isEmpty)
        scene.place.arrange(ColonyTests.layout())
        scene.run(0.2)
        #expect(spots(scene.place).allSatisfy { $0.seen > 0 && $0.seen < 1 })
        scene.run(1)
        #expect(spots(scene.place).allSatisfy { $0.seen == 1 })
    }

    /// 减弱动态效果时两页叠着换：露着头的跟着今天淡掉，同一只在那一群里淡入；手指拖着走时照样跟手。
    @Test(arguments: kinds) func reduceMotionFadesBetweenThePages(kind: Wild.Kind) {
        let scene = Scene(kind, stored: 12), place = scene.place, places = Self.perches(scene).count
        place.hush(true)
        place.lens.flat = true
        for rise in [0.0, 0.4, 1] {
            place.lens.rise = rise
            let peeking = Self.looks(scene).values.filter { $0[0].spot != nil }
            #expect(peeking.count == places)
            for looks in peeking {
                #expect(looks.count == 2 && abs(looks[0].seen - rise) < 0.001 && abs(looks[1].seen - (1 - rise)) < 0.001 && looks[1].top > Self.high - 60)
                #expect(looks[0].at == looks[0].own)
            }
        }
        (place.lens.flat, place.lens.rise) = (false, 0)
        #expect(Self.peeking(scene).allSatisfy { abs(Self.high - $0.top - Self.perches(scene)[$0.spot!].show) < 1 && $0.seen == 1 })
        // 又存下几只：新露头的淡入，淡完就停。
        place.fill(ColonyTests.stock(stored: 0))
        scene.run(1)
        #expect(Self.looks(scene, parting: true).isEmpty && !place.fading)
        place.fill(ColonyTests.stock(stored: 3))
        #expect(place.fading)
        scene.run(1)
        #expect(Self.peeking(scene).count == 3 && !place.fading)
    }
}
