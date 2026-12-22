import SwiftUI

/// 一条鱼怎么待在水里：身子正中在哪，头朝哪边，多长，身子弯成多大的弧。照片就是照这样拍的。
public struct Swim: Hashable, Sendable {
    /// 身子正中，画布坐标。
    package var center: CGPoint
    /// 头朝哪边：0 朝右，顺时针转为正（画布的 y 朝下）。
    package var heading: Double
    /// 从嘴尖到尾巴尖。
    package var length: CGFloat
    /// 顺着身子往前走 1 点，朝向转过多少（弧度）。正的往右拐。
    package var curve: Double

    /// 顺着身子的弧从正中往前走 `along` 点到了哪里。负的是往尾巴那边。
    package func point(_ along: Double) -> CGPoint {
        guard abs(curve) > 1e-6 else { return CGPoint(x: center.x + cos(heading) * along, y: center.y + sin(heading) * along) }
        let turned = heading + curve * along
        return CGPoint(x: center.x + (sin(turned) - sin(heading)) / curve, y: center.y + (cos(heading) - cos(turned)) / curve)
    }

    /// `point` 离这条鱼的脊背多远。
    func distance(to point: CGPoint) -> CGFloat {
        (-8...8).map { step in
            let spine = self.point(Double(step) / 16 * Double(length))
            return hypot(spine.x - point.x, spine.y - point.y)
        }.min()!
    }

    /// 连鳍带尾占到的方框。
    var box: CGRect {
        (-6...6).reduce(CGRect.null) { box, step in
            let along = Double(step) / 12, spine = point(along * Double(length))
            // 胸鳍张开的地方最宽，后半截窄一些，嘴那头是尖的。
            let half = length * (along > 0.36 ? 0.10 : along > 0.02 ? 0.27 : 0.18)
            return box.union(CGRect(around: spine, width: half * 2, height: half * 2))
        }
    }

    /// 整条顺着身子的弧往前游 `ahead` 点。
    func glide(_ ahead: Double) -> CGAffineTransform {
        let there = point(ahead)
        return CGAffineTransform(translationX: there.x, y: there.y).rotated(by: curve * ahead).translatedBy(x: -center.x, y: -center.y)
    }

    /// 照片摆到 `frame` 里时，照片里的这条鱼在哪。这里的坐标是照片边长算 1 的。
    package func placed(in frame: CGRect) -> Swim {
        Swim(center: CGPoint(x: frame.minX + center.x * frame.width, y: frame.minY + center.y * frame.height),
             heading: heading, length: length * frame.width, curve: curve / Double(frame.width))
    }
}

/// 一条鱼这一刻怎么游：尾巴摆到哪了、摆多大，身子往哪边弯，往前去了多远。都是和照片里比的。
struct Stroke: Equatable, Sendable {
    /// 尾巴摆了几个来回。
    var beat = 0.0
    /// 摆多大：0 是不摆，1 是使劲游。
    var sway = 0.0
    /// 身子比照片里多弯多少：从头到尾一共多转几弧度，正的往右拐。
    var bend = 0.0
    /// 顺着身子的弧往前去了几点。
    var ahead = 0.0

    static let rest = Stroke()
    /// 和照片里一模一样，直接画照片就行。
    var still: Bool { sway == 0 && bend == 0 && ahead == 0 }
}

/// 把一条鱼的照片顺着脊背横着切成几段，头那一段不动，后面的每段转一点，整条就弯了。
/// 相邻两段在切口上绕着同一点转，画的时候都只画到两段中间的那条线，拼起来不留缝、不重叠。
enum Ribbon {
    struct Piece {
        /// 这一段画在哪一块里：前后两条切口，一条四个点。
        var region: [CGPoint]
        /// 从照片上的位置到画出来的位置。
        var place: CGAffineTransform
    }

    /// 头占身长的几成，这一段不弯。
    static let head = 0.30

    /// `cuts` 是头后面切几段。
    static func pieces(_ swim: Swim, _ stroke: Stroke, cuts: Int) -> [Piece] {
        let long = Double(swim.length), start = long * head, step = long * (0.98 - head) / Double(cuts)
        /// 从嘴尖往后 `x` 点：脊背在哪，那里朝着哪边。
        func spine(_ x: Double) -> (at: CGPoint, facing: Double) {
            let along = long / 2 - x
            return (swim.point(along), swim.heading + swim.curve * along)
        }
        /// 每一段比照片里多转多少。越往尾巴摆得越开，摆动从头那边一路传到尾巴。
        func lean(_ k: Int) -> Double {
            let u = (Double(k) + 0.5) / Double(cuts)
            return stroke.sway * (0.10 + 0.40 * u) * sin(2 * .pi * (stroke.beat - 0.5 * u)) - stroke.bend * u * (0.98 - head)
        }
        // 尾巴往一边甩，头往另一边偏一点点。
        let nod = -0.11 * stroke.sway * sin(2 * .pi * (stroke.beat + 0.08))
        var places: [CGAffineTransform] = [], lines: [(at: CGPoint, facing: Double)] = []
        var joint = spine(start).at, before = nod
        places.append(CGAffineTransform(translationX: joint.x, y: joint.y).rotated(by: nod).translatedBy(x: -joint.x, y: -joint.y))
        for k in 0..<cuts {
            let here = spine(start + step * Double(k)), turn = lean(k)
            let place = CGAffineTransform(translationX: joint.x, y: joint.y).rotated(by: turn).translatedBy(x: -here.at.x, y: -here.at.y)
            places.append(place)
            lines.append((joint, here.facing + (before + turn) / 2))
            joint = spine(start + step * Double(k + 1)).at.applying(place)
            before = turn
        }
        // 头前面、尾巴后面都多画一截，照片到哪就画到哪。
        func far(_ line: (at: CGPoint, facing: Double), _ reach: Double) -> (at: CGPoint, facing: Double) {
            (CGPoint(x: line.at.x + cos(line.facing) * reach, y: line.at.y + sin(line.facing) * reach), line.facing)
        }
        let cut = [far(lines[0], start + long * 0.5)] + lines + [far(lines[cuts - 1], -(step + long * 0.5))]
        // 每一段往两边各画多宽（`side` 是 1 时在右手边，画布的 y 朝下）。切口斜着收拢的那边只到快碰上的地方。
        let wide = long * 0.46 + 6
        func reach(_ index: Int, _ side: Double) -> Double {
            guard places.indices.contains(index) else { return wide }
            let a = cut[index], b = cut[index + 1]
            // 往后走朝向变大，就是身子往左弯，左边收拢；反过来右边收拢。
            let closing = (a.facing - b.facing) * side
            return closing > 1e-6 ? min(wide, 0.9 * hypot(a.at.x - b.at.x, a.at.y - b.at.y) / closing) : wide
        }
        return places.enumerated().map { index, place in
            /// 一条切口上的四个点，从右手边到左手边。中间两个是和隔壁那段一样宽的地方：两段共用一模一样的一条线段，
            /// 切口上每个像素才正好归一段，不漏也不重。
            func edge(_ line: Int) -> [CGPoint] {
                func shared(_ side: Double) -> Double { min(reach(line - 1, side), reach(line, side)) }
                return [(1, reach(index, 1)), (1, shared(1)), (-1, shared(-1)), (-1, reach(index, -1))].map { side, reach in
                    CGPoint(x: cut[line].at.x - sin(cut[line].facing) * side * reach, y: cut[line].at.y + cos(cut[line].facing) * side * reach)
                }
            }
            return Piece(region: edge(index) + edge(index + 1).reversed(), place: place)
        }
    }

    /// 照这一刻的样子画出来。`frame` 是照片原来占的地方。
    static func draw(_ image: GraphicsContext.ResolvedImage, in frame: CGRect, _ swim: Swim, _ stroke: Stroke, cuts: Int, on context: GraphicsContext) {
        for piece in pieces(swim, stroke, cuts: cuts) {
            var part = context
            // 切口不磨边：一个像素正好归一段。磨了边，切口上两段都只盖住一部分，会露出一道细缝。
            part.clip(to: Path { path in
                path.addLines(piece.region)
                path.closeSubpath()
            }, style: FillStyle(antialiased: false))
            part.concatenate(piece.place)
            part.draw(image, in: frame)
        }
    }
}

/// 一条正在摆尾的鱼：还是那一张照片，连影子一起弯。
struct Swimming: View {
    var photo: Photo
    var swim: Swim
    var stroke: Stroke

    /// 尾巴摆开、往前游，会伸出照片原来的地方这么多。
    private static let room: CGFloat = 26

    var body: some View {
        if let image = Darkroom.photo(photo.cell) {
            let frame = photo.frame.insetBy(dx: -Self.room, dy: -Self.room)
            Canvas { context, _ in
                context.translateBy(x: -frame.minX, y: -frame.minY)
                context.concatenate(swim.glide(stroke.ahead))
                Ribbon.draw(context.resolve(Image(decorative: image, scale: 1).interpolation(.high)), in: photo.frame, swim, stroke, cuts: 12, on: context)
            }
            .frame(width: frame.width, height: frame.height)
            .position(x: frame.midX, y: frame.midY)
        }
    }
}

/// 鱼一蹿、一回来，水面荡开的几圈涟漪。`stirred` 一变就荡一次，荡完什么都不留。
struct Ripple: View {
    var stirred: Bool
    var center: CGPoint
    /// 最外面一圈荡到多大（半径）。
    var reach: CGFloat

    var body: some View {
        Color.clear.keyframeAnimator(initialValue: 0.0, trigger: stirred) { _, time in
            Rings(time: time, reach: reach)
                .position(center)
        } keyframes: { _ in
            // 每次都从头荡：先回到 0，再一口气走完。
            MoveKeyframe(0)
            LinearKeyframe(1, duration: 1.5)
        }
    }

    private struct Rings: View {
        var time: Double
        var reach: CGFloat

        var body: some View {
            ZStack {
                if time > 0, time < 1 {
                    ForEach(0..<3, id: \.self) { index in
                        // 一圈接一圈往外走，越走越慢、越淡。
                        let t = min(max((time - 0.13 * Double(index)) / 0.74, 0), 1), out = 1 - (1 - t) * (1 - t)
                        Circle()
                            .stroke(.white, lineWidth: 2.2 - 1.2 * t)
                            .frame(width: reach * 2 * (0.16 + 0.84 * out), height: reach * 2 * (0.16 + 0.84 * out))
                            .opacity(0.55 * min(t / 0.12, 1) * (1 - t))
                    }
                }
            }
        }
    }
}
