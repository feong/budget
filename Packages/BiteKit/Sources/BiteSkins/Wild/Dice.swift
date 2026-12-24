/// 定好种子的骰子（SplitMix64）：同一个种子每次掷出来都一样，测试才稳。水里的鱼、草地上的羊接着做什么都用它。
struct Dice {
    var state: UInt64

    /// 0 到 1，不含 1。
    mutating func next() -> Double {
        state &+= 0x9E37_79B9_7F4A_7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
        z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
        return Double((z ^ (z >> 31)) >> 11) / Double(1 << 53)
    }

    mutating func between(_ low: Double, _ high: Double) -> Double { low + (high - low) * next() }
}
