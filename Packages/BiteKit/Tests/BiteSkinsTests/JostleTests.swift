import BiteCore
import CoreGraphics
import Foundation
import simd
import Testing
@testable import BiteSkins

/// 玻璃罐、玻璃小猪里的东西跟着手机滚：码好的一堆竖着拿不会动；斜过去、倒过来往低处走；怎么摇都不会跑出罐子、不会陷进别的里面；停稳了就不再算。
@MainActor @Suite struct JostleTests {
    nonisolated static let jars = SkinID.allCases.filter { Skins.skin($0).store.rolls }
    nonisolated static let frame = 1.0 / 120

    /// 一直这样拿着手机，算 `seconds` 秒。返回算到的时刻。
    @discardableResult
    private func hold(_ jostle: Jostle, for seconds: Double, from start: Double = 0, press: Double = 0.5,
                      pull: (Double) -> CGVector) -> Double {
        var time = start
        jostle.step(to: time, pull: pull(time), press: press)
        while time < start + seconds {
            time += Self.frame
            jostle.step(to: time, pull: pull(time), press: press)
        }
        return time
    }

    private func poses(_ jostle: Jostle, _ skin: any Skin, _ count: Int) -> [Jostle.Pose] {
        let contents = Jostle.Contents(skin: skin.id, count: count)
        return (0..<count).compactMap { jostle.pose($0, in: contents) }
    }

    /// 每一份都在罐子里，没有两份陷进对方里面（推开时允许差一点点）。
    private func expectSettledInside(_ jostle: Jostle, _ skin: any Skin, _ count: Int, _ note: String) {
        let room = Room.inside(skin), places = Heap.places(count, of: skin)
        let centers = zip(poses(jostle, skin, count), places).map { pose, place in
            SIMD2(Double(pose.center.x), Double(pose.center.y - place.lift))
        }
        #expect(centers.count == count, "\(note)")
        for (index, center) in centers.enumerated() {
            #expect(center.x.isFinite && center.y.isFinite, "\(note) \(index)")
            #expect(room.edge(center).distance < 0.01, "\(note) \(index) \(center)")
            for other in centers[(index + 1)...] {
                #expect(simd_distance(center, other) > Double(Heap.gap) - 1.5, "\(note) \(index)")
            }
        }
    }

    private func average(_ poses: [Jostle.Pose]) -> CGPoint {
        CGPoint(x: poses.map(\.center.x).reduce(0, +) / CGFloat(poses.count), y: poses.map(\.center.y).reduce(0, +) / CGFloat(poses.count))
    }

    /// 码好的每一份都在罐子能到的地方里，打开存放处时不会有哪一份被推开。
    @Test(arguments: jars) func everyPlaceFitsInTheJar(id: SkinID) {
        let skin = Skins.skin(id), room = Room.inside(skin)
        for place in Heap.places(Heap.capacity(skin.store), of: skin) {
            #expect(room.edge(SIMD2(Double(place.rest.x), Double(place.rest.y))).distance <= 0.001, "\(place.rest)")
        }
    }

    /// 刚码好的一堆，竖着拿手机时本来就停得稳：打开存放处那一下一份都不动，很快就停下不再算。
    @Test(arguments: jars) func aFreshPileStaysPut(id: SkinID) {
        let skin = Skins.skin(id)
        for count in [1, 2, 7, 23, Heap.capacity(skin.store)] {
            let jostle = Jostle()
            jostle.fill(skin, count: count)
            let before = poses(jostle, skin, count)
            // 拿着看的时候手机斜着，往前后壁上也压着一点。
            hold(jostle, for: 2, press: 0.6) { _ in CGVector(dx: 0, dy: 0.8) }
            let after = poses(jostle, skin, count)
            let moved = zip(before, after).map { hypot($0.center.x - $1.center.x, $0.center.y - $1.center.y) }.max() ?? 0
            #expect(moved < 0.5, "\(id) \(count) moved \(moved)")
            #expect(jostle.resting, "\(id) \(count)")
        }
    }

    /// 手机往右斜，一堆往右边滚；倒过来，都落到罐口那头。都还在罐子里。
    @Test(arguments: jars) func tiltingSendsThePileDownhill(id: SkinID) {
        let skin = Skins.skin(id), count = 20
        let jostle = Jostle()
        jostle.fill(skin, count: count)
        let start = average(poses(jostle, skin, count))
        var time = hold(jostle, for: 3) { _ in CGVector(dx: sin(Double.pi / 3), dy: cos(Double.pi / 3)) }
        let right = average(poses(jostle, skin, count))
        #expect(right.x - start.x > 15, "\(id) \(right.x - start.x)")
        expectSettledInside(jostle, skin, count, "\(id) right")

        time = hold(jostle, for: 3, from: time) { _ in CGVector(dx: 0, dy: -1) }
        let upsideDown = average(poses(jostle, skin, count))
        #expect(start.y - upsideDown.y > 80, "\(id) \(start.y - upsideDown.y)")
        expectSettledInside(jostle, skin, count, "\(id) upside down")

        hold(jostle, for: 3, from: time) { _ in CGVector(dx: 0, dy: 1) }
        let back = average(poses(jostle, skin, count))
        #expect(abs(back.y - start.y) < 12, "\(id) \(back.y - start.y)")
        expectSettledInside(jostle, skin, count, "\(id) back")
        #expect(jostle.resting, "\(id)")
    }

    /// 使劲摇：撞来撞去，但哪一份都不会跑出罐子，也不会陷进别的里面。摇完竖着放好，停下来。
    @Test(arguments: jars) func shakingKeepsEverythingInside(id: SkinID) {
        let skin = Skins.skin(id)
        for count in [5, Heap.capacity(skin.store)] {
            let jostle = Jostle()
            jostle.fill(skin, count: count)
            let time = hold(jostle, for: 4) { time in
                CGVector(dx: 3.2 * sin(2 * .pi * 6.3 * time) + 0.4 * sin(2 * .pi * 1.1 * time),
                         dy: 1 + 2.6 * sin(2 * .pi * 4.7 * time + 1))
            }
            #expect(!jostle.resting, "\(id) \(count)")
            hold(jostle, for: 4, from: time) { _ in CGVector(dx: 0, dy: 1) }
            expectSettledInside(jostle, skin, count, "\(id) \(count)")
            #expect(jostle.resting, "\(id) \(count)")
        }
    }

    /// 手机平放在桌上（总有一两度斜）：贴着玻璃挡得住，什么都不挪。
    @Test(arguments: jars) func lyingFlatNothingDrifts(id: SkinID) {
        let skin = Skins.skin(id), count = 23
        let jostle = Jostle()
        jostle.fill(skin, count: count)
        let before = poses(jostle, skin, count)
        hold(jostle, for: 2, press: 1) { _ in CGVector(dx: 0.02, dy: 0.015) }
        let moved = zip(before, poses(jostle, skin, count)).map { hypot($0.center.x - $1.center.x, $0.center.y - $1.center.y) }.max() ?? 0
        #expect(moved < 0.5, "\(id) \(moved)")
    }

    /// 一颗蓝莓在罐底往右滚到罐壁，一边滚一边转；橘子瓣多半是滑，转得少。
    @Test func roundOnesRollFlatOnesSlide() {
        func turned(_ id: SkinID) -> Double {
            let skin = Skins.skin(id), jostle = Jostle()
            jostle.fill(skin, count: 1)
            let before = poses(jostle, skin, 1)[0]
            hold(jostle, for: 2) { _ in CGVector(dx: sin(Double.pi / 4), dy: cos(Double.pi / 4)) }
            let after = poses(jostle, skin, 1)[0]
            #expect(after.center.x - before.center.x > 30, "\(id)")
            return after.turn - before.turn
        }
        let berry = turned(.blueberry), wedge = turned(.orange)
        #expect(berry > 120, "\(berry)")
        #expect(wedge > 20 && wedge < berry, "\(wedge)")
    }

    /// 装的东西没变就接着上次的样子；变了（多存了一份、换了皮肤）就重新码好。
    @Test func refillingOnlyWhenTheContentsChange() {
        let skin = Skins.skin(.blueberry), jostle = Jostle()
        jostle.fill(skin, count: 12)
        let fresh = poses(jostle, skin, 12)
        hold(jostle, for: 3) { _ in CGVector(dx: -1, dy: 0) }
        let tipped = poses(jostle, skin, 12)
        #expect(tipped != fresh)
        jostle.fill(skin, count: 12)
        #expect(poses(jostle, skin, 12) == tipped)
        jostle.fill(skin, count: 13)
        let places = Heap.places(13, of: skin)
        #expect(poses(jostle, skin, 13).map(\.center) == places.map(\.center))
        // 装的不是画的那些时，画面照码好的画。
        #expect(jostle.pose(0, in: Jostle.Contents(skin: .blueberry, count: 12)) == nil)
        #expect(jostle.pose(0, in: Jostle.Contents(skin: .orange, count: 13)) == nil)
        // 保险柜里的不动。
        jostle.fill(Skins.skin(.cash), count: 5)
        #expect(jostle.contents == Jostle.Contents(skin: .blueberry, count: 13))
    }

    /// 停稳以后手机没怎么动，就一点都不算，罐子里的东西一点都不变。
    @Test func restingCostsNothing() {
        let skin = Skins.skin(.strawberry), jostle = Jostle()
        jostle.fill(skin, count: 30)
        var time = hold(jostle, for: 3) { _ in CGVector(dx: 0.5, dy: 0.86) }
        #expect(jostle.resting)
        let settled = poses(jostle, skin, 30)
        // 手抖的那一点不会把它叫醒。
        time = hold(jostle, for: 1, from: time) { time in CGVector(dx: 0.5 + 0.01 * sin(40 * time), dy: 0.86) }
        #expect(jostle.resting)
        #expect(poses(jostle, skin, 30) == settled)
        hold(jostle, for: 0.1, from: time) { _ in CGVector(dx: -0.5, dy: 0.86) }
        #expect(!jostle.resting)
    }

    /// 罐子里的每一份都能分成东西本身和影子，两张和原来的照片一样大。
    @Test(arguments: jars) func jarTokensSplitIntoBodyAndShadow(id: SkinID) throws {
        let skin = Skins.skin(id)
        for variant in 0..<8 {
            let whole = try #require(Darkroom.photo(skin.token(variant)))
            for part in [Cell.Part.bare, skin.shade.part] {
                let image = try #require(Darkroom.photo(skin.token(variant, part: part)), "\(id) \(variant) \(part)")
                #expect(image.width == whole.width && image.height == whole.height)
            }
            #expect(Darkroom.photo(skin.token(variant, dim: Darkroom.deepest, part: .bare)) != nil)
        }
    }
}
