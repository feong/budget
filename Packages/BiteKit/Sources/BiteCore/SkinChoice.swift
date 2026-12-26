import Foundation

/// 按给人挑时的先后排（第一次设置、换样子都用它）：默认的橘子打头，接着是整块屏幕会动的锦鲤，往后颜色、种类都和挨着的错开。
/// 换先后不影响「每天随机」，那边有自己的一份（`SkinChoice.eras`）。
public enum SkinID: String, CaseIterable, Codable, Sendable {
    case orange, koi, flower, balloon, chocolate, capybara, strawberry, sheep, blueberry, crab, cash, penguin, pomegranate, jellyfish, piggy, hedgehog
}

/// 固定一种皮肤，或者每天随机一种。
public enum SkinChoice: Hashable, Sendable {
    case fixed(SkinID)
    case daily

    /// 只由日期决定，所以 App、小组件和锁屏同一天看到的一样；相邻两天不重复。
    public func skin(on day: Day) -> SkinID {
        switch self {
        case .fixed(let id): id
        case .daily: Self.dailySkin(on: day)
        }
    }

    /// 哪天起有哪几种一起轮。以后再加新的，就在后面添一行，从加进来的第二天起：
    /// 之前的日子照当时有的几种排，看过的每一天都不变样。
    private static let eras: [(from: Day, skins: [SkinID])] = {
        let first: [SkinID] = [.orange, .blueberry, .strawberry, .pomegranate, .sheep, .cash]
        let second = first + [.flower, .koi, .chocolate]
        let third = second + [.balloon, .penguin, .jellyfish]
        let fourth = third + [.crab, .capybara, .hedgehog]
        return [(Day(number: 0), first), (Day(2026, 12, 24), second), (Day(2026, 12, 25), third), (Day(2026, 12, 26), fourth), (Day(2026, 12, 30), fourth + [.piggy])]
    }()

    private static func dailySkin(on day: Day) -> SkinID {
        let era = eras.lastIndex { $0.from <= day } ?? 0
        let (from, skins) = eras[era], index = day.number - from.number
        let round = Int((Double(index) / Double(skins.count)).rounded(.down))
        var order = shuffled(skins, round)
        // 每轮把全部皮肤各用一次。和上一轮末尾（新加了皮肤的头一轮，是前一天的那种）撞了就把前两个对调；
        // 这不会改变本轮末尾，所以不会连锁。
        let before = era > 0 && round == 0 ? dailySkin(on: from - 1) : shuffled(skins, round - 1).last
        if order.first == before { order.swapAt(0, 1) }
        return order[index - round * skins.count]
    }

    private static func shuffled(_ skins: [SkinID], _ round: Int) -> [SkinID] {
        var random = SplitMix(state: UInt64(bitPattern: Int64(round)) &* 0x9E37_79B9_7F4A_7C15)
        return skins.shuffled(using: &random)
    }
}

extension SkinChoice: Codable {
    public init(from decoder: any Decoder) throws {
        let name = try decoder.singleValueContainer().decode(String.self)
        // 认不出的名字（比如来自更新的版本）退回橘子，不让整个账本读不出来。
        self = name == "daily" ? .daily : .fixed(SkinID(rawValue: name) ?? .orange)
    }

    public func encode(to encoder: any Encoder) throws {
        var container = encoder.singleValueContainer()
        switch self {
        case .daily: try container.encode("daily")
        case .fixed(let id): try container.encode(id.rawValue)
        }
    }
}

struct SplitMix: RandomNumberGenerator {
    var state: UInt64

    mutating func next() -> UInt64 {
        state &+= 0x9E37_79B9_7F4A_7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
        z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
        return z ^ (z >> 31)
    }
}
