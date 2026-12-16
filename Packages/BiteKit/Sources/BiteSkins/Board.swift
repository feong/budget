import BiteCore
import SwiftUI

/// 一天的几份。App、小组件和 Siri 弹出的画面都用它。
public struct Board: View {
    /// 皮肤作画的画布边长。
    public static let side: CGFloat = 340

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
        render(skin)
            .frame(width: Self.side, height: Self.side)
            .scaleEffect(size / Self.side)
            .frame(width: size, height: size)
    }

    private func render(_ skin: some Skin) -> AnyView {
        let spots = skin.spots(count: count)
        return AnyView(
            ZStack {
                skin.back(count: count, scheme: scheme)
                ForEach(0..<count, id: \.self) { index in
                    skin.hole(index, of: count, scheme: scheme)
                        .opacity(spent.contains(index) ? 1 : 0)
                }
                ForEach(0..<count, id: \.self) { index in
                    skin.piece(index, of: count)
                        .modifier(Departure(
                            gone: spent.contains(index),
                            held: held.contains(index),
                            exit: reduceMotion ? Exit(offset: .zero) : skin.exit(index, of: count),
                            lift: skin.lift(index, of: count),
                            anchor: UnitPoint(x: spots[index].x / Self.side, y: spots[index].y / Self.side)
                        ))
                }
                skin.front(count: count, scheme: scheme)
            }
            .frame(width: Self.side, height: Self.side)
        )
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
}
