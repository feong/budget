import BiteCore
import SwiftUI

/// 一种皮肤：几张照片，加上怎么摆、花掉时怎么离开、存到哪里。
///
/// 所有照片都摆在边长 `Board.side` 的方形画布里，由外面统一缩放。
/// `spots` 是每一份的中心，用来判断点中了谁、以谁为轴放大。照片叫什么、占多大也在这里定，`SkinStudio` 照着拍。
public protocol Skin: Sendable {
    var id: SkinID { get }
    var palette: Palette { get }
    var store: StoreKind { get }
    /// 没有容器，整块屏幕是一片活的地方，今天的几份和存下的都在里面自己动：锦鲤的水、小羊的草地、热气球的天、企鹅的雪地、水母的海、螃蟹的沙滩、水豚的温泉、刺猬的落叶地。App 里它们在哪、点中了谁都归 `Habitat` 管，
    /// 下面这些固定的位置只给不会动的地方用：小组件、换样子的卡片。nil 就是有容器。
    var wild: Wild.Kind? { get }
    /// 夜里自己从里面亮起来（热气球、水母）：深色模式下的一份是另外拍的，照片名字后面带 `-dark`，见 `Cell.lit`。别的都是同一张照片照着月光。
    var glows: Bool { get }
    /// 不会动的地方，板子底下铺满的一张（一片水、一片草地、一片天），见 `Backdrop`。nil 就是只有底色。
    func scene(_ scheme: ColorScheme) -> Photo?

    /// 每一份的中心。数组长度必须等于 `count`。
    func spots(count: Int) -> [CGPoint]
    /// 一份画成着色器里原来大小的几倍。一个个分开摆的（蓝莓、草莓）份数少时画大些，好摆满画布；别的都是 1。
    func scale(count: Int) -> CGFloat
    /// 手指滑过时，离一份的中心多近才算经过了它。
    func reach(count: Int) -> CGFloat
    /// 手指点在这里是碰到了第几份：在就花掉，空着（在 `spent` 里）就放回。点在空白处返回 nil，什么都不发生。
    /// 大多数皮肤只看位置，不看 `spent`。钞票只返回还在的，所以点它只会花，不会放回。
    func slot(at point: CGPoint, count: Int, spent: Set<Int>) -> Int?
    /// 一次只拿一份，而且只能往上抽（钞票）。别的皮肤往哪边甩都行，滑过几份就一起花几份。
    var drawsUp: Bool { get }
    /// 围成一圈的皮肤有中心：把一份往中心推不算花，它会弹回原位。排成行的没有，返回 nil。
    var hub: Hub? { get }

    /// 一份，连同它落在下面的影子。
    func piece(_ index: Int, of count: Int) -> Photo
    /// 还没轮到的那天，这一份是什么样子：羊趴着睡，热气球埋在云里，企鹅头上落着雪，水母没亮，螃蟹埋在沙里，水豚只露着头顶，刺猬盖着叶子，金币背面朝上。nil 就是和平时一样。
    func asleep(_ index: Int, of count: Int, scheme: ColorScheme) -> Photo?
    /// 垫在所有份下面、不能花的部分，比如橘子皮。花掉后露出的空位也拍在里面。金币直接摆在页面上，这里只有它们压过的一点痕迹。整块屏幕都活着的（`wild`）是 nil。
    func back(count: Int, scheme: ColorScheme) -> Photo?
    /// 花掉的地方没有底色，`back` 上只有一点痕迹（金币）：板子画得小时要画重一些，见 `Board.again`。
    var faint: Bool { get }
    /// 挡在所有份前面的部分，比如钱包的袋口。
    func front(count: Int) -> Photo?
    /// 还没轮到的那一天盖着什么：整个的橘子、合上的皮夹……轮到那天时打开。
    func cover(count: Int, scheme: ColorScheme) -> Cover?

    /// 存下的堆在罐子里，相邻两份隔开的距离是一份大小的几倍。瘦长的要挨得更近，才不显得空。
    var snug: CGFloat { get }
    /// 罐子跟着手机动的时候，一份怎么滚、怎么弹。
    var feel: Feel { get }
    /// 罐子里一份的影子。东西在罐子里会滚，所以照片里拍下的影子不用，照东西的轮廓另做一个，转到什么角度都在右下方。
    var shade: Shade { get }

    /// 手指按住时抬起的位移。
    func lift(_ index: Int, of count: Int) -> CGSize
    /// 花掉时往哪里走，放回时照原路退回来。
    func exit(_ index: Int, of count: Int) -> Exit
    /// 围着中心（`hub`）一份挨一份转一圈的（橘子、花），这一份朝哪边：份数变了，留下的转过去，像合上、打开一把扇子（`TrialBoard`）。别的是 nil，直着挪过去。
    func turn(_ index: Int, of count: Int) -> Angle?
}

public extension Skin {
    var wild: Wild.Kind? { nil }
    var glows: Bool { false }
    func scene(_ scheme: ColorScheme) -> Photo? { nil }
    var hub: Hub? { nil }
    var drawsUp: Bool { false }
    func scale(count: Int) -> CGFloat { 1 }
    /// 默认：最近的一份，离得不太远。一个个分开的皮肤（蓝莓、草莓、羊）用这个；连成一整块的（橘子、石榴、钱包）各自按外形判断。
    func slot(at point: CGPoint, count: Int, spent: Set<Int>) -> Int? {
        nearest(to: point, count: count, within: reach(count: count) * 1.6)
    }
    /// 中心离 `point` 最近的那一份，比 `limit` 还远就不算。
    internal func nearest(to point: CGPoint, count: Int, within limit: CGFloat) -> Int? {
        let away = spots(count: count).map { hypot($0.x - point.x, $0.y - point.y) }
        return away.indices.min { away[$0] < away[$1] }.flatMap { away[$0] <= limit ? $0 : nil }
    }
    func asleep(_ index: Int, of count: Int, scheme: ColorScheme) -> Photo? { nil }
    var faint: Bool { false }
    func front(count: Int) -> Photo? { nil }
    func cover(count: Int, scheme: ColorScheme) -> Cover? { nil }
    var snug: CGFloat { 0.6 }
    var feel: Feel { Feel() }
    var shade: Shade { Shade(offset: CGVector(dx: 0.055, dy: 0.1), blur: 8, strength: 0.3) }
    func lift(_ index: Int, of count: Int) -> CGSize { CGSize(width: 0, height: -7) }
    func turn(_ index: Int, of count: Int) -> Angle? { nil }

    /// 单独一份有八个样子，存放处里轮着用，堆在一起才不会个个一样。`variant` 随便给，`dim` 是暗几档。
    /// `part` 是整张照片，还是只要东西本身、只要影子（罐子里分开画）。
    package func token(_ variant: Int, dim: Int = 0, part: Cell.Part = .whole) -> Cell {
        Cell("\(id.rawValue)-token", variant % 8, of: 8, dim: dim, part: part)
    }
}

/// 一份在罐子里怎么滚、怎么弹。
public struct Feel: Sendable {
    /// 撞上去弹回来几成。
    var bounce: Double
    /// 贴着别的东西、贴着玻璃滑时的摩擦：斜到 atan(friction) 才会整个滑下去。
    var friction: Double
    /// 斜到几度开始滚。圆的一斜就滚；瘦长的要斜得多，多半是滑着走、翻着走。
    var roll: Double

    init(bounce: Double = 0.2, friction: Double = 0.4, roll: Double = 8) {
        self.bounce = bounce
        self.friction = friction
        self.roll = roll
    }

    /// 滚动时受的阻力，和摩擦一样按压得多紧算：斜到 `roll` 度时刚好挡住。
    var resistance: Double { tan(roll * .pi / 180) }
    /// 贴着玻璃（罐壁、罐底、前后壁）时，滚着走、滑着走，哪样容易就哪样。
    var glass: Double { min(friction, resistance) }
}

/// 罐子里一份的影子：照着这一份的轮廓模糊一下，染成照片里影子的颜色，往右下挪开。
/// 几个数是照着照片里拍下的影子比出来的，东西不转的时候和原来几乎一样。
public struct Shade: Sendable {
    /// 往右下挪多远，按照片的边长算。
    var offset: CGVector
    /// 模糊几个像素（照片本身的像素），最浓是多少。
    var blur: Double
    var strength: Double

    var part: Cell.Part { .shade(blur: blur, strength: strength) }
}

public struct Hub: Sendable {
    public var center: CGPoint
    public var radius: CGFloat

    public init(center: CGPoint, radius: CGFloat) {
        self.center = center
        self.radius = radius
    }
}

public struct Exit: Sendable {
    public var offset: CGSize
    public var turn: Angle
    public var scale: CGFloat
    /// 一路上翻几个跟头（金币）。绕着从左上到右下的那条斜线翻：影子就在这条线上，怎么翻都还在右下方。
    public var flips: Double

    public init(offset: CGSize, turn: Angle = .zero, scale: CGFloat = 1, flips: Double = 0) {
        self.offset = offset
        self.turn = turn
        self.scale = scale
        self.flips = flips
    }
}

/// 还没轮到的日子盖着的东西。轮到那天（前面的花完了，或者过了零点）时打开，露出底下的几份；又轮不到了就盖回去。
public struct Cover: Sendable {
    public enum Opening: Sendable {
        /// 拿起来，往 `Exit` 那边拿走：橘子、石榴切开后的上半个，碟子和木盒的盖。
        case lift(Exit)
        /// 绕着上沿往上翻开：皮夹的盖。
        case flip
        /// 没有盖子，还没轮到的日子是夜里，轮到时天亮。两个颜色是夜里照在东西上的光，浅色、深色模式各一个。
        case dawn(UInt32, UInt32)
        /// 没有盖子，每一份自己翻过来：平时是 `Skin.piece`，盖着的日子是 `Skin.asleep`，打开时一份接一份跳起来翻个面。金币。
        case turnover
        /// 花苞绽开：花苞拧着往花心缩，花瓣一片片从它底下伸出来。`center` 是花心在画布上的位置，
        /// `core` 是花苞拧着的那一团，不带萼和影子：绽开时它压在花瓣上面，萼在花瓣底下。
        case bloom(center: CGPoint, core: Photo)
        /// 撕开：从上往下裂成左右两半，往两边倒下去拿走。包装纸。
        case tear
    }

    /// 盖子的照片，连同它比底下多出来的那一点影子。天亮的、自己翻过来的没有。
    package var photo: Photo?
    package var opening: Opening

    init(_ photo: Photo?, opening: Opening) {
        self.photo = photo
        self.opening = opening
    }
}

/// 存下的放在哪：水果进玻璃罐，钞票进保险柜，金币进玻璃小猪；鱼就在水里；别的动物、热气球各在各的地方，都敞着，没有装它们的东西。
public enum StoreKind: CaseIterable, Sendable {
    case jar, water, open, safe, pig

    /// 玻璃做的，看得见里面一份份堆着，跟着手机滚（`Jostle`）：玻璃罐、玻璃小猪。
    var rolls: Bool { self == .jar || self == .pig }
    /// 里面的东西跟着手机动：玻璃罐、玻璃小猪里的滚（`Jostle`），水里的鱼游，草地上的羊跑，别的也各有各的动法（`Habitat`）。保险柜里一捆捆码好的钞票不动。
    public var moves: Bool { self != .safe }
}

public struct Palette: Sendable {
    var backdropLight: Color
    var backdropDark: Color
    /// 小月历等处用的代表色。
    public var accent: Color
    /// 深色模式下照在东西上的光。白的就是和白天一样。
    var night: UInt32
    /// 次要的小字写多实，0 到 1。字底下不是一块纯色的（`wild`）要写实一点才读得清。
    public var quiet: Double
    /// 白天给按钮、卡片垫什么颜色。平时没有，垫淡淡一层墨；底下花花绿绿的（落叶）墨看不出来，要垫亮的。
    var pad: Color?

    public init(backdrop: UInt32, dark: UInt32, accent: UInt32, night: UInt32 = 0xFFFFFF, quiet: Double = 0.55, pad: UInt32? = nil) {
        backdropLight = Color(hex: backdrop)
        backdropDark = Color(hex: dark)
        self.accent = Color(hex: accent)
        self.night = night
        self.quiet = quiet
        self.pad = pad.map { Color(hex: $0) }
    }

    public func light(_ scheme: ColorScheme) -> Color { Color(hex: scheme == .dark ? night : 0xFFFFFF) }
    /// 照在东西上的光，拆成红绿蓝（sRGB，0…1）。
    func lightComponents(_ scheme: ColorScheme) -> SIMD3<Double> { Self.components(scheme == .dark ? night : 0xFFFFFF) }
    static func components(_ hex: UInt32) -> SIMD3<Double> {
        SIMD3(Double(hex >> 16 & 255), Double(hex >> 8 & 255), Double(hex & 255)) / 255
    }

    public func backdrop(_ scheme: ColorScheme) -> Color { scheme == .dark ? backdropDark : backdropLight }
    public func ink(_ scheme: ColorScheme) -> Color { Color(hex: scheme == .dark ? 0xF4EFE8 : 0x2E2A27) }
    /// 按钮、卡片底下垫的一层。`deep` 是用墨的话有多实。
    public func plate(_ scheme: ColorScheme, _ deep: Double = 0.07) -> Color {
        guard let pad, scheme != .dark else { return ink(scheme).opacity(deep) }
        return pad.opacity(min(7 * deep, 1))
    }
    /// 圈出今天的那一块：淡淡一层点缀的颜色，和地的颜色太近就实一点。底下花花绿绿的，白天垫亮的。
    public func spot(_ scheme: ColorScheme) -> Color {
        if pad != nil, scheme != .dark { return plate(scheme, 0.1) }
        let mark = accent.resolve(in: EnvironmentValues()), ground = backdrop(scheme).resolve(in: EnvironmentValues())
        let apart = hypot(hypot(mark.red - ground.red, mark.green - ground.green), mark.blue - ground.blue)
        return accent.opacity(Double(min(max(0.2, 0.13 / apart), 0.5)))
    }
    /// 字直接写在花花绿绿的地上时，底下垫一团和地一样颜色的光。别的皮肤不用。
    public func glow(_ scheme: ColorScheme) -> Color? { pad == nil ? nil : backdrop(scheme).opacity(0.72) }
}

extension Color {
    init(hex: UInt32) {
        self.init(.sRGB, red: Double(hex >> 16 & 255) / 255, green: Double(hex >> 8 & 255) / 255, blue: Double(hex & 255) / 255)
    }
}

public enum Skins {
    public static func skin(_ id: SkinID) -> any Skin {
        switch id {
        case .orange: return OrangeSkin()
        case .blueberry: return BlueberrySkin()
        case .strawberry: return StrawberrySkin()
        case .pomegranate: return PomegranateSkin()
        case .sheep: return SheepSkin()
        case .cash: return CashSkin()
        case .flower: return FlowerSkin()
        case .chocolate: return ChocolateSkin()
        case .koi: return KoiSkin()
        case .balloon: return BalloonSkin()
        case .penguin: return PenguinSkin()
        case .jellyfish: return JellyfishSkin()
        case .crab: return CrabSkin()
        case .capybara: return CapybaraSkin()
        case .hedgehog: return HedgehogSkin()
        case .piggy: return PiggySkin()
        }
    }
}
