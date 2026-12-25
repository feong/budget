import CoreGraphics
import Foundation
import Metal
import simd

/// 把那片水（`Lagoon`）画出来：水底、光网、鱼影、鱼、涟漪。着色器在 `lagoon.msl`，头一次用时在后台现编译（一两秒），系统会记住编译好的，
/// 下次打开就快了（零点几秒）；用着别的皮肤时先编好（`prepare`）。只管画：鱼在哪、镜头在哪都是 `Lagoon` 算好给的（`Shot`）。
@MainActor public final class LagoonPaint {
    /// 这一帧的水。和 `lagoon.msl` 里的 `Water` 一一对应，改一边要改另一边。下面两个也是。
    struct Water {
        var size: SIMD2<Float>
        var scroll: SIMD2<Float>
        var time: Float
        var night: Float
        var detail: Float
        var rings: Int32
    }

    struct Ring {
        var at: SIMD2<Float>
        var age: Float
        var force: Float
    }

    struct Fish {
        typealias Point = SIMD2<Float>
        /// 脊背上的点，从嘴尖到尾巴尖，隔得一样远。
        var spine: (Point, Point, Point, Point, Point, Point, Point, Point, Point, Point, Point, Point)
        var unit: Float
        var deep: Float
        var seen: Float
        var coat: Int32
        var arms: SIMD2<Float>

        static let nodes = 12

        init(spine points: [SIMD2<Double>], unit: Double, deep: Double, seen: Double, coat: Int, arms: SIMD2<Double>) {
            let p = points.map { Point(Float($0.x), Float($0.y)) }
            spine = (p[0], p[1], p[2], p[3], p[4], p[5], p[6], p[7], p[8], p[9], p[10], p[11])
            self.unit = Float(unit)
            self.deep = Float(deep)
            self.seen = Float(seen)
            self.coat = Int32(coat)
            self.arms = SIMD2(Float(arms.x), Float(arms.y))
        }
    }

    /// 一帧里要画的全部。
    public struct Shot {
        /// 画面多大，点。
        var size: CGSize
        /// 镜头走了多远，点：水底和水面的波跟着挪。
        var scroll: SIMD2<Double>
        var time: Double
        /// 0 是白天，1 是夜里。
        var night: Double
        /// 从最底下的画起。
        var fish: [Fish]
        var rings: [Ring]
    }

    /// 最多几圈涟漪、几条鱼一起画。
    static let mostRings = 12, mostFish = 96
    /// 光网一点几个像素。原来是 1.5，只有屏幕一半细：光聚得比一个像素还窄的地方画不全，线断成一节一节的，像串珠。
    static let detail = 3

    private let kit: Kit
    private let queue: MTLCommandQueue
    private var sheets: Sheets?
    /// 画着上一帧时已经在备下一帧，三份轮着用。
    private var schools: [MTLBuffer] = []
    private var turn = 0
    private let slots = DispatchSemaphore(value: 3)

    private init?(kit: Kit) {
        guard let queue = kit.device.makeCommandQueue() else { return nil }
        self.kit = kit
        self.queue = queue
        schools = (0..<3).compactMap { _ in
            kit.device.makeBuffer(length: Self.mostFish * MemoryLayout<Fish>.stride, options: .storageModeShared)
        }
        guard schools.count == 3 else { return nil }
    }

    /// 在后台编译着色器、读好照片。这台机器画不了就是 nil。
    public static func make(_ device: MTLDevice) async -> LagoonPaint? {
        await Task.detached(priority: .userInitiated) { Kit(device) }.value.flatMap(LagoonPaint.init)
    }

    /// 只编译一遍着色器（`Wild.Kind.prepare`）。
    nonisolated static func prepare() { _ = prepared }
    private nonisolated static let prepared: Void = {
        if let device = MTLCreateSystemDefaultDevice() { _ = Pipes(device) }
    }()

    /// 画一帧到 `target`，交给 GPU 就返回。画不了返回 nil。
    @discardableResult public func draw(_ shot: Shot, to target: MTLTexture) -> MTLCommandBuffer? {
        guard shot.size.width > 0, let sheets = sheets(for: shot.size, target), let buffer = queue.makeCommandBuffer() else { return nil }
        slots.wait()
        let slots = slots
        buffer.addCompletedHandler { _ in slots.signal() }
        turn = (turn + 1) % schools.count
        let school = schools[turn], count = min(shot.fish.count, Self.mostFish), rings = Array(shot.rings.suffix(Self.mostRings))
        shot.fish.withUnsafeBytes { fish in
            if let start = fish.baseAddress, count > 0 { school.contents().copyMemory(from: start, byteCount: count * MemoryLayout<Fish>.stride) }
        }
        var water = Water(size: SIMD2(Float(shot.size.width), Float(shot.size.height)), scroll: SIMD2(Float(shot.scroll.x), Float(shot.scroll.y)),
                          time: Float(shot.time), night: Float(shot.night), detail: Float(sheets.net.width) / Float(shot.size.width), rings: Int32(rings.count))
        let circles = rings.isEmpty ? [Ring(at: .zero, age: 0, force: 0)] : rings

        /// 画一遍：画到哪、清不清、怎么画。
        func pass(_ texture: MTLTexture, clear: Bool, through fine: MTLTexture? = nil, _ body: (MTLRenderCommandEncoder) -> Void) {
            let plan = MTLRenderPassDescriptor()
            plan.colorAttachments[0].texture = fine ?? texture
            plan.colorAttachments[0].resolveTexture = fine == nil ? nil : texture
            plan.colorAttachments[0].loadAction = clear ? .clear : .dontCare
            plan.colorAttachments[0].clearColor = MTLClearColorMake(0, 0, 0, 0)
            plan.colorAttachments[0].storeAction = fine == nil ? .store : .multisampleResolve
            guard let encoder = buffer.makeRenderCommandEncoder(descriptor: plan) else { return }
            encoder.setVertexBytes(&water, length: MemoryLayout<Water>.stride, index: 0)
            encoder.setFragmentBytes(&water, length: MemoryLayout<Water>.stride, index: 0)
            body(encoder)
            encoder.endEncoding()
        }
        func stir(_ encoder: MTLRenderCommandEncoder) {
            encoder.setVertexBytes(circles, length: circles.count * MemoryLayout<Ring>.stride, index: 1)
            encoder.setFragmentBytes(circles, length: circles.count * MemoryLayout<Ring>.stride, index: 1)
        }
        pass(sheets.slopes, clear: false) { encoder in
            stir(encoder)
            encoder.setRenderPipelineState(kit.pipes.slopes)
            encoder.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 3)
        }
        pass(sheets.net, clear: true, through: sheets.fine) { encoder in
            stir(encoder)
            encoder.setRenderPipelineState(kit.pipes.net)
            let cell = 3.0, margin = 60.0
            let columns = Int(((shot.size.width + margin * 2) / cell).rounded(.up)), rows = Int(((shot.size.height + margin * 2) / cell).rounded(.up))
            encoder.drawPrimitives(type: .triangleStrip, vertexStart: 0, vertexCount: (columns + 1) * 2, instanceCount: rows)
        }
        // 缩小的几级用来抹匀（`lagoon.msl` 的 `glow`）。
        if let blit = buffer.makeBlitCommandEncoder() {
            blit.generateMipmaps(for: sheets.net)
            blit.endEncoding()
        }
        let ribbon = 31 * 2
        pass(sheets.shade, clear: true) { encoder in
            guard count > 0 else { return }
            encoder.setRenderPipelineState(kit.pipes.shade)
            encoder.setVertexBuffer(school, offset: 0, index: 1)
            encoder.setFragmentTexture(kit.soft, index: 0)
            encoder.drawPrimitives(type: .triangleStrip, vertexStart: 0, vertexCount: ribbon, instanceCount: count)
        }
        pass(sheets.under, clear: false) { encoder in
            encoder.setRenderPipelineState(kit.pipes.ground)
            encoder.setFragmentTexture(sheets.net, index: 0)
            encoder.setFragmentTexture(sheets.shade, index: 1)
            encoder.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 3)
            encoder.setVertexBuffer(school, offset: 0, index: 1)
            encoder.setFragmentTexture(kit.lights, index: 1)
            encoder.setFragmentTexture(sheets.net, index: 2)
            // 一条一条地画：先两片胸鳍，再身子。叠在一起的几条才分得清上下。
            for index in 0..<count {
                encoder.setRenderPipelineState(kit.pipes.arm)
                encoder.setFragmentTexture(kit.fins, index: 0)
                encoder.drawPrimitives(type: .triangleStrip, vertexStart: 0, vertexCount: 4, instanceCount: 2, baseInstance: index * 2)
                encoder.setRenderPipelineState(kit.pipes.body)
                encoder.setFragmentTexture(kit.coats, index: 0)
                encoder.drawPrimitives(type: .triangleStrip, vertexStart: 0, vertexCount: ribbon, instanceCount: 1, baseInstance: index)
            }
        }
        pass(target, clear: false) { encoder in
            encoder.setRenderPipelineState(kit.pipes.top)
            encoder.setFragmentTexture(sheets.under, index: 0)
            encoder.setFragmentTexture(sheets.slopes, index: 1)
            encoder.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 3)
        }
        buffer.commit()
        return buffer
    }

    /// 画一帧成一张图，`scale` 是 1 点几个像素。出图的程序和测试用。
    package func picture(_ shot: Shot, scale: Double) -> CGImage? {
        Easel.picture(shot.size, scale: scale, kit.device) { draw(shot, to: $0) }
    }

    /// 几条鱼摆好了的一片水，停在一刻：App 图标用（`SkinStudio`）。`coat` 是第几种花纹。
    package func portrait(_ school: [(swim: Swim, coat: Int)], in size: CGSize, night: Bool, scale: Double) -> CGImage? {
        let fish = school.map { one in
            // 从嘴尖到尾巴尖，顺着身子的弧。
            let spine = (0..<Fish.nodes).map { node in
                let at = one.swim.point((0.5 - Double(node) / Double(Fish.nodes - 1)) * one.swim.length)
                return SIMD2(Double(at.x), Double(at.y))
            }
            return Fish(spine: spine, unit: Double(one.swim.length) / 100, deep: 0, seen: 1, coat: one.coat, arms: SIMD2(0.95, 0.80))
        }
        return picture(Shot(size: size, scroll: .zero, time: 9.4, night: night ? 1 : 0, fish: fish, rings: []), scale: scale)
    }

    // MARK: 跟着画面大小走的几张

    private struct Sheets {
        var size: CGSize
        var slopes: MTLTexture, net: MTLTexture, shade: MTLTexture, under: MTLTexture
        /// 光网先画在这上面，一个像素取四处再合成一处：聚得最紧的地方，光折成的三角形比一个像素还细，只取一处会一粒一粒的。
        var fine: MTLTexture
    }

    private func sheets(for size: CGSize, _ target: MTLTexture) -> Sheets? {
        if let sheets, sheets.size == size, sheets.under.width == target.width, sheets.under.height == target.height { return sheets }
        func sheet(_ format: MTLPixelFormat, _ width: Int, _ height: Int, smaller: Int = 1, samples: Int = 1) -> MTLTexture? {
            let plan = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: format, width: max(width, 1), height: max(height, 1), mipmapped: false)
            plan.mipmapLevelCount = smaller
            plan.usage = samples > 1 ? .renderTarget : [.renderTarget, .shaderRead]
            plan.storageMode = .private
            if samples > 1 {
                plan.textureType = .type2DMultisample
                plan.sampleCount = samples
                #if !targetEnvironment(simulator)
                // 画完就合成了，不用占内存。
                if kit.device.supportsFamily(.apple1) { plan.storageMode = .memoryless }
                #endif
            }
            return kit.device.makeTexture(descriptor: plan)
        }
        let width = Int(size.width.rounded(.up)), height = Int(size.height.rounded(.up))
        // 最小的那几级给鱼身上用，要抹开 7 点（`lagoon.msl` 的 `wet`）。
        guard let slopes = sheet(.rg16Float, width, height), let net = sheet(.r16Float, width * Self.detail, height * Self.detail, smaller: 6),
              let shade = sheet(.r8Unorm, width / 2, height / 2), let under = sheet(Easel.format, target.width, target.height),
              let fine = sheet(.r16Float, width * Self.detail, height * Self.detail, samples: Pipes.samples)
        else { return nil }
        let made = Sheets(size: size, slopes: slopes, net: net, shade: shade, under: under, fine: fine)
        sheets = made
        return made
    }

    // MARK: 一次备好的

    /// 编译好的着色器。
    private struct Pipes: @unchecked Sendable {
        let slopes, net, shade, ground, arm, body, top: MTLRenderPipelineState
        static let samples = 4

        init?(_ device: MTLDevice) {
            do {
                let library = try Easel.library("lagoon", device)
                func pipeline(_ vertex: String, _ fragment: String, _ format: MTLPixelFormat, samples: Int = 1,
                              _ blend: (MTLRenderPipelineColorAttachmentDescriptor) -> Void = { _ in }) throws -> MTLRenderPipelineState {
                    let plan = MTLRenderPipelineDescriptor()
                    plan.rasterSampleCount = samples
                    plan.vertexFunction = library.makeFunction(name: vertex)
                    plan.fragmentFunction = library.makeFunction(name: fragment)
                    plan.colorAttachments[0].pixelFormat = format
                    blend(plan.colorAttachments[0])
                    return try device.makeRenderPipelineState(descriptor: plan)
                }
                func over(_ color: MTLRenderPipelineColorAttachmentDescriptor) {
                    color.isBlendingEnabled = true
                    color.destinationRGBBlendFactor = .oneMinusSourceAlpha
                    color.destinationAlphaBlendFactor = .oneMinusSourceAlpha
                }
                slopes = try pipeline("screen", "slopes", .rg16Float)
                // 几片光叠在一起加起来；几条鱼的影子叠在一起不会更黑。
                net = try pipeline("beam", "net", .r16Float, samples: Self.samples) { $0.isBlendingEnabled = true; $0.destinationRGBBlendFactor = .one }
                shade = try pipeline("cast_", "shade", .r8Unorm) { $0.isBlendingEnabled = true; $0.destinationRGBBlendFactor = .one; $0.rgbBlendOperation = .max }
                ground = try pipeline("screen", "ground", Easel.format)
                arm = try pipeline("arm", "paddle", Easel.format, over)
                body = try pipeline("body", "flank", Easel.format, over)
                top = try pipeline("screen", "top", Easel.format)
            } catch {
                assertionFailure("\(error)")
                return nil
            }
        }
    }

    /// 编译好的着色器和标本照片。备好以后不再变，哪个线程都能用。
    private struct Kit: @unchecked Sendable {
        let device: MTLDevice
        let pipes: Pipes
        let coats, fins, lights, soft: MTLTexture

        init?(_ device: MTLDevice) {
            func album(_ file: String, _ count: Int) -> MTLTexture? { Easel.album((0..<count).map { Cell(file, $0, of: count) }, device) }
            guard let pipes = Pipes(device), let coats = album(Specimen.coat, Specimen.coats), let fins = album(Specimen.pectoral, Specimen.coats),
                  let lights = album(Specimen.light, Specimen.lamps), let soft = Self.outline(device), Easel.shrink([coats, fins, lights], device)
            else { return nil }
            self.device = device
            self.pipes = pipes
            self.coats = coats
            self.fins = fins
            self.lights = lights
            self.soft = soft
        }

        /// 影子：照身子的轮廓抹开，四周多留 14（`lagoon.msl` 的 `BLUR`）。几种花纹都一个样子，只做一张。
        private static func outline(_ device: MTLDevice) -> MTLTexture? {
            let cell = Cell(Specimen.coat, 0, of: Specimen.coats), room = 14, width = Int(Specimen.body.width) + room * 2, height = Int(Specimen.body.height) + room * 2
            guard let photo = Darkroom.photo(cell),
                  let canvas = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width, space: CGColorSpaceCreateDeviceGray(),
                                         bitmapInfo: CGImageAlphaInfo.alphaOnly.rawValue),
                  let bytes = canvas.data?.assumingMemoryBound(to: UInt8.self)
            else { return nil }
            canvas.interpolationQuality = .high
            canvas.draw(photo, in: CGRect(x: room, y: room, width: width - room * 2, height: height - room * 2))
            let soft = Darkroom.blurred(Array(UnsafeBufferPointer(start: bytes, count: width * height)), width: width, height: height, sigma: 3.6)
            let plan = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .r8Unorm, width: width, height: height, mipmapped: false)
            guard let sheet = device.makeTexture(descriptor: plan) else { return nil }
            sheet.replace(region: MTLRegionMake2D(0, 0, width, height), mipmapLevel: 0, withBytes: soft, bytesPerRow: width)
            return sheet
        }
    }
}
