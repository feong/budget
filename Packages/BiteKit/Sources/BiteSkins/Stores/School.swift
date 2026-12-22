import SwiftUI

/// 池塘里的鱼，全画在一张画布上：先画所有的影子（落在水底），再一条一条画鱼，尾巴、身子照这一刻弯过来。
/// 在哪、朝哪边、怎么摆尾都照 `jostle` 的；装的不是这些鱼时停在码好的位置上。
struct School: View {
    var skin: any Skin
    var places: [Heap.Place]
    var jostle: Jostle?
    var contents: Jostle.Contents
    /// 零点结算时从第几条起是正要游进来的，没有就是 `places.count`。
    var resting: Int
    var arrival: Arrival?

    var body: some View {
        // 一条接一条往里游，前后隔多久和抛过来的接得上；全部算在一段匀速的动画里，每一条再各取自己那一段。
        let total = arrival.map { Arrival.duration($0.count) } ?? 1
        Swimmers(progress: arrival?.down == true ? 1 : 0, total: total, gap: arrival.map { Stow.gap($0.count) } ?? 0, falls: arrival?.falls ?? true,
                 resting: resting, places: places,
                 poses: places.indices.map { jostle?.pose($0, in: contents) ?? Jostle.Pose(center: places[$0].center, turn: places[$0].turn) },
                 tokens: (0..<skin.token(0).count).map { variant in
                     Token(swim: skin.swim(token: variant), body: skin.token(variant, part: .bare), shade: skin.token(variant, part: skin.shade.part))
                 }, cast: skin.shade.offset)
            .animation(arrival == nil ? nil : .linear(duration: total), value: arrival?.down)
    }

    struct Token {
        var swim: Swim?
        var body: Cell
        var shade: Cell
    }
}

private struct Swimmers: View, Animatable {
    /// 正要游进来的几条，从第一条开始到最后一条停稳走了几成。
    var progress: Double
    var total: Double
    var gap: Double
    /// 减弱动态效果时不游，原地淡入。
    var falls: Bool
    var resting: Int
    var places: [Heap.Place]
    var poses: [Jostle.Pose]
    var tokens: [School.Token]
    /// 影子往右下挪多远，按照片的边长算。
    var cast: CGVector

    nonisolated var animatableData: Double {
        get { progress }
        set { progress = newValue }
    }

    /// 一条这一刻怎么画。`fresh` 是刚进水多久（0…1），画涟漪用；不是正进来的就是 1。
    private struct Shown {
        var pose: Jostle.Pose
        var opacity = 1.0
        var fresh = 1.0
    }

    var body: some View {
        // 照片在画面里先取好：画布里头只管画。
        let pictures = tokens.map { (body: Darkroom.photo($0.body), shade: Darkroom.photo($0.shade)) }
        let side = Heap.size * TokenView.margin
        Canvas { context, _ in
            let shown = poses.indices.map(now)
            let images = pictures.map { picture in
                (body: picture.body.map { context.resolve(Image(decorative: $0, scale: 1).interpolation(.high)) },
                 shade: picture.shade.map { context.resolve(Image(decorative: $0, scale: 1)) })
            }
            let order = shown.indices.sorted { places[$0].depth < places[$1].depth }
            /// 照片正中放到这条鱼那里，再转过去。照片里的鱼头朝右上。
            func turned(_ index: Int, _ offset: CGVector = .zero) -> GraphicsContext {
                let pose = shown[index].pose
                var layer = context
                layer.opacity = shown[index].opacity
                layer.translateBy(x: pose.center.x + offset.dx * side, y: pose.center.y + offset.dy * side)
                layer.rotate(by: .radians(pose.turn * .pi / 180 - (tokens[index % tokens.count].swim?.heading ?? 0)))
                return layer
            }
            let frame = CGRect(around: .zero, width: side, height: side)
            for index in order where shown[index].opacity > 0 {
                guard let shade = images[index % images.count].shade else { continue }
                turned(index, cast).draw(shade, in: frame)
            }
            for index in order where shown[index].opacity > 0 {
                let token = tokens[index % tokens.count], stroke = shown[index].pose.stroke
                guard let image = images[index % images.count].body else { continue }
                let layer = turned(index)
                guard let swim = token.swim?.placed(in: frame), !stroke.still else {
                    layer.draw(image, in: frame)
                    continue
                }
                Ribbon.draw(image, in: frame, swim, stroke, cuts: 5, on: layer)
            }
            for one in shown where one.fresh < 1 { splash(one, on: context) }
        }
    }

    /// 从入水口游到自己的位置：一进水冲得快，越来越慢，头先朝着要去的地方，快到了再转成停着的样子。
    private func now(_ index: Int) -> Shown {
        let pose = poses[index]
        guard index >= resting else { return Shown(pose: pose) }
        let t = min(max((progress * total - gap * Double(index - resting)) / Arrival.fall, 0), 1)
        guard falls else { return Shown(pose: pose, opacity: t) }
        guard t > 0 else { return Shown(pose: pose, opacity: 0) }
        guard t < 1 else { return Shown(pose: pose) }
        // 落点和抛过来的散开得一样多。
        let from = CGPoint(x: StoreView.size.width / 2 + CGFloat(index % 5 - 2) * 9, y: Heap.mouth(.pond)), to = pose.center
        let gone = 1 - pow(1 - t, 2.4), way = atan2(to.y - from.y, to.x - from.x), settle = min(max((t - 0.55) / 0.45, 0), 1)
        var moving = pose
        moving.center = CGPoint(x: from.x + (to.x - from.x) * gone, y: from.y + (to.y - from.y) * gone)
        moving.turn = (way + Shoal.turn(from: way, to: pose.turn * .pi / 180) * settle * settle * (3 - 2 * settle)) * 180 / .pi
        // 游进来时使劲摆两下，停稳时和 `jostle` 接得上。
        moving.stroke = Stroke(beat: pose.stroke.beat - 1.6 * (1 - t), sway: pose.stroke.sway + (0.85 - pose.stroke.sway) * (1 - t))
        return Shown(pose: moving, opacity: min(t / 0.08, 1), fresh: t)
    }

    /// 刚进水时在入水口荡开的一圈。
    private func splash(_ one: Shown, on context: GraphicsContext) {
        let t = one.fresh, radius = 8 + 26 * t, at = CGPoint(x: StoreView.size.width / 2, y: Heap.mouth(.pond))
        var layer = context
        layer.opacity = 0.5 * (1 - t)
        layer.stroke(Path(ellipseIn: CGRect(around: at, width: radius * 2, height: radius * 2)), with: .color(.white), lineWidth: 1.8 - t)
    }
}
