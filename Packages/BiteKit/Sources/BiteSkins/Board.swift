import BiteCore
import SwiftUI

/// 一天的几份。App、小组件和 Siri 弹出的画面都用它。
public struct Board: View {
    /// 皮肤的画布边长。
    public static let side: CGFloat = 340
    /// 一天最少、最多几份。照片按这些份数拍。
    package nonisolated static let counts = Plan.portionRange

    var skin: any Skin
    var count: Int
    var spent: Set<Int>
    var held: Set<Int>
    var size: CGFloat

    @Environment(\.colorScheme) private var scheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    public init(skin: any Skin, count: Int, spent: Set<Int>, held: Set<Int> = [], size: CGFloat) {
        self.skin = skin
        self.count = count
        self.spent = spent
        self.held = held
        self.size = size
    }

    public var body: some View {
        let spots = skin.spots(count: count)
        // 还没有分法时一份都没有，画一个最少份数的空盘子。
        let laid = min(max(count, Self.counts.lowerBound), Self.counts.upperBound)
        ZStack {
            PhotoView(photo: skin.back(count: laid, scheme: scheme))
            ForEach(0..<count, id: \.self) { index in
                PhotoView(photo: skin.piece(index, of: count))
                    .modifier(Departure(
                        gone: spent.contains(index),
                        held: held.contains(index),
                        exit: reduceMotion ? Exit(offset: .zero) : skin.exit(index, of: count),
                        lift: skin.lift(index, of: count),
                        anchor: UnitPoint(x: spots[index].x / Self.side, y: spots[index].y / Self.side)
                    ))
            }
            if let front = skin.front(count: laid) { PhotoView(photo: front) }
        }
        .frame(width: Self.side, height: Self.side)
        .colorMultiply(skin.palette.light(scheme))
        .scaleEffect(size / Self.side)
        .frame(width: size, height: size)
    }
}

/// 每一份始终留在画面树里，只改变它的位置和透明度。
/// 这样"花掉"和"放回"是同一段动画的正反两个方向，随时可以打断、掉头。
private struct Departure: ViewModifier {
    var gone: Bool
    var held: Bool
    var exit: Exit
    var lift: CGSize
    var anchor: UnitPoint

    func body(content: Content) -> some View {
        content
            .background {
                // 照片里拍的是贴着底的影子；拿起来了，底下再多一层散开的。只有拿着的才有，其余的不用白算。
                if held && !gone {
                    content.colorMultiply(.black).blur(radius: 8).offset(x: 4, y: 11).opacity(0.3).transition(.opacity)
                }
            }
            .scaleEffect(gone ? exit.scale : held ? 1.06 : 1, anchor: anchor)
            .rotationEffect(gone ? exit.turn : .zero, anchor: anchor)
            .offset(gone ? exit.offset : held ? lift : .zero)
            .opacity(gone ? 0 : 1)
    }
}

/// 手指落在哪一份上。整块画面都能点，不要求点得准。
public enum Touch: Equatable, Sendable {
    case spend(Int)
    case putBack(Int)

    /// `point` 用画布坐标。只有明确点在空位里才算放回，否则取最近的、还在的那一份。
    public static func target(at point: CGPoint, spots: [CGPoint], spent: Set<Int>, reach: CGFloat) -> Touch? {
        func distance(_ i: Int) -> CGFloat { hypot(spots[i].x - point.x, spots[i].y - point.y) }
        guard let nearest = spots.indices.min(by: { distance($0) < distance($1) }) else { return nil }
        if !spent.contains(nearest) { return .spend(nearest) }
        if distance(nearest) <= reach { return .putBack(nearest) }
        return spots.indices.filter { !spent.contains($0) }.min { distance($0) < distance($1) }.map(Touch.spend)
    }

    /// 手指从 `start` 到 `now`，是不是主要在往中心走。横着滑向旁边那份不算。
    public static func pushesIn(from start: CGPoint, to now: CGPoint, hub: Hub?) -> Bool {
        guard let hub else { return false }
        let inward = CGVector(dx: hub.center.x - start.x, dy: hub.center.y - start.y)
        let length = hypot(inward.dx, inward.dy)
        guard length > 1 else { return false }
        let moved = CGVector(dx: now.x - start.x, dy: now.y - start.y)
        let along = (moved.dx * inward.dx + moved.dy * inward.dy) / length
        let across = abs(moved.dx * inward.dy - moved.dy * inward.dx) / length
        return along > 14 && along > across
    }

    /// 这一小段路有没有从外面闯进中心。一开始就按在中心里的不算。
    public static func enters(_ hub: Hub?, from start: CGPoint, to end: CGPoint) -> Bool {
        guard let hub else { return false }
        func distance(_ p: CGPoint) -> CGFloat { hypot(p.x - hub.center.x, p.y - hub.center.y) }
        guard distance(start) > hub.radius else { return false }
        let dx = end.x - start.x, dy = end.y - start.y
        let square = dx * dx + dy * dy
        guard square > 0 else { return false }
        let t = min(max(((hub.center.x - start.x) * dx + (hub.center.y - start.y) * dy) / square, 0), 1)
        return distance(CGPoint(x: start.x + dx * t, y: start.y + dy * t)) <= hub.radius
    }

    /// 手指从 `start` 滑到 `end`，依次经过了哪几份。
    /// 滑得快时两个触点隔得很远，所以沿线一小步一小步地看；离哪一份都不够近的地方（比如橘子正中、橘子外面）不算。
    public static func passed(from start: CGPoint, to end: CGPoint, spots: [CGPoint], reach: CGFloat) -> [Int] {
        let steps = max(1, Int((hypot(end.x - start.x, end.y - start.y) / 6).rounded(.up)))
        var found: [Int] = []
        for step in 0...steps {
            let t = CGFloat(step) / CGFloat(steps)
            let point = CGPoint(x: start.x + (end.x - start.x) * t, y: start.y + (end.y - start.y) * t)
            func distance(_ i: Int) -> CGFloat { hypot(spots[i].x - point.x, spots[i].y - point.y) }
            guard let near = spots.indices.min(by: { distance($0) < distance($1) }), distance(near) <= reach else { continue }
            if found.last != near { found.append(near) }
        }
        return found
    }
}
