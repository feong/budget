import SwiftUI

public extension Color {
    init(hex: UInt32) {
        self.init(.sRGB, red: Double(hex >> 16 & 255) / 255, green: Double(hex >> 8 & 255) / 255, blue: Double(hex & 255) / 255)
    }
}

/// 一种材质的三个深浅：受光面、本色、暗部（也用来染影子）。
public struct Tone: Sendable {
    public var light: Color
    public var base: Color
    public var dark: Color

    public init(_ light: UInt32, _ base: UInt32, _ dark: UInt32) {
        self.light = Color(hex: light)
        self.base = Color(hex: base)
        self.dark = Color(hex: dark)
    }
}

/// 全部画面共用的柔和光影：上方来光，边缘一线高光，底部微暗，身下有染色的影子。
public struct Soft: View {
    var path: Path
    var tone: Tone
    var lift: CGFloat

    @Environment(\.colorScheme) private var scheme

    /// `lift` 是离开桌面的高度，0 表示没有影子。
    nonisolated public init(_ path: Path, _ tone: Tone, lift: CGFloat = 1) {
        self.path = path
        self.tone = tone
        self.lift = lift
    }

    /// 深色背景上，染色的影子会像在发光，所以换成黑色。
    private var shade: Color {
        guard lift > 0 else { return .clear }
        return scheme == .dark ? .black.opacity(0.4) : tone.dark.opacity(0.28)
    }

    public var body: some View {
        path.fill(
            LinearGradient(colors: [tone.light, tone.base], startPoint: .top, endPoint: .bottom)
                .shadow(.inner(color: .white.opacity(0.55), radius: 2.5, x: 0, y: 2))
                .shadow(.inner(color: tone.dark.opacity(0.4), radius: 5, x: 0, y: -3))
                .shadow(.drop(color: shade, radius: 7 * lift, x: 0, y: 5 * lift))
        )
    }
}

/// 花掉后留下的浅浅空位。
public struct Hollow: View {
    var path: Path
    var tint: Color

    nonisolated public init(_ path: Path, tint: Color) {
        self.path = path
        self.tint = tint
    }

    public var body: some View {
        path.fill(tint.opacity(0.09).shadow(.inner(color: tint.opacity(0.22), radius: 3, y: 1.5)))
    }
}

public extension Path {
    static func circle(_ center: CGPoint, _ radius: CGFloat) -> Path {
        Path(ellipseIn: CGRect(x: center.x - radius, y: center.y - radius, width: radius * 2, height: radius * 2))
    }

    static func rounded(_ x: CGFloat, _ y: CGFloat, _ width: CGFloat, _ height: CGFloat, _ radius: CGFloat) -> Path {
        Path(roundedRect: CGRect(x: x, y: y, width: width, height: height), cornerRadius: radius, style: .continuous)
    }

    /// 用圆角描边把尖角撑圆，同时向外长出 `radius`。
    func puffed(_ radius: CGFloat) -> Path {
        union(strokedPath(StrokeStyle(lineWidth: radius * 2, lineCap: .round, lineJoin: .round)))
    }
}
