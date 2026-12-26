import SwiftUI

/// 存放处停着时的样子，整个画成一张：东西、前后、明暗都和 `StoreView` 摆出来的一样，只是不会动。架子上以前的月份用，一个月一个。
///
/// `StoreView` 装满时是一百多张照片，每张都是一个视图。架子上一年十二个、五年六十个，哪怕在画面外，别处每动一帧都要把它们全过一遍（12-25）。
public struct StorePrint: View {
    var skin: any Skin
    var portions: Int
    /// 画多宽，高跟着 `StoreView.size` 的比例走。
    var width: CGFloat

    @Environment(\.colorScheme) private var scheme

    public init(skin: any Skin, portions: Int, width: CGFloat) {
        self.skin = skin
        self.portions = portions
        self.width = width
    }

    public var body: some View {
        let pieces = pieces, scale = width / StoreView.size.width
        // 影子比框大一圈，纸也要大一圈，不然被裁掉。凑到整点，画出来才不糊。
        let edges = pieces.reduce(CGRect(origin: .zero, size: StoreView.size)) { $0.union($1.reach) }
        let paper = edges.applying(CGAffineTransform(scaleX: scale, y: scale)).integral
        Canvas { context, _ in
            context.translateBy(x: -paper.minX, y: -paper.minY)
            context.scaleBy(x: scale, y: scale)
            for piece in pieces {
                var context = context
                context.translateBy(x: piece.frame.midX, y: piece.frame.midY)
                context.rotate(by: .degrees(piece.turn))
                context.draw(Image(decorative: piece.photo, scale: 1).interpolation(.high),
                             in: CGRect(around: .zero, width: piece.frame.width, height: piece.frame.height))
            }
        }
        .frame(width: paper.width, height: paper.height)
        .colorMultiply(skin.palette.light(scheme))
        .offset(x: paper.minX, y: paper.minY)
        .frame(width: width, height: width * StoreView.size.height / StoreView.size.width, alignment: .topLeading)
    }

    private struct Piece {
        var photo: CGImage
        /// 没转的时候在哪，用存放处自己的坐标。绕着正中间转。
        var frame: CGRect
        var turn: Double
        /// 转到什么角度都在这里面。
        var reach: CGRect { turn == 0 ? frame : CGRect(around: CGPoint(x: frame.midX, y: frame.midY), width: hypot(frame.width, frame.height), height: hypot(frame.width, frame.height)) }
    }

    /// 每一张照片画在哪，从后往前。和 `StoreView`、`Heap` 摆的一样，那边改了这里跟着改（`StorePrintTests` 会查）。
    private var pieces: [Piece] {
        func piece(_ cell: Cell, _ frame: CGRect, turn: Double = 0) -> Piece? { Darkroom.photo(cell).map { Piece(photo: $0, frame: frame, turn: turn) } }
        let places = Heap.places(portions, of: skin), shade = skin.shade
        let heap = places.indices.sorted { (places[$0].depth, $0) < (places[$1].depth, $1) }.flatMap { index in
            let place = places[index], side = place.size * TokenView.margin, frame = CGRect(around: place.center, width: side, height: side)
            return switch skin.store {
            case .jar, .pig, .water:
                [piece(skin.token(index, part: shade.part), frame.offsetBy(dx: shade.offset.dx * side, dy: shade.offset.dy * side), turn: place.turn),
                 piece(skin.token(index, dim: place.dim, part: .bare), frame, turn: place.turn)]
            case .open, .safe:
                [piece(skin.token(index, dim: place.dim).lit(skin, scheme), frame, turn: place.turn)]
            }
        }
        let photos = skin.store.resting.map { piece($0.cell, $0.frame) }
        // 罐子、小猪只有后壁在东西后面；保险柜的柜身和拨盘都在后面，前面只有门。
        let behind = switch skin.store {
        case .jar, .pig: 1
        case .safe: 2
        case .water, .open: 0
        }
        return (photos.prefix(behind) + heap + photos.dropFirst(behind)).compactMap { $0 }
    }
}
