import Accelerate
import CoreGraphics
import Foundation
import ImageIO
import SwiftUI
import WidgetKit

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
        /// 东西挡住的地方照片里没有，照四周的影子补上，盖子拿起来时，底下也是暗的。
        case cast
    }

    package init(_ file: String, _ index: Int = 0, of count: Int = 1, dim: Int = 0, part: Part = .whole) {
        self.file = file
        self.index = index
        self.count = count
        self.dim = dim
        self.part = part
    }

    /// 夜里自己亮着的皮肤（`Skin.glows`），深色模式下换成夜里拍的那张。
    package func lit(_ skin: any Skin, _ scheme: ColorScheme) -> Cell {
        guard skin.glows, scheme == .dark else { return self }
        var cell = self
        cell.file += "-dark"
        return cell
    }
}

/// 一张照片，和它在画布上占的位置。照片都由 `SkinStudio` 照着这里的名字和大小拍好，放在 Resources 里。
public struct Photo: Hashable, Sendable {
    package var cell: Cell
    /// 东西本身占的地方。
    package var subject: CGRect
    /// 整张照片占的地方，比东西本身多出来的是影子。
    package var frame: CGRect
    /// 画出来是拍的时候的几倍。几种份数共用一张照片的（蓝莓、草莓、羊），份数少的画大些，份数多的画小些。
    package var zoom: CGFloat

    package init(_ cell: Cell, of subject: CGRect, frame: CGRect, zoom: CGFloat = 1) {
        self.cell = cell
        self.subject = subject
        self.frame = frame
        self.zoom = zoom
    }

    /// 东西四边各多留一点，给影子。光从左上来，所以右边和下面留得多。
    init(_ cell: Cell, of subject: CGRect, left: CGFloat, top: CGFloat, right: CGFloat, bottom: CGFloat) {
        self.init(cell, of: subject, frame: CGRect(x: subject.minX - left, y: subject.minY - top,
                                                   width: subject.width + left + right, height: subject.height + top + bottom))
    }

    /// 几种份数共用的一份：`box` 是它在着色器里原来的大小，`margin` 是四边给影子多留的，画的时候都放大到 `scale` 倍；照片是按 `shot` 倍拍的。
    init(_ cell: Cell, at center: CGPoint, box: CGSize, margin: EdgeInsets, scale: CGFloat, shot: CGFloat) {
        self.init(cell, of: CGRect(around: center, width: box.width * scale, height: box.height * scale),
                  left: margin.leading * scale, top: margin.top * scale, right: margin.trailing * scale, bottom: margin.bottom * scale)
        zoom = scale / shot
    }

    /// 拍的时候的大小，东西的中心不动。
    package var natural: Photo {
        func grown(_ rect: CGRect) -> CGRect {
            CGRect(x: subject.midX + (rect.minX - subject.midX) / zoom, y: subject.midY + (rect.minY - subject.midY) / zoom,
                   width: rect.width / zoom, height: rect.height / zoom)
        }
        return Photo(cell, of: grown(subject), frame: grown(frame))
    }

    /// 见 `Cell.lit`。
    package func lit(_ skin: any Skin, _ scheme: ColorScheme) -> Photo {
        var photo = self
        photo.cell = cell.lit(skin, scheme)
        return photo
    }

    /// 挪到别处。
    package func moved(by offset: CGSize) -> Photo {
        Photo(cell, of: subject.offsetBy(dx: offset.width, dy: offset.height), frame: frame.offsetBy(dx: offset.width, dy: offset.height), zoom: zoom)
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
        Shown(cell: photo.cell, zoom: photo.zoom)
            .frame(width: photo.frame.width, height: photo.frame.height)
            .position(x: photo.frame.midX, y: photo.frame.midY)
    }
}

/// 照片本身，撑满给它的地方。
struct Shown: View {
    var cell: Cell
    /// 画出来是拍的时候的几倍（`Photo.zoom`）。
    var zoom: CGFloat = 1
    @Environment(\.photoScale) private var scale
    @Environment(\.photoAccent) private var accent

    var body: some View {
        if let image = Darkroom.photo(cell, scale: Board.photoScale(scale, zoom: zoom)) {
            Image(decorative: image, scale: 1).resizable().interpolation(.high)
                .widgetAccentedRenderingMode(accent)
        }
    }
}

public extension EnvironmentValues {
    /// 次要的小字写多实，见 `Palette.quiet`。
    @Entry var quiet = 0.55
    /// 照片按原来的几成读，1 是原样。小组件能用的内存很少，板子画得小，就只读那么大的（见 `Board.photoScale`）。
    @Entry var photoScale: Double = 1
    /// 不用立体的旋转（`rotation3DEffect`）：翻跟头、翻面都省掉，停着时看不出差别。小组件都要这样：
    /// 板子上只要有一处用了，哪怕转的是 0 度，桌面重画时后面的字也会停在上一次的样子，花掉了钱数却没变。
    @Entry var flat = false
    /// 小组件着色时照片怎么画。不设的话系统只看不透明的地方，整张照片涂成一片颜色，看不出哪份花掉了。
    @Entry var photoAccent: WidgetAccentedRenderingMode? = nil
}

public extension Board {
    /// 画板子的照片在画布上 1 点拍几个像素（`SkinStudio` 照这个拍）。存放处里单独一份的照片另算。
    static let photoDensity: CGFloat = 3.2

    /// 板子画成边长 `size` 点、屏幕 1 点 `displayScale` 个像素时，照片读原样的几成就够。
    /// 往上凑到 0.05 的整数倍：大小差一点的几块板（小号、中号的小组件）共用读好的那一份。
    static func photoScale(size: CGFloat, displayScale: CGFloat) -> Double {
        let needed = Double(size * displayScale / side / photoDensity)
        return min((needed * 20).rounded(.up) / 20, 1)
    }

    /// 画得比拍的时候大的要多读一点，画得小的少读一点。按原样读的（App 里）不管，用读好的那一份。
    internal static func photoScale(_ scale: Double, zoom: CGFloat) -> Double {
        scale < 1 && zoom != 1 ? min((scale * Double(zoom) * 20 - 0.001).rounded(.up) / 20, 1) : scale
    }
}

/// 照片只从文件里读一次，之后留在内存里。内存紧张时系统会自己清掉，下次用到再读。
package enum Darkroom {
    private final class Shelf: @unchecked Sendable {
        // NSCache 本身可以在几个线程里同时用。
        private let photos = NSCache<NSString, CGImage>()

        /// 小组件里用时只记得住最近几张：系统给它的内存很少（一般说是 30 MB），「每天随机」时时间线上几天的皮肤各不相同，
        /// 全留着就超了。留 6 MB 的话，轮到热气球、企鹅、水母的那几天最高到 29 MB，留 4.5 MB 是 26–27 MB。
        init(widget: Bool) {
            if widget { photos.totalCostLimit = 4_500_000 }
        }

        subscript(key: NSString) -> CGImage? {
            get { photos.object(forKey: key) }
            set {
                guard let newValue else { return photos.removeObject(forKey: key) }
                photos.setObject(newValue, forKey: key, cost: newValue.bytesPerRow * newValue.height)
            }
        }
    }
    private static let shelf = Shelf(widget: Bundle.main.bundleURL.pathExtension == "appex")
    /// 最暗是第几档。每一档比前一档少一成多的光。
    static let deepest = 3

    /// 照片放在哪。小组件扩展里不另放一份（`project.yml` 里构建完就删掉），读外面 App 里的那份，省下 20 MB。
    private static let folder: Bundle? = {
        let main = Bundle.main.bundleURL, name = "BiteKit_BiteSkins.bundle"
        guard main.pathExtension == "appex", !FileManager.default.fileExists(atPath: main.appending(path: name).path) else { return .module }
        // 小组件装在 App 里面：LeaveABite.app/PlugIns/LeaveABiteWidgets.appex。
        return Bundle(url: main.deletingLastPathComponent().deletingLastPathComponent().appending(path: name))
    }()

    /// 和照片放在一起的一个文件。
    static func file(_ name: String, _ kind: String) -> URL? { folder?.url(forResource: name, withExtension: kind) }

    /// `scale` 是读原样的几成（见 `Board.photoScale`），不到 1 时直接按小的解码。
    package static func photo(_ cell: Cell, scale: Double = 1) -> CGImage? {
        let scale = min(max(scale, 0.05), 1)
        let key = Self.key(cell, scale)
        if let ready = shelf[key] { return ready }
        if cell.dim > 0 || cell.part != .whole {
            // 暗几档的从同一样不暗的画出来，东西本身、影子从整张照片分出来。
            let made = cell.dim > 0 ? dimmed(cell, scale) : parted(cell, scale)
            if let made { shelf[key] = made }
            return made
        }
        guard let file = file(cell.file, "heic"),
              let source = CGImageSourceCreateWithURL(file as CFURL, nil),
              let whole = read(source, cells: cell.count, scale: scale), let space = whole.colorSpace
        else { return nil }
        // 现在就解码，画成屏幕直接能用的格式，上屏时不用再转。一条里的每一格都留下来，后面几份就不用再读文件了。
        let width = whole.width / cell.count
        var wanted: CGImage?
        for index in 0..<cell.count {
            guard let canvas = CGContext(data: nil, width: width, height: whole.height, bitsPerComponent: 8, bytesPerRow: 0, space: space,
                                         bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue)
            else { return nil }
            canvas.setBlendMode(.copy)
            canvas.draw(whole, in: CGRect(x: -index * width, y: 0, width: whole.width, height: whole.height))
            guard let one = canvas.makeImage() else { return nil }
            shelf[Self.key(Cell(cell.file, index, of: cell.count), scale)] = one
            if index == cell.index { wanted = one }
        }
        // 不从架子上再拿：小组件里架子小，刚放上去的可能已经被挤掉了。
        return wanted
    }

    /// 读出整张照片。不到原样大小的，让解码器直接给小的：先解出原样再缩，小组件一下子就要多占好几 MB。
    /// 一个文件里并排几格时，缩完每格还是一样宽的整数个像素，切开时不会差半个像素。
    private static func read(_ source: CGImageSource, cells: Int, scale: Double) -> CGImage? {
        guard scale < 1 else { return CGImageSourceCreateImageAtIndex(source, 0, nil) }
        guard let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
              let width = properties[kCGImagePropertyPixelWidth] as? Int, let height = properties[kCGImagePropertyPixelHeight] as? Int,
              width > 0, height > 0
        else { return nil }
        let row = max(Int((Double(width / cells) * scale).rounded()), 1) * cells
        // 给的是长边缩到多少。并排几格的照片都是横着长的，宽正好是 `row`。
        let longest = width >= height ? row : max(Int((Double(height * row) / Double(width)).rounded()), 1)
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceThumbnailMaxPixelSize: longest,
            kCGImageSourceShouldCacheImmediately: true,
        ]
        return CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary)
    }

    /// 一时用不上的先扔掉（草地上的羊动完了，头的那几格），下次用到再读。
    package static func forget(_ cells: [Cell]) {
        for cell in cells { shelf[key(cell, 1)] = nil }
    }

    private static func key(_ cell: Cell, _ scale: Double) -> NSString {
        "\(cell.file) \(cell.index) \(cell.dim) \(cell.part) \(scale)" as NSString
    }

    /// 把照片里的东西和影子分开。拍下的影子都不浓（不透明度在 0.4 以下），东西本身几乎不透明，按不透明度就分得开：
    /// 0.4 以下算影子，往上越来越算东西本身。东西朝光的那一边的边缘因此细了不到半个像素，看不出来。
    /// 影子不用拍下的那个，照东西本身的轮廓另做：拍下的影子贴着东西的样子，东西一转就对不上了。
    private static func parted(_ cell: Cell, _ scale: Double) -> CGImage? {
        var whole = cell
        whole.part = .whole
        guard let image = photo(whole, scale: scale), let space = image.colorSpace,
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
            let soft = blurred(outline, width: width, height: height, sigma: blur * scale)
            let tint = seen > 0 ? (red / seen, green / seen, blue / seen) : (0, 0, 0)
            // 影子糊开的比照片四周留的边还宽时（拿起来的盖子），越靠照片的边越淡，不然会在那里切出一条直线。
            func fade(_ length: Int) -> [Double] {
                (0..<length).map { place in
                    let t = min((Double(min(place, length - 1 - place)) + 0.5) / max(1.2 * blur * scale, 1), 1)
                    return t * t * (3 - 2 * t)
                }
            }
            let across = fade(width), down = fade(height)
            each { pixel, at in
                let alpha = min(Int((Double(soft[at]) * strength * across[at % width] * down[at / width]).rounded()), 255)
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
    static func blurred(_ plane: [UInt8], width: Int, height: Int, sigma: Double) -> [UInt8] {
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
    private static func dimmed(_ cell: Cell, _ scale: Double) -> CGImage? {
        var plain = cell
        plain.dim = 0
        guard let image = photo(plain, scale: scale), let space = image.colorSpace,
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
    /// `board`：板子上的几份也读。App 里自己动的（`Skin.wild`）不用照片，正用着它们时不读。几个文件同时读。
    static func load(_ skin: any Skin, counts: [Int], scheme: ColorScheme, store: Bool, covers: Bool = false, board: Bool = true) {
        var cells = store ? skin.store.photos.map(\.cell) + [skin.token(0).lit(skin, scheme)] : [], layers: [Cell] = []
        if store, skin.wild == .water { cells.append(Lilies.photo.cell) }
        if board, let scene = skin.scene(scheme) { cells.append(scene.cell) }
        for count in Set(counts) where Board.counts.contains(count) {
            if board { cells += [skin.back(count: count, scheme: scheme), skin.piece(0, of: count).lit(skin, scheme), skin.front(count: count)].compactMap { $0?.cell } }
            if board, covers { cells += [skin.asleep(0, of: count, scheme: scheme)?.lit(skin, scheme).cell].compactMap { $0 } }
            if covers, let cover = skin.cover(count: count, scheme: scheme) {
                cells += [cover.photo?.cell].compactMap { $0 }
                layers += cover.layers
            }
        }
        let files = Array(Set(cells))
        DispatchQueue.concurrentPerform(iterations: files.count) { _ = Darkroom.photo(files[$0]) }
        // 几种份数的盖子常是同一张，只拆一次。
        let lids = Array(Set(layers))
        DispatchQueue.concurrentPerform(iterations: lids.count) { _ = Darkroom.photo(lids[$0], scale: Cover.detail(lids[$0].part)) }
        guard store else { return }
        let variants = 0..<skin.token(0).count
        switch skin.store {
        case .jar, .pig:
            // 罐子里的东西本身和影子分开画，从刚读好的照片分出来；靠后的几份比照片暗，再从分出来的画。
            let parts = variants.flatMap { [skin.token($0, part: .bare), skin.token($0, part: skin.shade.part)] }
            DispatchQueue.concurrentPerform(iterations: parts.count) { _ = Darkroom.photo(parts[$0]) }
            let darker = variants.flatMap { variant in (1...Darkroom.deepest).map { skin.token(variant, dim: $0, part: .bare) } }
            DispatchQueue.concurrentPerform(iterations: darker.count) { _ = Darkroom.photo(darker[$0]) }
        case .water:
            // 鱼朝哪边影子都在右下方，也分开画。
            let parts = variants.flatMap { [skin.token($0, part: .bare), skin.token($0, part: skin.shade.part)] }
            DispatchQueue.concurrentPerform(iterations: parts.count) { _ = Darkroom.photo(parts[$0]) }
        case .open, .safe:
            break
        }
    }
}
