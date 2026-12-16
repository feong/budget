import SwiftUI

struct SheepView: View {
    var look: Look
    var gone = false
    var size: CGFloat = 67

    private var wool: Path {
        // 一圈小圆合成一朵云。
        let c = CGPoint(x: size * 0.46, y: size * 0.42)
        var p = Path(ellipseIn: CGRect(x: c.x - size * 0.33, y: c.y - size * 0.23, width: size * 0.66, height: size * 0.46))
        for k in 0..<9 {
            let a = Double(k) / 9 * 2 * .pi
            p = p.union(circle(CGPoint(x: c.x + cos(a) * size * 0.30, y: c.y + sin(a) * size * 0.20), size * 0.135))
        }
        return p
    }

    private var head: Path {
        Path(ellipseIn: CGRect(x: size * 0.72, y: size * 0.24, width: size * 0.25, height: size * 0.31))
            .rotation(.degrees(-16), anchor: .center).path(in: CGRect(x: 0, y: 0, width: size, height: size * 0.9))
    }

    private var ear: Path {
        Path(ellipseIn: CGRect(x: size * 0.665, y: size * 0.27, width: size * 0.16, height: size * 0.085))
    }

    private var legs: Path {
        var p = Path()
        for x in [0.27, 0.37, 0.56, 0.66] {
            p.addPath(rounded(CGRect(x: size * x - size * 0.028, y: size * 0.60, width: size * 0.056, height: size * 0.24), size * 0.028))
        }
        return p
    }

    var body: some View {
        let cream = Tone(light: .white, base: Color(0xF3EDE3), dark: Color(0x9C8F7C))
        let face = Tone(light: Color(0x5A5560), base: Color(0x45414C), dark: Color(0x1E1B24))
        ZStack(alignment: .topLeading) {
            if gone {
                Vacant(path: legs.union(wool).union(head), look: look)
            } else if look == .line {
                legs.fill(inkColor)
                Inked(path: wool, tone: Tone(light: Color(0xFFF6E4), base: .white, dark: .gray), look: look)
                wool.fill(.white.opacity(0.35))
                head.fill(inkColor)
                ear.fill(inkColor)
            } else {
                legs.fill(face.base)
                Inked(path: wool, tone: cream, look: look, lift: 0.5)
                Inked(path: head, tone: face, look: look, lift: 0.2)
                ear.fill(look == .soft ? Color(0x6B6572) : Color(0x5E5966))
                circle(CGPoint(x: size * 0.885, y: size * 0.375), size * 0.018).fill(.white)
            }
        }
        .frame(width: size, height: size * 0.9, alignment: .topLeading)
    }
}

struct FlockView: View {
    var look: Look
    var count = 9
    var gone: Set<Int> = []

    var body: some View {
        VStack(alignment: .leading, spacing: 26) {
            ForEach(0..<((count + 4) / 5), id: \.self) { row in
                HStack(spacing: 3) {
                    ForEach(row * 5..<min(count, row * 5 + 5), id: \.self) { i in
                        SheepView(look: look, gone: gone.contains(i)).offset(y: i % 2 == 0 ? 0 : 7)
                    }
                }
            }
        }
    }
}

struct FenceView: View {
    var look: Look
    var width: CGFloat = 393

    var body: some View {
        let wood = Tone(light: Color(0xE9C9A0), base: Color(0xD3A873), dark: Color(0x84582A))
        ZStack(alignment: .topLeading) {
            ForEach([26.0, 58.0], id: \.self) { y in
                Inked(path: rounded(CGRect(x: -12, y: y, width: width + 24, height: 13), 5), tone: wood, look: look, lift: 0.4)
            }
            ForEach(0..<7, id: \.self) { i in
                if look == .line {
                    rounded(CGRect(x: 14 + CGFloat(i) * 58, y: 4, width: 20, height: 140), 7).fill(Color(0xF7EBDA))
                }
                Inked(path: rounded(CGRect(x: 14 + CGFloat(i) * 58, y: 4, width: 17, height: 140), 7), tone: wood, look: look, lift: 0.5)
            }
        }
        .frame(width: width, height: 130, alignment: .topLeading)
    }
}
