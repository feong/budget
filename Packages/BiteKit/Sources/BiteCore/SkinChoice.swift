import Foundation

public enum SkinID: String, CaseIterable, Codable, Sendable {
    case orange, blueberry, strawberry, pomegranate, sheep, cash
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

    private static func dailySkin(on day: Day) -> SkinID {
        let all = SkinID.allCases
        let round = Int((Double(day.number) / Double(all.count)).rounded(.down))
        var order = shuffled(round)
        // 每轮把全部皮肤各用一次。和上一轮末尾撞了就把前两个对调；这不会改变本轮末尾，所以不会连锁。
        if order.first == shuffled(round - 1).last { order.swapAt(0, 1) }
        return order[day.number - round * all.count]
    }

    private static func shuffled(_ round: Int) -> [SkinID] {
        var random = SplitMix(state: UInt64(bitPattern: Int64(round)) &* 0x9E37_79B9_7F4A_7C15)
        return SkinID.allCases.shuffled(using: &random)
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
