import BiteCore
import CoreGraphics
import Foundation
import SwiftUI
import Testing
@testable import BiteSkins

/// 鱼摆尾是把一张照片顺着脊背切成几段弯过来的：不摆的时候就是照片本身；怎么弯，相邻两段都接得上，不裂开、不叠出亮线；
/// 头基本不动，尾巴甩得最开。
@Suite struct SwimTests {
    /// 几条弯法不一样的：直的、往左弯、往右弯、板子上真的一条。
    static let fishes = [
        Swim(center: CGPoint(x: 100, y: 100), heading: 0.4, length: 90, curve: 0),
        Swim(center: CGPoint(x: 100, y: 100), heading: -2, length: 110, curve: 1 / 80),
        Swim(center: CGPoint(x: 100, y: 100), heading: 2.6, length: 80, curve: -1 / 95),
        Skins.skin(.koi).swim(0, of: 3)!,
    ]
    static let strokes = (0..<8).map { Stroke(beat: Double($0) / 8, sway: 1, bend: $0 % 2 == 0 ? 0.95 : -0.95) }

    private func far(_ a: CGPoint, _ b: CGPoint) -> CGFloat { hypot(a.x - b.x, a.y - b.y) }

    @Test(arguments: fishes) func aStillFishIsThePhotoItself(swim: Swim) {
        for piece in Ribbon.pieces(swim, .rest, cuts: 8) {
            for corner in piece.region { #expect(far(corner.applying(piece.place), corner) < 0.001) }
        }
        #expect(Stroke.rest.still)
        #expect(swim.glide(0).isIdentity || far(CGPoint(x: 7, y: 9).applying(swim.glide(0)), CGPoint(x: 7, y: 9)) < 0.001)
    }

    /// 切口上脊背的那一点，跟着前一段走、跟着后一段走，到的是同一个地方。
    @Test(arguments: fishes, strokes) func everyJointHolds(swim: Swim, stroke: Stroke) {
        for cuts in [5, 12] {
            let pieces = Ribbon.pieces(swim, stroke, cuts: cuts), long = Double(swim.length)
            for cut in 0..<cuts {
                let along = long / 2 - long * (Ribbon.head + (0.98 - Ribbon.head) * Double(cut) / Double(cuts))
                let joint = swim.point(along)
                #expect(far(joint.applying(pieces[cut].place), joint.applying(pieces[cut + 1].place)) < 0.001, "\(cuts) \(cut)")
            }
        }
    }

    /// 使劲摆，嘴尖也只挪一点点；尾巴两边甩开的加起来有身长的五分之一以上。
    @Test(arguments: fishes) func theTailSwingsAndTheHeadHardlyMoves(swim: Swim) {
        let long = Double(swim.length), snout = swim.point(long / 2), tail = swim.point(-long * 0.46)
        var tips: [CGPoint] = []
        for step in 0..<24 {
            let pieces = Ribbon.pieces(swim, Stroke(beat: Double(step) / 24, sway: 1), cuts: 12)
            #expect(far(snout.applying(pieces[0].place), snout) < long * 0.05)
            tips.append(tail.applying(pieces.last!.place))
        }
        let swing = tips.map { a in tips.map { far(a, $0) }.max()! }.max()!
        #expect(swing > long * 0.2 && swing < long * 0.6, "\(swing) of \(long)")
    }

    /// 往前游是顺着身子的弧走：头朝哪边也跟着转过去。
    @Test(arguments: fishes) func glidingFollowsTheCurveOfTheBody(swim: Swim) {
        let there = swim.center.applying(swim.glide(20))
        #expect(far(there, swim.point(20)) < 0.001)
        let nose = swim.point(5).applying(swim.glide(20))
        #expect(far(nose, swim.point(25)) < 0.001)
    }

    /// 弯过来以后，切口上没有亮线，也没有缝：拿一张从头到尾一个颜色、半透明的照片来弯（鳍就是半透明的），
    /// 画出来还是那一个颜色、一样透明，中间没有更亮、更淡的点。
    @MainActor @Test(arguments: (0..<24).map { Stroke(beat: Double($0) / 24, sway: 1, bend: [0, 0.95, -0.95][$0 % 3]) }) func seamsDoNotShow(stroke: Stroke) throws {
        let side = 160, swim = Swim(center: CGPoint(x: 80, y: 80), heading: 0.5, length: 100, curve: 1 / 90)
        let paint = try #require(CGContext(data: nil, width: side, height: side, bitsPerComponent: 8, bytesPerRow: side * 4,
                                           space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
        paint.setFillColor(CGColor(srgbRed: 1, green: 1, blue: 1, alpha: 0.5))
        paint.fill(CGRect(x: 0, y: 0, width: side, height: side))
        let photo = try #require(paint.makeImage())
        let renderer = ImageRenderer(content: Canvas { context, _ in
            Ribbon.draw(context.resolve(Image(decorative: photo, scale: 1)), in: CGRect(x: 0, y: 0, width: side, height: side), swim, stroke, cuts: 12, on: context)
        }.frame(width: CGFloat(side), height: CGFloat(side)))
        renderer.scale = 2
        let drawn = try #require(renderer.cgImage)
        let read = try #require(CGContext(data: nil, width: side * 2, height: side * 2, bitsPerComponent: 8, bytesPerRow: side * 8,
                                          space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
        read.setBlendMode(.copy)
        read.draw(drawn, in: CGRect(x: 0, y: 0, width: side * 2, height: side * 2))
        let bytes = try #require(read.data).assumingMemoryBound(to: UInt8.self), row = read.bytesPerRow
        // 沿着弯过来的脊背，左右各看几点宽：这里是鱼身子，都要是那一个颜色。
        let pieces = Ribbon.pieces(swim, stroke, cuts: 12)
        for step in 0...200 {
            let x = Double(step) / 200 * 0.9, k = x < Ribbon.head ? 0 : min(1 + Int((x - Ribbon.head) / (0.98 - Ribbon.head) * 12), 12)
            let along = 50 - x * 100, spine = swim.point(along), facing = swim.heading + swim.curve * along
            for aside in stride(from: -7.0, through: 7, by: 1) {
                let at = CGPoint(x: spine.x - sin(facing) * aside, y: spine.y + cos(facing) * aside).applying(pieces[k].place)
                let pixel = Int(at.y * 2) * row + Int(at.x * 2) * 4
                let grey = Int(bytes[pixel]), solid = Int(bytes[pixel + 3])
                #expect(abs(grey - 128) <= 3 && abs(solid - 128) <= 3, "\(x) \(aside): \(grey) \(solid)")
            }
        }
    }

    /// 点在鱼身上任何一段都是这一条：头、尾巴都算。
    @Test(arguments: Board.counts) func aFishCanBeTouchedFromHeadToTail(count: Int) throws {
        let koi = Skins.skin(.koi)
        for index in 0..<count {
            let swim = try #require(koi.swim(index, of: count))
            for along in [-0.42, -0.2, 0, 0.2, 0.42] {
                #expect(koi.slot(at: swim.point(along * Double(swim.length)), count: count, spent: []) == index, "\(count) \(index) \(along)")
            }
        }
    }
}
