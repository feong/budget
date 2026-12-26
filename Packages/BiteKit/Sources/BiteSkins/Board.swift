import BiteCore
import SwiftUI

/// 一天的几份。App、小组件和 Siri 弹出的画面都用它。
public struct Board: View {
    /// 皮肤的画布边长。
    public static let side: CGFloat = 340
    /// 一天最少、最多几份。照片按这些份数拍。
    package nonisolated static let counts = Plan.portionRange
    /// 各种份数的摆法从 3 份到 10 份排成一列，`count` 份用第几种。照片只拍了这些；更少的（只有很旧的账本会有）借 3 份的前几个位置。
    nonisolated static func row(_ count: Int) -> Int { min(max(count, counts.lowerBound), counts.upperBound) - counts.lowerBound }

    /// 花掉的地方只有一点痕迹的（`Skin.faint`），板子画得小时叠着再画几遍：那道细边不到一个像素宽，照原来的浓淡就看不见了。
    /// 小号小组件多两遍，中号的多一遍；App 里的页面、换样子的卡片还是原来那么淡。
    nonisolated static func again(_ size: CGFloat) -> Int { size < side / 3 ? 2 : size < side / 2 ? 1 : 0 }

    var skin: any Skin
    var count: Int
    var spent: Set<Int>
    var held: Set<Int>
    var size: CGFloat
    var closed: Bool
    var stow: Stow?
    var bare: Bool
    /// 只给 `SkinSheet` 看盖子打开到一半的样子用：盖子开到几成，不看 `closed`。
    package var opened: Double?

    @Environment(\.colorScheme) private var scheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.flat) private var flat

    /// `closed`：还没轮到这一天，盖着（整个的橘子、合上的皮夹、夜里的羊）。变成 false 时打开，变回 true 时盖回去。
    /// `stow`：零点结算时，剩下的几份收进存放处。
    /// `bare`：只画盖子。东西在别处画着（没有容器的几种在整块屏幕里到处走，见 `Habitat`）。
    public init(skin: any Skin, count: Int, spent: Set<Int>, held: Set<Int> = [], size: CGFloat, closed: Bool = false, stow: Stow? = nil,
                bare: Bool = false) {
        self.skin = skin
        self.count = count
        self.spent = spent
        self.held = held
        self.size = size
        self.closed = closed
        self.stow = stow
        self.bare = bare
    }

    public var body: some View {
        let spots = skin.spots(count: count)
        // 还没有分法时一份都没有，画一个最少份数的空盘子。
        let laid = min(max(count, Self.counts.lowerBound), Self.counts.upperBound)
        let cover = skin.cover(count: laid, scheme: scheme)
        let open = opened ?? (closed ? 0 : 1)
        // 剩下的按先后排好，一份接一份收走。
        let kept = (0..<count).filter { !spent.contains($0) }
        // 花苞绽开时，花瓣和花心跟着一起张开。
        let bloom: CGPoint? = if case .bloom(let center, _)? = cover?.opening { center } else { nil }
        ZStack {
            if !bare, let back = skin.back(count: laid, scheme: scheme) {
                PhotoView(photo: back)
                ForEach(0..<(skin.faint ? Self.again(size) : 0), id: \.self) { _ in PhotoView(photo: back) }
            }
            if let bloom, let cover, let photo = cover.photo, !reduceMotion {
                Bud(photo: photo, progress: open, center: bloom)
                    .transaction(value: closed) { $0.animation = Cover.motion(cover.opening, still: false) }
            }
            // 锦鲤盖着的那天，鱼都躲在荷叶底下看不见，不画：不然会从叶子边上露出头尾，小组件也省一份内存。
            ForEach(bare || skin.wild == .water && open == 0 ? 0..<0 : 0..<count, id: \.self) { index in
                let asleep = skin.asleep(index, of: count, scheme: scheme)?.lit(skin, scheme), awake = skin.piece(index, of: count).lit(skin, scheme)
                let piece = (open < 0.5 ? asleep : nil) ?? awake
                face(piece, awake: awake, asleep: asleep, index: index, at: spots[index], cover: cover, open: open)
                    .modifier(Departure(
                        gone: spent.contains(index),
                        held: held.contains(index),
                        exit: exit(index),
                        lift: skin.lift(index, of: count),
                        anchor: UnitPoint(x: spots[index].x / Self.side, y: spots[index].y / Self.side)
                    ))
                    .modifier(stowing(index, at: spots[index], piece: piece, order: kept.firstIndex(of: index), of: kept.count))
                    .unfolding(from: bloom, progress: open, late: Double(index) / Double(max(count, 1)), still: reduceMotion, closed: closed)
            }
            if let front = skin.front(count: laid) {
                // 花蕊一直是那么大，花苞缩到它那么小时才露出来。
                PhotoView(photo: front).unfolding(from: bloom, progress: open, late: nil, still: reduceMotion, closed: closed)
            }
            if let cover, let photo = cover.photo {
                Unveil(photo: photo, progress: open, opening: cover.opening, still: reduceMotion)
                    .transaction(value: closed) { $0.animation = Cover.motion(cover.opening, still: reduceMotion) }
            }
        }
        .frame(width: Self.side, height: Self.side)
        .modifier(Daylight(progress: open, night: cover?.night(scheme), day: skin.palette.lightComponents(scheme), warm: scheme == .light))
        // 只有天亮的要整块板一起变；别的皮肤不碰这次的动画，同时在动的几份照样用自己的。
        .transaction(value: closed) { if let cover, cover.night(scheme) != nil { $0.animation = Cover.motion(cover.opening, still: reduceMotion) } }
        .scaleEffect(size / Self.side)
        .frame(width: size, height: size)
    }

    /// 花掉时往哪里走。减弱动态效果时在原地淡掉；小组件里不翻跟头（`flat`）。
    private func exit(_ index: Int) -> Exit {
        if reduceMotion { return Exit(offset: .zero) }
        var exit = skin.exit(index, of: count)
        if flat { exit.flips = 0 }
        return exit
    }

    /// 一份本身。自己会翻面的（`Cover.Opening.turnover`）两面都给，别的就是一张照片。
    @ViewBuilder private func face(_ piece: Photo, awake: Photo, asleep: Photo?, index: Int, at spot: CGPoint, cover: Cover?, open: Double) -> some View {
        if case .turnover? = cover?.opening, let asleep {
            let still = reduceMotion || flat
            Turnover(front: awake, back: asleep, progress: open, late: Double(index) / Double(max(count - 1, 1)),
                     anchor: UnitPoint(x: spot.x / Self.side, y: spot.y / Self.side), still: still)
                .transaction(value: closed) { $0.animation = Cover.motion(.turnover, still: still) }
        } else {
            PhotoView(photo: piece)
        }
    }

    /// 零点结算时，剩下的第 `order` 份往存放处去。还在的才收，花掉的早就不在了。
    private func stowing(_ index: Int, at spot: CGPoint, piece: Photo, order: Int?, of kept: Int) -> some ViewModifier {
        guard let stow, let order else { return Tossing(progress: 0, from: spot, to: spot, scale: 1, spin: 0, still: false, delay: 0) }
        // 落点在罐口里散开一点，不全挤在同一处。
        let to = CGPoint(x: stow.target.x + (spot.x - Self.side / 2) * 0.22, y: stow.target.y)
        let scale = stow.size / max(piece.subject.width, piece.subject.height, 1)
        return Tossing(progress: stow.gone ? 1 : 0, from: spot, to: to, scale: scale, spin: index % 2 == 0 ? 38 : -38,
                       still: stow.still, delay: Double(order) * Stow.gap(kept))
    }
}

/// 零点结算：一天剩下的几份一份接一份抛进存放处。`gone` 变成 true 时开始抛。
public struct Stow: Equatable, Sendable {
    /// 抛到哪里，用这块板的画布坐标（边长 `Board.side`），可以在板子外面。
    public var target: CGPoint
    /// 到了那里有多大，也是画布上的长度。
    public var size: CGFloat
    public var gone: Bool
    /// 减弱动态效果：不抛，原地淡掉。
    public var still: Bool

    public init(target: CGPoint, size: CGFloat, gone: Bool, still: Bool) {
        self.target = target
        self.size = size
        self.gone = gone
        self.still = still
    }

    /// 一份从出手到进存放处要多久。
    public static let flight = 0.55
    /// 一份接一份，隔多久。份数多就挨得紧一点，前后差不超过半秒。
    public static func gap(_ count: Int) -> Double { min(0.08, 0.5 / Double(max(count - 1, 1))) }
    /// 从第一份出手，到最后一份进去。
    public static func duration(_ count: Int) -> Double { flight + gap(count) * Double(max(count - 1, 0)) }
}

public extension View {
    /// 零点结算时抛进存放处的一份：`gone` 变成 true 时，从 `from` 往上一扬，再落到 `to`，越飞越小，到了就淡掉。
    /// 两个点都用这个画面自己的坐标。等 `delay` 秒才出手。`still`：不飞，原地淡掉。
    func tossed(_ gone: Bool, from: CGPoint, to: CGPoint, scale: CGFloat, spin: Double, still: Bool, delay: Double = 0) -> some View {
        modifier(Tossing(progress: gone ? 1 : 0, from: from, to: to, scale: scale, spin: spin, still: still, delay: delay))
    }
}

/// 抛出去的一份：像真的往下丢，先扬起来一点，越落越快。
private struct Tossing: ViewModifier {
    var progress: Double
    var from: CGPoint
    var to: CGPoint
    var scale: CGFloat
    var spin: Double
    var still: Bool
    var delay: Double

    func body(content: Content) -> some View {
        content
            .modifier(Toss(progress: progress, from: from, to: to, scale: scale, spin: spin, still: still))
            .animation((still ? Animation.easeOut(duration: 0.3) : .linear(duration: Stow.flight)).delay(delay), value: progress)
    }
}

private struct Toss: ViewModifier, Animatable {
    var progress: Double
    var from: CGPoint
    var to: CGPoint
    var scale: CGFloat
    var spin: Double
    var still: Bool

    nonisolated var animatableData: Double {
        get { progress }
        set { progress = newValue }
    }

    func body(content: Content) -> some View {
        let t = CGFloat(min(max(progress, 0), 1))
        let dx = to.x - from.x, dy = to.y - from.y
        // 出手时往上的速度，和照着它落到终点要的重力。
        let up = -max(70, abs(dy) * 0.32), fall = 2 * (dy - up)
        let shift = still ? CGSize.zero : CGSize(width: dx * t, height: up * t + fall * t * t / 2)
        let size = still ? 1 : 1 + (scale - 1) * t * t * (3 - 2 * t)
        let turn = still ? 0 : spin * Double(t) * .pi / 180
        // 最后一小段才淡掉，像是掉进去了。
        let fade = still ? t : min(max((t - 0.8) / 0.2, 0), 1)
        content
            .transformEffect(CGAffineTransform(translationX: from.x + shift.width, y: from.y + shift.height)
                .rotated(by: turn).scaledBy(x: size, y: size).translatedBy(x: -from.x, y: -from.y))
            .opacity(1 - Double(fade))
    }
}

extension Cover {
    /// 打开、盖回去用的动画。不回弹：盖子不会掀过头再落回来。
    static func motion(_ opening: Opening, still: Bool) -> Animation {
        if still { return .easeOut(duration: 0.35) }
        switch opening {
        case .lift: return .timingCurve(0.45, 0, 0.25, 1, duration: 0.85)
        case .flip: return .timingCurve(0.4, 0, 0.3, 1, duration: 0.75)
        case .dawn: return .easeInOut(duration: 1.1)
        // 快慢由每一份自己算（`Turnover`）。
        case .turnover: return .linear(duration: 1.1)
        case .bloom: return blooming(still: false)
        case .tear: return .timingCurve(0.4, 0, 0.35, 1, duration: 1.0)
        }
    }

    /// 花苞、花瓣、花蕊各自用，要一起动。
    static func blooming(still: Bool) -> Animation { still ? .easeOut(duration: 0.35) : .timingCurve(0.35, 0, 0.35, 1, duration: 1.15) }

    /// 拿起来时跟着盖子走的影子：照盖子的轮廓模糊开。
    static let shade = Cell.Part.shade(blur: 36, strength: 0.34)
    /// 拿起来时盖子拆成的几层，各按原样的几成读。
    static func detail(_ part: Cell.Part) -> Double {
        switch part {
        case .whole, .bare: 1
        case .cast: 0.5
        case .shade: 0.25
        }
    }

    /// 打开时另外要用的照片：拿起来的盖子、撕开的包装纸拆成的三层，花苞拧着的那一团。先备好，开始动的那一下才不会卡住。
    var layers: [Cell] {
        guard let photo else { return [] }
        switch opening {
        case .lift, .tear:
            return [.bare, .cast, Self.shade].map { part in
                var cell = photo.cell
                cell.part = part
                return cell
            }
        case .bloom(_, let core): return [core.cell]
        case .flip, .dawn, .turnover: return []
        }
    }

    /// 打开要多久，好排在后面的动画等它。
    public var duration: Double {
        switch opening {
        case .lift: 0.85
        case .flip: 0.75
        case .dawn, .turnover: 1.1
        case .bloom: 1.15
        case .tear: 1.0
        }
    }

    /// 夜里照在东西上的光。只有天亮的有。
    func night(_ scheme: ColorScheme) -> SIMD3<Double>? {
        guard case .dawn(let light, let dark) = opening else { return nil }
        return Palette.components(scheme == .dark ? dark : light)
    }
}

/// 盖子打开到几成：0 盖着，1 打开了，打开了就不画。打开和盖回去是同一段动画的正反两个方向，随时能掉头。
private struct Unveil: View, Animatable {
    var photo: Photo
    var progress: Double
    var opening: Cover.Opening
    /// 减弱动态效果：不动，只是淡掉。
    var still: Bool
    @Environment(\.colorScheme) private var scheme

    nonisolated var animatableData: Double {
        get { progress }
        set { progress = newValue }
    }

    var body: some View {
        let p = min(max(progress, 0), 1)
        // 盖着时画整张照片，动起来才拆开。换的那一下不淡入淡出。
        if p <= 0 || still {
            if p < 0.999 { PhotoView(photo: photo).opacity(1 - p).transition(.identity) }
        } else if p < 0.999 {
            switch opening {
            case .lift(let exit): lifted(p, exit).transition(.identity)
            case .flip: flipped(p).transition(.identity)
            case .bloom(let center, let core): Bud(photo: core, progress: p, center: center, above: true).transition(.identity)
            case .tear: torn(p).transition(.identity)
            case .dawn, .turnover: EmptyView()
            }
        }
    }

    /// 盖子本身在画布上占的地方。
    private var subject: CGRect { photo.subject }
    private var middle: UnitPoint { UnitPoint(x: subject.midX / Board.side, y: subject.midY / Board.side) }

    /// 先往上拿起来一点（放大、离开底下），再往旁边拿走，越走越快，走远了才淡掉。
    /// 照片里拍下的影子贴着底下的东西，不跟着走：盖子一离开就散了。跟着走的是另做的一层，拿得越高，往右下离得越远、越淡。
    private func lifted(_ p: Double, _ exit: Exit) -> some View {
        let rise = smooth(p / 0.3), away = pow(smooth((p - 0.12) / 0.88), 1.5)
        let seen = 1 - smooth((p - 0.7) / 0.28), apart = smooth(p / 0.25)
        let high = 10 * rise + 70 * away
        func carried(_ part: Cell.Part) -> some View {
            layer(part)
                .scaleEffect(1 + 0.05 * rise + (exit.scale - 1) * away, anchor: middle)
                .rotationEffect(exit.turn * away, anchor: middle)
                .offset(x: exit.offset.width * away - 3 * rise, y: exit.offset.height * away - 5 * rise)
        }
        return ZStack {
            layer(.cast).opacity(1 - apart)
            // 影子的颜色是照片里取的，带着东西自己的颜色，比深色的底还亮，看着像在发光；深色模式染成黑的。
            carried(Cover.shade).colorMultiply(scheme == .dark ? .black : .white)
                .offset(x: high * 0.55, y: high).opacity(apart * seen * (1 - 0.6 * away))
            carried(.bare).opacity(seen)
        }
    }

    /// 盖子拆开的一层。影子本来就是糊的，读小的就够。
    private func layer(_ part: Cell.Part) -> some View {
        var photo = photo
        photo.cell.part = part
        return PhotoView(photo: photo).environment(\.photoScale, Cover.detail(part))
    }

    /// 绕着上沿翻起来：下沿朝看的人抬起、越翻越暗，翻过去就看不见了。
    private func flipped(_ p: Double) -> some View {
        let angle = 96 * p
        return PhotoView(photo: photo)
            .brightness(-0.28 * sin(angle * .pi / 180))
            // 透视别太重：重了，翻起一点时下沿凑近镜头，整片看着比皮夹还长。
            .rotation3DEffect(.degrees(angle), axis: (x: 1, y: 0, z: 0), anchor: UnitPoint(x: middle.x, y: subject.minY / Board.side),
                              perspective: 0.18)
            .opacity(1 - smooth((p - 0.62) / 0.3))
    }
}

private extension Unveil {
    /// 撕开：正中一道毛边从上往下裂到底，左右两半绕着底边往两边倒，上头先张开，再各自拿走、淡掉。
    func torn(_ p: Double) -> some View {
        let rip = smooth(p / 0.16), open = smooth((p - 0.07) / 0.45), away = pow(smooth((p - 0.28) / 0.72), 1.4), seen = 1 - smooth((p - 0.66) / 0.3)
        let foot = UnitPoint(x: middle.x, y: subject.maxY / Board.side)
        return ZStack {
            layer(.cast).opacity(1 - smooth(p / 0.3))
            ForEach([-1.0, 1.0], id: \.self) { side in
                half(side, high: 7 * open + 40 * away, rip: rip)
                    .rotationEffect(.degrees(side * (6 * open + 26 * away)), anchor: foot)
                    .offset(x: side * (3 * open + 190 * away), y: -4 * open + 46 * away)
                    .opacity(seen)
            }
        }
    }

    /// 撕下来的半边，连同它离开底下以后散开的影子。撕口露出一道白的纸芯，`rip` 是从上往下裂到了几成。
    private func half(_ side: Double, high: Double, rip: Double) -> some View {
        let shape = Tear(side: side, subject: subject)
        return ZStack {
            layer(Cover.shade).colorMultiply(scheme == .dark ? .black : .white).mask { shape.blur(radius: 7) }
                .offset(x: high * 0.5, y: high * 0.9).opacity(min(high / 8, 1) * (1 - high / 90))
            layer(.bare).mask { shape }
            Tear.Core(subject: subject).trim(from: 0, to: rip).stroke(Color(hex: 0xF4EEE4), style: StrokeStyle(lineWidth: 5.5, lineJoin: .round))
                .mask { shape }
        }
    }
}

/// 撕口：从上到下一道歪歪扭扭的毛边，左右两半正好合得上。
private struct Tear: Shape {
    /// -1 是左半边，1 是右半边。
    var side: Double
    /// 被撕开的那张纸。
    var subject: CGRect

    nonisolated func path(in rect: CGRect) -> Path {
        let line = Self.line(through: subject, from: subject.minY - 60, to: subject.maxY + 100), far = side * 400
        return Path { path in
            path.addLines(line)
            path.addLine(to: CGPoint(x: line[line.count - 1].x + far, y: line[line.count - 1].y))
            path.addLine(to: CGPoint(x: line[0].x + far, y: line[0].y))
            path.closeSubpath()
        }
    }

    /// 毛边上的点，几点一个。大的弯加上小的毛刺，每次都一样。
    nonisolated static func line(through subject: CGRect, from top: CGFloat, to bottom: CGFloat) -> [CGPoint] {
        stride(from: top, through: bottom, by: 3.5).enumerated().map { step, y in
            let jag = sin(Double(step) * 12.9898 + 4.1) * 43_758.5453, bur = (jag - jag.rounded(.down) - 0.5) * 3.4
            return CGPoint(x: subject.midX + 7 * sin(y / 31) + 4 * sin(y / 13 + 2) + bur, y: y)
        }
    }

    /// 白的纸芯只有纸才有，两头露出来的金箔上没有。
    struct Core: Shape {
        var subject: CGRect

        nonisolated func path(in rect: CGRect) -> Path {
            Path { $0.addLines(Tear.line(through: subject, from: subject.minY - 60, to: subject.maxY + 100)
                .filter { $0.y > subject.minY + 31 && $0.y < subject.maxY - 31 }) }
        }
    }
}

/// 绽开中的花苞：拧着往花心缩，一直是实的，缩到花蕊那么大才淡掉。真花也是外层的先散开，正中的一团越来越小。
/// 画两次，动得一模一样：花瓣底下那次是整个的，花瓣伸出来就把托着它的萼盖住了；花瓣上面那次（`above`）只有拧着的那一团，影子落在花瓣上。
private struct Bud: View, Animatable {
    var photo: Photo
    var progress: Double
    var center: CGPoint
    var above = false

    nonisolated var animatableData: Double {
        get { progress }
        set { progress = newValue }
    }

    var body: some View {
        let p = min(max(progress, 0), 1)
        if p > 0, p < 0.999 {
            let t = smooth(p / 0.85), at = UnitPoint(x: center.x / Board.side, y: center.y / Board.side)
            PhotoView(photo: photo)
                .scaleEffect(1 - 0.78 * t, anchor: at)
                .rotationEffect(.degrees(120 * t), anchor: at)
                // 转完再加影子，影子才一直朝右下。刚开始动时还贴着萼，没有这层影子。
                .shadow(color: .black.opacity(above ? 0.34 * smooth(p / 0.3) : 0), radius: 7, x: 4, y: 7)
                .opacity(1 - smooth((p - 0.64) / 0.2))
                .transition(.identity)
        }
    }
}

/// 花苞绽开时的一片花瓣：盖着时收在花苞底下，看不见；打开时绕着花心转着伸出来，一片比一片晚一点点。
/// 盖回去是同一段倒着走。
private struct Unfold: ViewModifier, Animatable {
    var progress: Double
    var center: UnitPoint
    /// 比第一片晚多少，0…1。花蕊给 nil：不动，等花苞让开。
    var late: Double?
    /// 减弱动态效果：不动，只是淡入。
    var still: Bool

    nonisolated var animatableData: Double {
        get { progress }
        set { progress = newValue }
    }

    func body(content: Content) -> some View {
        let p = min(max(progress, 0), 1), t = still ? 1 : late.map { smooth((p - 0.04 - 0.16 * $0) / 0.72) } ?? 1
        content
            // 收着的时候比花苞拧着的那一团小一点，一点都不露出来，所以不用淡入。
            .scaleEffect(0.66 + 0.34 * t, anchor: center)
            .rotationEffect(.degrees(-60 * (1 - t)), anchor: center)
            .opacity(still ? p : p > 0 ? 1 : 0)
    }
}

private extension View {
    /// 盖着的是花苞时（`center` 是花心）跟着它张开；别的皮肤什么都不加。
    @ViewBuilder func unfolding(from center: CGPoint?, progress: Double, late: Double?, still: Bool, closed: Bool) -> some View {
        if let center {
            modifier(Unfold(progress: progress, center: UnitPoint(x: center.x / Board.side, y: center.y / Board.side), late: late, still: still))
                .transaction(value: closed) { $0.animation = Cover.blooming(still: still) }
        } else {
            self
        }
    }
}

/// 自己会翻面的一份（金币）：盖着时背面朝上；打开时一份接一份跳起来一点，翻半圈，落下时正面朝上。盖回去是同一段倒着走。
/// 绕着从左上到右下的那条斜线翻，和翻跟头时（`tumbling`）一样，影子一直在右下方。
private struct Turnover: View, Animatable {
    var front: Photo
    var back: Photo
    var progress: Double
    /// 比第一份晚多少，0…1。
    var late: Double
    var anchor: UnitPoint
    /// 减弱动态效果、小组件里：不翻，背面淡出去，正面淡进来。
    var still: Bool

    nonisolated var animatableData: Double {
        get { progress }
        set { progress = newValue }
    }

    var body: some View {
        let p = min(max(progress, 0), 1)
        if still {
            // 停着时只有一面。换的时候两面加在一起（`Dissolve`）：照片里都拍着影子，一面盖着另一面的话影子会重一层。
            if p > 0 && p < 1 {
                ZStack {
                    PhotoView(photo: front).modifier(Dissolve(shown: p))
                    PhotoView(photo: back).modifier(Dissolve(shown: 1 - p))
                }
                .compositingGroup()
                .transition(.identity)
            } else {
                PhotoView(photo: p < 1 ? back : front).transition(.identity)
            }
        } else {
            // 翻到侧面、只剩一条线的那一刻换照片，看不出来。
            let t = smooth((p - 0.5 * late) / 0.5), hop = sin(t * .pi)
            PhotoView(photo: t < 0.5 ? back : front)
                .rotation3DEffect(.degrees(t < 0.5 ? 180 * t : 180 * t - 180), axis: (x: 0.5, y: 0.87, z: 0), anchor: anchor, perspective: 0.2)
                .scaleEffect(1 + 0.1 * hop, anchor: anchor)
                .offset(y: -16 * hop)
        }
    }
}

/// 照在整块板上的光：没轮到的日子是夜里（`night`），轮到时天亮。没有夜里的皮肤一直是白天。
/// 浅色模式下天亮时先泛一点暖。
private struct Daylight: ViewModifier, Animatable {
    var progress: Double
    var night: SIMD3<Double>?
    var day: SIMD3<Double>
    var warm: Bool

    nonisolated var animatableData: Double {
        get { progress }
        set { progress = newValue }
    }

    func body(content: Content) -> some View {
        let p = min(max(progress, 0), 1)
        var light = day
        if let night {
            light = night + (day - night) * p
            if warm, night != day { light += SIMD3(0.10, 0.02, -0.10) * sin(p * .pi) }
        }
        return content.colorMultiply(Color(.sRGB, red: light.x, green: light.y, blue: light.z))
    }
}

private func smooth(_ x: Double) -> Double {
    let t = min(max(x, 0), 1)
    return t * t * (3 - 2 * t)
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
            .tumbling(exit.flips, progress: gone ? 1 : 0, anchor: anchor)
            .scaleEffect(gone ? exit.scale : held ? 1.06 : 1, anchor: anchor)
            .rotationEffect(gone ? exit.turn : .zero, anchor: anchor)
            .offset(gone ? exit.offset : held ? lift : .zero)
            .opacity(gone ? 0 : 1)
    }
}

extension View {
    /// 走掉的路上翻跟头（`Exit.flips`），`progress` 是走了几成。不翻的皮肤什么都不加，和原来一模一样。
    @ViewBuilder func tumbling(_ flips: Double, progress: Double, anchor: UnitPoint) -> some View {
        if flips == 0 {
            self
        } else {
            rotation3DEffect(.degrees(360 * flips * progress), axis: (x: 0.5, y: 0.87, z: 0), anchor: anchor, perspective: 0.2)
        }
    }
}

/// 手指落在哪一份上：还在的就花掉，空着的就放回。
public enum Touch: Equatable, Sendable {
    case spend(Int)
    case putBack(Int)

    /// `point` 用画布坐标。点在空白处返回 nil。除了钞票，同一个地方点两下一定是花掉再放回，不会因为那里空了就改成旁边的。
    public static func target(at point: CGPoint, on skin: any Skin, count: Int, spent: Set<Int>) -> Touch? {
        skin.slot(at: point, count: count, spent: spent).map { spent.contains($0) ? .putBack($0) : .spend($0) }
    }

    /// 只能往上抽的皮肤（钞票），手指从 `start` 到 `now`，这时松手算不算花：没怎么动是点了一下，算；动开了就要是往上的，斜一点也行。
    public static func drawsOut(from start: CGPoint, to now: CGPoint) -> Bool {
        let across = abs(now.x - start.x), up = start.y - now.y
        return hypot(across, up) <= 12 || up >= across * 0.5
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
