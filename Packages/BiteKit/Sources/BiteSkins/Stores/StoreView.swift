import SwiftUI

/// 存放处：水果进玻璃罐，钞票进保险柜，金币进玻璃小猪。几种一样大，所以今天的画面底下露出的那一截位置不用跟着变。
/// 存下的每一份都真的画出来，夹在后面和前面的照片中间。
/// 鱼、羊、热气球没有东西装着：App 里存下的在整块屏幕里到处走（`Habitat`），这里只有几条、几只，架子上以前的月份用。
public struct StoreView: View {
    public static let size = CGSize(width: 280, height: 330)

    var skin: any Skin
    var portions: Int
    var open: Bool
    var arrival: Arrival?
    var jostle: Jostle?
    var lift: CGFloat

    @Environment(\.colorScheme) private var scheme

    /// `open` 时罐盖掀开、保险柜的门打开；小猪没有盖子，竖起耳朵、眯起眼睛笑。零点结算时先开着，`arrival` 那几份落进去再关上。
    /// `jostle` 装着同样的东西时，玻璃罐里的每一份照它算出来的样子画（跟着手机滚）。
    /// `lift` 是罐盖掀开时往上抬多高，上面紧挨着字的地方抬低一点。
    public init(skin: any Skin, portions: Int, open: Bool = false, arrival: Arrival? = nil, jostle: Jostle? = nil, lift: CGFloat = 20) {
        self.skin = skin
        self.portions = portions
        self.open = open
        self.arrival = arrival
        self.jostle = jostle
        self.lift = lift
    }

    public var body: some View {
        let photos = skin.store.photos
        let heap = Heap(skin: skin, portions: portions, arrival: arrival, jostle: jostle).equatable()
        ZStack {
            if let back = photos.first { PhotoView(photo: back) }
            switch skin.store {
            case .jar:
                // 几份从罐口后沿的前面、前沿的后面落进去。
                heap
                PhotoView(photo: photos[1])
                // 盖子从左边掀起。掀开时在最后面，不挡着往里落的；盖上时压在最前面。
                PhotoView(photo: photos[2])
                    .rotationEffect(.degrees(open ? -9 : 0), anchor: Self.anchor(36, 62))
                    .offset(y: open ? -lift : 0)
                    .zIndex(open ? -1 : 1)
            case .water, .open:
                heap
            case .safe:
                // 关门时拨盘转一整圈。
                PhotoView(photo: photos[1])
                    .rotationEffect(.degrees(open ? -360 : 0), anchor: Self.anchor(photos[1].frame.midX, photos[1].frame.midY))
                heap
                // 门从左边的合页转开，开过直角，不挡着里面。
                PhotoView(photo: photos[2])
                    .rotation3DEffect(.degrees(open ? -98 : 0), axis: (0, 1, 0), anchor: Self.anchor(22, 188), perspective: 0.35)
            case .pig:
                // 金币从脑门上的投币口落进去，落在肚子里，隔着玻璃看得见。鼻子、脚和投币口拍在前面那层玻璃上。
                heap
                PhotoView(photo: photos[1])
                // 金币掉进来时耳朵竖直一点，绕着耳根转；眼睛眯成两道弯。
                PhotoView(photo: photos[2]).rotationEffect(.degrees(open ? 9 : 0), anchor: Self.anchor(66, 92))
                PhotoView(photo: photos[3]).rotationEffect(.degrees(open ? -9 : 0), anchor: Self.anchor(214, 92))
                PhotoView(photo: photos[4]).opacity(open ? 0 : 1)
                PhotoView(photo: photos[5]).opacity(open ? 1 : 0)
            }
        }
        .frame(width: Self.size.width, height: Self.size.height)
        .colorMultiply(skin.palette.light(scheme))
    }

    private static func anchor(_ x: CGFloat, _ y: CGFloat) -> UnitPoint {
        UnitPoint(x: x / size.width, y: y / size.height)
    }

    /// 零点结算时东西从哪里进去（罐口、柜门上沿、投币口），和落进去的一份有多大。
    /// 都是存放处自己的坐标（`size` 那么大的画布）。从外面抛过来的，飞到这里正好接上里面往下落的；装满了就在这里消失。
    public static func entry(for skin: any Skin) -> (point: CGPoint, size: CGFloat) {
        (CGPoint(x: size.width / 2, y: Heap.mouth(skin.store)), Heap.size(of: skin))
    }
}

extension StoreKind {
    /// 几张照片。第一张在存下的东西后面，其余的挡在前面。水里、敞着的没有。
    /// 小猪多几张：玻璃身子的后一半、前一半，左右两只耳朵，睁着的眼睛，笑着的眼睛。
    package var photos: [Photo] {
        switch self {
        case .jar:
            [photo("jar-back", -15, 30, 340, 325), photo("jar-front", 0, 30, 280, 300), photo("jar-lid", 25, 0, 230, 80)]
        case .water, .open:
            []
        case .safe:
            [photo("safe-body", -25, 5, 360, 355), photo("safe-dial", 115, 35, 50, 50), photo("safe-door", 10, 75, 265, 230)]
        case .pig:
            [photo("pig-back", -15, 35, 345, 320), photo("pig-front", 0, 35, 280, 300), photo("pig-ears", 5, 10, 95, 105, 0, of: 2),
             photo("pig-ears", 180, 10, 95, 105, 1, of: 2), photo("pig-eyes", 60, 130, 160, 45), photo("pig-smile", 60, 130, 160, 45)]
        }
    }

    /// 停着时用得着的几张：笑着的眼睛只有金币掉进来时才有。
    var resting: [Photo] { self == .pig ? photos.dropLast() : photos }

    private func photo(_ name: String, _ x: CGFloat, _ y: CGFloat, _ width: CGFloat, _ height: CGFloat, _ index: Int = 0, of count: Int = 1) -> Photo {
        let frame = CGRect(x: x, y: y, width: width, height: height)
        return Photo(Cell(name, index, of: count), of: frame, frame: frame)
    }
}
