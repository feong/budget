import BiteCore
import Foundation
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
        let spots = skin.spots(count: count), reach = skin.reach(count: count)
        for i in 0..<count {
            #expect(Touch.target(at: spots[i], spots: spots, spent: [], reach: reach) == .spend(i))
            #expect(Touch.target(at: spots[i], spots: spots, spent: [i], reach: reach) == .putBack(i))
        }
    }

    /// 每一份的中心都算碰到；板子的四个角是空白，点了什么都不发生。
    @Test(arguments: everyBoard) func onlyTouchingSomethingCounts(id: SkinID, count: Int) {
        let skin = Skins.skin(id)
        for spot in skin.spots(count: count) {
            #expect(skin.grabs(spot, count: count))
        }
        let side = Board.side
        for corner in [CGPoint(x: 2, y: 2), CGPoint(x: side - 2, y: 2), CGPoint(x: 2, y: side - 2), CGPoint(x: side - 2, y: side - 2)] {
            #expect(!skin.grabs(corner, count: count), "\(id) \(count) \(corner)")
        }
    }

    @Test func aLooseTapTakesTheNearestPortionLeft() {
        let spots = [CGPoint(x: 50, y: 50), CGPoint(x: 150, y: 50), CGPoint(x: 250, y: 50)]
        func target(_ x: CGFloat, _ spent: Set<Int>) -> Touch? {
            Touch.target(at: CGPoint(x: x, y: 50), spots: spots, spent: spent, reach: 30)
        }
        #expect(target(0, []) == .spend(0))
        #expect(target(0, [0]) == .spend(1))
        #expect(target(40, [0]) == .putBack(0))
        #expect(target(0, [0, 1, 2]) == nil)
        #expect(Touch.target(at: .zero, spots: [], spent: [], reach: 30) == nil)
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
