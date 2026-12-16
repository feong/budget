import SwiftUI

/// 三种候选画法。同一组形状，只换上色方式，方便直接比较。
enum Look: String, CaseIterable {
    case soft, flat, line

    var title: String {
        switch self {
        case .soft: "A 柔和光影"
        case .flat: "B 极简几何"
        case .line: "C 细线描边"
        }
    }

    func numeral(_ size: CGFloat) -> Font {
        switch self {
        case .soft: .system(size: size, weight: .semibold, design: .rounded)
        case .flat: .system(size: size, weight: .heavy, design: .default)
        case .line: .system(size: size, weight: .regular, design: .serif)
        }
    }
}

extension Color {
    init(_ hex: UInt32) {
        self.init(.sRGB, red: Double(hex >> 16 & 255) / 255, green: Double(hex >> 8 & 255) / 255, blue: Double(hex & 255) / 255)
    }
}

struct Tone {
    var light: Color
    var base: Color
    var dark: Color
}

let inkColor = Color(0x2E2A27)

/// 按画法给一个形状上色。
struct Inked: View {
    var path: Path
    var tone: Tone
    var look: Look
    var lift: CGFloat = 1
    var lineWidth: CGFloat = 1.6

    var body: some View {
        switch look {
        case .soft:
            path.fill(
                LinearGradient(colors: [tone.light, tone.base], startPoint: .top, endPoint: .bottom)
                    .shadow(.inner(color: .white.opacity(0.55), radius: 2.5, x: 0, y: 2))
                    .shadow(.inner(color: tone.dark.opacity(0.4), radius: 5, x: 0, y: -3))
                    .shadow(.drop(color: tone.dark.opacity(0.28 * lift), radius: 7 * lift, x: 0, y: 5 * lift))
            )
        case .flat:
            path.fill(tone.base)
        case .line:
            ZStack {
                path.fill(tone.light).offset(x: 3, y: 3)
                path.stroke(inkColor, style: StrokeStyle(lineWidth: lineWidth, lineCap: .round, lineJoin: .round))
            }
        }
    }
}

/// 花掉后留下的浅浅空位。
struct Vacant: View {
    var path: Path
    var look: Look
    var tint: Color = inkColor

    var body: some View {
        switch look {
        case .soft: path.fill(tint.opacity(0.07).shadow(.inner(color: tint.opacity(0.18), radius: 3, y: 1.5)))
        case .flat: path.fill(tint.opacity(0.08))
        case .line: path.stroke(tint.opacity(0.35), style: StrokeStyle(lineWidth: 1.2, lineCap: .round, dash: [3, 5]))
        }
    }
}

func circle(_ c: CGPoint, _ r: CGFloat) -> Path {
    Path(ellipseIn: CGRect(x: c.x - r, y: c.y - r, width: 2 * r, height: 2 * r))
}

func rounded(_ r: CGRect, _ radius: CGFloat) -> Path {
    Path(roundedRect: r, cornerRadius: radius, style: .continuous)
}
