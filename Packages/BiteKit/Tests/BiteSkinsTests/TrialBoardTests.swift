import BiteCore
import CoreGraphics
import Foundation
import SwiftUI
import Testing
@testable import BiteSkins

/// 试份数时的板子（有容器的几种）：停着的时候和平时的板子一模一样；份数怎么变，每一份都知道自己从哪来、往哪去。
@MainActor struct TrialBoardTests {
    nonisolated static let skins = SkinID.allCases.filter { Skins.skin($0).wild == nil }

    static func pixels(_ view: some View, scheme: ColorScheme) throws -> [UInt8] {
        let renderer = ImageRenderer(content: view.environment(\.colorScheme, scheme).background(Color(white: 0.5)))
        // 和手机上一样密：布局会把位置凑到整个像素，太疏了差得多。
        renderer.scale = 3
        let image = try #require(renderer.cgImage), side = Int(Board.side) * 3
        #expect(image.width == side && image.height == side)
        var bytes = [UInt8](repeating: 0, count: side * side * 4)
        let canvas = try #require(CGContext(data: &bytes, width: side, height: side, bitsPerComponent: 8, bytesPerRow: side * 4, space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
        canvas.draw(image, in: CGRect(x: 0, y: 0, width: side, height: side))
        return bytes
    }

    /// 设置好的那一刻，试的这块直接换成平时那块，一点都不能动。
    @Test(arguments: skins) func looksLikeTheBoardAtRest(id: SkinID) throws {
        let skin = Skins.skin(id)
        for (count, scheme) in [(3, ColorScheme.light), (7, .dark), (10, .light)] {
            let board = try Self.pixels(Board(skin: skin, count: count, spent: [], size: Board.side), scheme: scheme)
            let trial = try Self.pixels(TrialBoard(skin: skin, count: count, size: Board.side), scheme: scheme)
            var off = 0, worst = 0, seen = 0
            board.withUnsafeBufferPointer { a in
                trial.withUnsafeBufferPointer { b in
                    for at in 0..<a.count {
                        let far = abs(Int(a[at]) - Int(b[at]))
                        off += far
                        if far > worst { worst = far }
                        if a[at] != a[0] { seen += 1 }
                    }
                }
            }
            // 平时那块的每一份由布局凑到整个像素，这里是挪过去的：蓝莓、草莓差不到六分之一点。少了一颗、偏了一点的话，平均差 3 以上。
            #expect(Double(off) / Double(board.count) < 1, "\(id) \(count) 平均差 \(Double(off) / Double(board.count))，最多差 \(worst)")
            // 板子上真的有东西。
            #expect(Double(seen) / Double(board.count) > 0.2)
        }
    }

    typealias Laid = TrialBoard.Laid
    static let noon = Date(timeIntervalSince1970: 1_000_000)

    /// 不管怎么变，板子上的正好是每一份各一个，走了的记得自己从哪走的。
    static func check(_ laid: Laid, _ count: Int, sourceLocation: SourceLocation = #_sourceLocation) {
        let here = laid.pieces.filter(\.here)
        #expect(laid.count == count && here.count == count, sourceLocation: sourceLocation)
        #expect(here.compactMap(\.seat).map(\.index).sorted() == Array(0..<count) && here.allSatisfy { $0.seat?.count == count }, sourceLocation: sourceLocation)
    }

    /// 多出来的从外面飞进来，一份接一份，等留下的先挪开；少掉的照原来的样子飞走，也是一份接一份。
    @Test(arguments: skins) func addsAndTakesAwayOneByOne(id: SkinID) {
        let skin = Skins.skin(id)
        for from in 3...10 {
            for to in 3...10 where to != from {
                var laid = Laid(from, on: skin)
                Self.check(laid, from)
                #expect(laid.whole)
                let before = laid.pieces
                laid.lay(to, on: skin, at: Self.noon)
                Self.check(laid, to)
                #expect(!laid.whole)
                // 原来就在的不飞：不是挪过去，就是走掉。
                let stayed = zip(before, laid.pieces).filter { $0.here && $1.here }, gone = zip(before, laid.pieces).filter { $0.here && !$1.here }.map(\.1), came = zip(before, laid.pieces).filter { !$0.here && $1.here }.map(\.1)
                #expect(stayed.count == min(from, to) && stayed.allSatisfy { !$1.fresh && $1.wait == 0 })
                #expect(gone.count == max(from - to, 0) && gone.allSatisfy { $0.seat?.count == from })
                #expect(came.count == max(to - from, 0) && came.allSatisfy { $0.fresh && $0.wait > 0 })
                // 谁也不和谁一起动身，全都动身不过半秒不到，不用等。
                let waits = (gone + came).map(\.wait)
                #expect(Set(waits).count == waits.count && (waits.max() ?? 0) < 0.45)
            }
        }
    }

    /// 橘子、花、钞票是一溜排着的，从最后一份起添、起减，谁也不插队；别的各去最近的地方，正中的还在正中。
    @Test func movesNobodyFurtherThanNeeded() {
        for id in [SkinID.orange, .flower, .cash] {
            var laid = Laid(9, on: Skins.skin(id))
            laid.lay(5, on: Skins.skin(id), at: Self.noon)
            #expect(laid.pieces.prefix(9).map { $0.seat?.index } == Array(0..<9) && laid.pieces.prefix(9).map(\.here) == (0..<9).map { $0 < 5 })
        }
        // 蓝莓九颗、石榴九格，最后一份在正中；剩六份时正中的那一份还是它。
        for id in [SkinID.blueberry, .pomegranate] {
            let skin = Skins.skin(id)
            var laid = Laid(9, on: skin)
            laid.lay(6, on: skin, at: Self.noon)
            #expect(laid.pieces[8].here && laid.pieces[8].seat?.index == 5, "\(id)")
            laid.lay(9, on: skin, at: Self.noon + 5)
            #expect(laid.pieces[8].here && laid.pieces[8].seat?.index == 8, "\(id)")
        }
        // 一共走得最近：随便换两份的去处，只会更远。
        for id in Self.skins {
            let skin = Skins.skin(id)
            for (from, to) in [(9, 6), (6, 9), (10, 3), (3, 10), (7, 8), (8, 8)] {
                let a = skin.spots(count: from), b = skin.spots(count: to), pairs = Laid.nearest(a, b)
                func cost(_ i: Int, _ j: Int) -> Double { pow(a[i].x - b[j].x, 2) + pow(a[i].y - b[j].y, 2) }
                #expect(pairs.count == min(from, to) && Set(pairs.map(\.from)).count == pairs.count && Set(pairs.map(\.to)).count == pairs.count)
                for one in pairs {
                    for other in pairs where other.from != one.from {
                        #expect(cost(one.from, one.to) + cost(other.from, other.to) <= cost(one.from, other.to) + cost(other.from, one.to) + 1e-6)
                    }
                }
            }
        }
    }

    /// 连着点：刚要走的掉头回来，从半路上接着走；早就走了的，直接照新的样子飞进来。
    @Test(arguments: skins) func turnsBackWhoeverIsStillInTheAir(id: SkinID) {
        let skin = Skins.skin(id)
        var laid = Laid(9, on: skin)
        laid.lay(6, on: skin, at: Self.noon)
        let leaving = laid.pieces.indices.filter { laid.pieces[$0].seat != nil && !laid.pieces[$0].here }
        #expect(leaving.count == 3)
        laid.lay(10, on: skin, at: Self.noon + 0.2)
        Self.check(laid, 10)
        #expect(leaving.allSatisfy { laid.pieces[$0].here && !laid.pieces[$0].fresh } && laid.pieces.filter(\.fresh).count == 1)
        laid.lay(6, on: skin, at: Self.noon + 3)
        laid.lay(9, on: skin, at: Self.noon + 6)
        #expect(laid.pieces.filter(\.fresh).count == 3)
        // 又点了一次同样的，什么都不变。
        let before = laid
        laid.lay(9, on: skin, at: Self.noon + 7)
        #expect(laid == before)
        // 乱点一气，账也不乱。
        for (step, count) in [3, 10, 4, 9, 5, 8, 3, 7, 10, 6].enumerated() {
            laid.lay(count, on: skin, at: Self.noon + 10 + Double(step) * 0.15)
            Self.check(laid, count)
        }
    }

    /// 第一次设置：还没有分法时是空盘子，有了就整块一起出现；退回去改钱数时整块正滑走，留着原来的样子。
    @Test func appearsAllAtOnceTheFirstTime() {
        let skin = Skins.skin(.orange)
        var laid = Laid(0, on: skin)
        #expect(laid.count == 0 && laid.pieces.allSatisfy { $0.seat == nil && !$0.here })
        laid.lay(6, on: skin, at: Self.noon)
        Self.check(laid, 6)
        #expect(laid.whole)
        laid.lay(0, on: skin, at: Self.noon + 1)
        Self.check(laid, 6)
        laid.lay(8, on: skin, at: Self.noon + 2)
        Self.check(laid, 8)
        #expect(!laid.whole)
    }

    /// 围着中心转的，留下的都往同一边转，一份都不插队：看着是一把扇子合上、打开。
    @Test(arguments: [SkinID.orange, .flower]) func fansAroundTheMiddle(id: SkinID) throws {
        let skin = Skins.skin(id)
        #expect(skin.hub != nil)
        for count in 3...10 {
            let turns = try (0..<count).map { try #require(skin.turn($0, of: count)).degrees }
            #expect(zip(turns, turns.dropFirst()).allSatisfy { $0 < $1 } && turns.last! - turns[0] < 360)
            for (index, spot) in skin.spots(count: count).enumerated() {
                let hub = try #require(skin.hub).center, way = atan2(spot.y - hub.y, spot.x - hub.x) - turns[index] * .pi / 180
                #expect(abs(sin(way)) < 1e-6 && cos(way) > 0, "\(id) \(count) \(index)")
            }
        }
        #expect(Self.skins.filter { $0 != .orange && $0 != .flower }.allSatisfy { Skins.skin($0).turn(0, of: 6) == nil })
    }
}
