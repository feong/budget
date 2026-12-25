import BiteCore
import BiteSkins
import CoreGraphics
import Foundation
import ImageIO
import SwiftUI
import UniformTypeIdentifiers

/// App 图标，每种皮肤一款，橘子的是默认那款。由 `Design/AppIcon/make_icon.py` 调用，它再转成着色版、摆进 Assets.xcassets。
///
/// 和 App 里是同一样东西：一份份的几种，都少了右上角那一份；钞票是整个皮夹铺满图标，插着三张；猪猪储蓄罐是一张瓷的猪脸铺满图标，正投进一枚金币；整块屏幕会动的几种，是镜头凑近了拍 App 里的那片地方。
/// 主屏上只有手指头大，所以一款只有一样东西，占满整块。
@MainActor final class Icons {
    /// 一款画三张：白天、夜里，还有一张只有东西、底下全黑的，转成着色版用。
    enum Light: String, CaseIterable { case day = "", night = "-Dark", alone = "-Alone" }

    private static let side = 1024.0
    private let stage: Stage, paint: Painters
    /// 光线追踪的几款每个像素射多少条光线的倍数，见 `Assignments`。
    private let care: Double
    /// 光线追踪拍好的两层（`layers`），三张里灯一样的共用。
    private var shots: [String: (CGImage, CGImage)] = [:]

    init(stage: Stage, care: Double, paint: Painters) {
        (self.stage, self.care, self.paint) = (stage, care, paint)
    }

    func draw(_ id: SkinID, _ light: Light) throws -> CGImage {
        guard let image = try picture(id, light) else { throw Trouble("\(id.rawValue) 的图标画不出来") }
        return image
    }

    private func picture(_ id: SkinID, _ light: Light) throws -> CGImage? {
        switch id {
        case .orange:
            return board(id, 8, gone: 1, size: 930, down: 4, light)
        case .flower:
            return board(id, 8, gone: 1, size: 1040, over: 0xF1E2F0, light)
        case .blueberry:
            return board(id, 6, gone: 1, size: 1050, over: 0xD3DBF0, light)
        case .pomegranate:
            return board(id, 6, gone: 0, size: 1060, down: -18, over: 0xF6DEDD, light)
        case .cash:
            return try cash(light)
        case .chocolate:
            return try chocolate(light)
        case .strawberry:
            return try strawberry(light)
        case .koi:
            return koi(light)
        case .piggy:
            return try piggy(light)
        case .sheep:
            var stance = SheepSkin.stances[0]
            stance.heading = -0.55
            return closeup(136, x: 4, y: 1, light) { paint.grass?.portrait(stance, order: 5, in: $0, size: 2.25, scale: $1, night: $2) }
        case .balloon:
            return closeup(196, light) { frame, scale, night in
                paint.sky?.portrait(BalloonSkin.stances[0], night: light != .day, in: frame, size: 58, scale: scale, whole: night != nil)
            }
        case .jellyfish:
            return closeup(176, x: 8, y: 20, light) { frame, scale, night in
                paint.sea?.portrait(JellyfishSkin.stances[4], night: light != .day, order: 4, in: frame, size: 58, scale: scale, whole: night != nil)
            }
        case .penguin:
            return closeup(200, x: -6, y: -67, light) { paint.snow?.portrait(PenguinSkin.stances[3], order: 3, in: $0, size: 2, scale: $1, night: $2) }
        case .crab:
            // 两只钳子举得一样高，直直地看着你。
            var stance = CrabSkin.stances[1]
            (stance.heading, stance.left, stance.right) = (-.pi / 2, 1.35, 1.35)
            return closeup(210, x: 1, y: -27, light) { paint.sand?.portrait(stance, order: 1, in: $0, size: 1.66, scale: $1, night: $2) }
        case .capybara:
            var stance = CapybaraSkin.stances[0]
            (stance.heading, stance.lids, stance.pitch) = (-1.25, 0.42, 0.14)
            return closeup(136, x: 8, y: -20, light) { paint.spring?.portrait(stance, order: 0, in: $0, size: 1.7, scale: $1, night: $2) }
        case .hedgehog:
            // 站起来招手。夜里的叶子太暗，天只黑到七成多。
            return closeup(152, x: -2, y: -34, dusk: 0.75, light) { paint.leaves?.portrait(HedgehogSkin.stances[1], order: 1, in: $0, size: 1.8, scale: $1, night: $2) }
        }
    }

    // MARK: 一份份的

    /// App 里那块板子，拿走第 `gone` 份，摆在今天画面的底色上。`over` 是白天另换的底色：东西边上是白的那几款，底色深一点才看得清。
    private func board(_ id: SkinID, _ count: Int, gone: Int, size: CGFloat, down: CGFloat = 0, over color: UInt32? = nil, _ light: Light) -> CGImage? {
        let skin = Skins.skin(id), scheme: ColorScheme = light == .day ? .light : .dark
        let tone = color.map { Color(red: Double($0 >> 16 & 255) / 255, green: Double($0 >> 8 & 255) / 255, blue: Double($0 & 255) / 255) }
        return render(ZStack {
            switch light {
            case .day: tone ?? skin.palette.backdrop(.light)
            case .night: skin.palette.backdrop(.dark)
            case .alone: Color.black
            }
            Board(skin: skin, count: count, spent: [gone], size: size).offset(y: down)
        }.environment(\.colorScheme, scheme))
    }

    /// 摊在金箔上的一板，横竖三块，掰掉右上角的。金箔铺满整块图标，所以不用 App 里的照片，单独拍。
    private func chocolate(_ light: Light) throws -> CGImage? {
        let room = 324.0, block = 90.0, across = 3, half = block * Double(across) / 2
        // 掰掉的那块排在最后：拍金箔时算上它，压过的印子才在；拍巧克力时不算。
        let places = (0..<across * across).filter { $0 != across - 1 } + [across - 1]
        let blocks = places.map { SIMD4(Float((Double($0 % across) + 0.5) * block - half), Float(half - (Double($0 / across) + 0.5) * block), Float(block / 2), Float(block / 2)) }
        var shot = Shot()
        (shot.a, shot.b, shot.e) = (Float(half), Float(half), 120)
        let (foil, bar) = try layers("chocolate", room, shot, blocks, rough: .foil)
        // 夜里金箔暗成深铜色，比巧克力还暗，掰掉的那块才看得清。
        let shade = light == .day ? Color.white : light == .night ? Color(red: 0.4, green: 0.31, blue: 0.24) : Color(white: 0.2)
        return render(ZStack {
            Color.black
            Image(decorative: foil, scale: 1).resizable().colorMultiply(shade)
            Image(decorative: bar, scale: 1).resizable()
        })
    }

    /// 铺满整块图标的皮夹：四边的皮一直铺到画外，皮边和线照着图标的圆角拐弯。里面插着三张钞票，和 App 里一样左右错开，越往后越暗一点，小了也分得清是三张。
    private func cash(_ light: Light) throws -> CGImage? {
        // 图标边长合 268 点，和 App 里皮夹一样宽；口袋高 120 点；桌面裁掉的圆角半径是边长的 0.2237 倍。
        let room = 268.0, pocket = 120.0, dot = Self.side / room
        var shot = Shot()
        (shot.a, shot.b, shot.g) = (Float(room / 2), Float(pocket / 2), 60)
        let (wallet, front) = try layers("cash", room, shot, [])
        guard let note = Darkroom.photo(Cell("cash-note")) else { throw Trouble("没有钞票的照片") }
        // 照片四边比钞票多出来的是影子，见 `CashSkin.piece`。
        let photo = CGSize(width: 252, height: 136), shrink = 0.9, middle = 118.0 + 6, over = 8.0
        // 夜里皮子暗下来，钞票还亮着；着色版里钞票最亮，皮子只留个样子。
        let leather = light == .day ? Color.white : light == .night ? Color(red: 0.56, green: 0.50, blue: 0.48) : Color(white: 0.55)
        let paper = light == .night ? 0.94 : 1.0
        return render(ZStack(alignment: .topLeading) {
            Color.black
            Image(decorative: wallet, scale: 1).resizable().colorMultiply(leather)
            ForEach(0..<3, id: \.self) { index in
                let back = Double(2 - index), aside = index % 2 == 0 ? -4.0 : 4.0
                Image(decorative: note, scale: 1).resizable().interpolation(.high)
                    .frame(width: photo.width * shrink * dot, height: photo.height * shrink * dot)
                    .colorMultiply(Color(red: paper * (1 - 0.09 * back), green: paper * (1 - 0.05 * back), blue: paper * (1 - 0.07 * back)))
                    .offset(x: (room / 2 + aside - middle * shrink) * dot, y: (27 + 38 * Double(index) - over * shrink) * dot)
            }
            // 口袋沿投在钞票上的一道暗影。
            LinearGradient(colors: [.clear, .black.opacity(0.3)], startPoint: .top, endPoint: .bottom)
                .frame(height: 12 * dot).offset(y: (room - pocket - 12) * dot)
            Image(decorative: front, scale: 1).resizable().colorMultiply(leather)
        })
    }

    /// 木板上四颗，拿走右上角的，露出它的浅槽。木板铺满整块图标，也单独拍。
    private func strawberry(_ light: Light) throws -> CGImage? {
        let spots = [CGPoint(x: -57, y: -58.5), CGPoint(x: -57, y: 60.5), CGPoint(x: 57, y: 60.5), CGPoint(x: 57, y: -58.5)]
        var shot = Shot()
        (shot.a, shot.b, shot.e, shot.h) = (300, 300, 34, light == .day ? 0 : 1)
        let (wood, berries) = try layers("strawberry", 262, shot, spots.map { SIMD4(Float($0.x), Float(-$0.y), 0, 1.9) })
        return render(ZStack {
            Color.black
            Image(decorative: wood, scale: 1).resizable().colorMultiply(Color(white: light == .alone ? 0.4 : 1))
            Image(decorative: berries, scale: 1).resizable()
        })
    }

    /// 一张猪脸铺满整块图标，没有底色：脸一直铺到画外，脑门上的投币口里正投进一枚金币。和睡着的盖是同一只，这里醒着。
    /// 着色版用夜里那张转：深釉里金币最亮，鼻子、耳朵次之。
    private func piggy(_ light: Light) throws -> CGImage? {
        let room = 268.0, night = light != .day, key = "piggy \(night)"
        if let taken = shots[key]?.0 { return render(Image(decorative: taken, scale: 1).resizable()) }
        var shot = Shot()
        (shot.count, shot.variant, shot.h, shot.flags) = (1, 3, night ? 1 : 0, 1 | 16)
        let frame = CGRect(x: (Board.side - room) / 2, y: (Board.side - room) / 2, width: room, height: room)
        let face = try Print.solid(try stage.shoot("piggy", frame: frame, scale: Self.side / 2 / room, samples: max(Int(176 * care), 4), shot: shot)).image()
        shots[key] = (face, face)
        return render(Image(decorative: face, scale: 1).resizable())
    }

    /// 拍两层：底下铺满的一层，每一份的印子都在；上面是除了最后一份以外的几份，连影子。`room` 是图标的边长合多少点。
    private func layers(_ scene: String, _ room: Double, _ shot: Shot, _ spots: [SIMD4<Float>], rough: Print.Rough? = nil) throws -> (CGImage, CGImage) {
        let key = "\(scene) \(shot.h)"
        if let taken = shots[key] { return taken }
        let frame = CGRect(x: (Board.side - room) / 2, y: (Board.side - room) / 2, width: room, height: room), rest = Array(spots.dropLast())
        /// 1 是一份份的，2 是垫在底下的，4 是桌面。
        func take(_ flags: UInt32, _ spots: [SIMD4<Float>]) throws -> Negative {
            var shot = shot
            (shot.flags, shot.count) = (flags, Int32(spots.count))
            // 主屏上最大两百来个像素，拍一半细就够。
            return try stage.shoot(scene, frame: frame, scale: Self.side / 2 / room, samples: max(Int(160 * care), 4), shot: shot, spots: spots)
        }
        let taken = (try Print.solid(try take(2 | 4, spots)).image(), try Print.piece(try take(1 | 2 | 4, rest), over: try take(2 | 4, rest), rough: rough).image())
        shots[key] = taken
        return taken
    }

    // MARK: 整块屏幕会动的

    /// 凑近了拍 App 里的那片地方：`wide` 点见方，正中在那只的原点往右 `x`、往下 `y`。`dusk` 是夜里天黑到几成。
    /// `portrait` 拿到取景、1 点几个像素、天有多黑（不要地的那张是 nil）。
    private func closeup(_ wide: Double, x: Double = 0, y: Double = 0, dusk: Double = 1, _ light: Light, _ portrait: (CGRect, Double, Double?) -> CGImage?) -> CGImage? {
        let frame = CGRect(x: x - wide / 2, y: y - wide / 2, width: wide, height: wide)
        guard let picture = portrait(frame, Self.side / wide, light == .day ? 0 : light == .night ? dusk : nil) else { return nil }
        return light == .alone ? render(Image(decorative: picture, scale: 1).background(.black)) : picture
    }

    /// 两条首尾相接，转着圈游。鱼和水是一起画的，分不开，不要地的那张用夜里的：水几乎是黑的。
    private func koi(_ light: Light) -> CGImage? {
        let wide = 196.0, away = 48.0, start = 0.5
        let school = [(turn: start + .pi, coat: 0), (start, 2)].map { one in
            (swim: Swim(center: CGPoint(x: wide / 2 + cos(one.turn) * away, y: wide / 2 + sin(one.turn) * away), heading: one.turn + .pi / 2, length: 162, curve: 1 / 60), coat: one.coat)
        }
        return paint.water?.portrait(school, in: CGSize(width: wide, height: wide), night: light != .day, scale: Self.side / wide)
    }

    // MARK: 画成图

    private func render(_ view: some View) -> CGImage? {
        let renderer = ImageRenderer(content: view.frame(width: Self.side, height: Self.side))
        renderer.scale = 1
        return renderer.cgImage
    }
}

extension CGImage {
    /// 写成 PNG。
    func save(to url: URL) throws {
        guard let file = CGImageDestinationCreateWithURL(url as CFURL, UTType.png.identifier as CFString, 1, nil) else { throw Trouble("写不了 \(url.path)") }
        CGImageDestinationAddImage(file, self, nil)
        guard CGImageDestinationFinalize(file) else { throw Trouble("写不了 \(url.path)") }
    }
}
