import Accelerate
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
    package var part: Part

    /// 整张照片，还是只要东西本身、只要它的影子。罐子里的东西会滚，两样分开画，影子才一直在右下方。
    package enum Part: Hashable, Sendable {
        case whole
        /// 东西本身，照片里拍下的影子去掉了。
        case bare
        /// 照东西的轮廓做的影子：模糊 `blur` 个像素，最浓到 `strength`，染成照片里影子的颜色。
        /// 还在东西底下，没有挪开，画的时候再往右下挪。
        case shade(blur: Double, strength: Double)
        /// 照片里拍下的影子，`bare` 原地叠在它上面，和整张照片几乎一样（只差在东西的毛边）。
        /// 东西挡住的地方照片里没有，照四周的影子补上，羊蹦起来时，身子底下的草地也是暗的。
        case cast
    }

    package init(_ file: String, _ index: Int = 0, of count: Int = 1, dim: Int = 0, part: Part = .whole) {
        self.file = file
        self.index = index
        self.count = count
        self.dim = dim
        self.part = part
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
        let key = Self.key(cell)
        if let ready = shelf.photos.object(forKey: key) { return ready }
        if cell.dim > 0 || cell.part != .whole {
            // 暗几档的从同一样不暗的画出来，东西本身、影子从整张照片分出来。
            let made = cell.dim > 0 ? dimmed(cell) : parted(cell)
            if let made { shelf.photos.setObject(made, forKey: key) }
            return made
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
            shelf.photos.setObject(one, forKey: Self.key(Cell(cell.file, index, of: cell.count)))
        }
        return shelf.photos.object(forKey: key)
    }

    /// 一时用不上的先扔掉（草地上的羊动完了，头的那几格），下次用到再读。
    package static func forget(_ cells: [Cell]) {
        for cell in cells { shelf.photos.removeObject(forKey: key(cell)) }
    }

    private static func key(_ cell: Cell) -> NSString {
        "\(cell.file) \(cell.index) \(cell.dim) \(cell.part)" as NSString
    }

    /// 把照片里的东西和影子分开。拍下的影子都不浓（不透明度在 0.4 以下），东西本身几乎不透明，按不透明度就分得开：
    /// 0.4 以下算影子，往上越来越算东西本身。东西朝光的那一边的边缘因此细了不到半个像素，看不出来。
    /// 影子不用拍下的那个，照东西本身的轮廓另做：拍下的影子贴着东西的样子，东西一转就对不上了。
    private static func parted(_ cell: Cell) -> CGImage? {
        var whole = cell
        whole.part = .whole
        guard let image = photo(whole), let space = image.colorSpace,
              let canvas = CGContext(data: nil, width: image.width, height: image.height, bitsPerComponent: 8, bytesPerRow: 0, space: space,
                                     bitmapInfo: image.bitmapInfo.rawValue),
              let bytes = canvas.data?.assumingMemoryBound(to: UInt8.self)
        else { return nil }
        canvas.setBlendMode(.copy)
        canvas.draw(image, in: CGRect(x: 0, y: 0, width: image.width, height: image.height))
        let width = canvas.width, height = canvas.height, row = canvas.bytesPerRow
        // 存的是乘过透明度的颜色，一个点四个字节：蓝、绿、红、透明度。
        func each(_ body: (_ pixel: Int, _ at: Int) -> Void) {
            for y in 0..<height {
                for x in 0..<width { body(y * row + x * 4, y * width + x) }
            }
        }
        switch cell.part {
        case .whole:
            return image
        case .bare:
            each { pixel, _ in
                let alpha = Int(bytes[pixel + 3])
                guard alpha > 0 else { return }
                let kept = solid(alpha)
                for at in pixel..<pixel + 3 { bytes[at] = UInt8(Int(bytes[at]) * kept / alpha) }
                bytes[pixel + 3] = UInt8(kept)
            }
        case .shade(let blur, let strength):
            // 影子的颜色：照片里只有影子的那些点平均起来。透光的东西（草莓、石榴籽）影子带着自己的颜色。
            var outline = [UInt8](repeating: 0, count: width * height)
            var red = 0, green = 0, blue = 0, seen = 0
            each { pixel, at in
                let alpha = Int(bytes[pixel + 3])
                outline[at] = UInt8(solid(alpha))
                guard alpha > 13, alpha < 90 else { return }
                red += Int(bytes[pixel + 2]) * 255 / alpha
                green += Int(bytes[pixel + 1]) * 255 / alpha
                blue += Int(bytes[pixel]) * 255 / alpha
                seen += 1
            }
            let soft = blurred(outline, width: width, height: height, sigma: blur)
            let tint = seen > 0 ? (red / seen, green / seen, blue / seen) : (0, 0, 0)
            each { pixel, at in
                let alpha = min(Int((Double(soft[at]) * strength).rounded()), 255)
                bytes[pixel] = UInt8(tint.2 * alpha / 255)
                bytes[pixel + 1] = UInt8(tint.1 * alpha / 255)
                bytes[pixel + 2] = UInt8(tint.0 * alpha / 255)
                bytes[pixel + 3] = UInt8(alpha)
            }
        case .cast:
            // 只有影子的点（`bare` 一点都没留的）原样留着。沾着东西的点，连东西的毛边，照片里都看不到底下的影子，
            // 拿四周的影子补：只在看得到影子的点上取平均（模糊这些点，再除掉它们的权重）。
            // 毛边那一圈不照原样分：原样分的话，剩下的是一圈淡淡的东西本身的颜色，羊蹦起来，草地上就留着一圈白边。
            var known = [UInt8](repeating: 0, count: width * height), weight = known, hidden = [Bool](repeating: false, count: width * height)
            var red = 0, green = 0, blue = 0, seen = 0
            each { pixel, at in
                let alpha = Int(bytes[pixel + 3])
                guard solid(alpha) == 0 else {
                    hidden[at] = true
                    return
                }
                weight[at] = 255
                known[at] = UInt8(alpha)
                if alpha > 13, alpha < 90 {
                    red += Int(bytes[pixel + 2]) * 255 / alpha
                    green += Int(bytes[pixel + 1]) * 255 / alpha
                    blue += Int(bytes[pixel]) * 255 / alpha
                    seen += 1
                }
            }
            // 挡住的那一块有一只羊那么大，模糊得够宽，中间才补得到。
            let sum = blurred(known, width: width, height: height, sigma: Double(min(width, height)) * 0.09)
            let room = blurred(weight, width: width, height: height, sigma: Double(min(width, height)) * 0.09)
            let tint = seen > 0 ? (red / seen, green / seen, blue / seen) : (0, 0, 0)
            each { pixel, at in
                guard hidden[at] else { return }
                let alpha = room[at] > 0 ? min(Int(sum[at]) * 255 / Int(room[at]), 255) : 0
                bytes[pixel] = UInt8(tint.2 * alpha / 255)
                bytes[pixel + 1] = UInt8(tint.1 * alpha / 255)
                bytes[pixel + 2] = UInt8(tint.0 * alpha / 255)
                bytes[pixel + 3] = UInt8(alpha)
            }
        }
        return canvas.makeImage()
    }

    /// 不透明度（0…255）里算东西本身的那一份。
    private static func solid(_ alpha: Int) -> Int {
        min(max((alpha - 102) * 255 / 153, 0), 255)
    }

    /// 三遍方框模糊，差不多就是标准差 `sigma` 个像素的高斯模糊。照片外面当作什么都没有。
    private static func blurred(_ plane: [UInt8], width: Int, height: Int, sigma: Double) -> [UInt8] {
        var one = plane, two = [UInt8](repeating: 0, count: plane.count)
        // 三遍宽 w 的方框，方差是 (w² - 1) / 4。宽要是单数。
        let side = UInt32(2 * Int(((4 * sigma * sigma + 1).squareRoot() - 1) / 2 + 0.5) + 1)
        one.withUnsafeMutableBytes { first in
            two.withUnsafeMutableBytes { second in
                var a = vImage_Buffer(data: first.baseAddress, height: vImagePixelCount(height), width: vImagePixelCount(width), rowBytes: width)
                var b = vImage_Buffer(data: second.baseAddress, height: vImagePixelCount(height), width: vImagePixelCount(width), rowBytes: width)
                for pass in 0..<3 {
                    if pass % 2 == 0 {
                        vImageBoxConvolve_Planar8(&a, &b, nil, 0, 0, side, side, 0, vImage_Flags(kvImageBackgroundColorFill))
                    } else {
                        vImageBoxConvolve_Planar8(&b, &a, nil, 0, 0, side, side, 0, vImage_Flags(kvImageBackgroundColorFill))
                    }
                }
            }
        }
        // 单数遍以后落在第二块里。
        return two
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
        guard store else { return }
        let variants = 0..<skin.token(0).count
        switch skin.store {
        case .jar:
            // 罐子里的东西本身和影子分开画，从刚读好的照片分出来；靠后的几份比照片暗，再从分出来的画。
            let parts = variants.flatMap { [skin.token($0, part: .bare), skin.token($0, part: skin.shade.part)] }
            DispatchQueue.concurrentPerform(iterations: parts.count) { _ = Darkroom.photo(parts[$0]) }
            let darker = variants.flatMap { variant in (1...Darkroom.deepest).map { skin.token(variant, dim: $0, part: .bare) } }
            DispatchQueue.concurrentPerform(iterations: darker.count) { _ = Darkroom.photo(darker[$0]) }
        case .pen:
            // 羊圈里的羊走起来身子一颠一颠，影子留在草地上，也分开画。
            let parts = variants.flatMap { [skin.token($0, part: .bare), skin.token($0, part: .cast)] }
            DispatchQueue.concurrentPerform(iterations: parts.count) { _ = Darkroom.photo(parts[$0]) }
        case .safe:
            break
        }
    }
}
