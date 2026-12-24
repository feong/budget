import CoreGraphics
import Foundation
import Metal

/// 两片野外（锦鲤的水、羊的草地）画起来共用的几样：屏幕要的格式、现编译着色器、把照片读成一页一页的、画成一张图。
package enum Easel {
    /// 屏幕那一层要用的格式：和照片一样，存的是屏幕上的颜色，混合也照这个算。
    package static let format = MTLPixelFormat.bgra8Unorm
    package static var space: CGColorSpace? { CGColorSpace(name: CGColorSpace.displayP3) }

    /// 编译 Resources 里的 `<name>.msl`。头一次一两秒，系统会记住编译好的，下次打开就快了。
    static func library(_ name: String, _ device: MTLDevice) throws -> MTLLibrary {
        guard let file = Darkroom.file(name, "msl") else { throw CocoaError(.fileNoSuchFile) }
        // 哪个系统上都按 iOS 18 的那一版语言编译：在新系统上编得过，旧系统上就编得过。
        let options = MTLCompileOptions()
        options.languageVersion = .version3_2
        return try device.makeLibrary(source: String(contentsOf: file, encoding: .utf8), options: options)
    }

    /// 几张一样大的照片，一格一页。缩小的几级要另外算（`shrink`）。
    static func album(_ cells: [Cell], _ device: MTLDevice) -> MTLTexture? {
        defer { Darkroom.forget(cells) }
        guard let first = cells.first.flatMap({ Darkroom.photo($0) }) else { return nil }
        let plan = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: format, width: first.width, height: first.height, mipmapped: true)
        plan.textureType = .type2DArray
        plan.arrayLength = cells.count
        guard let album = device.makeTexture(descriptor: plan) else { return nil }
        for (page, cell) in cells.enumerated() {
            guard let photo = Darkroom.photo(cell), photo.width == first.width, photo.height == first.height,
                  let data = photo.dataProvider?.data, let bytes = CFDataGetBytePtr(data)
            else { return nil }
            album.replace(region: MTLRegionMake2D(0, 0, photo.width, photo.height), mipmapLevel: 0, slice: page,
                          withBytes: bytes, bytesPerRow: photo.bytesPerRow, bytesPerImage: photo.bytesPerRow * photo.height)
        }
        return album
    }

    /// 算好缩小的几级：画得比拍的时候小时才不会一粒一粒地闪。
    static func shrink(_ albums: [MTLTexture], _ device: MTLDevice) -> Bool {
        guard let queue = device.makeCommandQueue(), let buffer = queue.makeCommandBuffer(), let blit = buffer.makeBlitCommandEncoder() else { return false }
        for album in albums { blit.generateMipmaps(for: album) }
        blit.endEncoding()
        buffer.commit()
        return true
    }

    /// 画一帧成一张图，`scale` 是 1 点几个像素；`clear` 是底下透明的。出图的程序和测试用。
    @MainActor package static func picture(_ size: CGSize, scale: Double, clear: Bool = false, _ device: MTLDevice, _ draw: (MTLTexture) -> MTLCommandBuffer?) -> CGImage? {
        let width = max(Int((size.width * scale).rounded()), 1), height = max(Int((size.height * scale).rounded()), 1)
        let plan = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: format, width: width, height: height, mipmapped: false)
        plan.usage = [.renderTarget, .shaderRead]
        plan.storageMode = .shared
        guard let target = device.makeTexture(descriptor: plan), let buffer = draw(target) else { return nil }
        buffer.waitUntilCompleted()
        guard buffer.status == .completed, let space,
              let canvas = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4, space: space,
                                     bitmapInfo: (clear ? CGImageAlphaInfo.premultipliedFirst : .noneSkipFirst).rawValue | CGBitmapInfo.byteOrder32Little.rawValue),
              let bytes = canvas.data
        else { return nil }
        target.getBytes(bytes, bytesPerRow: width * 4, from: MTLRegionMake2D(0, 0, width, height), mipmapLevel: 0)
        return canvas.makeImage()
    }
}
