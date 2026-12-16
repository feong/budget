import SwiftUI

struct OrangeView: View {
    var look: Look
    var count = 9
    var gone: Set<Int> = []
    var radius: CGFloat = 138

    private var center: CGPoint { CGPoint(x: radius + 20, y: radius + 20) }

    private func wedge(_ i: Int) -> Path {
        let step = 2 * Double.pi / Double(count)
        let mid = -Double.pi / 2 + (Double(i) + 0.5) * step
        let half = step / 2
        let outer = radius * 0.80, corner = radius * 0.085
        // 先画内缩的尖角，再用圆角描边扩出去，得到圆润的瓣。
        let gap = corner + radius * 0.022
        let apex = gap / sin(half)
        var p = Path()
        let tip = CGPoint(x: center.x + cos(mid) * apex, y: center.y + sin(mid) * apex)
        p.move(to: tip)
        let edge = half - asin(gap / outer)
        p.addArc(center: center, radius: outer, startAngle: .radians(mid - edge), endAngle: .radians(mid + edge), clockwise: false)
        p.closeSubpath()
        return p.union(p.strokedPath(StrokeStyle(lineWidth: corner * 2, lineCap: .round, lineJoin: .round)))
    }

    private func pulp(_ i: Int) -> Path {
        let step = 2 * Double.pi / Double(count)
        let mid = -Double.pi / 2 + (Double(i) + 0.5) * step
        var p = Path()
        for (k, t) in [-0.24, 0.02, 0.26].enumerated() {
            let a = mid + t * step
            let r0 = radius * [0.50, 0.40, 0.54][k], r1 = radius * [0.72, 0.66, 0.70][k]
            p.move(to: CGPoint(x: center.x + cos(a) * r0, y: center.y + sin(a) * r0))
            p.addLine(to: CGPoint(x: center.x + cos(a) * r1, y: center.y + sin(a) * r1))
        }
        return p
    }

    var body: some View {
        let peel = Tone(light: Color(0xFFB65C), base: Color(0xF58A1F), dark: Color(0xB4560A))
        let flesh = Tone(light: Color(0xFFC169), base: Color(0xFF9A2E), dark: Color(0xD96A0B))
        ZStack {
            Inked(path: circle(center, radius), tone: peel, look: look, lift: 1.6)
            if look != .line {
                circle(center, radius * 0.925).fill(Color(0xFFF1DC))
            } else {
                circle(center, radius * 0.925).fill(Color(0xFFFBF3))
                circle(center, radius * 0.925).stroke(inkColor.opacity(0.8), lineWidth: 1.2)
            }
            ForEach(0..<count, id: \.self) { i in
                if gone.contains(i) {
                    Vacant(path: wedge(i), look: look, tint: Color(0xB4560A))
                } else {
                    Inked(path: wedge(i), tone: flesh, look: look, lift: 0.35)
                    pulp(i).stroke(look == .line ? inkColor.opacity(0.45) : .white.opacity(look == .soft ? 0.42 : 0.5),
                                   style: StrokeStyle(lineWidth: look == .line ? 1.1 : 3, lineCap: .round))
                }
            }
        }
        .frame(width: center.x * 2, height: center.y * 2)
    }
}

/// 玻璃罐。露出一截时只看得到盖子和罐肩。
struct JarView: View {
    var look: Look
    var width: CGFloat = 220

    var body: some View {
        let lid = Tone(light: Color(0xF7E3C4), base: Color(0xE6C693), dark: Color(0x9A7440))
        let glass = Tone(light: .white.opacity(0.9), base: Color(0xE9F1F1).opacity(0.85), dark: Color(0x7F9C9C))
        let body = rounded(CGRect(x: 0, y: 30, width: width, height: 240), 44)
        ZStack(alignment: .topLeading) {
            Inked(path: body, tone: glass, look: look, lift: 0.8)
            if look == .flat { body.stroke(Color(0xC9DADA), lineWidth: 2) }
            Inked(path: rounded(CGRect(x: width * 0.12, y: 0, width: width * 0.76, height: 36), 11), tone: lid, look: look, lift: 0.5)
            if look == .soft {
                rounded(CGRect(x: 20, y: 58, width: 9, height: 90), 5).fill(.white.opacity(0.9))
            }
        }
        .frame(width: width, height: 270, alignment: .topLeading)
    }
}
