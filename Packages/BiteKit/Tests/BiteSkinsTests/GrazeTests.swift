import BiteCore
import CoreGraphics
import Foundation
import SwiftUI
import Testing
@testable import BiteSkins

/// 草地上的羊闲着时自己吃草：一次一两只，平时抬着头的低下去吃草再抬起来，平时在吃草的抬头看看或者嚼两口；
/// 花掉的、按着的不动；不看了很快都回到平时的样子；停着的时候不用一帧一帧地算。
/// 盆里的鱼一样，闲着时摆几下尾巴；被按住、花掉、放回的那一下马上甩几下。
@MainActor @Suite struct GrazeTests {
    nonisolated static let frame = 1.0 / 60
    let sheep = Skins.skin(.sheep)

    /// 从 `start` 开始一帧一帧算 `seconds` 秒，每一帧之后看一眼每只羊的头在哪。返回算到的时刻。
    @discardableResult
    private func run(_ graze: Graze, for seconds: Double, from start: Double = 0, look: ([Double]) -> Void = { _ in }) -> Double {
        var time = start
        while time < start + seconds {
            graze.step(to: time)
            look(graze.spots.map(\.reach))
            time += Self.frame
        }
        return time
    }

    private func grazing(_ count: Int) -> Graze {
        let graze = Graze()
        graze.fill(sheep, count: count)
        graze.begin(at: 0)
        return graze
    }

    /// 一次最多两只在动，一分钟里差不多每只都动过；头一直在平时那张和另一头之间。
    @Test(arguments: [3, 10]) func oneOrTwoAtATime(count: Int) {
        let graze = grazing(count)
        var moved = Set<Int>(), most = 0
        run(graze, for: 60) { reaches in
            #expect(reaches.allSatisfy { (0...1).contains($0) })
            let busy = reaches.indices.filter { reaches[$0] > 0 }
            most = max(most, busy.count)
            moved.formUnion(busy)
        }
        #expect(most <= Graze.together)
        #expect(most >= 1)
        #expect(moved.count >= min(count, 8), "\(moved.sorted())")
    }

    /// 平时抬着头的：低到底吃草，扯几口（头稍微抬一下又回去），再抬回平时的样子。
    /// 平时在吃草的（每五只的第四只）：要么抬到底看看你，要么只嚼两口，头抬一点点。
    @Test func headsGoAllTheWayAndBack() {
        let graze = grazing(10)
        var deepest = Array(repeating: 0.0, count: 10), bites = Array(repeating: 0, count: 10)
        var before = Array(repeating: 0.0, count: 10), rising = Array(repeating: false, count: 10)
        run(graze, for: 120) { reaches in
            for index in reaches.indices {
                deepest[index] = max(deepest[index], reaches[index])
                // 头从 1 往回抬一点又低下去，算扯了一口。
                let up = reaches[index] < before[index]
                if !up, rising[index], reaches[index] > before[index], before[index] > 0.7 { bites[index] += 1 }
                rising[index] = up
                before[index] = reaches[index]
            }
        }
        let high = (0..<10).filter { sheep.head($0, of: 10)?.low == false }
        #expect(high.count == 8)
        #expect(high.filter { deepest[$0] == 1 }.count >= 6, "\(deepest)")
        #expect(high.contains { bites[$0] >= 2 }, "\(bites)")
        for low in [3, 8] { #expect(deepest[low] > 0.1, "\(deepest)") }
    }

    /// 花掉的、手指按着的不去动它。
    @Test func awayOnesAreLeftAlone() {
        let graze = grazing(10)
        graze.away = Set(0..<10).subtracting([2, 7])
        var moved = Set<Int>()
        run(graze, for: 60) { reaches in moved.formUnion(reaches.indices.filter { reaches[$0] > 0 }) }
        #expect(moved == [2, 7])
    }

    /// 不看了：不再有新的，正在动的不到半秒都回到平时的样子，以后不用再算。
    @Test func endingBringsEveryoneBack() {
        let graze = grazing(10)
        var time = 0.0
        // 等到有一只低着头。
        while !graze.spots.contains(where: { $0.reach > 0.5 }), time < 30 {
            graze.step(to: time)
            time += Self.frame
        }
        #expect(time < 30)
        graze.end(at: time)
        run(graze, for: 0.5, from: time)
        #expect(graze.spots.allSatisfy { $0.reach == 0 })
        #expect(graze.still)
        #expect(graze.step(to: time + 0.6) == nil)
    }

    /// 头停着的时候（低着头没在扯草、还没轮到下一只）不用一帧一帧地算：照着返回的时刻算，省下三成以上，羊照样在动。
    /// 刚开始看时，第一只动之前一帧都不用算。
    @Test func restsWithoutFrames() {
        let graze = grazing(10)
        let first = graze.step(to: 0)
        #expect((0.6...1.4).contains(first ?? 0), "\(String(describing: first))")
        var time = 0.0, steps = 0, moved = Set<Int>()
        while time < 60 {
            let wake = graze.step(to: time)
            steps += 1
            moved.formUnion(graze.spots.indices.filter { graze.spots[$0].reach > 0 })
            guard let wake else { break }
            #expect(wake >= time)
            time = wake > time ? wake : time + Self.frame
        }
        #expect(Double(steps) < 60 / Self.frame * 0.7, "\(steps)")
        #expect(moved.count >= 8)
    }

    /// 盆里的鱼：一次最多两条在摆，一分钟里差不多每条都摆过；往前游出一小段再回来，摆完和照片里一样；一帧一帧接得上，不跳。
    @Test(arguments: [3, 10]) func fishSwishTheirTailsNowAndThen(count: Int) {
        let koi = Skins.skin(.koi), graze = Graze()
        graze.fill(koi, count: count)
        graze.begin(at: 0)
        #expect(graze.swimming)
        var time = 0.0, last = graze.spots.map(\.stroke), moved = Set<Int>(), most = 0, ahead = 0.0
        while time < 60 {
            graze.step(to: time)
            let now = graze.spots.map(\.stroke)
            let busy = now.indices.filter { !now[$0].still }
            most = max(most, busy.count)
            moved.formUnion(busy)
            for (a, b) in zip(now, last) {
                #expect(a.sway >= 0 && a.sway <= 1 && a.ahead > -0.01)
                #expect(abs(a.sway - b.sway) < 0.1 && abs(a.ahead - b.ahead) < 1)
                ahead = max(ahead, a.ahead)
            }
            last = now
            time += Self.frame
        }
        #expect(most <= Graze.together && most >= 1)
        // 摆一次比羊低一次头久，一分钟轮不到那么多条。
        #expect(moved.count >= min(count, 6), "\(moved.sorted())")
        #expect(ahead > 3 && ahead < 16, "\(ahead)")
        graze.end(at: time)
        graze.step(to: time + 0.5)
        #expect(graze.still)
        #expect(graze.step(to: time + 0.6) == nil)
    }

    /// 花掉一条：不等轮到，马上叫醒，使劲甩几下，一秒里停下；按住的那条轻轻摆两下。羊不这样，没在看着时也不这样。
    @Test func aFishDartsTheMomentItIsTouched() {
        let koi = Skins.skin(.koi), graze = Graze()
        var woken = 0
        graze.roused = { woken += 1 }
        graze.fill(koi, count: 5)
        graze.gone = [4]
        #expect(woken == 0)
        graze.begin(at: 0)
        graze.step(to: 0)
        func most(_ index: Int, from start: Double) -> Double {
            var sway = 0.0, time = start
            while time < start + 1 {
                graze.step(to: time)
                sway = max(sway, graze.spots[index].stroke.sway)
                time += Self.frame
            }
            return sway
        }
        graze.away = [4, 1]
        #expect(woken == 1)
        let held = most(1, from: 0.1)
        graze.gone = [4, 1]
        #expect(woken == 2)
        let gone = most(1, from: 1.2)
        #expect(held > 0.2 && gone > held + 0.2, "\(held) \(gone)")
        #expect(graze.spots[1].stroke.still)
        let flock = Graze()
        flock.roused = { woken += 1 }
        flock.fill(sheep, count: 5)
        flock.begin(at: 0)
        flock.gone = [1]
        flock.away = [1]
        #expect(woken == 2 && !flock.swimming)
    }

    /// 换了只数：都回到平时的样子，重新来。别的皮肤没有会动的头。
    @Test func newCountStartsOver() {
        let graze = grazing(10)
        run(graze, for: 8)
        graze.fill(sheep, count: 6)
        #expect(graze.spots.count == 6)
        #expect(graze.spots.allSatisfy { $0.reach == 0 })
        graze.fill(Skins.skin(.orange), count: 6)
        #expect(graze.spot(0) == nil)
    }

    /// 头的每一格和平时那张一样大，后半个身子不变：拍的时候每轮只放一遍（`steady`），每个像素的随机数只看像素和第几遍，
    /// 碰不到头的光线每一格都一样，只差在每个文件各自压缩的那一点点（HEIC 有损），头挪的时候羊毛不会闪。
    /// 肚子底下暗的那一块会差得多一点：头低下去挡了天光、又把光反到肚子底下，本来就该变。
    /// 噪点一变（一轮放几遍跟着 GPU 快慢变了），边上的毛一圈都会差到二三十档。
    @Test(arguments: 0..<10) func onlyTheHeadMoves(index: Int) throws {
        let head = try #require(sheep.head(index, of: 10))
        let rest = try #require(Darkroom.photo(sheep.piece(index, of: 10).cell))
        let still = try pixels(rest)
        for frame in head.frames {
            let image = try #require(Darkroom.photo(frame))
            #expect(image.width == rest.width && image.height == rest.height)
            let now = try pixels(image)
            var back: [Int] = [], moved = 0
            for y in 0..<rest.height {
                for x in 0..<rest.width {
                    let at = (y * rest.width + x) * 4
                    let gap = (0..<4).map { abs(Int(now[at + $0]) - Int(still[at + $0])) }.max()!
                    // 羊朝右，左边三分之一是屁股和尾巴。
                    if x < rest.width / 3 { back.append(gap) }
                    if gap > 24 { moved += 1 }
                }
            }
            back.sort()
            #expect(back.last! <= 24 && back[back.count * 99 / 100] <= 6, "\(frame) \(back.last!) \(back[back.count * 99 / 100])")
            #expect(moved > 200, "\(frame) \(moved)")
        }
    }

    /// 挪到两格中间：两张按比例加起来，哪里都和两张的平均一样浓。只调透明度叠起来的话，影子和羊毛的毛边会在中间变淡。
    @Test func betweenTwoFramesNothingFades() throws {
        let head = try #require(sheep.head(0, of: 10))
        let steps = Double(head.frames.count)
        let first = try render(reach: 1 / steps), second = try render(reach: 2 / steps), between = try render(reach: 1.5 / steps)
        #expect(first.count == between.count && second.count == between.count)
        var checked = 0, faded = 0
        for at in stride(from: 3, to: between.count, by: 4) where first[at] > 30 && first[at] < 200 {
            let expected = (Double(first[at]) + Double(second[at])) / 2
            if Double(between[at]) < expected - 3 { faded += 1 }
            checked += 1
        }
        #expect(checked > 500)
        #expect(faded == 0, "\(faded) of \(checked)")
    }

    /// 草地上第一只羊头挪到 `reach` 时的样子，画成和照片一样大小。
    private func render(reach: Double) throws -> [UInt8] {
        let photo = sheep.piece(0, of: 10)
        let spot = Graze.Spot()
        spot.reach = reach
        let view = Piece(photo: photo, head: sheep.head(0, of: 10), spot: spot)
            .frame(width: Board.side, height: Board.side)
            .offset(x: Board.side / 2 - photo.frame.midX, y: Board.side / 2 - photo.frame.midY)
            .frame(width: photo.frame.width, height: photo.frame.height)
        let renderer = ImageRenderer(content: view)
        renderer.scale = 3.2
        return try pixels(try #require(renderer.cgImage))
    }

    /// 照片的像素：乘过透明度的蓝、绿、红、透明度，一行接一行。`ImageRenderer` 画出来的是浮点的颜色，一律转成 sRGB 再比。
    private func pixels(_ image: CGImage) throws -> [UInt8] {
        var bytes = [UInt8](repeating: 0, count: image.width * image.height * 4)
        let space = try #require(image.bitsPerComponent == 8 ? image.colorSpace : CGColorSpace(name: CGColorSpace.sRGB))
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
