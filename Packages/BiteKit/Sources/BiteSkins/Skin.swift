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

    /// 每一份的中心。数组长度必须等于 `count`。
    func spots(count: Int) -> [CGPoint]
    /// 手指落在空位中心多近以内算"放回去"。
    func reach(count: Int) -> CGFloat
    /// 手指落在这里算不算碰到了东西。只有碰到了才花或放回，点空白什么都不发生。
    func grabs(_ point: CGPoint, count: Int) -> Bool
    /// 围成一圈的皮肤有中心：把一份往中心推不算花，它会弹回原位。排成行的没有，返回 nil。
    var hub: Hub? { get }

    /// 一份，连同它落在下面的影子。
    func piece(_ index: Int, of count: Int) -> Photo
    /// 垫在所有份下面、不能花的部分，比如橘子皮。花掉后露出的空位也拍在里面。
    func back(count: Int, scheme: ColorScheme) -> Photo
    /// 挡在所有份前面的部分，比如钱包的袋口。
    func front(count: Int) -> Photo?

    /// 存下的堆在罐子里，相邻两份隔开的距离是一份大小的几倍。瘦长的要挨得更近，才不显得空。
    var snug: CGFloat { get }

    /// 手指按住时抬起的位移。
    func lift(_ index: Int, of count: Int) -> CGSize
    /// 花掉时往哪里走。
    func exit(_ index: Int, of count: Int) -> Exit
}

public extension Skin {
    var hub: Hub? { nil }
    /// 默认：离最近的一份不太远。一个个分开的皮肤（蓝莓、草莓、羊）用这个；连成一整块的（橘子、石榴、钱包）各自按外形判断。
    func grabs(_ point: CGPoint, count: Int) -> Bool {
        let spots = spots(count: count), limit = reach(count: count) * 1.6
        return spots.contains { hypot($0.x - point.x, $0.y - point.y) <= limit }
    }
    func front(count: Int) -> Photo? { nil }
    var snug: CGFloat { 0.6 }
    func lift(_ index: Int, of count: Int) -> CGSize { CGSize(width: 0, height: -7) }

    /// 单独一份有八个样子，存放处里轮着用，堆在一起才不会个个一样。`variant` 随便给，`dim` 是暗几档。
    package func token(_ variant: Int, dim: Int = 0) -> Cell { Cell("\(id.rawValue)-token", variant % 8, of: 8, dim: dim) }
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

    public init(offset: CGSize, turn: Angle = .zero, scale: CGFloat = 1) {
        self.offset = offset
        self.turn = turn
        self.scale = scale
    }
}

/// 存下的放在哪：水果进玻璃罐，羊进羊圈，钞票进保险柜。
public enum StoreKind: Sendable {
    case jar, pen, safe
}

public struct Palette: Sendable {
    var backdropLight: Color
    var backdropDark: Color
    /// 小月历等处用的代表色。
    public var accent: Color
    /// 深色模式下照在东西上的光。白的就是和白天一样。
    var night: Color

    public init(backdrop: UInt32, dark: UInt32, accent: UInt32, night: UInt32 = 0xFFFFFF) {
        backdropLight = Color(hex: backdrop)
        backdropDark = Color(hex: dark)
        self.accent = Color(hex: accent)
        self.night = Color(hex: night)
    }

    func light(_ scheme: ColorScheme) -> Color { scheme == .dark ? night : .white }

    public func backdrop(_ scheme: ColorScheme) -> Color { scheme == .dark ? backdropDark : backdropLight }
    public func ink(_ scheme: ColorScheme) -> Color { Color(hex: scheme == .dark ? 0xF4EFE8 : 0x2E2A27) }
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
        }
    }
}
