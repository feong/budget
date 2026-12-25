import BiteCore
import CoreGraphics
import Foundation
import Metal
import simd
import Testing
@testable import BiteSkins

/// 试份数的那一页（设置里的「分成几份」）：八片活的地方都一样，几只在上半截走来走去；份数一改，多的从外面来，少的自己走。
/// 第一次设置、和正看着的那天改了份数，用的是同一套。
@MainActor struct TrialTests {
    nonisolated static let kinds = Wild.Kind.allCases
    static let today = ColonyTests.today, size = ColonyTests.size
    /// 标题和返回按钮。下半截是份数的按钮，动物到 538 为止。
    static let page = Wild.Layout.Page(words: CGRect(x: 76, y: 110, width: 250, height: 46), signs: [CGRect(x: 0, y: 62, width: 60, height: 48)], roof: 66, floor: 538)

    /// 随便哪一种的一只。
    struct One {
        /// 走着的、淡着的没有：不算这一页的几份了。
        var slot: Int?
        var at, middle: SIMD2<Double>
        /// 有多大，慢慢要变成多大。
        var size: Double
        var seen: Double
        var alive: Bool
        /// 已经在里面自己走了，不是正在来、正要走。
        var settled: Bool
        /// 还没动身。
        var waiting: Bool
        /// 长什么样：哪种花色的球、哪种颜色的水母。别的都一样。
        var look: Int
    }

    @MainActor final class Scene {
        let place: any Habitat
        var now = 0.0

        /// `lens`：试份数的那一页在存放处右边两个屏幕的地方。
        init(_ kind: Wild.Kind, count: Int?, lens: Wild.Lens = .init(along: Double(TrialTests.today.number), rise: 1, aside: 2), still: Bool = false) {
            place = kind.habitat()
            place.arrange(.init(size: TrialTests.size, leaf: CGPoint(x: 201, y: 361), leafRadius: 166, words: ColonyTests.words, signs: ColonyTests.signs,
                                later: [ColonyTests.strip], clear: CGRect(x: 0, y: 212, width: 402, height: 262), roof: 66, floor: 874, trial: TrialTests.page))
            place.lens = lens
            if still { place.hush(true) }
            fill(count)
        }

        func fill(_ count: Int?) {
            var pages = [Wild.Stock.Page(day: TrialTests.today, count: 6, gone: [1])]
            if let count { pages.append(.init(day: Wild.trial, count: count, gone: [])) }
            place.fill(.init(pages: pages, stored: 12))
        }

        func run(_ seconds: Double, each: () -> Void = {}) {
            let end = now + seconds
            while now < end - 1e-9 {
                now += 1 / 60
                place.advance(to: now)
                each()
            }
        }

        func all(_ home: Wild.Home = .day(Wild.trial)) -> [One] {
            if let lagoon = place as? Lagoon {
                return lagoon.fish.filter { $0.home == home }.map {
                    One(slot: $0.tag?.slot, at: $0.at, middle: $0.at, size: $0.length, seen: $0.seen, alive: $0.alive, settled: $0.act == .swim,
                        waiting: $0.act == .rise && $0.age <= 0, look: 0)
                }
            }
            if let meadow = place as? Meadow {
                return meadow.flock.filter { $0.home == home }.map {
                    One(slot: $0.tag?.slot, at: $0.at, middle: $0.middle, size: $0.size, seen: $0.seen, alive: $0.alive, settled: $0.act == .roam,
                        waiting: $0.act == .back && $0.age <= 0, look: 0)
                }
            }
            return (place as! any Colony).ones.filter { $0.home == home }.map {
                One(slot: $0.tag?.slot, at: $0.at, middle: $0.middle, size: $0.size, seen: $0.seen, alive: $0.alive, settled: $0.act == .roam,
                    waiting: $0.act == .back && $0.age <= 0, look: ($0 as? Balloon)?.look ?? ($0 as? Jelly)?.look ?? 0)
            }
        }
        /// 这一页的几份。
        func alive() -> [One] { all().filter(\.alive) }
    }

    /// `count` 份时每一只该有多大：照这一页一上来就是这么多份的样子，按第几份排好。
    static func sizes(_ kind: Wild.Kind, _ count: Int) -> [Double] { Scene(kind, count: count).alive().sorted { $0.slot! < $1.slot! }.map(\.size) }
    /// 企鹅、螃蟹、水豚、刺猬有大有小，大小是跟着每一只的；别的几种第几份多大是定好的。
    static func spread(_ kind: Wild.Kind) -> Double { kind == .snow ? 0.17 : [.beach, .onsen, .grove].contains(kind) ? 0.14 : 0.02 }

    // MARK: 在哪、看不看得见

    /// 只有镜头到了那里才看得见；从设置过去时跟着那一页从右边进来。今天的、存下的几只不跟着露出来。
    @Test func waitsTwoScreensRightOfTheStore() {
        let home = Wild.Home.day(Wild.trial), day = Double(Self.today.number)
        func view(_ rise: Double, _ aside: Double, flat: Bool = false) -> Wild.View {
            .init(size: Self.size, lens: .init(along: day, rise: rise, aside: aside, flat: flat), fade: 1)
        }
        #expect(view(1, 2).origin(home) == .zero && view(1, 2).sees(home))
        #expect(view(1, 1.5).origin(home) == SIMD2(201, 0) && view(1, 1.5).sees(home))
        for (rise, aside) in [(0.0, 0.0), (1, 0), (1, 1), (0, 1)] { #expect(!view(rise, aside).sees(home), "\(rise) \(aside)") }
        #expect(!view(1, 2).sees(.day(Self.today)) && !view(1, 2).sees(.store))
        // 减弱动态效果时原地淡入淡出，也只在那一页上。
        #expect(view(1, 2, flat: true).shown(home) == 1 && view(1, 1.5, flat: true).shown(home) == 0.5)
        for (rise, aside) in [(0.0, 0.0), (1, 0), (1, 1)] { #expect(view(rise, aside, flat: true).shown(home) == 0, "\(rise) \(aside)") }
    }

    /// 一直在动，待在上半截，不挡标题，也不压着返回按钮。
    @Test(arguments: kinds, [3, 6, 10]) func livesInTheUpperHalf(kind: Wild.Kind, count: Int) {
        let scene = Scene(kind, count: count)
        #expect(scene.alive().count == count)
        var looks = 0.0, onTitle = 0.0, onBack = 0.0, moved = 0.0, last = scene.alive().map(\.at)
        for _ in 0..<120 {
            scene.run(0.5)
            let now = scene.alive()
            for one in now {
                let middle = CGPoint(x: one.middle.x, y: one.middle.y)
                looks += 1
                if Self.page.words.contains(middle) { onTitle += 1 }
                if Self.page.signs[0].contains(middle) { onBack += 1 }
                #expect(middle.x > -4 && middle.x < 406 && middle.y > 40 && middle.y < 542, "\(middle)")
            }
            moved += Double(zip(last, now).count { simd_distance($0, $1.at) > 1 })
            last = now.map(\.at)
        }
        // 鱼在水底下，路过时字照样看得清。
        #expect(onTitle / looks < (kind == .water ? 0.15 : 0.03), "\(onTitle / looks)")
        #expect(onBack / looks < 0.02, "\(onBack / looks)")
        #expect(moved / looks > 0.3, "\(moved / looks)")
    }

    // MARK: 改份数

    /// 点了别的份数：原来的几只一只都不凭空消失、不跳开、不忽然变大变小，多的后来才进来；几秒以后不多不少，都是新的大小。
    @Test(arguments: kinds, [(6, 9), (9, 4), (3, 10), (10, 3), (5, 6), (6, 5)]) func changesByComingAndGoing(kind: Wild.Kind, change: (Int, Int)) {
        let (before, after) = change, scene = Scene(kind, count: before)
        scene.run(5)
        let old = scene.alive()
        scene.fill(after)
        let new = scene.all()
        for one in old {
            #expect(new.contains { $0.slot == one.slot && $0.at == one.at && $0.size == one.size && $0.seen == one.seen }, "第 \(one.slot!) 份")
        }
        // 多的几只还没动身；少的几只还看得见，马上就走。
        #expect(new.filter { ($0.slot ?? 0) >= before && !$0.waiting }.isEmpty)
        #expect(new.filter { $0.seen > 0.9 && !$0.waiting }.count == before)
        var last = Dictionary(uniqueKeysWithValues: new.filter { !$0.waiting }.compactMap { one in one.slot.map { ($0, one) } })
        scene.run(4) {
            for one in scene.all() where one.seen > 0.05 && !one.waiting {
                guard let slot = one.slot else { continue }
                if let was = last[slot] {
                    #expect(simd_distance(was.at, one.at) < 32, "第 \(slot) 份跳了一下")
                    #expect(abs(one.size / was.size - 1) < 0.12, "第 \(slot) 份忽然变大变小")
                }
                last[slot] = one
            }
        }
        let now = scene.alive()
        #expect(now.compactMap(\.slot).sorted() == Array(0..<after))
        #expect(now.allSatisfy(\.settled) && scene.all().allSatisfy { $0.alive || $0.seen == 0 })
        for (one, size) in zip(now.sorted { $0.slot! < $1.slot! }, Self.sizes(kind, after)) { #expect(abs(one.size / size - 1) < Self.spread(kind), "第 \(one.slot!) 份 \(one.size) \(size)") }
        for one in now { #expect(one.middle.x > -4 && one.middle.x < 406 && one.middle.y > 40 && one.middle.y < 542, "\(one.middle)") }
        // 球不会有两只一个花色；水母的颜色匀着来。
        let same = Dictionary(grouping: now, by: \.look).values.map(\.count).max()!
        if kind == .sky { #expect(same == 1) }
        if kind == .sea { #expect(same <= 2) }
    }

    /// 连着点几下，不等它们走完：最后停在最后点的那种。
    @Test(arguments: kinds) func followsQuickTaps(kind: Wild.Kind) {
        for wait in [0.05, 0.25, 0.6] {
            let scene = Scene(kind, count: 6)
            scene.run(3)
            for count in [10, 3, 4, 9, 3, 8] {
                let before = scene.alive().filter { $0.seen > 0.01 && !$0.waiting }
                scene.fill(count)
                let after = scene.all()
                for one in before { #expect(after.contains { $0.slot == one.slot && $0.at == one.at && $0.seen > 0.01 }, "\(wait) 第 \(one.slot!) 份") }
                scene.run(wait)
            }
            scene.run(5)
            #expect(scene.alive().compactMap(\.slot).sorted() == Array(0..<8) && scene.alive().allSatisfy(\.settled), "\(wait)")
            #expect(scene.all().allSatisfy { $0.alive || $0.seen == 0 }, "\(wait)")
        }
    }

    /// 新来的走到半路又被减掉：从当时的样子掉头，不会先忽然变实、变大。锦鲤是从水底淡出来的，最容易看出闪一下。
    @Test(arguments: kinds) func turnsAwayHalfWayWithoutAFlash(kind: Wild.Kind) {
        for wait in [0.2, 0.35, 0.5, 0.7] {
            let scene = Scene(kind, count: 4)
            scene.run(2)
            scene.fill(9)
            scene.run(wait)
            var last = Dictionary(uniqueKeysWithValues: scene.all().filter { !$0.waiting }.compactMap { one in one.slot.map { ($0, one) } })
            scene.fill(4)
            scene.run(3) {
                for one in scene.all() {
                    guard let slot = one.slot, let was = last[slot] else { continue }
                    #expect(slot < 4 || one.seen <= was.seen + 0.13, "\(wait) 第 \(slot) 份 \(was.seen) → \(one.seen)")
                    #expect(simd_distance(was.at, one.at) < 32, "\(wait) 第 \(slot) 份跳了一下")
                    last[slot] = one
                }
            }
            #expect(scene.alive().compactMap(\.slot).sorted() == Array(0..<4) && scene.all().allSatisfy { $0.alive || $0.seen == 0 })
        }
    }

    /// 新来的走到半路被减掉，还排着队没走，马上又加回来：接着往里来，不会停在半透明、停在外面。
    @Test(arguments: kinds) func carriesOnWhenTheMindChangesTwice(kind: Wild.Kind) {
        for wait in [0.05, 0.15, 0.3, 0.45, 0.6] {
            for pause in [0, 0.02, 0.1, 0.2] {
                let scene = Scene(kind, count: 4)
                scene.run(2)
                scene.fill(9)
                scene.run(wait)
                scene.fill(4)
                scene.run(pause)
                scene.fill(9)
                scene.run(3.5)
                let now = scene.alive()
                #expect(now.compactMap(\.slot).sorted() == Array(0..<9), "\(wait) \(pause)")
                for one in now {
                    #expect(one.seen > 0.99 && one.middle.x > -4 && one.middle.x < 406 && one.middle.y > 40 && one.middle.y < 542, "\(wait) \(pause) 第 \(one.slot!) 份 \(one.seen) \(one.middle)")
                }
            }
        }
    }

    /// 第一次设置：还没选到分几份时今天一只都没有，选到了一只接一只来；退回去改钱数，又都走掉。
    @Test(arguments: kinds) func arrivesOnTheFirstDay(kind: Wild.Kind) {
        let scene = Scene(kind, count: nil, lens: .init(along: Double(Self.today.number)))
        func fill(_ count: Int) { scene.place.fill(.init(pages: [.init(day: Self.today, count: count, gone: [])], stored: 0)) }
        func here() -> [One] { scene.all(.day(Self.today)).filter(\.alive) }
        fill(0)
        scene.run(4)
        #expect(here().isEmpty)
        fill(6)
        #expect(scene.all(.day(Self.today)).filter(\.waiting).count == 6)
        scene.run(4)
        #expect(here().count == 6 && here().allSatisfy { $0.settled && $0.seen > 0.99 })
        fill(0)
        #expect(scene.all(.day(Self.today)).filter { $0.seen > 0.9 }.count == 6)
        scene.run(5)
        #expect(scene.all(.day(Self.today)).allSatisfy { $0.seen == 0 })
    }

    /// 那一页不在镜头里时（从设置里再点进去，上次试的没存），直接就是该有的几只，不用等它们来。
    @Test(arguments: kinds) func changesAtOnceOutOfSight(kind: Wild.Kind) {
        let scene = Scene(kind, count: 9)
        scene.run(2)
        scene.place.lens.aside = 1
        scene.fill(4)
        #expect(scene.all().filter { $0.seen > 0 }.count == 4 && scene.alive().allSatisfy(\.settled))
        // 关掉那一页就不留着。再点进去是新的几只。
        scene.fill(nil)
        #expect(scene.all().isEmpty)
        scene.fill(7)
        #expect(scene.alive().count == 7 && scene.alive().allSatisfy(\.settled))
    }

    /// 减弱动态效果：都待在原处，旧的淡出，新的淡入，没有谁跑来跑去。
    @Test(arguments: kinds) func onlyFadesUnderReduceMotion(kind: Wild.Kind) {
        let scene = Scene(kind, count: 6, lens: .init(along: Double(Self.today.number), rise: 1, aside: 2, flat: true), still: true)
        scene.run(1)
        scene.fill(9)
        var places: [Int: SIMD2<Double>] = [:]
        scene.run(1.5) {
            for (index, one) in scene.all().enumerated() where one.alive {
                if let was = places[one.slot!] { #expect(was == one.at, "第 \(index) 只挪了") }
                places[one.slot!] = one.at
            }
        }
        #expect(scene.alive().count == 9 && scene.alive().allSatisfy { $0.seen > 0.99 } && !scene.place.fading)
        #expect(scene.all().allSatisfy { $0.alive || $0.seen == 0 })
        for (one, size) in zip(scene.alive().sorted { $0.slot! < $1.slot! }, Self.sizes(kind, 9)) { #expect(abs(one.size / size - 1) < 0.001) }
    }

    /// UI 测试用的 `-calm 1`：真的都待在原处，过多久都点得到。小羊原来还会蹦，一两分钟就蹦到屏幕外面去了。
    @Test(arguments: kinds) func staysPutForTheUITests(kind: Wild.Kind) {
        let scene = Scene(kind, count: 9)
        scene.place.calm = true
        scene.run(1)
        let start = Dictionary(uniqueKeysWithValues: scene.alive().map { ($0.slot!, $0.at) })
        for _ in 0..<60 {
            scene.run(2)
            for one in scene.alive() { #expect(simd_distance(one.at, start[one.slot!]!) < 20, "第 \(one.slot!) 份") }
        }
    }

    /// 减弱动态效果时，设置再往里一层，地上的样子和设置那一页一样：草还是一根一根的，不会糊成一片。
    @Test(arguments: kinds) func theGroundStaysTheSameOneLevelDeeper(kind: Wild.Kind) async throws {
        guard let device = MTLCreateSystemDefaultDevice() else { return }
        var pictures: [Data] = []
        for aside in [1.0, 2] {
            let scene = Scene(kind, count: nil, lens: .init(along: Double(Self.today.number), rise: 1, aside: aside, flat: true), still: true)
            scene.run(0.5)
            let draw = try #require(await scene.place.painter(on: device)), image = try #require(Easel.picture(Self.size, scale: 1, device, draw))
            pictures.append(try #require(image.dataProvider?.data) as Data)
        }
        #expect(pictures[0] == pictures[1])
    }
}
