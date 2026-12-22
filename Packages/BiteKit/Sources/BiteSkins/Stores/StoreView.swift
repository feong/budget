import SwiftUI

/// 存放处：水果进玻璃罐，羊进羊圈，鱼进池塘，钞票进保险柜。四种一样大，所以今天的画面底下露出的那一截位置不用跟着变。
/// 存下的每一份都真的画出来，夹在后面和前面的照片中间。
public struct StoreView: View {
    public static let size = CGSize(width: 280, height: 330)

    var skin: any Skin
    var portions: Int
    var open: Bool
    var arrival: Arrival?
    var jostle: Jostle?

    @Environment(\.colorScheme) private var scheme

    /// `open` 时罐盖掀开、羊圈的门拉开、池塘里盖着入水口的荷叶漂开、保险柜的门打开。零点结算时先开着，`arrival` 那几份落进去再关上。
    /// `jostle` 装着同样的东西时，玻璃罐里的每一份、羊圈里的每一只、池塘里的每一条照它算出来的样子画（跟着手机滚、走、游）。
    public init(skin: any Skin, portions: Int, open: Bool = false, arrival: Arrival? = nil, jostle: Jostle? = nil) {
        self.skin = skin
        self.portions = portions
        self.open = open
        self.arrival = arrival
        self.jostle = jostle
    }

    public var body: some View {
        let photos = skin.store.photos
        let heap = Heap(skin: skin, portions: portions, arrival: arrival, jostle: jostle).equatable()
        ZStack {
            PhotoView(photo: photos[0])
            switch skin.store {
            case .jar:
                // 几份从罐口后沿的前面、前沿的后面落进去。
                heap
                PhotoView(photo: photos[1])
                // 盖子从左边掀起。掀开时在最后面，不挡着往里落的；盖上时压在最前面。
                PhotoView(photo: photos[2])
                    .rotationEffect(.degrees(open ? -9 : 0), anchor: Self.anchor(36, 62))
                    .offset(y: open ? -20 : 0)
                    .zIndex(open ? -1 : 1)
            case .pen:
                heap
                // 小门绕着左边的桩子转开。
                PhotoView(photo: photos[2])
                    .rotation3DEffect(.degrees(open ? -78 : 0), axis: (0, 1, 0), anchor: Self.anchor(100, 270), perspective: 0.4)
                PhotoView(photo: photos[1])
            case .pond:
                heap
                PhotoView(photo: photos[1])
                // 盖着入水口的荷叶往左漂开，一边漂一边转，还浮在水上。
                PhotoView(photo: photos[2])
                    .rotationEffect(.degrees(open ? -64 : 0), anchor: Self.anchor(photos[2].subject.midX, photos[2].subject.midY))
                    .offset(x: open ? -58 : 0, y: open ? 12 : 0)
            case .safe:
                // 关门时拨盘转一整圈。
                PhotoView(photo: photos[1])
                    .rotationEffect(.degrees(open ? -360 : 0), anchor: Self.anchor(photos[1].frame.midX, photos[1].frame.midY))
                heap
                // 门从左边的合页转开，开过直角，不挡着里面。
                PhotoView(photo: photos[2])
                    .rotation3DEffect(.degrees(open ? -98 : 0), axis: (0, 1, 0), anchor: Self.anchor(22, 188), perspective: 0.35)
            }
        }
        .frame(width: Self.size.width, height: Self.size.height)
        .colorMultiply(skin.palette.light(scheme))
    }

    private static func anchor(_ x: CGFloat, _ y: CGFloat) -> UnitPoint {
        UnitPoint(x: x / size.width, y: y / size.height)
    }

    /// 零点结算时东西从哪里进去（罐口、羊圈后面的栅栏顶、池塘的入水口、柜门上沿），和落进去的一份有多大。
    /// 都是存放处自己的坐标（`size` 那么大的画布）。从外面抛过来的，飞到这里正好接上里面往下落的；装满了就在这里消失。
    public static func entry(for skin: any Skin) -> (point: CGPoint, size: CGFloat) {
        (CGPoint(x: size.width / 2, y: Heap.mouth(skin.store)), Heap.size(of: skin))
    }
}

extension StoreKind {
    /// 三张照片。第一张在存下的东西后面，其余的挡在前面。
    package var photos: [Photo] {
        switch self {
        case .jar:
            [photo("jar-back", -15, 30, 340, 325), photo("jar-front", 0, 30, 280, 300), photo("jar-lid", 25, 0, 230, 80)]
        case .pen:
            [photo("pen-back", -15, 15, 340, 355), photo("pen-front", 0, 230, 290, 80), photo("pen-gate", 90, 230, 110, 80)]
        case .pond:
            [photo("pond-back", -15, -5, 340, 365), photo("pond-front", 15, 40, 250, 275),
             Photo(Cell("pond-lily"), of: CGRect(x: 109, y: 29, width: 62, height: 62), left: 9, top: 9, right: 19, bottom: 24)]
        case .safe:
            [photo("safe-body", -25, 5, 360, 355), photo("safe-dial", 115, 35, 50, 50), photo("safe-door", 10, 75, 265, 230)]
        }
    }

    private func photo(_ name: String, _ x: CGFloat, _ y: CGFloat, _ width: CGFloat, _ height: CGFloat) -> Photo {
        let frame = CGRect(x: x, y: y, width: width, height: height)
        return Photo(Cell(name), of: frame, frame: frame)
    }
}
