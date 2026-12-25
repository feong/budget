import BiteCore
import CoreGraphics
import Foundation
import Metal
import simd
import Testing
@testable import BiteSkins

/// 热气球、企鹅、水母、螃蟹、水豚、刺猬共用一套管账的（`Colony`）：花掉、放回、存下、取回、过零点、没轮到、手指点中谁，六片地方都得守一样的规矩。
/// 各自怎么动另外测。
@MainActor struct ColonyTests {
    nonisolated static let kinds: [Wild.Kind] = [.sky, .snow, .sea, .beach, .onsen, .grove]
    static let today = Day(2026, 12, 24), tomorrow = today + 1
    nonisolated static let size = CGSize(width: 402, height: 874)
    static let words = CGRect(x: 76, y: 555, width: 250, height: 134)
    /// 数字右边的回退、右上角的「提前存下」；看着以后时左上角的「今天」。
    static let signs = [CGRect(x: 321, y: 561, width: 48, height: 48), CGRect(x: 272, y: 105, width: 130, height: 36)], back = CGRect(x: 0, y: 105, width: 100, height: 36)
    /// 花完以后那一排标签的地方。
    static let strip = CGRect(x: 0, y: 725, width: 402, height: 34)

    static func layout(tags shown: Bool = false) -> Wild.Layout {
        .init(size: size, leaf: CGPoint(x: 201, y: 340), leafRadius: 165, words: words, signs: signs + (shown ? [strip] : []), later: [strip], plain: signs + [back, strip],
              clear: CGRect(x: 0, y: 212, width: 402, height: 262), roof: 63, floor: size.height)
    }

    static func stock(count: Int = 6, gone: Set<Int> = [], stowed: Bool = false, stored: Int = 0, tomorrow closed: Bool = true) -> Wild.Stock {
        .init(pages: [.init(day: today, count: count, gone: gone, stowed: stowed), .init(day: tomorrow, count: count, gone: [], closed: closed)], stored: stored)
    }

    /// 一片活的地方，连同一只一帧一帧往前走的钟。
    @MainActor final class Scene {
        let place: any Colony
        var now = 0.0

        init(_ kind: Wild.Kind, _ stock: Wild.Stock, at day: Day = today) {
            place = kind.habitat() as! any Colony
            place.arrange(ColonyTests.layout())
            place.lens.along = Double(day.number)
            place.fill(stock)
        }

        convenience init(_ kind: Wild.Kind, count: Int = 6, gone: Set<Int> = [], stored: Int = 0) {
            self.init(kind, ColonyTests.stock(count: count, gone: gone, stored: stored))
        }

        func run(_ seconds: Double, each: () -> Void = {}) {
            let end = now + seconds
            while now < end - 1e-9 {
                now += 1 / 60
                place.advance(to: now)
                each()
            }
        }

        var ones: [any Dweller] { place.ones }
        /// 某一页上，还能花的（存放处里是存下的）几只。
        func alive(_ home: Wild.Home = .day(today)) -> [any Dweller] { ones.filter { $0.home == home && $0.alive } }
        func one(_ slot: Int, on day: Day = today) -> (any Dweller)? { ones.first { $0.tag == .init(day: day, slot: slot) } }
        /// 正中在屏幕上哪里。
        func seen(_ one: any Dweller) -> SIMD2<Double> { one.middle + place.origin(one.home) }
    }

    // MARK: 平时

    /// 没有刘海的手机状态栏矮：最上面的海、石头、草坪跟着往上挪，露出来的够不到「提前存下」；有刘海的不挪。
    @Test(arguments: [Wild.Kind.beach, .onsen, .grove]) func theTopEdgeFollowsTheStatusBar(_ kind: Wild.Kind) {
        let place = Scene(kind, count: 6).place
        #expect(place.stage.lift == 0)
        var small = Self.layout()
        small.daily.roof = 24
        place.arrange(small)
        #expect((26...32).contains(place.stage.lift), "\(place.stage.lift)")
    }

    /// 减弱动态效果时镜头不动，存放处、设置是原地淡进来的：淡到几成，字底下就照那一页的铺平几成。平时跟着镜头走，不用管。
    @Test(arguments: [Wild.Kind.snow, .beach, .onsen, .grove]) func theGroundCalmsUnderAPageThatFadesIn(_ kind: Wild.Kind) {
        let place = Scene(kind, count: 6).place
        place.lens.rise = 0.6
        #expect(place.stage.fold == .zero)
        place.lens.flat = true
        #expect(place.stage.fold == SIMD2(0.6, 0) && place.stage.scroll.y == 0)
        (place.lens.rise, place.lens.aside) = (1, 2)
        #expect(place.stage.fold == SIMD2(0, 1))
    }

    @Test(arguments: kinds, [3, 6, 10]) func everyoneIsOnTheScreenAndOffTheText(kind: Wild.Kind, count: Int) {
        var looks = 0.0, onWords = 0.0, onSigns = 0.0, onGate = 0.0
        for later in 0..<3 {
            let day = Self.today + later, scene = Scene(kind, .init(pages: [.init(day: day, count: count, gone: [])], stored: 0), at: day)
            #expect(scene.alive(.day(day)).count == count)
            for _ in 0..<50 {
                scene.run(0.5)
                for one in scene.alive(.day(day)) {
                    let middle = CGPoint(x: one.middle.x, y: one.middle.y)
                    looks += 1
                    if Self.words.contains(middle) { onWords += 1 }
                    if Self.signs.contains(where: { $0.contains(middle) }) { onSigns += 1 }
                    if middle.y > 874 - Wild.gate.height / 2, abs(middle.x - 201) < Wild.gate.width / 2 { onGate += 1 }
                    // 身子一直在画面里，手指点得到。
                    #expect(middle.x > 16 && middle.x < 386 && middle.y > 50 && middle.y < 845, "\(middle)")
                }
            }
        }
        #expect(onWords / looks < 0.01 && onSigns / looks < 0.01 && onGate / looks < 0.01, "\(onWords / looks) \(onSigns / looks) \(onGate / looks)")
    }

    /// 刚打开时不摆在会出来按钮的地方：减弱动态效果时它们不动，还没轮到的那天也一直待在原处，盖住了就点不到、看不清。
    /// 标签出来几秒以后，几乎没有谁在底下。
    @Test(arguments: kinds) func keepsClearOfEveryButton(kind: Wild.Kind) {
        for count in 3...10 {
            for later in 0..<12 {
                let day = Self.today + later, scene = Scene(kind, .init(pages: [.init(day: day, count: count, gone: [], closed: true)], stored: 0), at: day)
                for one in scene.ones {
                    let middle = CGPoint(x: one.middle.x, y: one.middle.y)
                    #expect(!([Self.words, Self.strip, Self.back] + Self.signs).contains { $0.contains(middle) }, "\(count) \(day) \(middle)")
                }
            }
        }
        var under = 0.0, looks = 0.0
        for count in [4, 7, 10] {
            let scene = Scene(kind, count: count)
            scene.run(12)
            scene.place.arrange(Self.layout(tags: true))
            scene.run(6)
            for _ in 0..<40 {
                scene.run(0.25)
                looks += Double(count)
                under += Double(scene.alive().count { Self.strip.contains(CGPoint(x: $0.middle.x, y: $0.middle.y)) })
            }
        }
        #expect(under / looks < 0.02, "\(under / looks)")
    }

    /// 在哪、什么姿势。站住了也在转身、扭头、理毛、挥钳子、嚼东西，差不多照身上挪得最多的地方的点数算。
    private static func stance(_ one: any Dweller) -> SIMD4<Double> {
        func moved(_ turn: Double, _ nod: Double) -> SIMD4<Double> { SIMD4(one.middle.x, one.middle.y, turn, nod) }
        switch one {
        case let bird as Penguin: return moved(bird.heading * 20 + bird.look.value * 10, bird.nod.value * 12)
        case let crab as Crab: return moved(crab.heading * 40 + crab.pose.look * 6, (crab.pose.left + crab.pose.leftFeed) * 24 - (crab.pose.right + crab.pose.rightFeed) * 24)
        case let capy as Capybara: return moved(capy.heading * 40 + capy.pose.look * 30, capy.pose.up + capy.pose.nod * 30 + capy.pose.jaw * 3)
        case let hog as Hedgehog: return moved(hog.heading * 36 + hog.pose.look * 24, (hog.pose.nod + hog.pose.rear + hog.pose.curl) * 30)
        default: return moved(0, 0)
        }
    }

    /// 一直在活动：哪一只都没有好几秒一点不动的。
    @Test(arguments: kinds, [3, 6, 10]) func isAlwaysOnTheMove(kind: Wild.Kind, count: Int) {
        let scene = Scene(kind, count: count)
        scene.run(1)
        var before = scene.alive().map(Self.stance), still = 0.0
        for _ in 0..<20 {
            scene.run(2)
            let now = scene.alive().map(Self.stance)
            still += Double(zip(before, now).count { simd_distance($0, $1) < 1 })
            before = now
        }
        #expect(still / Double(20 * count) < 0.12, "\(still / Double(20 * count))")
    }

    /// 往画面深处走只看得见背，所以是斜着上去的：背对着人的时候不多，一大半都背过去的时候更少。直着走的话，三成时间背对着人，六分之一的时候过半。
    @Test(arguments: [Wild.Kind.onsen, .grove]) func theirFacesShow(kind: Wild.Kind) {
        var back = 0.0, turned = 0.0, looks = 0.0
        for later in 0..<8 {
            let day = Self.today + later, scene = Scene(kind, .init(pages: [.init(day: day, count: 8, gone: [])], stored: 0), at: day)
            for _ in 0..<60 {
                scene.run(0.5)
                let away = scene.ones.count { one in
                    switch one {
                    case let capy as Capybara: sin(capy.heading + capy.pose.look) > 0.45
                    case let hog as Hedgehog: !hog.balled && sin(hog.heading + hog.pose.look) > 0.45
                    default: false
                    }
                }
                (back, looks) = (back + Double(away) / 8, looks + 1)
                if away > 4 { turned += 1 }
            }
        }
        #expect(back / looks < 0.25 && turned / looks < 0.10, "\(back / looks) \(turned / looks)")
    }

    /// 踩着数字的边了，往回退：不从数字上穿过去，也不在上面打转。
    @Test(arguments: [Wild.Kind.snow, .beach, .onsen, .grove]) func whoeverTouchesTheNumberStepsBack(kind: Wild.Kind) {
        /// 把一只放到字的上边往里 `deep` 点；多久没压着边了。
        func edge<Place: Colony>(_ place: Place, _ x: Double, deep: Double) -> () -> Bool where Place.One: Walker {
            let one = place.ones[0], bar = place.bars(one.size, on: one.home)[0]
            place.roster.ones[0].at = SIMD2(x, Double(bar.minY) + deep)
            return { bar.insetBy(dx: 4, dy: 4).contains(CGPoint(x: place.ones[0].at.x, y: place.ones[0].at.y)) }
        }
        var worst = 0.0, slowest = 0.0
        for later in 0..<6 {
            for x in [130.0, 201, 272] {
                let day = Self.today + later, scene = Scene(kind, .init(pages: [.init(day: day, count: 8, gone: [])], stored: 0), at: day)
                scene.run(6)
                let on = switch scene.place {
                case let snow as Snow: edge(snow, x, deep: 12)
                case let beach as Beach: edge(beach, x, deep: 12)
                case let onsen as Onsen: edge(onsen, x, deep: 12)
                default: edge(scene.place as! Grove, x, deep: 12)
                }
                var over = 0.0, touching = 0.0
                scene.run(5) {
                    let middle = scene.ones[0].middle
                    if Self.words.contains(CGPoint(x: middle.x, y: middle.y)) { over += 1 / 60.0 }
                    if on() { touching += 1 / 60.0 }
                }
                (worst, slowest) = (max(worst, over), max(slowest, touching))
            }
        }
        #expect(worst < 0.2 && slowest < 3, "\(worst) \(slowest)")
    }

    @Test(arguments: kinds, [3, 10]) func movesWithoutJumps(kind: Wild.Kind, count: Int) {
        let scene = Scene(kind, count: count, stored: 20)
        for rise in [0.0, 1] {
            scene.place.lens.rise = rise
            var last = scene.ones.map(\.at)
            scene.run(15) {
                let now = scene.ones.map(\.at)
                for (a, b) in zip(last, now) { #expect(simd_distance(a, b) < 3, "跳了一下") }
                last = now
            }
        }
    }

    // MARK: 花掉、放回

    @Test(arguments: kinds) func aSpentOneLeavesAndComesBack(kind: Wild.Kind) throws {
        for slot in 0..<6 {
            let scene = Scene(kind)
            scene.run(2)
            let home = try #require(scene.one(slot)).middle
            scene.place.fill(Self.stock(gone: [slot]))
            // 一花掉就点不到了；三四秒里出了画面。
            #expect(scene.alive().count == 5 && scene.place.place(of: slot, on: Self.today) == nil)
            scene.run(3.5)
            let gone = try #require(scene.one(slot))
            #expect(gone.act == .gone && gone.seen == 0)
            // 放回来：从走掉的那边回到原来待的地方。那儿已经站了别的，就停在它旁边。
            let near = scene.alive().map { min(simd_distance($0.middle, home), simd_distance($0.goal, home)) }.min()!
            scene.place.fill(Self.stock())
            #expect(scene.alive().count == 6)
            // 量的是它到了的那一刻，接着它又自己动了。
            var landed: SIMD2<Double>?
            scene.run(3.4) {
                guard landed == nil, let now = scene.one(slot), now.act == .roam else { return }
                landed = now.middle
            }
            let back = try #require(scene.one(slot)), there = try #require(landed)
            #expect(back.act == .roam && back.seen == 1)
            #expect(simd_distance(there, home) < (near < 60 ? 90 : 40), "\(slot) \(there) \(home) \(near)")
        }
    }

    /// 刚走就后悔了：不等它出去，掉头就回来，中间不闪、不跳。
    @Test(arguments: kinds, [0.1, 0.45, 0.8]) func itCanTurnBackHalfway(kind: Wild.Kind, after: Double) throws {
        for slot in 0..<6 {
            let scene = Scene(kind)
            scene.run(2)
            scene.place.fill(Self.stock(gone: [slot]))
            scene.run(after)
            var last = try #require(scene.one(slot))
            guard last.act == .leave else { continue }
            scene.place.fill(Self.stock())
            scene.run(3.4) {
                guard let now = scene.one(slot) else { return }
                #expect(simd_distance(now.at, last.at) < 17 && now.seen == 1, "\(slot) \(now.at) \(last.at)")
                last = now
            }
            #expect(last.act == .roam, "\(slot)")
        }
    }

    // MARK: 手指

    @Test(arguments: kinds) func touchFindsTheOneUnderTheFinger(kind: Wild.Kind) throws {
        let scene = Scene(kind, count: 3), place = scene.place
        scene.run(3)
        for slot in 0..<3 { #expect(place.touch(try #require(place.place(of: slot, on: Self.today)), on: Self.today) == slot) }
        // 离哪只都远的地方什么都没有；花掉的也点不到。
        let spots = (0..<800).map { index -> SIMD2<Double> in SIMD2(Double(index % 20) * 20, 60 + Double(index / 20) * 20) }, all = scene.alive()
        let empty = try #require(spots.first { spot in all.allSatisfy { one in one.reach(to: spot) > 1.8 } })
        #expect(place.touch(CGPoint(x: empty.x, y: empty.y), on: Self.today) == nil)
        let spot = try #require(place.place(of: 1, on: Self.today))
        place.fill(Self.stock(count: 3, gone: [1]))
        #expect(place.touch(spot, on: Self.today) != 1)
        // 镜头挪开半个屏幕，点的地方跟着挪。
        place.lens.along += 0.5
        #expect(place.touch(try #require(place.place(of: 0, on: Self.today)), on: Self.today) == 0)
    }

    /// 动着的时候点它正在的地方也点得中：每一只，随时。
    @Test(arguments: kinds, [3, 6, 10]) func everyoneCanAlwaysBeTapped(kind: Wild.Kind, count: Int) {
        var missed = 0.0, looks = 0.0
        for later in 0..<4 {
            let day = Self.today + later, scene = Scene(kind, .init(pages: [.init(day: day, count: count, gone: [])], stored: 0), at: day)
            for _ in 0..<30 {
                scene.run(0.5)
                for slot in 0..<count {
                    guard let place = scene.place.place(of: slot, on: day) else { continue }
                    looks += 1
                    if scene.place.touch(place, on: day) != slot { missed += 1 }
                }
            }
        }
        #expect(looks == Double(count * 120) && missed / looks < 0.01, "\(missed / looks)")
    }

    @Test(arguments: kinds) func aHeldOneStaysUnderTheFinger(kind: Wild.Kind) throws {
        for slot in 0..<6 {
            let scene = Scene(kind)
            scene.run(2)
            scene.place.held = [slot]
            scene.run(0.6)
            let before = try #require(scene.one(slot)).middle
            scene.run(2)
            #expect(simd_distance(try #require(scene.one(slot)).middle, before) < 14, "\(slot)")
            scene.place.held = []
            scene.run(1)
            #expect(try #require(scene.one(slot)).act == .roam)
        }
    }

    // MARK: 存下、取回

    @Test(arguments: kinds) func savedOnesGoToTheStoreAndBack(kind: Wild.Kind) {
        let scene = Scene(kind, gone: [0], stored: 10), place = scene.place
        scene.run(2)
        let before = Dictionary(uniqueKeysWithValues: scene.alive().map { ($0.tag!, scene.seen($0)) }), sizes = Dictionary(uniqueKeysWithValues: scene.alive().map { ($0.tag!, $0.size) })
        place.fill(Self.stock(gone: [0], stowed: true, stored: 15))
        #expect(scene.alive(.store).count == 15)
        // 屏幕上看着的位置先不变，再自己往下去，三秒多全到了，也变成存放处里的大小。
        for one in scene.ones where one.home == .store && one.tag != nil { #expect(simd_distance(scene.seen(one), before[one.tag!]!) < 0.01) }
        scene.run(3.4)
        let saved = scene.alive(.store).filter { $0.tag != nil }, room = Self.layout().clear.insetBy(dx: -4, dy: -40)
        #expect(saved.count == 5)
        for one in saved { #expect(room.contains(CGPoint(x: one.middle.x, y: one.middle.y)) && one.act == .roam, "\(one.middle) \(one.act)") }
        // 取回来：原来的那几只回到今天，又变回原来的大小。
        place.fill(Self.stock(gone: [0], stored: 10))
        #expect(scene.alive(.store).count == 10)
        scene.run(3.4)
        #expect(Set(scene.alive().compactMap(\.tag?.slot)) == [1, 2, 3, 4, 5])
        for one in scene.alive() { #expect(one.act == .roam && one.middle.y > 40 && one.middle.y < 840 && abs(one.size - sizes[one.tag!]!) < 0.5, "\(one.middle) \(one.size)") }
    }

    /// 引导练完，换回真的账：练的时候今天的全存下了，真的账上有两只早就花掉了。它们不留在存放处，退回来照样回来。
    /// 放回来、取回来的，到了就稳住，不冲过头。原来经过那里时还飞快，就算到了，热气球、水母接着往上冲出屏幕（录屏看出来的）。
    @Test(arguments: kinds, [false, true]) func comingBackTheyStopWhereTheyBelong(kind: Wild.Kind, saved: Bool) {
        let scene = Scene(kind, stored: 10), place = scene.place
        // 都待在原处，才看得出停得准不准。
        place.calm = true
        scene.run(2)
        place.fill(saved ? Self.stock(stowed: true, stored: 16) : Self.stock(gone: Set(0..<6), stored: 10))
        scene.run(4)
        place.fill(Self.stock(stored: 10))
        var past: [Int: Double] = [:]
        scene.run(5) {
            for one in scene.alive() {
                let slot = one.tag!.slot, far = simd_distance(one.at, one.den)
                if far < 10 || past[slot] != nil { past[slot] = max(past[slot] ?? 0, far) }
            }
        }
        #expect(past.count == 6)
        for (slot, far) in past { #expect(far < 24, "\(slot) 冲过了 \(far) 点") }
    }

    @Test(arguments: kinds) func onesAlreadySpentDoNotStayInTheStore(kind: Wild.Kind) {
        let scene = Scene(kind, stored: 10)
        scene.run(1)
        scene.place.fill(Self.stock(stowed: true, stored: 16))
        scene.run(3.4)
        scene.place.fill(Self.stock(gone: [0, 3], stored: 10))
        scene.run(3.4)
        #expect(scene.alive(.store).count == 10)
        #expect(Set(scene.alive().compactMap(\.tag?.slot)) == [1, 2, 4, 5])
        scene.place.fill(Self.stock(gone: [0], stored: 10))
        scene.run(3.4)
        #expect(Set(scene.alive().compactMap(\.tag?.slot)) == [1, 2, 3, 4, 5])
    }

    /// 存下以后重开过 App：不知道是哪几只，随便领几只上来，存放处里的数不变多也不变少。
    @Test(arguments: kinds) func onesTakenBackAfterRelaunchComeFromTheStore(kind: Wild.Kind) {
        let scene = Scene(kind, Self.stock(gone: [0], stowed: true, stored: 15))
        #expect(scene.alive().isEmpty)
        scene.run(1)
        scene.place.fill(Self.stock(gone: [0], stored: 10))
        #expect(scene.alive(.store).count == 10)
        #expect(scene.alive().count { $0.act == .travel } == 5)
        scene.run(3.4)
        #expect(scene.alive().count { $0.act == .roam } == 5)
    }

    @Test(arguments: kinds) func crossingMidnightMovesNothing(kind: Wild.Kind) {
        let scene = Scene(kind, stored: 4)
        scene.run(1)
        let before = Dictionary(uniqueKeysWithValues: scene.alive().map { ($0.tag!, scene.seen($0)) }), scroll = scene.place.scroll
        // 过了零点：昨天剩下的存下，新的一天在右边，镜头还停在昨天。
        scene.place.fill(.init(pages: [.init(day: Self.today, count: 6, gone: [], stowed: true), .init(day: Self.tomorrow, count: 6, gone: [], closed: true)], stored: 10))
        #expect(scene.place.scroll == scroll)
        for one in scene.ones where one.tag?.day == Self.today { #expect(simd_distance(scene.seen(one), before[one.tag!]!) < 0.01) }
    }

    /// 隔了几天才打开：早先存下的几只从左边进来，再往下去存放处。
    @Test(arguments: kinds) func onesSavedWhileAwayPassThrough(kind: Wild.Kind) {
        let scene = Scene(kind, stored: 2), room = Self.layout().clear.insetBy(dx: -4, dy: -40)
        scene.run(1)
        var next = Self.stock(stored: 9)
        next.passing = 7
        scene.place.fill(next)
        let passing = scene.alive(.store).filter { $0.act == .travel }
        #expect(passing.count == 7)
        #expect(passing.allSatisfy { scene.seen($0).x < 0 })
        scene.run(4.5)
        for one in scene.alive(.store) { #expect(one.act == .roam && room.contains(CGPoint(x: one.middle.x, y: one.middle.y)), "\(one.middle)") }
    }

    /// 存放处装满了就是满的，再存多少都那么多；存的少了，多的不见。
    @Test(arguments: kinds) func theStoreNeverOverflows(kind: Wild.Kind) {
        let scene = Scene(kind, stored: 500), full = type(of: scene.place).capacity
        scene.place.lens.rise = 1
        #expect(scene.alive(.store).count == full)
        let small = scene.alive(.store).map(\.size).reduce(0, +) / Double(full)
        scene.run(2)
        scene.place.fill(Self.stock(stored: 3))
        #expect(scene.alive(.store).count == 3)
        scene.run(5)
        // 存得多画得小；少了慢慢又大回来。
        #expect(scene.alive(.store).map(\.size).reduce(0, +) / 3 > small)
    }

    /// 存放处里都在空着的那一块，不挡着上面的数字、下面的字；谁也不把谁整个挡住。
    @Test(arguments: kinds, [1, 5, 30, 60]) func storedOnesStayInTheOpen(kind: Wild.Kind, stored: Int) {
        let scene = Scene(kind, stored: stored), room = Self.layout().clear.insetBy(dx: 4, dy: -14)
        scene.place.lens.rise = 1
        for _ in 0..<20 {
            scene.run(0.5)
            let all = scene.alive(.store)
            #expect(all.count == stored)
            for one in all { #expect(room.contains(CGPoint(x: one.middle.x, y: one.middle.y)), "\(one.middle)") }
        }
    }

    // MARK: 还没轮到、轮到了

    @Test(arguments: kinds) func tomorrowsWaitForTheirTurn(kind: Wild.Kind) throws {
        let scene = Scene(kind), home = Wild.Home.day(Self.tomorrow), place = scene.place
        #expect(scene.alive(home).count == 6 && place.dusk[Self.tomorrow] == 1 && place.dusk[Self.today] == 0)
        place.lens.along += 1
        scene.run(3)
        // 点得到，只是不花：动一动，又待回去。
        for slot in 0..<6 {
            let before = try #require(scene.one(slot, on: Self.tomorrow)).middle
            #expect(place.touch(try #require(place.place(of: slot, on: Self.tomorrow)), on: Self.tomorrow) == slot)
            place.refuse(slot, on: Self.tomorrow)
            var far = 0.0
            scene.run(4) { far = max(far, simd_distance(scene.one(slot, on: Self.tomorrow)!.middle, before)) }
            #expect(simd_distance(try #require(scene.one(slot, on: Self.tomorrow)).middle, before) < 14, "\(slot)")
        }
        // 轮到了：天色慢慢变，一只接一只醒过来，三四秒以后都自在地待着。
        place.fill(Self.stock(tomorrow: false))
        scene.run(0.3)
        #expect(try #require(place.dusk[Self.tomorrow]) > 0.3)
        scene.run(3.7)
        #expect(place.dusk[Self.tomorrow] == 0)
        let before = scene.alive(home).map(\.middle)
        scene.run(4)
        #expect(zip(before, scene.alive(home).map(\.middle)).allSatisfy { simd_distance($0, $1) > 0.5 })
    }

    /// 没人看着时轮到的，一翻过去就已经是醒着的样子。
    @Test(arguments: kinds) func wakingOutOfSightIsAlreadyOver(kind: Wild.Kind) {
        let scene = Scene(kind)
        scene.place.fill(Self.stock(tomorrow: false))
        #expect(scene.place.dusk[Self.tomorrow] == 0)
    }

    /// 明天天没亮，只暗明天那一页：存放处、设置和再往里的几页都是亮的，从哪天走过去都一样，也不在左边漏出一条别的颜色。
    @Test(arguments: kinds) func onlyTheDayItselfIsDark(kind: Wild.Kind) {
        let place = Scene(kind).place, across = stride(from: 0.0, through: 402, by: 6)
        for x in across { #expect(place.gloom(at: x) == 0, "\(x)") }
        place.lens.along += 1
        for x in across { #expect(place.gloom(at: x) == 1, "\(x)") }
        place.lens.rise = 1
        for day in [Self.today, Self.tomorrow] {
            place.lens.along = Double(day.number)
            for aside in [0, 0.5, 1, 2] {
                place.lens.aside = aside
                for x in across { #expect(place.gloom(at: x) == 0, "\(day) \(aside) \(x)") }
            }
        }
    }

    @Test(arguments: kinds) func aDayClosedAgainGoesBackToWaiting(kind: Wild.Kind) throws {
        let scene = Scene(kind)
        scene.place.fill(Self.stock(tomorrow: false))
        scene.place.lens.along += 1
        scene.run(3)
        scene.place.fill(Self.stock())
        scene.run(4)
        #expect(try #require(scene.place.dusk[Self.tomorrow]) > 0.99)
        let before = scene.alive(.day(Self.tomorrow)).map(\.middle)
        scene.run(3)
        #expect(zip(before, scene.alive(.day(Self.tomorrow)).map(\.middle)).allSatisfy { simd_distance($0, $1) < 14 })
    }

    // MARK: 手机

    /// 猛地一歪、倒过来、使劲摇，都不冲出屏幕，也不跑到上面、下面的字里去；停下来几秒就都好了。
    @Test(arguments: kinds, [12, 60]) func shakingKeepsThemInTheStore(kind: Wild.Kind, stored: Int) {
        let scene = Scene(kind, stored: stored)
        scene.place.lens.rise = 1
        let room = Self.layout().clear.insetBy(dx: 0, dy: -26)
        var moved = 0.0
        func hold(_ seconds: Double, _ x: Double, _ y: Double, shaking: Bool = false) {
            var last = scene.alive(.store).map(\.middle)
            scene.run(seconds) {
                let shake = shaking ? CGVector(dx: 3 * sin(scene.now * 28), dy: 2 * sin(scene.now * 22)) : .zero
                scene.place.feel(pull: CGVector(dx: x + shake.dx, dy: y + shake.dy), shake: shake, over: 1 / 60)
                let now = scene.alive(.store).map(\.middle)
                for at in now { #expect(room.contains(CGPoint(x: at.x, y: at.y)), "\(at)") }
                moved = max(moved, zip(last, now).map { simd_distance($0, $1) }.max() ?? 0)
                last = now
            }
        }
        hold(2, 0, 1)
        hold(2, 1, 0)
        hold(2, -1, 0)
        hold(2, 0, -1)
        hold(1, 0, 1)
        moved = 0
        hold(2, 0, 1, shaking: true)
        #expect(moved > 0.4, "\(moved)")
        hold(4, 0, 1)
    }

    // MARK: 减弱动态效果

    @Test(arguments: kinds) func reduceMotionHoldsEverythingStill(kind: Wild.Kind) throws {
        let scene = Scene(kind, stored: 5), place = scene.place
        place.hush(true)
        scene.run(0.5)
        let before = scene.ones.map(\.at), time = place.time
        scene.run(2)
        #expect(scene.ones.map(\.at) == before && place.time == time && place.rings == 0 && !place.fading)
        // 花掉只是淡出，存下的直接在存放处。
        place.fill(Self.stock(gone: [1], stored: 5))
        scene.run(0.06)
        let fading = try #require(scene.one(1))
        #expect(fading.seen < 1 && fading.seen > 0 && place.fading)
        scene.run(1)
        #expect(scene.one(1)?.seen == 0)
        place.fill(Self.stock(gone: [1], stowed: true, stored: 10))
        let room = Self.layout().clear.insetBy(dx: 0, dy: -26)
        #expect(scene.alive(.store).count == 10)
        #expect(scene.alive(.store).allSatisfy { room.contains(CGPoint(x: $0.middle.x, y: $0.middle.y)) && $0.act == .roam })
        // 又取回来：直接在那里，不压着字、按钮，也不叠在一起。
        place.fill(Self.stock(gone: [1], stored: 5))
        let back = scene.alive()
        #expect(back.count == 5 && back.allSatisfy { $0.act == .roam })
        for (index, one) in back.enumerated() {
            #expect(!([Self.words] + Self.signs).contains { $0.contains(CGPoint(x: one.middle.x, y: one.middle.y)) })
            for other in back[(index + 1)...] { #expect(simd_distance(one.middle, other.middle) > 20) }
        }
    }

    // MARK: 画出来

    /// 着色器编译得过；动着的、减弱动态效果时翻到一半的都画得出来，白天亮、夜里暗；画一帧用不了多久。
    @Test(arguments: kinds) func paints(kind: Wild.Kind) async throws {
        guard let device = MTLCreateSystemDefaultDevice() else { return }
        let scene = Scene(kind, stored: 20), draw = try #require(await scene.place.painter(on: device))
        scene.run(1)
        func light() throws -> Double {
            let image = try #require(Easel.picture(Self.size, scale: 1, device, draw))
            #expect(image.width == 402 && image.height == 874)
            let data = try #require(image.dataProvider?.data), bytes = try #require(CFDataGetBytePtr(data))
            var sum = 0.0, looks = 0.0
            for y in stride(from: 5, to: 874, by: 11) {
                for x in stride(from: 5, to: 402, by: 11) {
                    let at = y * image.bytesPerRow + x * 4
                    sum += (Double(bytes[at]) + Double(bytes[at + 1]) + Double(bytes[at + 2])) / 765
                    looks += 1
                }
            }
            return sum / looks
        }
        for rise in [0.0, 0.5, 1] {
            scene.place.lens.rise = rise
            scene.place.lens.flat = rise == 0.5
            scene.place.night = 0
            #expect(try light() > 0.6, "\(rise)")
            scene.place.night = 1
            #expect(try light() < 0.36, "\(rise)")
        }
    }
}

private extension Colony {
    var dusk: [Day: Double] { roster.dusk }
    var time: Double { roster.time }
    var rings: Int { roster.rings.count }
}
