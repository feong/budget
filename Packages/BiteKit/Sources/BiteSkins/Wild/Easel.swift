import CoreGraphics
import Foundation
import Metal
import Synchronization

/// 几片活的地方画起来共用的几样：屏幕要的格式、现编译着色器、把照片读成一页一页的、画成一张图。
package enum Easel {
    /// 屏幕那一层要用的格式：和照片一样，存的是屏幕上的颜色，混合也照这个算。
    package static let format = MTLPixelFormat.bgra8Unorm
    package static var space: CGColorSpace? { CGColorSpace(name: CGColorSpace.displayP3) }

    /// 编译 Resources 里的 `<name>.msl`，前面接上 `after` 那几份。头一次一两秒，系统会记住编译好的，下次打开就快了。
    static func library(_ name: String, after: [String] = [], _ device: MTLDevice) throws -> MTLLibrary {
        let source = try (after + [name]).map { part in
            guard let file = Darkroom.file(part, "msl") else { throw CocoaError(.fileNoSuchFile) }
            return try String(contentsOf: file, encoding: .utf8)
        }.joined(separator: "\n")
        // 哪个系统上都按 iOS 18 的那一版语言编译：在新系统上编得过，旧系统上就编得过。
        let options = MTLCompileOptions()
        options.languageVersion = .version3_2
        return try device.makeLibrary(source: source, options: options)
    }

    /// 怎么叠到底下的颜色上：直接盖掉；乘过透明度的叠上去；亮的加上去；两个里取大的；颜色不动，只比远近。
    enum Blend { case cover, over, add, most, none }

    /// 一对着色器。`samples` 是一个像素取几处，`depth` 是要不要比远近。
    static func pipe(_ library: MTLLibrary, _ vertex: String, _ fragment: String, _ blend: Blend = .over, samples: Int = 1, depth: Bool = false,
                     format: MTLPixelFormat = Easel.format) throws -> MTLRenderPipelineState {
        let plan = MTLRenderPipelineDescriptor()
        plan.rasterSampleCount = samples
        plan.vertexFunction = library.makeFunction(name: vertex)
        plan.fragmentFunction = library.makeFunction(name: fragment)
        if depth { plan.depthAttachmentPixelFormat = .depth32Float }
        let color: MTLRenderPipelineColorAttachmentDescriptor = plan.colorAttachments[0]
        color.pixelFormat = format
        color.isBlendingEnabled = blend != .cover
        color.destinationRGBBlendFactor = blend == .over ? .oneMinusSourceAlpha : .one
        color.destinationAlphaBlendFactor = blend == .over ? .oneMinusSourceAlpha : .one
        if blend == .most { (color.rgbBlendOperation, color.alphaBlendOperation) = (.max, .max) }
        if blend == .none { color.writeMask = [] }
        return try library.device.makeRenderPipelineState(descriptor: plan)
    }

    /// `wild.msl` 里那张四面接得上的杂色，先画好。
    static func grain(_ library: MTLLibrary, _ device: MTLDevice) throws -> MTLTexture? {
        let side = 256, plan = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .rgba8Unorm, width: side, height: side, mipmapped: true)
        plan.usage = [.renderTarget, .shaderRead]
        plan.storageMode = .private
        let pipe = try pipe(library, "sheet", "speckle", .cover, format: .rgba8Unorm), pass = MTLRenderPassDescriptor()
        guard let sheet = device.makeTexture(descriptor: plan), let queue = device.makeCommandQueue(), let buffer = queue.makeCommandBuffer() else { return nil }
        pass.colorAttachments[0].texture = sheet
        pass.colorAttachments[0].loadAction = .dontCare
        guard let encoder = buffer.makeRenderCommandEncoder(descriptor: pass) else { return nil }
        encoder.setRenderPipelineState(pipe)
        encoder.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 3)
        encoder.endEncoding()
        guard let blit = buffer.makeBlitCommandEncoder() else { return nil }
        blit.generateMipmaps(for: sheet)
        blit.endEncoding()
        buffer.commit()
        // 等它真的画好（在后台，几毫秒）：画的那一头是另一条队列，不会等这边，机器忙时第一帧会用到半成品。
        buffer.waitUntilCompleted()
        return sheet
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

    /// 算好缩小的几级：画得比拍的时候小时才不会一粒一粒地闪。算完了才回来，见 `grain`。
    static func shrink(_ albums: [MTLTexture], _ device: MTLDevice) -> Bool {
        guard let queue = device.makeCommandQueue(), let buffer = queue.makeCommandBuffer(), let blit = buffer.makeBlitCommandEncoder() else { return false }
        for album in albums { blit.generateMipmaps(for: album) }
        blit.endEncoding()
        buffer.commit()
        buffer.waitUntilCompleted()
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

/// 一帧一帧地交给 GPU：画着上一帧时已经在备下一帧，每样数据三份轮着用。
@MainActor final class Reel {
    private let queue: MTLCommandQueue
    /// 三份，每份里每样数据一块。
    private let shelves: [[MTLBuffer]]
    private var turn = 0
    private let slots = DispatchSemaphore(value: 3)
    /// 有一帧的东西多得显卡一遍装不下。这时不占内存的图（`Ground.Sheets`）没法分几遍接着画，整帧作废；出过一次，以后就换成占内存的。
    nonisolated static let overflowed = Atomic(false)

    /// `rooms` 是每样数据最多多少字节。
    init?(_ device: MTLDevice, rooms: [Int]) {
        guard let queue = device.makeCommandQueue() else { return nil }
        self.queue = queue
        shelves = (0..<3).map { _ in rooms.compactMap { device.makeBuffer(length: $0, options: .storageModeShared) } }
        guard shelves.allSatisfy({ $0.count == rooms.count }) else { return nil }
    }

    /// 备一帧：`body` 拿到这一帧用的几块数据，把要画的排好；排好就交上去，不等画完。
    func roll(_ body: (MTLCommandBuffer, [MTLBuffer]) -> Void) -> MTLCommandBuffer? {
        guard let buffer = queue.makeCommandBuffer() else { return nil }
        slots.wait()
        let slots = slots
        buffer.addCompletedHandler { done in
            if (done.error as? MTLCommandBufferError)?.code == .memoryless { Self.overflowed.store(true, ordering: .relaxed) }
            slots.signal()
        }
        turn = (turn + 1) % shelves.count
        body(buffer, shelves[turn])
        buffer.commit()
        return buffer
    }
}

extension MTLBuffer {
    /// 把一排数据放进去，放不下的不要。放进去几个。
    func fill<Item>(_ items: [Item]) -> Int {
        let count = min(items.count, length / MemoryLayout<Item>.stride)
        items.withUnsafeBytes { bytes in
            if let start = bytes.baseAddress, count > 0 { contents().copyMemory(from: start, byteCount: count * MemoryLayout<Item>.stride) }
        }
        return count
    }
}
