import BiteCore
import CoreGraphics
import Foundation
import simd
import Testing
@testable import BiteSkins

/// 池塘里的鱼：打开存放处就游起来，看久了大多歇下；手机一斜都往低的那边游；摇一摇四处乱窜；
/// 怎么游都在水里，不穿到石头底下；不看了慢慢停住，不再算。
@MainActor @Suite struct ShoalTests {
    nonisolated static let frame = 1.0 / 60
    let skin = Skins.skin(.koi)

    /// 一直这样拿着手机，算 `seconds` 秒，每一帧之后看一眼。返回算到的时刻。
    @discardableResult
    private func hold(_ jostle: Jostle, for seconds: Double, from start: Double = 0, turn: Double = 0, shake: ((Double) -> CGVector)? = nil,
                      _ look: ([Jostle.Pose]) -> Void = { _ in }) -> Double {
        var time = start
        let phone = FlockTests.held(turn: turn)
        while time < start + seconds {
            let jolt = shake?(time) ?? .zero
            jostle.step(to: time, pull: CGVector(dx: phone.pull.dx + jolt.dx, dy: phone.pull.dy + jolt.dy), press: phone.press, shake: jolt)
            look(poses(jostle))
            time += Self.frame
        }
        return time
    }

    private func poses(_ jostle: Jostle) -> [Jostle.Pose] {
        guard let contents = jostle.contents else { return [] }
        return (0..<contents.count).compactMap { jostle.pose($0, in: contents) }
    }

    private func average(_ poses: [Jostle.Pose]) -> CGPoint {
        CGPoint(x: poses.map(\.center.x).reduce(0, +) / CGFloat(poses.count), y: poses.map(\.center.y).reduce(0, +) / CGFloat(poses.count))
    }

    private func expectInWater(_ poses: [Jostle.Pose], _ note: String) {
        for (index, pose) in poses.enumerated() {
            #expect(Shoal.beyond(SIMD2(Double(pose.center.x), Double(pose.center.y))) < 0.1, "\(note) \(index) \(pose.center)")
        }
    }

    private func pond(_ count: Int) -> Jostle {
        let jostle = Jostle()
        jostle.fill(skin, count: count)
        return jostle
    }

    /// 码好的每一条都在水里，装满了也是；打开存放处时一条都不会跳一下。
    @Test func everyHomeIsInTheWater() {
        let places = Heap.places(Heap.capacity(.pond), of: skin), jostle = pond(Heap.capacity(.pond))
        expectInWater(places.map { Jostle.Pose(center: $0.center, turn: $0.turn) }, "home")
        for (pose, place) in zip(poses(jostle), places) {
            #expect(hypot(pose.center.x - place.center.x, pose.center.y - place.center.y) < 0.01)
            #expect(abs(pose.turn - place.turn) < 0.01)
        }
    }

    /// 打开以后都游起来，慢慢地，头朝着哪边就往哪边去；一帧里挪不了多远，不跳。
    @Test(arguments: [3, 14, 32]) func openingTheStoreSetsThemSwimming(count: Int) {
        let jostle = pond(count)
        let start = poses(jostle)
        var last = start, far = [Double](repeating: 0, count: count), leap = 0.0, backwards = 0
        hold(jostle, for: 8, shake: nil) { now in
            for index in now.indices {
                let step = SIMD2(Double(now[index].center.x - last[index].center.x), Double(now[index].center.y - last[index].center.y))
                far[index] += simd_length(step)
                leap = max(leap, simd_length(step))
                let facing = now[index].turn * .pi / 180
                if simd_length(step) > 0.12, simd_dot(step, SIMD2(cos(facing), sin(facing))) < 0 { backwards += 1 }
            }
            last = now
            expectInWater(now, "swimming \(count)")
        }
        #expect(far.filter { $0 > 20 }.count >= count * 3 / 4, "\(far)")
        #expect(leap < 0.7, "\(leap)")
        #expect(backwards == 0)
        #expect(poses(jostle).contains { $0.stroke.sway > 0.2 })
        #expect(!jostle.resting)
    }

    /// 看久了都歇下来：半分钟以后一次只有一条在游，中间有都停着的时候，那时不用一帧一帧地算。
    @Test func afterAWhileMostOfThemRest() {
        let jostle = pond(14)
        let time = hold(jostle, for: 36)
        var last = poses(jostle), most = 0, rests = 0, frames = 0, moved: Set<Int> = []
        hold(jostle, for: 50, from: time, shake: nil) { now in
            let moving = now.indices.filter { hypot(now[$0].center.x - last[$0].center.x, now[$0].center.y - last[$0].center.y) > 0.05 }
            most = max(most, moving.count)
            moved.formUnion(moving)
            rests += jostle.resting ? 1 : 0
            frames += 1
            last = now
        }
        #expect(most == 1, "\(most)")
        #expect(moved.count >= 4, "\(moved)")
        #expect(rests > frames / 5, "\(rests) of \(frames)")
    }

    /// 往右斜都往右边游，往左斜都游回左边；挤在一头也还在水里。
    @Test func tiltingSendsThemDownhill() {
        let jostle = pond(16)
        let start = average(poses(jostle))
        var time = hold(jostle, for: 5, turn: 45)
        let right = average(poses(jostle))
        #expect(right.x - start.x > 28, "\(right.x - start.x)")
        expectInWater(poses(jostle), "right")
        time = hold(jostle, for: 6, from: time, turn: -45)
        #expect(average(poses(jostle)).x - right.x < -56, "\(average(poses(jostle)).x - right.x)")
        expectInWater(poses(jostle), "left")
    }

    /// 摇一摇，一下子都蹿出去，过一会儿又慢下来；全程都在水里。
    @Test(arguments: [5, 32]) func shakingScattersThem(count: Int) {
        let jostle = pond(count)
        var fastest = 0.0, last = poses(jostle)
        let shake = { (time: Double) in time < 0.8 ? CGVector(dx: 2.2 * sin(2 * .pi * 4.5 * time), dy: 1.4 * sin(2 * .pi * 3.5 * time + 1)) : .zero }
        let time = hold(jostle, for: 1.6, shake: shake) { now in
            for (a, b) in zip(now, last) { fastest = max(fastest, hypot(a.center.x - b.center.x, a.center.y - b.center.y) / Self.frame) }
            last = now
            expectInWater(now, "shaking \(count)")
        }
        #expect(fastest > 80, "\(fastest)")
        hold(jostle, for: 3, from: time)
        last = poses(jostle)
        var calm = 0.0
        hold(jostle, for: 1, from: time + 3, shake: nil) { now in
            for (a, b) in zip(now, last) { calm = max(calm, hypot(a.center.x - b.center.x, a.center.y - b.center.y) / Self.frame) }
            last = now
        }
        #expect(calm < 40, "\(calm)")
    }

    /// 不看了：三秒里都慢慢停住，不再算；再打开，接着上次的地方，不跳回去。
    @Test func leavingLetsThemDriftToAStop() {
        let jostle = pond(14)
        var time = hold(jostle, for: 6)
        jostle.leave()
        time = hold(jostle, for: 3, from: time)
        #expect(jostle.settled)
        let stopped = poses(jostle)
        hold(jostle, for: 5, from: time)
        #expect(poses(jostle) == stopped)
        #expect(stopped.allSatisfy { $0.stroke.sway == 0 })
        jostle.fill(skin, count: 14)
        #expect(poses(jostle).map(\.center) == stopped.map(\.center))
    }

    /// 新一天又进来几条：原来的还在它们游到的地方，新来的停在码好的位置上。
    @Test func newcomersLeaveTheOthersWhereTheySwam() {
        let jostle = pond(10)
        let time = hold(jostle, for: 5)
        jostle.leave()
        hold(jostle, for: 3, from: time)
        let swum = poses(jostle)
        // 零点结算时池塘画的是 13 条，`Jostle` 里还是 10 条。
        let arriving = Jostle.Contents(skin: .koi, count: 13)
        #expect((0..<10).map { jostle.pose($0, in: arriving) } == swum)
        #expect(jostle.pose(10, in: arriving) == nil)
        jostle.fill(skin, count: 13)
        #expect(Array(poses(jostle).prefix(10)) == swum)
        #expect(zip(poses(jostle).suffix(3), Heap.places(13, of: skin).suffix(3)).allSatisfy { hypot($0.center.x - $1.center.x, $0.center.y - $1.center.y) < 0.01 })
        // 换成别的皮肤，再换回来，重新码。
        jostle.fill(Skins.skin(.orange), count: 10)
        #expect(jostle.pose(0, in: Jostle.Contents(skin: .koi, count: 10)) == nil)
    }
}
