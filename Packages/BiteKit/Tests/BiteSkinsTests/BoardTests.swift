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
}
