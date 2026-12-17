import CoreGraphics
import Foundation

/// 钞票的印刷层。全是自己设计的示意纹样：扭索花纹、橘子徽记、一条金属安全条；不写面额，不参照任何真钞。
enum Artwork {
    static let size = CGSize(width: 236, height: 118)
    static let scale = 6.0

    /// 一格一个像素，xyz 是线性颜色，w 是油墨厚度；金属条记作 2。
    static func banknote() throws -> (pixels: [SIMD4<Float>], width: Int, height: Int) {
        let width = Int(size.width * scale), height = Int(size.height * scale)
        let color = try canvas(width, height), ink = try canvas(width, height)
        for context in [color, ink] {
            context.translateBy(x: 0, y: CGFloat(height))
            context.scaleBy(x: scale, y: -scale)
            context.setLineCap(.round)
        }
        ink.setFillColor(CGColor(gray: 0, alpha: 1))
        ink.fill(CGRect(origin: .zero, size: size))
        paper(color)
        let pen = Pen(color: color, ink: ink)
        engrave(pen)

        // 安全条：只在 ink 里记成最亮，颜色由着色器给。
        let strip = CGRect(x: 170, y: 0, width: 9, height: size.height)
        var pixels: [SIMD4<Float>] = []
        pixels.reserveCapacity(width * height)
        guard let a = color.data?.assumingMemoryBound(to: UInt8.self), let b = ink.data?.assumingMemoryBound(to: UInt8.self) else {
            throw Trouble("钞票画不出来")
        }
        for y in 0..<height {
            for x in 0..<width {
                let i = y * color.bytesPerRow + x * 4, j = y * ink.bytesPerRow + x * 4
                func linear(_ byte: UInt8) -> Float {
                    let c = Float(byte) / 255
                    return c <= 0.04045 ? c / 12.92 : pow((c + 0.055) / 1.055, 2.4)
                }
                let at = CGPoint(x: Double(x) / scale, y: Double(y) / scale)
                // 金属条上冲出一串小圆孔，露出底下的纸。
                let hole = hypot(at.x - strip.midX, (at.y - 5).truncatingRemainder(dividingBy: 10) - 5) < 1.7
                let foil = strip.contains(at) && !hole
                pixels.append(SIMD4(linear(a[i]), linear(a[i + 1]), linear(a[i + 2]), foil ? 2 : Float(b[j]) / 255))
            }
        }
        return (pixels, width, height)
    }

    private static func canvas(_ width: Int, _ height: Int) throws -> CGContext {
        guard let space = CGColorSpace(name: CGColorSpace.displayP3),
              let context = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0, space: space,
                                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
        else { throw Trouble("画布开不出来") }
        return context
    }

    private static func color(_ hex: UInt32, _ alpha: CGFloat = 1) -> CGColor {
        CGColor(colorSpace: CGColorSpace(name: CGColorSpace.displayP3)!,
                components: [CGFloat(hex >> 16 & 255) / 255, CGFloat(hex >> 8 & 255) / 255, CGFloat(hex & 255) / 255, alpha])!
    }

    /// 同一笔同时落在颜色和油墨厚度上。
    private struct Pen {
        var color: CGContext
        var ink: CGContext

        func stroke(_ path: CGPath, _ hex: UInt32, _ alpha: CGFloat = 1, width: CGFloat, weight: CGFloat = 0.7) {
            color.addPath(path)
            color.setStrokeColor(Artwork.color(hex, alpha))
            color.setLineWidth(width)
            color.strokePath()
            ink.addPath(path)
            ink.setStrokeColor(CGColor(gray: 1, alpha: weight * alpha))
            ink.setLineWidth(width)
            ink.strokePath()
        }

        func fill(_ path: CGPath, _ hex: UInt32, _ alpha: CGFloat = 1, weight: CGFloat = 0.7) {
            color.addPath(path)
            color.setFillColor(Artwork.color(hex, alpha))
            color.fillPath()
            ink.addPath(path)
            ink.setFillColor(CGColor(gray: 1, alpha: weight * alpha))
            ink.fillPath()
        }
    }

    private static func paper(_ context: CGContext) {
        let colors = [color(0xCFE9D6), color(0xE9F3DC), color(0xC4E4D2)] as CFArray
        let gradient = CGGradient(colorsSpace: CGColorSpace(name: CGColorSpace.displayP3), colors: colors, locations: [0, 0.5, 1])!
        context.drawLinearGradient(gradient, start: .zero, end: CGPoint(x: size.width, y: 0), options: [])
    }

    private static func curve(_ range: ClosedRange<Double>, steps: Int, _ point: (Double) -> CGPoint) -> CGPath {
        let path = CGMutablePath()
        for k in 0...steps {
            let p = point(range.lowerBound + (range.upperBound - range.lowerBound) * Double(k) / Double(steps))
            if k == 0 { path.move(to: p) } else { path.addLine(to: p) }
        }
        return path
    }

    /// 一圈扭索花纹：同一条起伏的圆，错开相位画很多遍。
    private static func rosette(_ pen: Pen, at c: CGPoint, radius: Double, lobes: Double, depth: Double, turns: Int, hex: UInt32, width: CGFloat) {
        for k in 0..<turns {
            let phase = Double(k) / Double(turns) * 2 * .pi
            pen.stroke(curve(0...(2 * .pi), steps: 360) { a in
                let r = radius * (1 - depth + depth * cos(lobes * a + phase))
                return CGPoint(x: c.x + cos(a) * r, y: c.y + sin(a) * r)
            }, hex, 0.85, width: width)
        }
    }

    private static func engrave(_ pen: Pen) {
        let deep: UInt32 = 0x1F6B4E, mid: UInt32 = 0x4C9A77, pale: UInt32 = 0x7DBB9C, gold: UInt32 = 0xC98F3F
        // 底纹：一层极细的波浪。
        for k in 0..<60 {
            let y0 = Double(k) * 2.1 - 3
            pen.stroke(curve(0...236, steps: 240) { x in
                CGPoint(x: x, y: y0 + 2.2 * sin(x / 19 + Double(k) * 0.33) + 1.1 * sin(x / 6.6 - Double(k) * 0.21))
            }, pale, 0.42, width: 0.32, weight: 0.3)
        }
        // 四边的细框，内外两道，中间一串小波。
        for (inset, width) in [(3.4, 0.8), (5.2, 0.32)] {
            pen.stroke(CGPath(roundedRect: CGRect(origin: .zero, size: size).insetBy(dx: inset, dy: inset), cornerWidth: 5, cornerHeight: 5, transform: nil),
                       deep, 0.9, width: width)
        }
        // 上下两条交织的花边。露在钱包外面的主要就是上面这条。
        for y0 in [14.0, 104.0] {
            for k in 0..<6 {
                let phase = Double(k) / 6 * 2 * .pi
                pen.stroke(curve(44...160, steps: 400) { x in
                    let t = (x - 44) / 116, swell = 0.35 + 0.65 * pow(sin(t * 6 * .pi), 2)
                    return CGPoint(x: x, y: y0 + 4.9 * swell * sin(t * 12 * .pi + phase))
                }, k % 2 == 0 ? deep : mid, 0.9, width: 0.5)
            }
        }
        // 角上的小花。
        for c in [CGPoint(x: 24, y: 14), CGPoint(x: 208, y: 14), CGPoint(x: 24, y: 104), CGPoint(x: 208, y: 104)] {
            pen.fill(CGPath(ellipseIn: CGRect(x: c.x - 7.2, y: c.y - 7.2, width: 14.4, height: 14.4), transform: nil), 0xF3F8E9, 0.95, weight: 0)
            rosette(pen, at: c, radius: 7.0, lobes: 8, depth: 0.22, turns: 5, hex: deep, width: 0.36)
            rosette(pen, at: c, radius: 3.7, lobes: 5, depth: 0.35, turns: 4, hex: gold, width: 0.34)
        }
        // 正中的大花，里面是少了一瓣的橘子。
        let c = CGPoint(x: 112, y: 59)
        pen.fill(CGPath(ellipseIn: CGRect(x: c.x - 34, y: c.y - 34, width: 68, height: 68), transform: nil), 0xF0F7E4, 0.92, weight: 0)
        rosette(pen, at: c, radius: 34, lobes: 14, depth: 0.13, turns: 10, hex: mid, width: 0.4)
        rosette(pen, at: c, radius: 26, lobes: 9, depth: 0.10, turns: 6, hex: deep, width: 0.4)
        pen.stroke(CGPath(ellipseIn: CGRect(x: c.x - 18, y: c.y - 18, width: 36, height: 36), transform: nil), gold, 1, width: 1.8)
        for k in 0..<8 where k != 1 {
            let a = -Double.pi / 2 + (Double(k) + 0.5) * .pi / 4, half = Double.pi / 8 - 0.10
            let wedge = CGMutablePath()
            wedge.move(to: CGPoint(x: c.x + cos(a) * 3.2, y: c.y + sin(a) * 3.2))
            wedge.addArc(center: c, radius: 14.6, startAngle: a - half, endAngle: a + half, clockwise: false)
            wedge.closeSubpath()
            pen.fill(wedge, gold, 0.92)
        }
        // 两侧的竖线纹。
        for k in 0..<9 {
            let x = 20 + Double(k) * 2.2
            pen.stroke(curve(38...80, steps: 60) { y in CGPoint(x: x + 2.6 * sin((y - 38) / 42 * 2 * .pi), y: y) }, mid, 0.8, width: 0.45)
        }
    }
}
