import BiteCore
import CoreGraphics
import Foundation
import simd
import Testing
@testable import BiteSkins

/// 羊圈里的羊跟着手机走：拿稳了只偶尔有一只溜达；往旁边斜，都转身朝低的那边走；倒过来走到后面的栅栏；
/// 平常怎么拿着都算平地；摇一摇蹦起来；怎么动都在栅栏里，谁也不会站进谁的身子里；不看了就站住，不再算。
@MainActor @Suite struct FlockTests {
    nonisolated static let frame = 1.0 / 120
    let skin = Skins.skin(.sheep)

    /// 手机往后仰 `back` 度、再像方向盘那样往右转 `turn` 度时，`Jostle.step` 收到的 `pull` 和 `press`。
    static func held(back: Double = 38, turn: Double = 0) -> (pull: CGVector, press: Double) {
        let back = back * .pi / 180, turn = turn * .pi / 180
        return (CGVector(dx: sin(turn) * cos(back), dy: cos(turn) * cos(back)), sin(back))
    }

    /// 一直这样拿着手机，算 `seconds` 秒，每一帧之后看一眼。`shake` 是手机自己晃的那一下，`Tilt` 会另外告诉羊圈。返回算到的时刻。
    @discardableResult
    private func hold(_ jostle: Jostle, for seconds: Double, from start: Double = 0, shake: (Double) -> CGVector = { _ in .zero },
                      phone: (Double) -> (pull: CGVector, press: Double), look: ([Jostle.Pose]) -> Void = { _ in }) -> Double {
        var time = start
        while time < start + seconds {
            let now = phone(time), jolt = shake(time)
            jostle.step(to: time, pull: CGVector(dx: now.pull.dx + jolt.dx, dy: now.pull.dy + jolt.dy), press: now.press, shake: jolt)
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

    /// 都在栅栏里面，谁也没站进谁的身子里（推开时允许差一点点）。
    private func expectApart(_ poses: [Jostle.Pose], _ note: String) {
        let fence = Flock.fence.insetBy(dx: -0.01, dy: -0.01)
        for (index, pose) in poses.enumerated() {
            #expect(fence.contains(pose.center), "\(note) \(index) \(pose.center)")
            for other in poses[(index + 1)...] {
                let apart = SIMD2(Double(pose.center.x - other.center.x), Double(pose.center.y - other.center.y) / Flock.slant)
                #expect(simd_length(Flock.round(apart)) > 2 * Flock.radius - 1, "\(note) \(index)")
            }
        }
    }

    /// 码好的每一只都在栅栏里，装满了也谁都不挨着谁：打开存放处时一只都不会被挤开。
    @Test func everyHomeFitsInThePen() {
        let places = Heap.places(Heap.capacity(.pen), of: skin)
        expectApart(places.map { Jostle.Pose(center: $0.center, turn: 0) }, "home")
    }

    /// 刚打开存放处时，手机平常怎么拿着（竖一点、仰一点）都算平地：谁都不动，一下就站稳了。
    @Test(arguments: [20.0, 38, 60]) func openingFindsLevelGround(back: Double) {
        let jostle = Jostle()
        jostle.fill(skin, count: 30)
        let before = poses(jostle)
        hold(jostle, for: 0.45) { _ in Self.held(back: back) }
        #expect(poses(jostle) == before, "\(back)")
        #expect(jostle.resting, "\(back)")
    }

    /// 拿稳了，隔一会儿有一只自己走两步、转个身；同一时间只有一只在走（碰到别的，那只最多被挤开一点）。
    @Test func standingStillOneStrollsAtATime() {
        let jostle = Jostle()
        jostle.fill(skin, count: 20)
        var last = poses(jostle), moved: Set<Int> = [], most = 0, turned = false
        hold(jostle, for: 40, phone: { _ in Self.held() }) { now in
            let moving = zip(last, now).enumerated().filter { _, pair in pair.0.center != pair.1.center }.map(\.offset)
            moved.formUnion(moving)
            most = max(most, moving.count)
            turned = turned || now.contains { $0.squash < 1 }
            last = now
        }
        #expect(moved.count >= 5, "\(moved)")
        #expect(most <= 2, "\(most)")
        #expect(turned)
        expectApart(last, "after strolling")
    }

    /// 往右斜，羊转过身朝右走，挤在右边的栅栏边；再往左斜，都转回来往左走。走的时候一颠一颠的。
    @Test func tiltingSendsTheFlockDownhill() {
        let jostle = Jostle()
        jostle.fill(skin, count: 20)
        let start = average(poses(jostle))
        var bobbed = false
        var time = hold(jostle, for: 4, phone: { _ in Self.held(turn: 40) }) { now in bobbed = bobbed || now.contains { $0.hop > 1 } }
        let right = poses(jostle)
        #expect(average(right).x - start.x > 30, "\(average(right).x - start.x)")
        #expect(bobbed)
        // 双数的照片朝右，单数的朝左：朝右站着的，单数的是转过身的。
        for (index, pose) in right.enumerated() { #expect(pose.flipped == (index % 2 == 1), "\(index)") }
        expectApart(right, "right")

        time = hold(jostle, for: 4, from: time) { _ in Self.held(turn: -40) }
        let left = poses(jostle)
        #expect(average(left).x - start.x < -30, "\(average(left).x - start.x)")
        for (index, pose) in left.enumerated() { #expect(pose.flipped == (index % 2 == 0), "\(index)") }
        expectApart(left, "left")
    }

    /// 倒过来，羊走到后面的栅栏那头。
    @Test func upsideDownTheyGoToTheBack() {
        let jostle = Jostle()
        jostle.fill(skin, count: 20)
        let start = average(poses(jostle))
        hold(jostle, for: 0.5) { _ in Self.held() }
        hold(jostle, for: 4, from: 0.5) { _ in Self.held(turn: 180) }
        let back = poses(jostle)
        #expect(start.y - average(back).y > 25, "\(start.y - average(back).y)")
        expectApart(back, "upside down")
    }

    /// 往前后斜：平常怎么拿着都算平地，慢慢换个角度拿也是；一下子竖起来，地往前低；一下子平放，往后低。往旁边斜照实算。
    @Test func levelGroundFollowsHowThePhoneIsHeld() {
        var flock = Flock(places: Heap.places(10, of: skin))
        flock.look()
        func feel(_ phone: (pull: CGVector, press: Double), for seconds: Double = 0.5) -> SIMD2<Double> {
            var downhill = SIMD2<Double>.zero
            for _ in 0..<Int(seconds / Self.frame) {
                downhill = flock.sense(pull: SIMD2(Double(phone.pull.dx), Double(phone.pull.dy)), press: phone.press, shake: .zero,
                                       over: Self.frame).downhill
            }
            return downhill
        }
        #expect(simd_length(feel(Self.held(back: 50))) < 0.01)
        // 慢慢仰到 75°，再慢慢竖到 15°：一直是平地。
        for back in stride(from: 50.0, through: 75, by: 1) { #expect(simd_length(feel(Self.held(back: back), for: 0.2)) < Flock.footing) }
        for back in stride(from: 75.0, through: 15, by: -1) { #expect(simd_length(feel(Self.held(back: back), for: 0.2)) < Flock.footing) }
        let level = feel(Self.held(back: 15), for: 3)
        #expect(simd_length(level) < 0.01)
        // 一下子仰到平放：地往后低，一直这样拿着也一直低。
        let flat = feel(Self.held(back: 90), for: 3)
        #expect(flat.y < -Flock.footing, "\(flat)")
        // 竖回来，再一下子倒过来：也是往后低。
        #expect(simd_length(feel(Self.held(back: 15), for: 0.5)) < 0.05)
        #expect(feel(Self.held(back: 15, turn: 180), for: 1).y < -Flock.footing)
        // 往右转 30°：往右低。
        let right = feel(Self.held(back: 15, turn: 30), for: 1)
        #expect(right.x > Flock.footing, "\(right)")
        // 转得不到 15°，羊站得住。
        #expect(abs(feel(Self.held(back: 15, turn: 10), for: 1).x) < Flock.footing)
    }

    /// 使劲摇：蹦起来、窜来窜去，可都在栅栏里，谁也没站进谁的身子里。被甩来甩去不转身，摇的时候地也不算斜。
    @Test(arguments: [6, 45]) func shakingMakesThemJump(count: Int) {
        let jostle = Jostle()
        jostle.fill(skin, count: count)
        let facing = poses(jostle).map(\.flipped)
        var jumped = 0.0, turned = false
        let shake = { (time: Double) in CGVector(dx: 2.2 * sin(2 * .pi * 4.5 * time), dy: 1.4 * sin(2 * .pi * 3.5 * time + 1)) }
        let time = hold(jostle, for: 2, shake: shake, phone: { _ in Self.held() }) { now in
            jumped = max(jumped, now.map { Double($0.hop) }.max() ?? 0)
            turned = turned || now.contains { $0.squash < 1 }
            expectApart(now, "shaking \(count)")
        }
        #expect(jumped > 6, "\(jumped)")
        #expect(!turned)
        #expect(poses(jostle).map(\.flipped) == facing)
        jostle.leave()
        hold(jostle, for: 1.5, from: time) { _ in (CGVector(dx: 0, dy: 1), 0) }
        #expect(jostle.settled)
        expectApart(poses(jostle), "after shaking \(count)")
    }

    /// 不看了：走着的走完这一步就站住，什么都不再算，过多久都不会有哪只自己走。
    @Test func leavingLetsThemStandStill() {
        let jostle = Jostle()
        jostle.fill(skin, count: 20)
        var time = hold(jostle, for: 1.2) { _ in Self.held(turn: 40) }
        #expect(!jostle.resting)
        jostle.leave()
        time = hold(jostle, for: 1, from: time) { _ in (CGVector(dx: 0, dy: 1), 0) }
        #expect(jostle.settled)
        let stood = poses(jostle)
        #expect(stood.allSatisfy { $0.hop == 0 && $0.squash == 1 })
        hold(jostle, for: 10, from: time) { _ in (CGVector(dx: 0, dy: 1), 0) }
        #expect(poses(jostle) == stood)
        // 再打开，接着上次站的地方。
        jostle.fill(skin, count: 20)
        #expect(poses(jostle) == stood)
    }

    /// 新一天又进来几只：原来的还在它们走到的地方，新来的站在码好的位置上；落进来的那一段里，原来的也不跳回去。
    @Test func newcomersLeaveTheOthersWhereTheyWalked() {
        let jostle = Jostle()
        jostle.fill(skin, count: 10)
        let time = hold(jostle, for: 3) { _ in Self.held(turn: 40) }
        jostle.leave()
        hold(jostle, for: 1, from: time) { _ in (CGVector(dx: 0, dy: 1), 0) }
        let walked = poses(jostle)
        #expect(walked.map(\.center) != Heap.places(10, of: skin).map(\.center))
        // 零点结算时罐子画的是 13 只，`Jostle` 里还是 10 只。
        let arriving = Jostle.Contents(skin: .sheep, count: 13)
        #expect((0..<10).map { jostle.pose($0, in: arriving) } == walked)
        #expect(jostle.pose(10, in: arriving) == nil)
        jostle.fill(skin, count: 13)
        let now = poses(jostle)
        #expect(Array(now.prefix(10)) == walked)
        #expect(now.suffix(3).map(\.center) == Heap.places(13, of: skin).suffix(3).map(\.center))
        // 换了皮肤就重新码。
        #expect(jostle.pose(0, in: Jostle.Contents(skin: .orange, count: 10)) == nil)
    }

    /// 羊的照片能分成身子和贴在草地上的影子：只有影子的地方、整个是身子的地方，叠回去和原来的一模一样；
    /// 身子底下照片里看不到的影子补上了，羊蹦起来时那里也是暗的。
    @Test func sheepSplitIntoBodyAndGroundShadow() throws {
        for variant in 0..<8 {
            let whole = try #require(Darkroom.photo(skin.token(variant)))
            let bare = try #require(Darkroom.photo(skin.token(variant, part: .bare)))
            let cast = try #require(Darkroom.photo(skin.token(variant, part: .cast)))
            #expect(cast.width == whole.width && cast.height == whole.height)
            let a = try pixels(whole), b = try pixels(bare), c = try pixels(cast)
            var under = 0, body = 0
            for at in stride(from: 0, to: a.count, by: 4) {
                let alpha = Int(a[at + 3])
                guard alpha <= 102 || alpha == 255 else { continue }
                for channel in 0..<4 {
                    // 身子盖在影子上（乘过透明度的颜色）。
                    let over = Int(b[at + channel]) + Int(c[at + channel]) * (255 - Int(b[at + 3])) / 255
                    #expect(abs(over - Int(a[at + channel])) <= 1, "\(variant) \(at) \(channel)")
                }
                if alpha == 255 {
                    body += 1
                    if c[at + 3] > 20 { under += 1 }
                }
            }
            #expect(under > body / 3, "\(variant) \(under) of \(body)")
        }
    }

    /// 照片的像素：乘过透明度的蓝、绿、红、透明度，一行接一行。
    private func pixels(_ image: CGImage) throws -> [UInt8] {
        var bytes = [UInt8](repeating: 0, count: image.width * image.height * 4)
        // 用照片自己的色彩空间，不转颜色，乘过透明度的数才对得上。
        let space = try #require(image.colorSpace)
        try bytes.withUnsafeMutableBytes { buffer in
            let canvas = try #require(CGContext(data: buffer.baseAddress, width: image.width, height: image.height, bitsPerComponent: 8,
                                                bytesPerRow: image.width * 4, space: space,
                                                bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue))
            canvas.setBlendMode(.copy)
            canvas.draw(image, in: CGRect(x: 0, y: 0, width: image.width, height: image.height))
        }
        return bytes
    }
}
