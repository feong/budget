import BiteCore
import SwiftUI

/// 一天一个钱包，一份是一张钞票，错开叠放，每张露出上面一截。花掉时从钱包里抽走。
///
/// 钞票是自己设计的示意图案：圆角矩形、波浪线、圆形徽记，不写面额，不参照任何国家的真钞。
struct CashSkin: Skin {
    let id = SkinID.cash
    let store = StoreKind.safe
    let palette = Palette(backdrop: 0xF4F7F2, dark: 0x131815, accent: paper)

    static let paper = Tone(0xD3EBDA, 0xA9D3B8, 0x3F7A59)
    static let mark = Color(hex: 0x2F6B4B)
    private static let leather = Tone(0xB98560, 0x97623F, 0x4C2B16)
    private static let lining = Tone(0x8A5A3A, 0x74472B, 0x3A1F0F)

    private let side: CGFloat = 340
    static let noteSize = CGSize(width: 236, height: 118)
    /// 最后一张露出口袋的高度。
    private let strip: CGFloat = 30
    private let pocketHeight: CGFloat = 112

    /// 相邻两张错开的高度：张数少时宽松，十张也能放下。
    private func step(_ count: Int) -> CGFloat {
        count > 1 ? min(40, (336 - strip - pocketHeight) / CGFloat(count - 1)) : 0
    }

    private func top(_ count: Int) -> CGFloat {
        (side - (CGFloat(count - 1) * step(count) + strip + pocketHeight)) / 2
    }

    private func pocketTop(_ count: Int) -> CGFloat {
        top(count) + CGFloat(count - 1) * step(count) + strip
    }

    /// 第几张的左上角。单双张左右错开一点。
    private func corner(_ index: Int, _ count: Int) -> CGPoint {
        CGPoint(x: (side - Self.noteSize.width) / 2 + (index % 2 == 0 ? -5 : 5),
                y: top(count) + CGFloat(index) * step(count))
    }

    /// 这一张露在外面的高度：被下一张或口袋挡住之前的那一截。
    private func shown(_ index: Int, _ count: Int) -> CGFloat {
        index == count - 1 ? strip : step(count)
    }

    func spots(count: Int) -> [CGPoint] {
        (0..<count).map { index in
            let origin = corner(index, count)
            return CGPoint(x: origin.x + Self.noteSize.width / 2, y: origin.y + shown(index, count) / 2)
        }
    }

    func reach(count: Int) -> CGFloat { min(step(count) > 0 ? step(count) : strip, strip) * 0.5 }
    /// 露在口袋外面的钞票都算，钱包外面和口袋不算。
    func grabs(_ point: CGPoint, count: Int) -> Bool {
        let left = (side - Self.noteSize.width) / 2 - 5
        return point.x >= left && point.x <= left + Self.noteSize.width + 10
            && point.y >= top(count) && point.y <= pocketTop(count)
    }

    @ViewBuilder func piece(_ index: Int, of count: Int) -> some View {
        Self.banknote(at: corner(index, count), size: Self.noteSize)
    }

    func hole(_ index: Int, of count: Int, scheme: ColorScheme) -> some View {
        // 只留露出来的那一截，叠在一起才不会越来越深。
        let origin = corner(index, count)
        let frame = Path.rounded(origin.x, origin.y, Self.noteSize.width, Self.noteSize.height, 12)
        let visible = Path(CGRect(x: origin.x - 1, y: origin.y - 1, width: Self.noteSize.width + 2, height: shown(index, count) + 1))
        return Hollow(frame.intersection(visible), tint: Self.leather.dark)
    }

    /// 钱包里面的衬里，从口袋上沿往上露出一截。
    func back(count: Int, scheme: ColorScheme) -> some View {
        let pocket = pocketTop(count)
        return Soft(.rounded(42, pocket - 34, 256, pocketHeight + 34, 22), Self.lining, lift: 0.4)
    }

    /// 钱包的口袋，挡住每张钞票的下半截。
    @ViewBuilder func front(count: Int, scheme: ColorScheme) -> some View {
        let pocket = pocketTop(count)
        ZStack {
            Soft(.rounded(36, pocket, 268, pocketHeight, 24), Self.leather, lift: 1.4)
            Path.rounded(46, pocket + 10, 248, pocketHeight - 20, 16)
                .stroke(Color(hex: 0xE6C3A2).opacity(0.55), style: StrokeStyle(lineWidth: 1.3, lineCap: .round, dash: [6, 5]))
        }
    }

    /// 一张示意钞票。`origin` 是左上角。
    @ViewBuilder static func banknote(at origin: CGPoint, size: CGSize) -> some View {
        let unit = size.width / 236
        let frame = Path.rounded(origin.x, origin.y, size.width, size.height, 12 * unit)
        ZStack {
            Soft(frame, paper, lift: 0.5)
            wave(origin, size).stroke(mark.opacity(0.35), style: StrokeStyle(lineWidth: 1.3 * unit, lineCap: .round))
            Path.circle(CGPoint(x: origin.x + 24 * unit, y: origin.y + 16 * unit), 7 * unit).fill(mark.opacity(0.55))
            Path.circle(CGPoint(x: origin.x + size.width - 24 * unit, y: origin.y + 16 * unit), 7 * unit).fill(mark.opacity(0.55))
            Path.circle(CGPoint(x: origin.x + size.width / 2, y: origin.y + size.height * 0.58), 22 * unit)
                .stroke(mark.opacity(0.4), lineWidth: 1.6 * unit)
        }
    }

    /// 票面上沿两条交织的波浪线，纯装饰。
    private static func wave(_ origin: CGPoint, _ size: CGSize) -> Path {
        let unit = size.width / 236
        var path = Path()
        for phase in [0.0, Double.pi] {
            for k in 0...80 {
                let t = Double(k) / 80
                let point = CGPoint(x: origin.x + 44 * unit + t * (size.width - 88 * unit),
                                    y: origin.y + 16 * unit + 4 * unit * sin(t * 8 * .pi + phase))
                if k == 0 { path.move(to: point) } else { path.addLine(to: point) }
            }
        }
        return path
    }

    func token(size: CGFloat) -> some View {
        Self.banknote(at: CGPoint(x: size * 0.04, y: size * 0.27), size: CGSize(width: size * 0.92, height: size * 0.46))
            .frame(width: size, height: size)
    }

    func lift(_ index: Int, of count: Int) -> CGSize { CGSize(width: 0, height: -10) }

    /// 往上抽出钱包。
    func exit(_ index: Int, of count: Int) -> Exit {
        Exit(offset: CGSize(width: index % 2 == 0 ? -8 : 8, height: -(corner(index, count).y + 150)),
             turn: .degrees(index % 2 == 0 ? -4 : 4))
    }
}
