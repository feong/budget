import SwiftUI

/// 一排排摆，每排居中；上下两排差一份的正好错开，像水果店里码水果。不管几份都摆满差不多大的一块地方，份数少的每一份画得大些。
struct Rows: Sendable {
    /// 一种份数怎么摆。
    struct Setting: Sendable {
        /// 从上到下，每排几份。
        var rows: [Int]
        /// 一份画成原来的几倍。
        var scale: CGFloat
        /// 同一排相邻两份、上下两排，中心隔多远。
        var across: CGFloat, down: CGFloat
    }

    /// 3 到 10 份各一种（`Board.row`）。
    var settings: [Setting]
    /// 整组的中心。画布边长是 `Board.side`（340）。
    var center: CGPoint

    func scale(count: Int) -> CGFloat { settings[Board.row(count)].scale }

    /// 从左到右、从上到下，每一份的中心。
    func spots(count: Int) -> [CGPoint] {
        let setting = settings[Board.row(count)]
        var spots: [CGPoint] = [], y = center.y - CGFloat(setting.rows.count - 1) / 2 * setting.down
        for wide in setting.rows {
            let left = center.x - CGFloat(wide - 1) / 2 * setting.across
            spots += (0..<wide).map { CGPoint(x: left + CGFloat($0) * setting.across, y: y) }
            y += setting.down
        }
        return Array(spots.prefix(max(count, 0)))
    }
}
