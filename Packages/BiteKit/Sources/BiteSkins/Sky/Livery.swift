import Foundation

/// 球伞的花样：一圈 24 瓣，从口到顶 16 排，哪一块是什么颜色。照着真的热气球画的几种老花样：竖条、方格、锯齿、螺旋。
enum Livery {
    static let gores = 24, rows = 16, count = 12

    private static let red: UInt32 = 0xDB3F35, cream: UInt32 = 0xFFF3DE, navy: UInt32 = 0x233F73, gold: UInt32 = 0xF4B22E, teal: UInt32 = 0x2A9A97,
                       sky: UInt32 = 0x58ACE0, pink: UInt32 = 0xF29BB2, plum: UInt32 = 0x7B3A73, orange: UInt32 = 0xF0752B, green: UInt32 = 0x5E9E4A

    /// 第 `look` 种，第 `gore` 瓣、从口往上第 `row` 排的颜色。
    static func color(_ look: Int, gore: Int, row: Int) -> UInt32 {
        let zig = abs(gore % 8 - 4)
        switch look % count {
        case 0: return row >= 14 || row == 3 ? navy : (gore / 3) % 2 == 0 ? red : cream
        case 1: return row <= 3 ? navy : (gore / 2) % 3 == 0 ? cream : sky
        case 2: return [red, orange, gold, green, sky, plum][((gore + row) / 2) % 6]
        case 3:
            let step = row + zig
            return (9...14).contains(step) ? (step % 3 == 0 ? red : cream) : row >= 14 ? red : gold
        case 4: return row >= 14 || row <= 2 ? teal : (gore / 2 + row / 2) % 2 == 0 ? teal : cream
        case 5: return row >= 14 ? plum : [plum, cream, pink][(gore % 6) / 2]
        case 6: return [plum, red, orange, gold, cream, cream][min(max((row + zig - 1) / 3, 0), 5)]
        case 7:
            let step = (row + zig) % 7
            return step < 2 ? red : step == 3 ? sky : cream
        case 8: return (7...9).contains(row) ? gold : (gore / 2) % 2 == 0 ? navy : cream
        case 9: return [green, gold, cream][((gore + row) / 3) % 3]
        case 10: return row >= 13 ? cream : (gore / 4) % 2 == 0 ? orange : gold
        default: return [plum, pink, cream, pink][((gore + 24 - row) / 2) % 4]
        }
    }

    /// 洗一遍牌：一天的几只花样都不一样。
    static func deal(_ dice: inout Dice) -> [Int] {
        var looks = Array(0..<count)
        for last in stride(from: count - 1, to: 0, by: -1) { looks.swapAt(last, Int(dice.next() * Double(last + 1))) }
        return looks
    }
}
