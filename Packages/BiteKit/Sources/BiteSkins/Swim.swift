import SwiftUI

/// 一条鱼怎么待在水里：身子正中在哪，头朝哪边，多长，身子弯成多大的弧。照片就是照这样拍的。
/// 只给不会动的地方用（小组件、换样子的卡片、架子上以前的月份）；App 里自己游的鱼见 `Carp`。
package struct Swim: Hashable, Sendable {
    /// 身子正中，画布坐标。
    package var center: CGPoint
    /// 头朝哪边：0 朝右，顺时针转为正（画布的 y 朝下）。
    package var heading: Double
    /// 从嘴尖到尾巴尖。
    package var length: CGFloat
    /// 顺着身子往前走 1 点，朝向转过多少（弧度）。正的往右拐。
    package var curve: Double

    package init(center: CGPoint, heading: Double, length: CGFloat, curve: Double) {
        (self.center, self.heading, self.length, self.curve) = (center, heading, length, curve)
    }

    /// 顺着身子的弧从正中往前走 `along` 点到了哪里。负的是往尾巴那边。
    func point(_ along: Double) -> CGPoint {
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

    /// 照片摆到 `frame` 里时，照片里的这条鱼在哪。这里的坐标是照片边长算 1 的。
    package func placed(in frame: CGRect) -> Swim {
        Swim(center: CGPoint(x: frame.minX + center.x * frame.width, y: frame.minY + center.y * frame.height),
             heading: heading, length: length * frame.width, curve: curve / Double(frame.width))
    }
}
