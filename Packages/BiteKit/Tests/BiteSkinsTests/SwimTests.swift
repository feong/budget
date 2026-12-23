import BiteCore
import CoreGraphics
import Testing
@testable import BiteSkins

/// 不会动的地方（小组件、换样子的卡片）摆着的几条锦鲤：散开，谁也不碰谁，不出画布；每条从头到尾都点得中。
@Suite struct SwimTests {
    let koi = KoiSkin()

    private func far(_ a: CGPoint, _ b: CGPoint) -> CGFloat { hypot(a.x - b.x, a.y - b.y) }
    /// 脊背上从嘴尖到尾巴尖的一串点。
    private func spine(_ swim: Swim) -> [CGPoint] { (-10...10).map { swim.point(Double($0) / 20 * Double(swim.length)) } }

    /// 顺着身子走，走多远就是多远，弯着也一样；脊背上的点离脊背是 0。
    @Test func pointsRunAlongTheBody() {
        for curve: Double in [0, 1 / 80, -1 / 95] {
            let swim = Swim(center: CGPoint(x: 100, y: 100), heading: 0.7, length: 90, curve: curve), points = spine(swim)
            #expect(far(swim.point(0), swim.center) < 0.001)
            for (a, b) in zip(points, points.dropFirst()) { #expect(abs(far(a, b) - 4.5) < 0.02) }
            #expect(points.allSatisfy { swim.distance(to: $0) < 3 })
        }
    }

    @Test(arguments: Board.counts) func theFishKeepClearOfEachOther(count: Int) {
        let fish = (0..<count).map { koi.swim($0, of: count) }, canvas = CGRect(x: 0, y: 0, width: 340, height: 340)
        for (index, one) in fish.enumerated() {
            #expect(spine(one).allSatisfy { canvas.insetBy(dx: 4, dy: 4).contains($0) }, "\(count) \(index)")
            for other in fish[(index + 1)...] {
                // 身子最宽的地方不到身长的四分之一，脊背离开这么远就挨不着。
                #expect(spine(one).map { other.distance(to: $0) }.min()! > one.length * 0.22, "\(count) \(index)")
            }
        }
    }

    /// 点在鱼身上任何一段都是这一条：头、尾巴都算。
    @Test(arguments: Board.counts) func aFishCanBeTouchedFromHeadToTail(count: Int) {
        for index in 0..<count {
            let swim = koi.swim(index, of: count)
            for along in [-0.42, -0.2, 0, 0.2, 0.42] {
                #expect(koi.slot(at: swim.point(along * Double(swim.length)), count: count, spent: []) == index, "\(count) \(index) \(along)")
            }
        }
    }
}
