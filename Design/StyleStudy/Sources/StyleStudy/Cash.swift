import SwiftUI

/// 示意钞票：圆角矩形、面额数字、一圈几何花纹。不参照任何国家的真钞。
struct NoteView: View {
    var look: Look
    var gone = false
    var value = "20"
    var size = CGSize(width: 264, height: 132)

    /// 票面中间两条交织的波浪线，纯装饰。
    private var wave: Path {
        var p = Path()
        for phase in [0.0, Double.pi] {
            for k in 0...120 {
                let t = Double(k) / 120
                let pt = CGPoint(x: 62 + t * (size.width - 124), y: 16 + 4.5 * sin(t * 10 * .pi + phase))
                if k == 0 { p.move(to: pt) } else { p.addLine(to: pt) }
            }
        }
        return p
    }

    var body: some View {
        let green = Tone(light: Color(0xCFE8D6), base: Color(0xA9D3B8), dark: Color(0x3F7A59))
        let frame = rounded(CGRect(origin: .zero, size: size), 12)
        let mark = look == .line ? inkColor : Color(0x2F6B4B)
        ZStack(alignment: .topLeading) {
            if gone {
                // 只留露出来的那一条，叠在一起才不会越来越深。
                Vacant(path: frame.intersection(Path(CGRect(x: -1, y: -1, width: size.width + 2, height: 26))), look: look)
            } else {
                if look == .line { frame.fill(.white) }
                Inked(path: frame, tone: green, look: look, lift: 0.5)
                if look == .flat { frame.stroke(Color(0x7DB694), lineWidth: 1.5) }
                wave.stroke(mark.opacity(0.4), style: StrokeStyle(lineWidth: 1.3, lineCap: .round))
                Text(value).font(look.numeral(19)).foregroundStyle(mark).position(x: 27, y: 18)
                Text(value).font(look.numeral(19)).foregroundStyle(mark).position(x: size.width - 27, y: 18)
            }
        }
        .frame(width: size.width, height: size.height, alignment: .topLeading)
    }
}

struct WalletView: View {
    var look: Look
    var count = 9
    var gone = 3

    var body: some View {
        let leather = Tone(light: Color(0xB98560), base: Color(0x97623F), dark: Color(0x4C2B16))
        let step: CGFloat = 27
        let pocketTop = CGFloat(count) * step + 6
        let pocket = rounded(CGRect(x: 0, y: pocketTop, width: 304, height: 116), 24)
        ZStack(alignment: .topLeading) {
            Inked(path: rounded(CGRect(x: 5, y: pocketTop - 26, width: 294, height: 120), 22),
                  tone: Tone(light: Color(0x8A5A3A), base: Color(0x74472B), dark: Color(0x3A1F0F)), look: look, lift: 0.4)
            ForEach(0..<count, id: \.self) { i in
                NoteView(look: look, gone: i < gone).offset(x: 20, y: CGFloat(i) * step)
            }
            if look == .line { pocket.fill(Color(0xFBF3E8)) }
            Inked(path: pocket, tone: leather, look: look, lift: 1.4)
            rounded(CGRect(x: 10, y: pocketTop + 10, width: 284, height: 96), 16)
                .stroke(look == .line ? inkColor.opacity(0.5) : Color(0xE6C3A2).opacity(0.55), style: StrokeStyle(lineWidth: 1.3, lineCap: .round, dash: [6, 5]))
        }
        .frame(width: 304, height: pocketTop + 116, alignment: .topLeading)
    }
}

/// 打开门的保险柜。
struct SafeView: View {
    var look: Look
    var bundles = 8

    private var quad: Path {
        var p = Path()
        p.move(to: CGPoint(x: 246, y: 14))
        p.addLine(to: CGPoint(x: 330, y: -8))
        p.addLine(to: CGPoint(x: 330, y: 262))
        p.addLine(to: CGPoint(x: 246, y: 236))
        p.closeSubpath()
        return p.union(p.strokedPath(StrokeStyle(lineWidth: 10, lineJoin: .round)))
    }

    var body: some View {
        let steel = Tone(light: Color(0x8E9BA8), base: Color(0x6C7A89), dark: Color(0x27313B))
        let door = Tone(light: Color(0xA3AFBB), base: Color(0x7F8D9B), dark: Color(0x2F3A45))
        let hole = rounded(CGRect(x: 20, y: 20, width: 210, height: 210), 14)
        ZStack(alignment: .topLeading) {
            ForEach([34.0, 188.0], id: \.self) { x in
                Inked(path: rounded(CGRect(x: x, y: 240, width: 28, height: 26), 7), tone: steel, look: look, lift: 0.4)
            }
            if look == .line { rounded(CGRect(x: 0, y: 0, width: 250, height: 250), 26).fill(.white) }
            Inked(path: rounded(CGRect(x: 0, y: 0, width: 250, height: 250), 26), tone: steel, look: look, lift: 1.6)
            hole.fill(look == .line ? Color(0xF2F4F5) : Color(0x2B343D))
            if look == .line { hole.stroke(inkColor, lineWidth: 1.4) }
            rounded(CGRect(x: 20, y: 122, width: 210, height: 7), 2).fill(look == .line ? inkColor.opacity(0.75) : Color(0x55626F))
            ForEach(0..<bundles, id: \.self) { i in
                let shelf: CGFloat = i < 5 ? 221 : 116
                let col = i < 5 ? i % 2 : (i - 5) % 2
                let layer = i < 5 ? i / 2 : (i - 5) / 2
                BundleView(look: look).offset(x: 32 + CGFloat(col) * 98, y: shelf - 26 - CGFloat(layer) * 28)
            }
            if look == .line { quad.fill(.white) }
            Inked(path: quad, tone: door, look: look, lift: 1.2)
            let dial = Path(ellipseIn: CGRect(x: 274, y: 100, width: 30, height: 48))
            Inked(path: dial, tone: Tone(light: Color(0xF2E2B8), base: Color(0xDDC07C), dark: Color(0x7C6020)), look: look, lift: 0.5)
            Path(ellipseIn: CGRect(x: 284, y: 116, width: 10, height: 16)).fill(look == .line ? inkColor : Color(0x8E6F2C))
        }
        .frame(width: 340, height: 270, alignment: .topLeading)
    }
}

struct BundleView: View {
    var look: Look

    var body: some View {
        let green = Tone(light: Color(0xCFE8D6), base: Color(0xA9D3B8), dark: Color(0x2E5E45))
        let block = rounded(CGRect(x: 0, y: 0, width: 90, height: 25), 5)
        ZStack(alignment: .topLeading) {
            if look == .line { block.fill(.white) }
            Inked(path: block, tone: green, look: look, lift: 0.3, lineWidth: 1.3)
            if look == .flat { block.stroke(Color(0x6FA886), lineWidth: 1) }
            Rectangle().fill(look == .line ? Color(0xF3D9A8) : Color(0xFFF6E2)).frame(width: 18, height: 25).offset(x: 36)
            if look == .line { Rectangle().stroke(inkColor, lineWidth: 1).frame(width: 18, height: 25).offset(x: 36) }
        }
        .frame(width: 90, height: 25, alignment: .topLeading)
    }
}

/// 今天画面底部露出的保险柜顶边。
struct SafeTopView: View {
    var look: Look

    var body: some View {
        let steel = Tone(light: Color(0x8E9BA8), base: Color(0x6C7A89), dark: Color(0x27313B))
        ZStack(alignment: .topLeading) {
            Inked(path: rounded(CGRect(x: 0, y: 0, width: 250, height: 250), 26), tone: steel, look: look, lift: 1)
            rounded(CGRect(x: 20, y: 20, width: 210, height: 210), 14)
                .stroke(look == .line ? inkColor : Color(0x27313B).opacity(0.45), lineWidth: 1.6)
        }
        .frame(width: 250, height: 250, alignment: .topLeading)
    }
}
