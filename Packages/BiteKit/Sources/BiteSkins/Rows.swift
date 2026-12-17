import SwiftUI

/// 五个一排，像小朋友数数那样五个五个地摆。
///
/// 只有一排时居中；多于一排时每排从左边起，第二排对着第一排，一眼就能数出"五个加几个"。
struct Rows: Sendable {
    static let perRow = 5

    /// 相邻两个中心的横向、纵向间距。
    var pitch: CGSize
    /// 整组的中心。画布边长是 `Board.side`（340）。
    var center = CGPoint(x: 170, y: 170)

    func spots(count: Int) -> [CGPoint] {
        let rows = Self.rows(count)
        let across = rows > 1 ? Self.perRow : count
        return (0..<count).map { index in
            let row = index / Self.perRow, column = index % Self.perRow
            return CGPoint(x: center.x + (CGFloat(column) - CGFloat(across - 1) / 2) * pitch.width,
                           y: center.y + (CGFloat(row) - CGFloat(rows - 1) / 2) * pitch.height)
        }
    }

    /// 刚好把所有中心围住、再往外留出 `margin` 的方框，用来画垫在下面的盘子、草地。
    func bounds(count: Int, margin: CGSize) -> CGRect {
        let rows = Self.rows(max(count, 1))
        let across = rows > 1 ? Self.perRow : max(count, 1)
        let width = CGFloat(across - 1) * pitch.width + margin.width * 2
        let height = CGFloat(rows - 1) * pitch.height + margin.height * 2
        return CGRect(x: center.x - width / 2, y: center.y - height / 2, width: width, height: height)
    }

    static func rows(_ count: Int) -> Int { (count + perRow - 1) / perRow }
}
