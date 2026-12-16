import BiteCore
import SwiftUI

/// 一种皮肤：东西长什么样、怎么摆、花掉时怎么离开、存到哪里。
///
/// 所有内容都画在边长 `Board.side` 的方形画布里，由外面统一缩放。
/// 每一份都按它在画布里的实际位置来画；`spots` 告诉外面它的中心，用来判断点中了谁、以谁为轴放大。
public protocol Skin: Sendable {
    associatedtype Piece: View
    associatedtype Hole: View
    associatedtype Back: View
    associatedtype Front: View
    associatedtype Token: View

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

    @ViewBuilder func piece(_ index: Int, of count: Int) -> Piece
    @ViewBuilder func hole(_ index: Int, of count: Int, scheme: ColorScheme) -> Hole
    /// 垫在所有份下面、不能花的部分，比如橘子皮。
    @ViewBuilder func back(count: Int, scheme: ColorScheme) -> Back
    /// 挡在所有份前面的部分，比如钱包的袋口。
    @ViewBuilder func front(count: Int, scheme: ColorScheme) -> Front
    /// 单独一份，画满边长 1 的方框（乘以 `size`）。存放处里用它。
    @ViewBuilder func token(size: CGFloat) -> Token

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
    func front(count: Int, scheme: ColorScheme) -> some View { EmptyView() }
    func lift(_ index: Int, of count: Int) -> CGSize { CGSize(width: 0, height: -7) }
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
    public var accent: Tone

    public init(backdrop: UInt32, dark: UInt32, accent: Tone) {
        backdropLight = Color(hex: backdrop)
        backdropDark = Color(hex: dark)
        self.accent = accent
    }

    public func backdrop(_ scheme: ColorScheme) -> Color { scheme == .dark ? backdropDark : backdropLight }
    public func ink(_ scheme: ColorScheme) -> Color { Color(hex: scheme == .dark ? 0xF4EFE8 : 0x2E2A27) }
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
