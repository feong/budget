import CoreGraphics
import Foundation
import ImageIO
import SwiftUI

/// 照片文件里的一格。同一组的几份并排拍在一个文件里，读一次就都有了。
package struct Cell: Hashable, Sendable {
    package var file: String
    package var index: Int
    /// 这个文件一共几格，每格一样宽。
    package var count: Int
    /// 比照片本来的样子暗几档，最多 `Darkroom.deepest`。堆在一起时，被前面挡住光的用。
    package var dim: Int

    package init(_ file: String, _ index: Int = 0, of count: Int = 1, dim: Int = 0) {
        self.file = file
        self.index = index
        self.count = count
        self.dim = dim
    }
}

/// 一张照片，和它在画布上占的位置。照片都由 `SkinStudio` 照着这里的名字和大小拍好，放在 Resources 里。
public struct Photo: Hashable, Sendable {
    package var cell: Cell
    /// 东西本身占的地方。
    package var subject: CGRect
    /// 整张照片占的地方，比东西本身多出来的是影子。
    package var frame: CGRect

    package init(_ cell: Cell, of subject: CGRect, frame: CGRect) {
        self.cell = cell
        self.subject = subject
        self.frame = frame
    }

    /// 东西四边各多留一点，给影子。光从左上来，所以右边和下面留得多。
    init(_ cell: Cell, of subject: CGRect, left: CGFloat, top: CGFloat, right: CGFloat, bottom: CGFloat) {
        self.init(cell, of: subject, frame: CGRect(x: subject.minX - left, y: subject.minY - top,
                                                   width: subject.width + left + right, height: subject.height + top + bottom))
    }

    /// 挪到别处。
    package func moved(by offset: CGSize) -> Photo {
        Photo(cell, of: subject.offsetBy(dx: offset.width, dy: offset.height), frame: frame.offsetBy(dx: offset.width, dy: offset.height))
    }
}

extension CGRect {
    init(around center: CGPoint, width: CGFloat, height: CGFloat) {
        self.init(x: center.x - width / 2, y: center.y - height / 2, width: width, height: height)
    }
}

/// 把照片摆到它的位置上。
struct PhotoView: View {
    var photo: Photo

    var body: some View {
        Shown(cell: photo.cell)
            .frame(width: photo.frame.width, height: photo.frame.height)
            .position(x: photo.frame.midX, y: photo.frame.midY)
    }
}

/// 照片本身，撑满给它的地方。
struct Shown: View {
    var cell: Cell

    var body: some View {
        if let image = Darkroom.photo(cell) {
            Image(decorative: image, scale: 1).resizable().interpolation(.high)
        }
    }
}

/// 照片只从文件里读一次，之后留在内存里。内存紧张时系统会自己清掉，下次用到再读。
package enum Darkroom {
    private final class Shelf: @unchecked Sendable {
        // NSCache 本身可以在几个线程里同时用。
        let photos = NSCache<NSString, CGImage>()
    }
    private static let shelf = Shelf()
    /// 最暗是第几档。每一档比前一档少一成多的光。
    static let deepest = 3

    package static func photo(_ cell: Cell) -> CGImage? {
        let key = "\(cell.file) \(cell.index) \(cell.dim)" as NSString
        if let ready = shelf.photos.object(forKey: key) { return ready }
        if cell.dim > 0 {
            let darker = dimmed(cell)
            if let darker { shelf.photos.setObject(darker, forKey: key) }
            return darker
        }
        guard let file = Bundle.module.url(forResource: cell.file, withExtension: "heic"),
              let source = CGImageSourceCreateWithURL(file as CFURL, nil),
              let whole = CGImageSourceCreateImageAtIndex(source, 0, nil), let space = whole.colorSpace
        else { return nil }
        // 现在就解码，画成屏幕直接能用的格式，上屏时不用再转。一条里的每一格都留下来，后面几份就不用再读文件了。
        let width = whole.width / cell.count
        for index in 0..<cell.count {
            guard let canvas = CGContext(data: nil, width: width, height: whole.height, bitsPerComponent: 8, bytesPerRow: 0, space: space,
                                         bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue)
            else { return nil }
            canvas.setBlendMode(.copy)
            canvas.draw(whole, in: CGRect(x: -index * width, y: 0, width: whole.width, height: whole.height))
            guard let one = canvas.makeImage() else { return nil }
            shelf.photos.setObject(one, forKey: "\(cell.file) \(index) 0" as NSString)
        }
        return shelf.photos.object(forKey: key)
    }

    /// 同一张照片压暗几档。挡在前面的是一样的东西，光在它们之间弹几次才照得进来，每弹一次就多染一层自己的颜色，
    /// 所以是越暗越浓，不是发灰发黑。提前画好，比每一帧现算省事。
    private static func dimmed(_ cell: Cell) -> CGImage? {
        var plain = cell
        plain.dim = 0
        guard let image = photo(plain), let space = image.colorSpace,
              let canvas = CGContext(data: nil, width: image.width, height: image.height, bitsPerComponent: 8, bytesPerRow: 0, space: space,
                                     bitmapInfo: image.bitmapInfo.rawValue),
              let bytes = canvas.data?.assumingMemoryBound(to: UInt8.self)
        else { return nil }
        canvas.draw(image, in: CGRect(x: 0, y: 0, width: image.width, height: image.height))
        let dim = Double(cell.dim)
        let curve = (0...255).map { Int(255 * pow(0.93, dim) * pow(Double($0) / 255, 1 + 0.22 * dim)) }
        for pixel in stride(from: 0, to: canvas.bytesPerRow * canvas.height, by: 4) {
            // 存的是乘过透明度的颜色，先除回去再查表。
            let alpha = Int(bytes[pixel + 3])
            guard alpha > 0 else { continue }
            for at in pixel..<pixel + 3 { bytes[at] = UInt8(curve[min(Int(bytes[at]) * 255 / alpha, 255)] * alpha / 255) }
        }
        return canvas.makeImage()
    }
}

public extension Skins {
    /// 先把一种皮肤要用的照片读好，等画面用到时就不会卡一下。`store`：连存放处的一起读。`covers`：连还没轮到的日子盖着的一起读。
    /// 几个文件同时读。
    static func load(_ skin: any Skin, counts: [Int], scheme: ColorScheme, store: Bool, covers: Bool = false) {
        var cells = store ? skin.store.photos.map(\.cell) + [skin.token(0)] : []
        for count in Set(counts) where Board.counts.contains(count) {
            cells += [skin.back(count: count, scheme: scheme), skin.piece(0, of: count), skin.front(count: count)].compactMap { $0?.cell }
            if covers, let cover = skin.cover(count: count, scheme: scheme)?.photo { cells.append(cover.cell) }
        }
        let files = Array(Set(cells))
        DispatchQueue.concurrentPerform(iterations: files.count) { _ = Darkroom.photo(files[$0]) }
        // 罐子里靠后的几份比照片暗，从刚读好的照片画出来。
        guard store, skin.store == .jar else { return }
        let darker = (0..<skin.token(0).count).flatMap { variant in (1...Darkroom.deepest).map { skin.token(variant, dim: $0) } }
        DispatchQueue.concurrentPerform(iterations: darker.count) { _ = Darkroom.photo(darker[$0]) }
    }
}
