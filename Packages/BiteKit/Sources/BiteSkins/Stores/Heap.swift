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

/// 罐子里的一份：东西本身和影子分开画，滚到什么角度，影子都还在右下方（光一直从左上来）。
/// 罐子跟着手机动时，在哪、转了多少、暗几档都照 `jostle` 的；不然就是码好的样子。
private struct Bead: View {
    var skin: any Skin
    var place: Heap.Place
    var index: Int
    var jostle: Jostle?
    var contents: Jostle.Contents

    var body: some View {
        // 照片比东西大一圈，多出来的地方原来是影子。
        let side = place.size * TokenView.margin, shade = skin.shade
        let dim = jostle?.dim(index, in: contents) ?? place.dim
        ZStack {
            Shown(cell: skin.token(index, part: shade.part))
                .frame(width: side, height: side)
                .modifier(Roll(jostle: jostle, contents: contents, index: index, home: place, side: side,
                               offset: CGSize(width: shade.offset.dx * side, height: shade.offset.dy * side)))
            Shown(cell: skin.token(index, dim: dim, part: .bare))
                .frame(width: side, height: side)
                .modifier(Roll(jostle: jostle, contents: contents, index: index, home: place, side: side, offset: .zero))
        }
        .frame(width: place.size, height: place.size)
    }
}

/// 挪到 `jostle` 算出来的位置、转到它的角度。滚动时只有这里一帧一帧地变，照片和外面的一样都不重算。
/// 影子跟着东西转（轮廓要对得上），再往右下挪开 `offset`，挪的方向不跟着转。
private struct Roll: ViewModifier {
    var jostle: Jostle?
    var contents: Jostle.Contents
    var index: Int
    var home: Heap.Place
    /// 照片的边长。
    var side: CGFloat
    var offset: CGSize

    func body(content: Content) -> some View {
        let pose = jostle?.pose(index, in: contents)
        let center = pose?.center ?? home.center, turn = pose?.turn ?? home.turn
        content.transformEffect(CGAffineTransform(translationX: side / 2 + center.x - home.center.x + offset.width,
                                                  y: side / 2 + center.y - home.center.y + offset.height)
            .rotated(by: turn * .pi / 180)
            .translatedBy(x: -side / 2, y: -side / 2))
    }
}

/// 羊圈里的一只：影子贴着草地，身子走起来一颠一颠、左右晃，吓着了会蹦，影子跟着淡一点；
/// 转身时横着收窄，换成朝另一边的那张照片再撑开。在哪、怎么样都照 `jostle` 的，装的不是这些羊时站在码好的位置上。
/// 只有这一只动了才重算，所以照片也在这里挑。
private struct Lamb: View {
    var skin: any Skin
    var place: Heap.Place
    var index: Int
    var jostle: Jostle
    var contents: Jostle.Contents

    /// 脚踩在照片的哪里：左右晃、转身都绕着它。
    static let feet = UnitPoint(x: 0.5, y: 0.78)

    var body: some View {
        let pose = jostle.pose(index, in: contents) ?? Jostle.Pose(center: place.center, turn: 0)
        let side = place.size * TokenView.margin
        let variant = pose.flipped ? index ^ 1 : index
        let feet = CGPoint(x: side * Self.feet.x, y: side * Self.feet.y)
        let shift = CGSize(width: pose.center.x - place.center.x, height: pose.center.y - place.center.y)
        // 蹦得越高，影子越小越淡。
        let shrink = 1 - pose.hop / 80
        ZStack {
            Shown(cell: skin.token(variant, part: .cast))
                .frame(width: side, height: side)
                .transformEffect(CGAffineTransform(translationX: feet.x + shift.width, y: feet.y + shift.height)
                    .scaledBy(x: pose.squash * shrink, y: shrink)
                    .translatedBy(x: -feet.x, y: -feet.y))
                .opacity(1 - min(Double(pose.hop) / 30, 0.45))
            Shown(cell: skin.token(variant, part: .bare))
                .frame(width: side, height: side)
                .transformEffect(CGAffineTransform(translationX: feet.x + shift.width, y: feet.y + shift.height - pose.hop)
                    .rotated(by: pose.turn * .pi / 180)
                    .scaledBy(x: pose.squash, y: 1)
                    .translatedBy(x: -feet.x, y: -feet.y))
        }
        .frame(width: place.size, height: place.size)
    }
}

/// 前后次序。羊走来走去，谁挡着谁跟着变；别的照码好的。
private struct Rank: ViewModifier {
    var jostle: Jostle?
    var contents: Jostle.Contents
    var index: Int
    var home: Double

    func body(content: Content) -> some View {
        content.zIndex(jostle?.pose(index, in: contents)?.depth ?? home)
    }
}

/// 存放处里的一堆：每一份都真的画出来，一直是一样大，不会为了多装几份缩小。
/// 装满了（`capacity`）就是满的：再存下的照样抛进罐口，只是不再往里放。
/// 同一份每次都落在同一个地方，再存一份，前面的不会乱跳。
/// 跟着手机动时（`jostle`），玻璃罐里的每一份在哪、转了多少、暗几档，羊圈里的每一只在哪、朝哪边、颠多高，都照它算出来的画。
struct Heap: View, Equatable {
    var skin: any Skin
    var portions: Int
    var arrival: Arrival?
    var jostle: Jostle?

    /// 一份画多大，用存放处自己的坐标。存了多少都是这么大。
    nonisolated static let size: CGFloat = 46
    /// 罐子里相邻两份的中心隔多远，跟着手机滚的时候每一份就是这么大的一个圆。
    static let gap = size * 0.6
    /// 罐底两边圆角的半径，按一份的中心能到的地方量。
    static let bend: CGFloat = 46

    /// 最多装几份：一份 `size` 那么大时装得下几份。玻璃罐 61 份，羊圈 45 只，池塘 32 条，保险柜 28 捆。
    static func capacity(_ kind: StoreKind) -> Int {
        switch kind {
        case .jar: Int(jar.width * jar.height / (size * size * 0.36) * 0.83)
        case .pen: herd.columns * herd.rows
        case .pond: school.columns * school.rows
        case .safe: shelf.columns * shelf.layers
        }
    }

    /// 这种皮肤的一份在存放处里画多大。罐子里隔开的距离都一样，瘦长的（橘子瓣）挨得更近、画得大一点，才不显得空。
    static func size(of skin: any Skin) -> CGFloat {
        skin.store == .jar ? size * 0.6 / skin.snug : size
    }

    /// 零点结算时 `arriving` 份落进来，收完以后一共 `portions` 份：落下来的是这一堆里的哪几份。
    /// 就是最后那几份；装满以后再存的不往里放，罐子里什么都不落。
    static func falling(_ arriving: Int, into portions: Int, of kind: StoreKind) -> Range<Int> {
        let drawn = min(max(portions, 0), capacity(kind))
        return min(max(portions - arriving, 0), drawn)..<drawn
    }

    /// 外面重算时，这一堆没变就不用跟着重算。
    nonisolated static func == (a: Heap, b: Heap) -> Bool {
        a.skin.id == b.skin.id && a.portions == b.portions && a.arrival == b.arrival && a.jostle === b.jostle
    }

    var body: some View {
        let places = Self.places(portions, of: skin)
        let resting = arrival.map { Self.falling($0.count, into: portions, of: skin.store).lowerBound } ?? places.count
        let contents = Jostle.Contents(skin: skin.id, count: places.count)
        // 单独圈成一层：前后次序只在这一堆里面算，不会跑到玻璃外面去。
        ZStack {
            if skin.store == .pond {
                School(skin: skin, places: places, jostle: jostle, contents: contents, resting: resting, arrival: arrival)
            }
            ForEach(skin.store == .pond ? 0..<0 : places.indices, id: \.self) { index in
                let place = places[index]
                Group {
                    let token = Group {
                        if skin.store == .jar {
                            Bead(skin: skin, place: place, index: index, jostle: jostle, contents: contents)
                        } else if skin.store == .pen, let jostle {
                            Lamb(skin: skin, place: place, index: index, jostle: jostle, contents: contents)
                        } else {
                            TokenView(skin: skin, size: place.size, variant: index, dim: place.dim).rotationEffect(.degrees(place.turn))
                        }
                    }
                    if let arrival, index >= resting {
                        // 都从罐口落下来：落得越深，起点离自己越远。还没轮到的先不露出来。
                        let height = arrival.falls ? max(place.center.y - Self.mouth(skin.store), 0) : 0
                        token
                            .modifier(Fall(progress: arrival.down ? 1 : 0, height: height,
                                           aside: skin.store == .jar ? Self.mouth(for: place) - place.center.x : 0,
                                           spin: Self.noise(index, 7) * (skin.store == .jar ? 1.4 : 0.35), size: place.size))
                            // 一份接一份隔多久按收进来的份数算，和抛过来的接得上；装不下的那几份只抛不落。
                            .animation(arrival.motion(index - resting, of: arrival.count), value: arrival.down)
                    } else {
                        token
                    }
                }
                .position(place.center)
                .modifier(Rank(jostle: skin.store == .pen ? jostle : nil, contents: contents, index: index, home: place.depth))
            }
        }
    }

    /// 从哪里落进去，存放处自己坐标里的高度：罐口、羊圈后面的栅栏顶、池塘的入水口、保险柜门的上沿。
    static func mouth(_ kind: StoreKind) -> CGFloat {
        switch kind {
        case .jar: 70
        case .pen: 64
        case .pond: 60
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
        /// 画的时候比停着的地方往下错开多少。罐子里错开一点，前后看起来才不在一个平面上。
        var lift: CGFloat = 0

        /// 这一份真正停在哪。罐子跟着手机滚的时候从这里算起。
        var rest: CGPoint { CGPoint(x: center.x, y: center.y - lift) }
    }

    /// 能放东西的范围，用存放处自己的坐标。
    static let jar = CGRect(x: 14, y: 84, width: 252, height: 224)
    static let pen = CGRect(x: 32, y: 80, width: 216, height: 182)
    static let safe = CGRect(x: 41, y: 104, width: 198, height: 166)
    /// 鱼的身子正中能到的地方：水面往里缩一点，嘴碰不到石头。
    nonisolated static let pond = CGRect(x: 58, y: 62, width: 164, height: 204)

    /// 码法算过一次就记住，每种皮肤、每个份数各记一份：存放处架子上以前月份的小罐子份数各不一样，
    /// 跟这个月的罐子、`Jostle` 量的满罐子轮流来算，只记一个就要来回重算。一种皮肤最多记 `capacity` 加一种。
    private static var known: [SkinID: [Int: [Place]]] = [:]

    /// 存了 `count` 份时每一份在哪。装满了就只有 `capacity` 份。
    static func places(_ count: Int, of skin: any Skin) -> [Place] {
        let count = min(max(count, 0), capacity(skin.store))
        if let ready = known[skin.id]?[count] { return ready }
        let places = switch skin.store {
        case .jar: tumbled(count, size: size(of: skin))
        case .pen: grazing(count)
        case .pond: schooling(count)
        case .safe: stacked(count)
        }
        known[skin.id, default: [:]][count] = places
        return places
    }

    /// 每一份固定的随机数，-1…1。
    private static func noise(_ index: Int, _ kind: Double) -> Double {
        let value = sin(Double(index) * 12.9898 + kind * 78.233 + 1) * 43_758.5453
        return (value - value.rounded(.down)) * 2 - 1
    }

    // MARK: 罐子里：一份份落下去，滚到不能再低为止

    private static func tumbled(_ count: Int, size: CGFloat) -> [Place] {
        // 前后好几层叠在一起看，所以画面上挨得比真的碰到还近。圆的、瘦长的隔开一样的距离，瘦长的画得大一点（`size(of:)`）。
        let half = (jar.width - size * 0.80) / 2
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
                // 一直找到两颗中间的窝底。差一点没到底的，罐子跟着手机滚起来时会自己滑进去，一打开存放处就动一下。
                while step > 0.01 {
                    let left = max(here - step, jar.midX - half), right = min(here + step, jar.midX + half)
                    let a = rest(left), b = rest(right)
                    if max(a, b) > low + 1e-4 { (here, low) = a > b ? (left, a) : (right, b) } else { step /= 2 }
                }
                if low > y { (x, y) = (here, low) }
            }
            xs.append(x)
            ys.append(y)
            // 光都从左上来，所以只轻轻转一点，样子靠换照片（跟着手机滚起来以后转多少都行，影子是另画的）。
            // 前后错开，有的压在前面，有的被压住。
            let lift = noise(index, 2) * size * 0.05
            return Place(center: CGPoint(x: x, y: y + lift), size: size, turn: noise(index, 1) * 16, depth: noise(index, 5), lift: lift)
        }
        let dims = shading(places.map(\.center), depths: places.map(\.depth))
        return zip(places, dims).map { place, dim in
            var place = place
            place.dim = dim
            return place
        }
    }

    /// 罐子里每一份暗几档：前面压着它的越多、越近，照到的光越少。有了明暗，一堆才有前后，不像贴在一个平面上。
    static func shading(_ centers: [CGPoint], depths: [Double]) -> [Int] {
        centers.indices.map { index in
            let covered = centers.indices.reduce(0.0) { sum, other in
                guard depths[other] > depths[index] else { return sum }
                let far = hypot(centers[other].x - centers[index].x, centers[other].y - centers[index].y)
                return sum + max(1 - far / (gap * 1.6), 0)
            }
            return min(Int(covered / 0.5), Darkroom.deepest)
        }
    }

    // MARK: 羊圈里：东一只西一只，多了才挤

    /// 羊圈里一排站几只、站几排。前后错开站，所以挨得比身子还近。
    private static let herd = (columns: Int(pen.width / (size * 0.80)), rows: Int(pen.height / (size * 0.42)))

    private static func grazing(_ count: Int) -> [Place] {
        let (columns, rows) = herd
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

    // MARK: 池塘里：绕着圈，各游各的

    /// 池塘里横着游得开几条、上下几排。
    private static let school = (columns: 4, rows: 8)

    /// 照羊圈那样挑位置，头都差不多顺时针绕着池塘中间，各自偏一点。`turn` 是头朝哪边。
    private static func schooling(_ count: Int) -> [Place] {
        let (columns, rows) = school
        let pitch = CGSize(width: pond.width / CGFloat(columns), height: pond.height / CGFloat(rows))
        var free = (0..<rows * columns).map { slot in
            let row = slot / columns
            return CGPoint(x: pond.minX + (CGFloat(slot % columns) + (row % 2 == 0 ? 0.34 : 0.66)) * pitch.width,
                           y: pond.minY + (CGFloat(row) + 0.5) * pitch.height)
        }
        return (0..<min(count, free.count)).map { index in
            // 花色是八条一轮。这两个数是挑过的：先来的几条散得开，同一种花色的、金黄和橙黄的也都离得远，不会挤成一堆。
            let wish = CGPoint(x: pond.minX + (0.5 + Double(index + 1) * 0.7159).truncatingRemainder(dividingBy: 1) * pond.width,
                               y: pond.minY + (0.5 + Double(index + 1) * 0.8186).truncatingRemainder(dividingBy: 1) * pond.height)
            func far(_ p: CGPoint) -> CGFloat { hypot(p.x - wish.x, p.y - wish.y) }
            var spot = free.remove(at: free.indices.min { far(free[$0]) < far(free[$1]) } ?? 0)
            spot.x += noise(index, 1) * pitch.width * 0.14
            spot.y += noise(index, 2) * pitch.height * 0.18
            // 池塘的角是圆的，角上的往里挪一点。
            let kept = Shoal.inside(SIMD2(Double(spot.x), Double(spot.y)))
            spot = CGPoint(x: kept.x, y: kept.y)
            let around = atan2(spot.y - pond.midY, spot.x - pond.midX) + .pi / 2
            return Place(center: spot, size: size, turn: (around + noise(index, 3) * 0.7) * 180 / .pi, depth: noise(index, 5))
        }
    }

    // MARK: 保险柜里：一捆捆码整齐

    /// 保险柜里一层放几捆、码几层、一层多高。上面一捆往里缩一点，下面那捆的顶露出一条边，才分得清一捆捆。
    private static let shelf = (columns: Int(safe.width / (size * 1.04)), layers: Int((safe.height - 4) / (size * 0.45)), tall: size * 0.45)

    private static func stacked(_ count: Int) -> [Place] {
        let (columns, _, tall) = shelf
        let pitch = safe.width / CGFloat(columns)
        return (0..<count).map { index in
            let layer = index / columns, column = index % columns
            return Place(center: CGPoint(x: safe.minX + (CGFloat(column) + 0.5) * pitch + noise(index, 1) * size * 0.025,
                                         y: safe.maxY - (CGFloat(layer) + 0.5) * tall),
                         size: size, depth: Double(layer))
        }
    }
}
