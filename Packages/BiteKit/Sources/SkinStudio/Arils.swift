import Foundation
import simd

/// 石榴一格里的籽摆在哪、多大。坐标是场景里的：原点在画布正中，y 往上。
/// 分格和 `pomegranate.msl` 一样：位置先扭一扭（`sway`），再看离哪一格的中心最近。两边的式子要一起改。
enum Arils {
    /// 隔膜围住的那一圈的半径、格底多深、石榴的中心，和着色器里的 `ROOM`、`BED`、`MIDDLE` 一样。
    static let room: Float = 131, bed: Float = -16
    static let middle = SIMD2<Float>(0, -10)
    /// 相邻两粒大约隔多远。
    static let spacing: Float = 17

    static func sway(_ at: SIMD2<Float>) -> SIMD2<Float> {
        at + SIMD2(3.0 * sin(0.043 * at.y + 1.3) + 1.3 * sin(0.097 * at.x + 0.4),
                   3.0 * sin(0.051 * at.x + 2.1) + 1.3 * sin(0.089 * at.y + 3.3))
    }

    /// 离第 `index` 格的边（隔膜正中，或者外面那一圈）多远，格里是正的。`at` 和 `centers` 都从石榴中心量起。
    static func inside(_ at: SIMD2<Float>, _ index: Int, _ centers: [SIMD2<Float>]) -> Float {
        let q = sway(at), mine = centers[index], own = simd_distance_squared(q, mine)
        var edge = room - simd_length(at)
        for (other, center) in centers.enumerated() where other != index {
            edge = min(edge, (simd_distance_squared(q, center) - own) / (2 * simd_distance(center, mine)))
        }
        return edge
    }

    /// 第 `index` 格里的籽。`centers` 是每一格的中心，场景坐标。每粒两个：第一个 xy 是位置，z 是中心多高，w 是多大；
    /// 第二个是它转了多少（四元数）。
    /// 先在格里按六角格撒好，再让它们互相推开几十轮（Lloyd）：贴着隔膜的也挤得满满的，每一粒的大小跟着它占到的地方走。
    static func pack(_ index: Int, among centers: [SIMD2<Float>]) -> [SIMD4<Float>] {
        let local = centers.map { $0 - middle }
        // 籽的中心离隔膜正中至少这么远：隔膜顶上半边的厚度，再空一点。
        let margin: Float = 2.0, step: Float = 0.8
        var ground: [SIMD2<Float>] = []
        var y = -room
        while y <= room {
            var x = -room
            while x <= room {
                let at = SIMD2(x, y)
                if simd_length(at) < room, inside(at, index, local) > margin { ground.append(at) }
                x += step
            }
            y += step
        }
        // 六角格每一格转一个角度，各格的籽不会排成同一个方向。
        let angle = Float(index) * 1.7 + Float(centers.count) * 0.6
        let a = SIMD2<Float>(cos(angle), sin(angle)) * spacing, b = SIMD2<Float>(cos(angle + .pi / 3), sin(angle + .pi / 3)) * spacing
        let reach = Int(room * 2 / spacing) + 2
        var points: [SIMD2<Float>] = []
        for i in -reach...reach {
            for j in -reach...reach {
                let p = local[index] + a * Float(i) + b * Float(j)
                if simd_length(p) < room, inside(p, index, local) > spacing * 0.42 { points.append(p) }
            }
        }
        var share = [Float](repeating: 0, count: points.count)
        for _ in 0..<40 {
            var sum = [SIMD2<Float>](repeating: .zero, count: points.count)
            share = [Float](repeating: 0, count: points.count)
            for at in ground {
                var best = 0, near = Float.infinity
                for (k, p) in points.enumerated() {
                    let d = simd_distance_squared(at, p)
                    if d < near { near = d; best = k }
                }
                sum[best] += at
                share[best] += 1
            }
            points = points.indices.map { share[$0] > 0 ? sum[$0] / share[$0] : points[$0] }
        }
        return points.enumerated().flatMap { k, p in
            // 占到多大地方就长多大，再大两成：挨着的挤在一起，压出棱来，中间不露缝。
            let size = min(max((share[k] * step * step / .pi).squareRoot() * 1.2, spacing * 0.4), spacing * 0.7)
            // 格中间的堆得高一点，贴着隔膜的低一点，再各自高高低低。底下稍稍陷进格底的浅窝里。
            let t = min(max((inside(p, index, local) - 4) / 18, 0), 1), middling = t * t * (3 - 2 * t)
            let rise = 1.2 * middling + (noise(k, index, 0) - 0.5) * 1.0
            let at = p + middle
            // 随便转一个方向：三个随机数变成一个均匀的四元数。
            let u = (noise(k, index, 1), noise(k, index, 2) * 2 * .pi, noise(k, index, 3) * 2 * .pi)
            let turn = SIMD4((1 - u.0).squareRoot() * sin(u.1), (1 - u.0).squareRoot() * cos(u.1), u.0.squareRoot() * sin(u.2), u.0.squareRoot() * cos(u.2))
            return [SIMD4(at.x, at.y, bed + size * 0.85 + rise, size), turn]
        }
    }

    private static func noise(_ k: Int, _ index: Int, _ salt: Int) -> Float {
        var h = UInt32(truncatingIfNeeded: k &* 747796405 &+ index &* 2891336453 &+ salt &* 1013904223 &+ 12345)
        h = ((h >> ((h >> 28) &+ 4)) ^ h) &* 277803737
        h = (h >> 22) ^ h
        return Float(h % 10000) / 10000
    }
}
