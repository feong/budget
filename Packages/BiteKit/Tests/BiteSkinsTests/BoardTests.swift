import BiteCore
import Foundation
import SwiftUI
import Testing
@testable import BiteSkins

@Suite struct BoardTests {
    static let everyBoard = SkinID.allCases.flatMap { id in (1...10).map { (id, $0) } }

    @Test(arguments: everyBoard) func everyPortionHasItsOwnPlaceOnTheBoard(id: SkinID, count: Int) {
        let skin = Skins.skin(id)
        let spots = skin.spots(count: count)
        #expect(spots.count == count)
        for (i, spot) in spots.enumerated() {
            #expect(CGRect(x: 0, y: 0, width: Board.side, height: Board.side).contains(spot))
            for other in spots[(i + 1)...] {
                #expect(hypot(spot.x - other.x, spot.y - other.y) >= 20)
            }
        }
    }

    @Test(arguments: everyBoard) func tappingTheMiddleOfAPortionHitsThatPortion(id: SkinID, count: Int) {
        let skin = Skins.skin(id)
        let spots = skin.spots(count: count)
        for i in 0..<count {
            #expect(Touch.target(at: spots[i], on: skin, count: count, spent: []) == .spend(i))
            #expect(Touch.target(at: spots[i], on: skin, count: count, spent: [i]) == .putBack(i))
        }
    }

    /// 板上随便哪一点，点一下花掉哪份，再点一下放回的就是那份，不会变成花掉旁边的。离中心远的地方也一样。
    @Test(arguments: everyBoard) func tappingTheSamePlaceTwicePutsItBack(id: SkinID, count: Int) {
        let skin = Skins.skin(id)
        var touched: Set<Int> = []
        for x in stride(from: CGFloat(1), to: Board.side, by: 4) {
            for y in stride(from: CGFloat(1), to: Board.side, by: 4) {
                let point = CGPoint(x: x, y: y)
                guard let index = skin.slot(at: point, count: count) else { continue }
                touched.insert(index)
                #expect(Touch.target(at: point, on: skin, count: count, spent: []) == .spend(index))
                #expect(Touch.target(at: point, on: skin, count: count, spent: [index]) == .putBack(index))
            }
        }
        #expect(touched == Set(0..<count))
    }

    /// 钞票露出来的是一长条，点左头、右头和点中间一样。
    @Test(arguments: 1...10) func aNoteCanBeTappedAnywhereAlongItsStrip(count: Int) {
        let skin = Skins.skin(.cash)
        for (index, spot) in skin.spots(count: count).enumerated() {
            for dx in [-110, -60, 0, 60, 110] as [CGFloat] {
                #expect(skin.slot(at: CGPoint(x: spot.x + dx, y: spot.y), count: count) == index, "\(count) \(index) \(dx)")
            }
        }
    }

    /// 每一份的中心都算碰到；板子的四个角是空白，点了什么都不发生。
    @Test(arguments: everyBoard) func onlyTouchingSomethingCounts(id: SkinID, count: Int) {
        let skin = Skins.skin(id)
        for spot in skin.spots(count: count) {
            #expect(skin.slot(at: spot, count: count) != nil)
        }
        let side = Board.side
        for corner in [CGPoint(x: 2, y: 2), CGPoint(x: side - 2, y: 2), CGPoint(x: 2, y: side - 2), CGPoint(x: side - 2, y: side - 2)] {
            #expect(skin.slot(at: corner, count: count) == nil, "\(id) \(count) \(corner)")
        }
    }

    /// 每种皮肤在每种份数下要用的照片都在，浅色深色都有。缺了就用 `SkinStudio` 补拍。
    @Test(arguments: SkinID.allCases, Board.counts) func everyPhotoHasBeenTaken(id: SkinID, count: Int) {
        let skin = Skins.skin(id)
        var photos = [skin.back(count: count, scheme: .light), skin.back(count: count, scheme: .dark)] + skin.store.photos
        photos += (0..<count).map { skin.piece($0, of: count) }
        if let front = skin.front(count: count) { photos.append(front) }
        for cell in photos.map(\.cell) + (0..<8).map { skin.token($0) } {
            #expect(Darkroom.photo(cell) != nil, "\(cell)")
        }
    }

    /// 再存一份，前面存下的不会跳到别处；画得下的份数都画出来。
    @MainActor @Test(arguments: SkinID.allCases) func savingOneMoreLeavesTheRestInPlace(id: SkinID) {
        let skin = Skins.skin(id)
        #expect(Heap.places(0, of: skin).isEmpty)
        let room = switch skin.store {
        case .jar: Heap.jar
        case .pen: Heap.pen
        case .safe: Heap.safe
        }
        for count in 1...Heap.mostDrawn {
            let places = Heap.places(count, of: skin)
            #expect(places.count == count)
            let before = Heap.places(count - 1, of: skin)
            // 换小一号时整堆重新码过，那一次不比。
            if before.first?.size == places.first?.size { #expect(places.dropLast().map(\.center) == before.map(\.center)) }
            #expect(places.allSatisfy { room.contains($0.center) }, "\(count)")
        }
    }

    @Test func aFastSlideStillFindsEveryPortionOnTheWay() {
        let spots = [CGPoint(x: 50, y: 50), CGPoint(x: 150, y: 50), CGPoint(x: 250, y: 50)]
        func passed(_ from: CGPoint, _ to: CGPoint) -> [Int] { Touch.passed(from: from, to: to, spots: spots, reach: 30) }
        #expect(passed(spots[0], spots[2]) == [0, 1, 2])
        #expect(passed(spots[2], spots[0]) == [2, 1, 0])
        // 往外甩出去，不会带上旁边的。
        #expect(passed(spots[1], CGPoint(x: 190, y: 400)) == [1])
        #expect(passed(CGPoint(x: 100, y: 300), CGPoint(x: 200, y: 300)) == [])
        #expect(Touch.passed(from: .zero, to: spots[0], spots: [], reach: 30) == [])
    }

    /// 橘子的每一瓣：往外甩、横着滑都不算往里推，直奔中心才算。
    @Test(arguments: 3...10) func onlyPushingTowardsTheMiddleCounts(count: Int) throws {
        let skin = Skins.skin(.orange)
        let hub = try #require(skin.hub)
        for spot in skin.spots(count: count) {
            let dx = (hub.center.x - spot.x), dy = (hub.center.y - spot.y)
            func moved(_ along: CGFloat, _ across: CGFloat) -> CGPoint {
                CGPoint(x: spot.x + dx * along - dy * across, y: spot.y + dy * along + dx * across)
            }
            #expect(Touch.pushesIn(from: spot, to: moved(0.5, 0), hub: hub))
            #expect(Touch.enters(hub, from: spot, to: moved(1, 0)))
            #expect(Touch.enters(hub, from: spot, to: moved(3, 0)), "一下甩过中心也算")
            for out in [moved(-2, 0), moved(0, 1), moved(0, -1), moved(0.05, 0)] {
                #expect(!Touch.pushesIn(from: spot, to: out, hub: hub))
                #expect(!Touch.enters(hub, from: spot, to: out))
            }
        }
        #expect(!Touch.enters(hub, from: hub.center, to: .zero), "从中心往外滑")
        #expect(!Touch.pushesIn(from: .zero, to: hub.center, hub: nil))
    }
}
