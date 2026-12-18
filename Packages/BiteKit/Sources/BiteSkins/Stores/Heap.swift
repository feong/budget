import BiteCore
import SwiftUI

/// 零点结算时落进存放处的几份，就是那一堆里最后的 `count` 份。`down` 变成 true，它们一份接一份从罐口（栅栏顶、柜门上沿）
/// 落到自己的位置上，和从板子上抛过来的一份份接上。
public struct Arrival: Equatable, Sendable {
    public var count: Int
    public var down: Bool
    /// false 就是不落，原地淡入（减弱动态效果）。
    public var falls: Bool

    public init(count: Int, down: Bool, falls: Bool) {
        self.count = count
        self.down = down
        self.falls = falls
    }

    /// 一份从开始落到停稳要多久。
    public static let fall = 0.6

    /// 从第一份开始落，到最后一份停稳。一份接一份隔多久和抛过来的一样，好一份份接上。
    public static func duration(_ count: Int) -> Double { fall + Stow.gap(count) * Double(max(count - 1, 0)) }

    func motion(_ order: Int, of count: Int) -> Animation {
        falls ? .linear(duration: Self.fall).delay(Stow.gap(count) * Double(order)) : .easeOut(duration: 0.3)
    }
}

/// 一份从上面落下来：越落越快，碰到了轻轻弹一下再停稳。还没开始落的看不见，落的时候一直看得见；
/// 不落的（减弱动态效果）原地淡入。
private struct Fall: ViewModifier, Animatable {
    /// 0 还没开始落，1 停稳了。
    var progress: Double
    var height: CGFloat
    /// 快到的时候才往旁边挪这么多。
    var aside: CGFloat
    var spin: Double
    /// 这一份的边长。
    var size: CGFloat

    nonisolated var animatableData: Double {
        get { progress }
        set { progress = newValue }
    }

    func body(content: Content) -> some View {
        let touch = 0.8, t = min(progress / touch, 1), after = max(progress - touch, 0) / (1 - touch)
        // 从罐口落进来，进来时已经有速度了。
        let up = height * (1 - t * (1 + t) / 2) + (height > 0 ? size * 0.5 * after * (1 - after) : 0)
        content
            .transformEffect(CGAffineTransform(translationX: size / 2 + aside * min(up / 90, 1), y: size / 2 - up)
                .rotated(by: spin * (1 - t))
                .translatedBy(x: -size / 2, y: -size / 2))
            .opacity(height > 0 ? (progress > 0.001 ? 1 : 0) : progress)
    }
}

/// 存放处里的一堆：每一份都真的画出来。装满了才开始缩小，始终装得下。
/// 同一份每次都落在同一个地方，再存一份，前面的不会乱跳。
struct Heap: View, Equatable {
    var skin: any Skin
    var portions: Int
    var arrival: Arrival?

    static let mostDrawn = 160

    /// 外面重算时，这一堆没变就不用跟着重算。
    nonisolated static func == (a: Heap, b: Heap) -> Bool {
        a.skin.id == b.skin.id && a.portions == b.portions && a.arrival == b.arrival
    }

    var body: some View {
        let places = Self.places(min(portions, Self.mostDrawn), of: skin)
        let resting = places.count - min(arrival?.count ?? 0, places.count)
        // 单独圈成一层：前后次序只在这一堆里面算，不会跑到玻璃外面去。
        ZStack {
            ForEach(places.indices, id: \.self) { index in
                let place = places[index]
                Group {
                    let token = TokenView(skin: skin, size: place.size, variant: index, dim: place.dim).rotationEffect(.degrees(place.turn))
                    if let arrival, index >= resting {
                        // 都从罐口落下来：落得越深，起点离自己越远。还没轮到的先不露出来。
                        let height = arrival.falls ? max(place.center.y - Self.mouth(skin.store), 0) : 0
                        token
                            .modifier(Fall(progress: arrival.down ? 1 : 0, height: height,
                                           aside: skin.store == .jar ? Self.mouth(for: place) - place.center.x : 0,
                                           spin: Self.noise(index, 7) * (skin.store == .jar ? 1.4 : 0.35), size: place.size))
                            .animation(arrival.motion(index - resting, of: places.count - resting), value: arrival.down)
                    } else {
                        token
                    }
                }
                .position(place.center)
                .zIndex(place.depth)
            }
        }
    }

    /// 从哪里落进去，存放处自己坐标里的高度：罐口、羊圈后面的栅栏顶、保险柜门的上沿。
    static func mouth(_ kind: StoreKind) -> CGFloat {
        switch kind {
        case .jar: 70
        case .pen: 64
        case .safe: 96
        }
    }

    /// 罐口比罐身窄：要落到边上去的，先从罐口里面进来。
    private static func mouth(for place: Place) -> CGFloat {
        let reach = 92 - place.size / 2
        return min(max(place.center.x, jar.midX - reach), jar.midX + reach)
    }

    struct Place: Equatable {
        var center: CGPoint
        var size: CGFloat
        var turn: Double = 0
        /// 大的画在前面。
        var depth: Double
        /// 被前面的挡住了光，暗几档。
        var dim = 0
    }

    /// 能放东西的范围，用存放处自己的坐标。
    static let jar = CGRect(x: 14, y: 84, width: 252, height: 224)
    static let pen = CGRect(x: 32, y: 80, width: 216, height: 182)
    static let safe = CGRect(x: 41, y: 104, width: 198, height: 166)

    /// 码法算过一次就记住。
    private static var known: [SkinID: [Place]] = [:]

    static func places(_ count: Int, of skin: any Skin) -> [Place] {
        if let ready = known[skin.id], ready.count == count { return ready }
        let places = switch skin.store {
        case .jar: tumbled(count, snug: skin.snug)
        case .pen: grazing(count)
        case .safe: stacked(count)
        }
        known[skin.id] = places
        return places
    }

    /// 一份有多大：装得下就用最大的，装不下再换小一号。`room` 是这么大的能装几份。
    private static func size(for count: Int, room: (CGFloat) -> Int) -> CGFloat {
        let sizes: [CGFloat] = [46, 41, 37, 33, 29, 26, 23, 20]
        return sizes.first { room($0) >= count } ?? sizes[sizes.count - 1]
    }

    /// 每一份固定的随机数，-1…1。
    private static func noise(_ index: Int, _ kind: Double) -> Double {
        let value = sin(Double(index) * 12.9898 + kind * 78.233 + 1) * 43_758.5453
        return (value - value.rounded(.down)) * 2 - 1
    }

    // MARK: 罐子里：一份份落下去，滚到不能再低为止

    private static func tumbled(_ count: Int, snug: CGFloat) -> [Place] {
        // 前后好几层叠在一起看，所以画面上挨得比真的碰到还近。圆的、瘦长的隔开一样的距离，瘦长的画得大一点。
        let gap = size(for: count) { Int(jar.width * jar.height / ($0 * $0 * 0.36) * 0.83) } * 0.6, size = gap / snug
        let half = (jar.width - size * 0.80) / 2, bend: CGFloat = 46
        var xs: [CGFloat] = [], ys: [CGFloat] = []

        /// 在 `x` 这里落下去，停在多高。
        func rest(_ x: CGFloat) -> CGFloat {
            // 罐底两边是圆的，越靠边越高。
            let side = max(abs(x - jar.midX) + size * 0.40 - (jar.width / 2 - bend), 0)
            var y = jar.maxY - size * 0.42 - (bend - max(bend * bend - side * side, 0).squareRoot())
            for other in max(0, xs.count - 40)..<xs.count {
                let dx = abs(xs[other] - x)
                if dx < gap { y = min(y, ys[other] - (gap * gap - dx * dx).squareRoot()) }
            }
            return y
        }

        let places = (0..<count).map { index in
            var x = jar.midX, y = -CGFloat.infinity
            for attempt in 0..<3 {
                var here = jar.midX + noise(index, Double(attempt) + 3) * half, low = rest(here), step = gap * 0.4
                while step > 1 {
                    let left = max(here - step, jar.midX - half), right = min(here + step, jar.midX + half)
                    let a = rest(left), b = rest(right)
                    if max(a, b) > low + 0.01 { (here, low) = a > b ? (left, a) : (right, b) } else { step /= 2 }
                }
                if low > y { (x, y) = (here, low) }
            }
            xs.append(x)
            ys.append(y)
            // 光都从左上来，所以只轻轻转一点，样子靠换照片。前后错开，有的压在前面，有的被压住。
            return Place(center: CGPoint(x: x, y: y + noise(index, 2) * size * 0.05), size: size, turn: noise(index, 1) * 16, depth: noise(index, 5))
        }
        // 前面压着它的越多、越近，照到的光越少。有了明暗，一堆才有前后，不像贴在一个平面上。
        return places.map { place in
            let covered = places.reduce(0.0) { sum, other in
                guard other.depth > place.depth else { return sum }
                return sum + max(1 - hypot(other.center.x - place.center.x, other.center.y - place.center.y) / (gap * 1.6), 0)
            }
            var place = place
            place.dim = min(Int(covered / 0.5), Darkroom.deepest)
            return place
        }
    }

    // MARK: 羊圈里：东一只西一只，多了才挤

    private static func grazing(_ count: Int) -> [Place] {
        func grid(_ size: CGFloat) -> (columns: Int, rows: Int) { (Int(pen.width / (size * 0.80)), Int(pen.height / (size * 0.42))) }
        let size = size(for: count) { grid($0).columns * grid($0).rows }, (columns, rows) = grid(size)
        let pitch = CGSize(width: pen.width / CGFloat(columns), height: pen.height / CGFloat(rows))
        var free = (0..<rows * columns).map { slot in
            let row = slot / columns
            return CGPoint(x: pen.minX + (CGFloat(slot % columns) + (row % 2 == 0 ? 0.36 : 0.64)) * pitch.width,
                           y: pen.minY + (CGFloat(row) + 0.5) * pitch.height)
        }
        return (0..<min(count, free.count)).map { index in
            // 这两个数列出来的点总是隔得开，先来的几只就不会扎堆。
            let wish = CGPoint(x: pen.minX + (0.5 + Double(index + 1) * 0.7548776662).truncatingRemainder(dividingBy: 1) * pen.width,
                               y: pen.minY + (0.5 + Double(index + 1) * 0.5698402910).truncatingRemainder(dividingBy: 1) * pen.height)
            func far(_ p: CGPoint) -> CGFloat { hypot(p.x - wish.x, p.y - wish.y) }
            var spot = free.remove(at: free.indices.min { far(free[$0]) < far(free[$1]) } ?? 0)
            spot.x += noise(index, 1) * pitch.width * 0.12
            spot.y += noise(index, 2) * pitch.height * 0.16
            return Place(center: spot, size: size, depth: spot.y)
        }
    }

    // MARK: 保险柜里：一捆捆码整齐

    private static func stacked(_ count: Int) -> [Place] {
        // 上面一捆往里缩一点，下面那捆的顶露出一条边，才分得清一捆捆。
        func grid(_ size: CGFloat) -> (columns: Int, tall: CGFloat) { (Int(safe.width / (size * 1.04)), size * 0.45) }
        let size = size(for: count) { grid($0).columns * Int((safe.height - 4) / grid($0).tall) }, (columns, tall) = grid(size)
        let pitch = safe.width / CGFloat(columns)
        return (0..<count).map { index in
            let layer = index / columns, column = index % columns
            return Place(center: CGPoint(x: safe.minX + (CGFloat(column) + 0.5) * pitch + noise(index, 1) * size * 0.025,
                                         y: safe.maxY - (CGFloat(layer) + 0.5) * tall),
                         size: size, depth: Double(layer))
        }
    }
}
