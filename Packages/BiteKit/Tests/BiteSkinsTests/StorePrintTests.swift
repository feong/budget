import BiteCore
import CoreGraphics
import SwiftUI
import Testing
@testable import BiteSkins

/// 架子上的小罐子整个画成一张（12-25）：要和 `StoreView` 一张张摆出来的一样。
@MainActor struct StorePrintTests {
    static func pixels(_ view: some View, scheme: ColorScheme) throws -> (bytes: [UInt8], side: (Int, Int)) {
        // 四周多留一圈，影子也比。
        let renderer = ImageRenderer(content: view.padding(16).environment(\.colorScheme, scheme).background(Color(white: 0.5)))
        renderer.scale = 3
        let image = try #require(renderer.cgImage)
        var bytes = [UInt8](repeating: 0, count: image.width * image.height * 4)
        let canvas = try #require(CGContext(data: &bytes, width: image.width, height: image.height, bitsPerComponent: 8, bytesPerRow: image.width * 4,
                                            space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
        canvas.draw(image, in: CGRect(x: 0, y: 0, width: image.width, height: image.height))
        return (bytes, (image.width, image.height))
    }

    @Test(arguments: SkinID.allCases) func looksLikeTheStoreAtRest(id: SkinID) throws {
        let skin = Skins.skin(id)
        // 架子上两种大小：平常 44 点宽，小屏幕 36 点。
        for (portions, scheme, width) in [(0, ColorScheme.light, 44.0), (1, .dark, 44), (9, .light, 36), (40, .dark, 44), (500, .light, 44), (500, .dark, 36)] {
            let scale = width / StoreView.size.width
            let store = try Self.pixels(StoreView(skin: skin, portions: portions).scaleEffect(scale)
                .frame(width: width, height: StoreView.size.height * scale), scheme: scheme)
            let print = try Self.pixels(StorePrint(skin: skin, portions: portions, width: width), scheme: scheme)
            #expect(store.side == print.side)
            var off = 0, worst = 0, seen = 0
            for at in store.bytes.indices {
                let far = abs(Int(store.bytes[at]) - Int(print.bytes[at]))
                off += far
                worst = max(worst, far)
                if store.bytes[at] != store.bytes[at % 4] { seen += 1 }
            }
            let count = Double(store.bytes.count)
            // 缩小时取样差一点：44 点宽最多 0.6，36 点宽最多 0.92。前后次序反了、没分明暗、门画到东西后面、偏了半个点，都到 2.6 以上（12-25 试过，44 点宽）。
            #expect(Double(off) / count < 1.3, "\(id) \(portions) 平均差 \(Double(off) / count)，最多差 \(worst)")
            // 真的画了东西。一份都没存时，水里、草地上什么都没有。
            #expect(portions == 0 && skin.wild != nil ? seen == 0 : Double(seen) / count > 0.005)
        }
    }
}
