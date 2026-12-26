import CoreGraphics
import Foundation
import ImageIO
import UniformTypeIdentifiers

/// 洗出来的照片：屏幕上的颜色（Display P3，已编码、已乘透明度）。
struct Print {
    var width: Int
    var height: Int
    var pixels: [SIMD4<Float>]

    private init(_ negative: Negative, _ develop: (Int) -> SIMD4<Float>) {
        width = negative.width
        height = negative.height
        pixels = (0..<negative.width * negative.height).map(develop)
    }

    /// 只要东西本身，别的地方透明。
    static func solid(_ negative: Negative) -> Print {
        Print(negative) { index in
            let light = negative.portion[index] + negative.holder[index]
            return SIMD4(Develop.color(light) * light.w, light.w)
        }
    }

    /// 不是颜色，是记下来的一个数（草皮每一处有多高）：原样写成灰色。
    static func level(_ negative: Negative) -> Print {
        Print(negative) { index in
            let film = negative.portion[index] + negative.holder[index]
            return SIMD4(SIMD3(repeating: film.w > 0.0005 ? film.x / film.w : 0), 1)
        }
    }

    /// 桌面上的影子：比没挡住时（`open`）暗了多少，就盖多黑的一层。`strength` 是浓淡，`fade` 是离照片的边多少像素开始收淡。
    static func shadow(_ negative: Negative, open: Float, strength: Float, fade: Float = 40) -> Print {
        // 东西边缘只露出一丝桌面，噪点最多，和旁边的匀一匀。影子本来就是糊的，看不出来。
        let table = negative.blurred(negative.table, reach: 3)
        return Print(negative) { index in
            let light = table[index]
            guard light.w > 0.004 else { return .zero }
            let left = min(max(light.brightness / light.w / open, 0), 1)
            let dark = max(1 - pow(left, 1 / 2.2) - 0.035, 0) / 0.965
            let alpha = dark * strength * negative.inset(index, fade)
            // 影子不是死黑，带一点暖。
            return SIMD4(0.11, 0.07, 0.04, 1) * alpha
        }
    }

    /// 落在上面的影子是什么颜色，要抹开多少像素才看不出一处处的碎。金箔上偏褐，折痕粗；水底的是深青色，
    /// 和 App 里自己游的鱼的影子一样，要比夜里的水还深，不然深色模式下影子反倒亮起来。
    struct Rough {
        var color: SIMD3<Float>
        var reach: Int
        static let foil = Rough(color: SIMD3(0.17, 0.08, 0.02), reach: 14)
        static let water = Rough(color: SIMD3(0.02, 0.10, 0.12), reach: 3)
    }

    /// 一份，连同它落在底下的影子。`empty` 是拿走以后的样子，两张一比就知道底下暗了多少、染上了什么颜色。
    /// `rough`：底下是皱过的金箔那样细碎的东西，一处处对不上（箔还像镜子，拿走这一份，映在里面的也跟着变），
    /// 抹得更匀，影子只算深浅，染成给的这个颜色。不然那些碎点躺在原处看不出，这一份一飞起来就跟着跑。
    /// `shade`：影子留几成。盖子的影子要在 0.4 以下，App 里才分得清哪些是影子、哪些是盖子本身（`Darkroom.parted`）。
    static func piece(_ negative: Negative, over empty: Negative, rough: Rough? = nil, shade: Float = 1) -> Print {
        // 两张照片的噪点不一样，各自抹匀了再比。不然噪点也会当成影子，平时看不出，这一份一挪开就露出来。
        func ground(_ film: Negative) -> [SIMD4<Float>] { film.blurred(zip(film.holder, film.table).map { $0 + $1 }, reach: rough?.reach ?? 2) }
        let below = ground(negative), bare = ground(empty), near = negative.beside()
        return Print(negative) { index in
            let own = negative.portion[index], front = SIMD4(Develop.color(own) * own.w, own.w)
            guard below[index].w > 0.02, bare[index].w > 0.02 else { return front }
            if let rough {
                let left = below[index].brightness / below[index].w / (bare[index].brightness / bare[index].w)
                let alpha = max(1 - pow(min(left, 1), 1 / 2.2) - 0.02, 0) * (1 - own.w) * near[index] * negative.inset(index)
                return front + SIMD4(rough.color, 1) * alpha * shade
            }
            let now = Develop.color(below[index]), before = Develop.color(bare[index])
            // 本来就很暗的通道（橘子皮几乎没有蓝色）不按比例算，不然一点噪点也会变成影子。
            let drop = (before - now) / SIMD3(max(before.x, 0.25), max(before.y, 0.25), max(before.z, 0.25))
            let dark = min(max(drop.x, drop.y, drop.z, 0), 1)
            let alpha = Develop.faint(dark)
            guard alpha > 0 else { return front }
            let tint = (now - before * (1 - dark)).clamped(lowerBound: .zero, upperBound: .one) * (alpha / dark)
            return front + SIMD4(tint, alpha) * (1 - own.w) * near[index] * negative.inset(index) * shade
        }
    }

    /// 页面上压过的痕迹：比平的页面（`flat`）暗的地方盖一点 `ink`，亮的地方添一点白，别处全透明，自己没有底色。`dark`、`light` 是两样各留几成。
    static func trace(_ negative: Negative, over flat: Negative, ink: SIMD3<Float>, dark: Float, light: Float) -> Print {
        let pressed = negative.blurred(negative.table, reach: 1), even = flat.blurred(flat.table, reach: 12)
        return Print(negative) { index in
            guard pressed[index].w > 0.02, even[index].w > 0.02 else { return .zero }
            let shade = pow(pressed[index].brightness / pressed[index].w / (even[index].brightness / even[index].w), 1 / 2.2)
            let low = max(1 - shade - 0.02, 0) * dark, high = max(shade - 1 - 0.01, 0) * light
            return SIMD4(ink, 1) * low + SIMD4(repeating: 1) * high
        }
    }

    /// 玻璃：背后换成纯黑、纯白各拍一次。黑底上看到的就是它自己的反光，两张差多少就是透过去多少。
    static func glass(black: Negative, white: Negative) -> Print {
        Print(black) { index in
            let night = black.portion[index], day = white.portion[index]
            guard night.w > 0.0005, day.w > 0.0005 else { return .zero }
            let shine = Develop.color(night), pass = Develop.color(day) - shine
            // 正对着看几乎是透明的，发灰的那一点去掉，只留边上的深和亮处的反光。
            let alpha = min(max(1 - (pass.x + pass.y + pass.z) / 3 - 0.10, 0) / 0.90, 1)
            let light = (shine - 0.06).clamped(lowerBound: .zero, upperBound: .one) / 0.94
            return SIMD4(light, max(alpha, light.max())) * night.w
        }
    }

    /// 有颜色的玻璃：三种颜色透过去的不一样多，可照片只有一个不透明度。按透得最少的那种颜色定，
    /// 别的颜色多透过去的，当后面有 `behind` 那么亮补上。`glass` 那样取平均，粉玻璃会灰掉。
    static func tinted(black: Negative, white: Negative, behind: Float = 0.80) -> Print {
        Print(black) { index in
            let night = black.portion[index], day = white.portion[index]
            guard night.w > 0.0005, day.w > 0.0005 else { return .zero }
            // 和 `glass` 一样，正对着看时发灰的那一点去掉。
            let shine = Develop.color(night), zero = SIMD3<Float>.zero, one = SIMD3<Float>.one
            let pass = ((Develop.color(day) - shine).clamped(lowerBound: zero, upperBound: one) / 0.90).clamped(lowerBound: zero, upperBound: one)
            let least = pass.min(), light = (shine - 0.05).clamped(lowerBound: zero, upperBound: one) / 0.95
            let color = (light + (pass - least) * behind).clamped(lowerBound: zero, upperBound: one)
            return SIMD4(color, max(1 - least, color.max())) * night.w
        }
    }

    /// 只要本色（着色器里标志位 512 拍的），不打灯，也不洗：App 里自己打光的标本用。
    static func coat(_ negative: Negative) -> Print {
        Print(negative) { index in
            let film = negative.portion[index]
            guard film.w > 0.0005 else { return .zero }
            return SIMD4(Develop.encoded(film / film.w), 1) * film.w
        }
    }

    /// 只要深浅：每一处比摊平在灯下的桌面（`open`，也是 0.8 的白）亮几成。白是 `Lagoon` 那边的 `Specimen.brightest`。
    static func tone(_ negative: Negative, open: Float, brightest: Float) -> Print {
        Print(negative) { index in
            let film = negative.portion[index]
            guard film.w > 0.0005 else { return .zero }
            let shade = film.brightness / film.w / open / brightest
            return SIMD4(Develop.encoded(SIMD4(repeating: shade)), 1) * film.w
        }
    }

    /// 已经画好的一张图（`LagoonPaint`、`MeadowPaint` 画的）。
    init(_ picture: CGImage) throws {
        width = picture.width
        height = picture.height
        guard let space = CGColorSpace(name: CGColorSpace.displayP3),
              let canvas = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4, space: space,
                                     bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue), let bytes = canvas.data
        else { throw Trouble("画不进去") }
        canvas.draw(picture, in: CGRect(x: 0, y: 0, width: width, height: height))
        let dots = bytes.assumingMemoryBound(to: UInt8.self)
        pixels = (0..<width * height).map { SIMD4(Float(dots[$0 * 4]), Float(dots[$0 * 4 + 1]), Float(dots[$0 * 4 + 2]), Float(dots[$0 * 4 + 3])) / 255 }
    }

    /// 几格从左到右拼成一条。每格一样大。
    static func strip(_ cells: [Print]) -> Print {
        guard var whole = cells.first, cells.count > 1 else { return cells[0] }
        whole.pixels = (0..<whole.height).flatMap { row in cells.flatMap { $0.pixels[(row * $0.width)..<((row + 1) * $0.width)] } }
        whole.width *= cells.count
        return whole
    }

    /// 把 `other` 盖在上面。
    func under(_ other: Print) -> Print {
        var result = self
        for index in pixels.indices { result.pixels[index] = other.pixels[index] + pixels[index] * (1 - other.pixels[index].w) }
        return result
    }

    /// 每个像素本来的颜色（不乘透明度）。透明的地方也填上旁边的颜色：HEIC 把颜色和透明度分开压，
    /// 而颜色压得更粗，那里要是黑的，黑色就会渗进边缘，留下一圈杂点。
    private func spread() -> [SIMD4<Float>] {
        // 一层层缩小一半，直到只剩一点；再从小到大，空着的地方用小图里的颜色补上。
        // 影子虽然淡，也要留住自己的颜色；淡到一成以下颜色不可靠，才越来越多地用旁边的。
        var levels = [(width, height, pixels.map { $0.w > 0 ? $0 * (min($0.w * 10, 1) / $0.w) : .zero })]
        while let (w, h, fine) = levels.last, w > 1 || h > 1 {
            let half = ((w + 1) / 2, (h + 1) / 2)
            var small = [SIMD4<Float>](repeating: .zero, count: half.0 * half.1)
            for y in 0..<h { for x in 0..<w { small[y / 2 * half.0 + x / 2] += fine[y * w + x] } }
            levels.append((half.0, half.1, small.map { $0.w > 1 ? $0 / $0.w : $0 }))
        }
        var below = levels.removeLast()
        for (w, h, fine) in levels.reversed() {
            var full = fine
            for y in 0..<h {
                for x in 0..<w { full[y * w + x] += below.2[y / 2 * below.0 + x / 2] * max(1 - fine[y * w + x].w, 0) }
            }
            below = (w, h, full)
        }
        return below.2.map { $0.w > 0 ? $0 / $0.w : .zero }
    }

    func image() throws -> CGImage {
        var bytes = [UInt8](repeating: 0, count: width * height * 4)
        for (index, color) in spread().enumerated() {
            for channel in 0..<3 { bytes[index * 4 + channel] = UInt8(min(max(color[channel], 0), 1) * 255 + 0.5) }
            bytes[index * 4 + 3] = UInt8(min(max(pixels[index].w, 0), 1) * 255 + 0.5)
        }
        guard let space = CGColorSpace(name: CGColorSpace.displayP3),
              let provider = CGDataProvider(data: Data(bytes) as CFData),
              let image = CGImage(width: width, height: height, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: width * 4, space: space,
                                  bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.last.rawValue),
                                  provider: provider, decode: nil, shouldInterpolate: true, intent: .defaultIntent)
        else { throw Trouble("图片拼不出来") }
        return image
    }

    func save(to url: URL) throws {
        guard let file = CGImageDestinationCreateWithURL(url as CFURL, UTType.heic.identifier as CFString, 1, nil) else {
            throw Trouble("写不了 \(url.path)")
        }
        CGImageDestinationAddImage(file, try image(), [kCGImageDestinationLossyCompressionQuality: 0.8] as CFDictionary)
        guard CGImageDestinationFinalize(file) else { throw Trouble("写不了 \(url.path)") }
    }
}

/// 从光到屏幕颜色。
enum Develop {
    static let exposure: Float = 0.80

    /// 这个像素里，被这一层盖住的那部分是什么颜色。亮部慢慢收住，不一下子变成死白。
    static func color(_ light: SIMD4<Float>) -> SIMD3<Float> {
        guard light.w > 0.0005 else { return .zero }
        var out = SIMD3<Float>()
        for channel in 0..<3 {
            let x = max(light[channel] / light.w * exposure, 0), knee: Float = 0.72
            let y = x < knee ? x : knee + (1 - knee) * tanh((x - knee) / (1 - knee) * 0.82)
            out[channel] = y <= 0.0031308 ? y * 12.92 : 1.055 * pow(y, 1 / 2.4) - 0.055
        }
        return out
    }

    /// 线性的值换成屏幕上的，不调亮暗。
    static func encoded(_ light: SIMD4<Float>) -> SIMD3<Float> {
        var out = SIMD3<Float>()
        for channel in 0..<3 {
            let y = min(max(light[channel], 0), 1)
            out[channel] = y <= 0.0031308 ? y * 12.92 : 1.055 * pow(y, 1 / 2.4) - 0.055
        }
        return out
    }

    /// 淡得看不见的影子当没有，不然照片的方框会隐隐露出来。
    static func faint(_ alpha: Float) -> Float { max(0, min(alpha, 0.97) - 0.016) }
}

extension Negative {
    /// 离照片的边太近时影子慢慢淡掉，不会齐刷刷切断。
    func inset(_ index: Int, _ fade: Float = 40) -> Float {
        let x = index % width, y = index / width
        let edge = Float(min(x, width - 1 - x, y, height - 1 - y)) / fade
        let t = min(edge, 1)
        return t * t * (3 - 2 * t)
    }

    /// 影子只落在东西旁边，再远的差别都是噪点。光从左上来，所以右下方留得远一点。紧挨着是 1，离远了慢慢到 0。
    fileprivate func beside() -> [Float] {
        let cover = blurred(portion.map { SIMD4(0, 0, 0, $0.w) }, reach: 18).map(\.w)
        return cover.indices.map { index in
            let x = index % width, y = index / width
            let most = (0...2).reduce(Float(0)) { most, step in
                let x = x - step * 11, y = y - step * 15
                return x >= 0 && y >= 0 ? max(most, cover[y * width + x]) : most
            }
            let t = min(most / 0.12, 1)
            return t * t * (3 - 2 * t)
        }
    }

    /// 把一层抹匀：横竖各抹两遍。每个像素都带着份量，抹完一除，没有东西的地方不会把旁边带黑。
    fileprivate func blurred(_ source: [SIMD4<Float>], reach: Int) -> [SIMD4<Float>] {
        var layer = source
        func sweep(_ count: Int, _ length: Int, _ at: (Int, Int) -> Int) {
            for line in 0..<count {
                var sum = SIMD4<Float>.zero
                let row = (0..<length).map { layer[at(line, $0)] }
                for k in -reach..<length {
                    if k + reach < length { sum += row[k + reach] }
                    if k - reach - 1 >= 0 { sum -= row[k - reach - 1] }
                    if k >= 0 { layer[at(line, k)] = sum / Float(reach * 2 + 1) }
                }
            }
        }
        for _ in 0..<2 {
            sweep(height, width) { $0 * width + $1 }
            sweep(width, height) { $1 * width + $0 }
        }
        return layer
    }

    /// 裁出其中一块，用像素算。伸出去的部分是空白。
    func crop(x: Int, y: Int, width: Int, height: Int) -> Negative {
        func cut(_ layer: [SIMD4<Float>]) -> [SIMD4<Float>] {
            (0..<width * height).map { index in
                let column = x + index % width, row = y + index / width
                guard (0..<self.width).contains(column), (0..<self.height).contains(row) else { return .zero }
                return layer[row * self.width + column]
            }
        }
        return Negative(width: width, height: height, portion: cut(portion), holder: cut(holder), table: cut(table))
    }
}

extension SIMD4<Float> {
    var brightness: Float { x * 0.3 + y * 0.6 + z * 0.1 }
}
