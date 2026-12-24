import CoreGraphics
import Foundation
import Metal
import simd

/// 把那片雪地（`Snow`）画出来：雪、脚印、滑痕、影子、企鹅、飘着的雪。着色器在 `snow.msl`，头一次用时在后台现编译，用着别的皮肤时先编好（`prepare`）。
/// 只管画：企鹅在哪、什么姿势都是 `Snow` 算好给的（`Shot`）。企鹅没有标本照片：GPU 照着一团泥（`snow.msl` 的 `trunk` 那几个）翻出一张网（`Net`），
/// 每一只都是这张网，各自扭头、迈步、趴下。
@MainActor package final class SnowPaint {
    /// 这一帧的雪地。和 `snow.msl` 里的 `Field` 一一对应，改一边要改另一边。下面三个也是。
    struct Field {
        var size: SIMD2<Float>
        var scroll: SIMD2<Float>
        var dusk: SIMD2<Float>
        var turned: Float
        var first: Float
        var words: SIMD4<Float>
        var clear: SIMD2<Float>
        var time: Float
        var night: Float
        var tall: Float
        var bare: Float
    }

    struct Bird {
        /// 脚踩在屏幕上哪里，一个单位几点，朝哪边（0 朝右，往画面深处转为正）。
        var at: SIMD2<Float>
        var size: Float
        var heading: Float
        /// 往前倾，左右晃；头左右扭，低头。
        var lean: Float = 0
        var roll: Float = 0
        var look: Float = 0
        var nod: Float = 0
        /// 趴下去几成，翅膀张开多少，离地多高，迈到哪（-1 到 1）。
        var slide: Float = 0
        var flap: Float = 0
        var hop: Float = 0
        var stride: Float = 0
        /// 有多实；哪一只；蹲下去几成；身上落着多少雪。
        var seen: Float = 1
        var odd: Float = 0
        var squat: Float = 0
        var snow: Float = 0
        /// 它待的那天有多黑。
        var dusk: Float = 0
        private var pad = (Float(0), Float(0), Float(0))

        init(at: SIMD2<Float>, size: Float, heading: Float) { (self.at, self.size, self.heading) = (at, size, heading) }
    }

    /// 雪上的一个印子：正中在屏幕上哪里，前后左右各多宽，点；朝哪边，前头、后头各多深，是不是滑出来的一条里的一截。
    struct Track {
        var at: SIMD2<Float>
        var half: SIMD2<Float>
        var heading: Float
        var deep: Float
        var tail: Float
        var groove: Float

        init(at: SIMD2<Float>, half: SIMD2<Float>, heading: Float, deep: Float, tail: Float? = nil, groove: Bool) {
            (self.at, self.half, self.heading, self.deep, self.tail, self.groove) = (at, half, heading, deep, tail ?? deep, groove ? 1 : 0)
        }
    }

    /// 一团雪末，十来粒：从头上抖下来的，扑倒时溅起来的。
    struct Puff {
        var at: SIMD2<Float>
        var speed: SIMD2<Float>
        var age: Float
        var size: Float
        var seen: Float
        var odd: Float
    }

    /// 一帧里要画的全部。
    struct Shot {
        var size: CGSize
        /// 镜头走了多远，点。
        var scroll: SIMD2<Double>
        /// 每天那一页上写字的一块；存放处里空着的那一块从哪到哪。这两处以外的雪平一点。
        var words = CGRect.zero
        var clear = 212.0...474.0
        /// 镜头左右的两天各有多黑，从左边那天往右边那天走了几成，左边那天的左边在屏幕上哪里。
        var dusk = SIMD2<Float>.zero
        var turned = 0.0
        var first = 0.0
        var time: Double
        /// 0 是白天，1 是夜里。
        var night: Double
        var birds: [Bird]
        var tracks: [Track] = []
        var puffs: [Puff] = []
        /// 照片：只要企鹅和影子，不画雪，底下透明。
        var bare = false
    }

    /// 最多几只企鹅、几个印子、几团雪末一起画。
    static let most = 96, mostTracks = 760, mostPuffs = 24
    /// 雪面隔几点算一次；一格里最多闪一粒，一格多大；最多飘几片。和 `snow.msl` 的 `MESH`、`PLOT`、`flake` 一样。
    private static let mesh = 4.0, plot = 16.0
    /// 画得比这个大（一个单位几点）的用细的那张网。
    private static let near: Float = 0.86

    private let kit: Kit
    private let reel: Reel
    private var sheets: Sheets?

    private init?(kit: Kit) {
        guard let reel = Reel(kit.device, rooms: [Self.most * MemoryLayout<Bird>.stride, Self.mostTracks * MemoryLayout<Track>.stride, Self.mostPuffs * MemoryLayout<Puff>.stride]) else { return nil }
        (self.kit, self.reel) = (kit, reel)
    }

    /// 在后台编译着色器。这台机器画不了就是 nil。
    package static func make(_ device: MTLDevice) async -> SnowPaint? {
        await Task.detached(priority: .userInitiated) { Kit(device) }.value.flatMap(SnowPaint.init)
    }

    /// 只编译一遍着色器（`Wild.Kind.prepare`）。
    nonisolated static func prepare() { _ = prepared }
    private nonisolated static let prepared: Void = {
        if let device = MTLCreateSystemDefaultDevice() { _ = Kit(device) }
    }()

    /// 画一帧到 `target`，交给 GPU 就返回。画不了返回 nil。
    @discardableResult func draw(_ shot: Shot, to target: MTLTexture) -> MTLCommandBuffer? {
        guard shot.size.width > 0, let sheets = sheets(for: target, fine: shot.bare) else { return nil }
        let wide = Double(shot.size.width), high = Double(shot.size.height)
        var field = Field(size: SIMD2(Float(wide), Float(high)), scroll: SIMD2<Float>(shot.scroll), dusk: shot.dusk, turned: Float(shot.turned), first: Float(shot.first),
                          words: SIMD4(Float(shot.words.minX), Float(shot.words.minY), Float(shot.words.maxX), Float(shot.words.maxY)), clear: SIMD2(Float(shot.clear.lowerBound), Float(shot.clear.upperBound)),
                          time: Float(shot.time), night: Float(shot.night), tall: Float(high), bare: shot.bare ? 1 : 0)
        // 近的、大的用细的网，存放处里小的一群用粗的；正淡出、淡入的另画，不然看得见身子里面。
        let solid = shot.birds.filter { $0.seen > 0.996 }, big = solid.filter { $0.size > Self.near }, small = solid.filter { $0.size <= Self.near }, faint = shot.birds.filter { $0.seen <= 0.996 }
        return reel.roll { buffer, rooms in
            let count = rooms[0].fill(big + small + faint), tracks = rooms[1].fill(Array(shot.tracks.suffix(Self.mostTracks))), puffs = rooms[2].fill(Array(shot.puffs.suffix(Self.mostPuffs)))
            func bind(_ encoder: MTLRenderCommandEncoder) {
                encoder.setVertexBytes(&field, length: MemoryLayout<Field>.stride, index: 0)
                encoder.setFragmentBytes(&field, length: MemoryLayout<Field>.stride, index: 0)
            }
            // 影子、脚印先画在一张上：几个影子叠在一起不会更黑。
            let marks = MTLRenderPassDescriptor()
            marks.colorAttachments[0].texture = sheets.marks
            marks.colorAttachments[0].loadAction = .clear
            marks.colorAttachments[0].clearColor = MTLClearColor(red: 0, green: 0, blue: 0, alpha: 0)
            guard let encoder = buffer.makeRenderCommandEncoder(descriptor: marks) else { return }
            bind(encoder)
            if tracks > 0 {
                encoder.setRenderPipelineState(kit.pipes.dent)
                encoder.setVertexBuffer(rooms[1], offset: 0, index: 1)
                encoder.drawPrimitives(type: .triangleStrip, vertexStart: 0, vertexCount: 4, instanceCount: tracks)
            }
            if count > 0 {
                encoder.setRenderPipelineState(kit.pipes.shade)
                encoder.setVertexBuffer(rooms[0], offset: 0, index: 1)
                encoder.drawPrimitives(type: .triangleStrip, vertexStart: 0, vertexCount: 4, instanceCount: count)
            }
            encoder.endEncoding()

            let plan = MTLRenderPassDescriptor()
            plan.colorAttachments[0].texture = sheets.fine
            plan.colorAttachments[0].resolveTexture = target
            plan.colorAttachments[0].loadAction = shot.bare ? .clear : .dontCare
            plan.colorAttachments[0].clearColor = MTLClearColor(red: 0, green: 0, blue: 0, alpha: 0)
            plan.colorAttachments[0].storeAction = .multisampleResolve
            plan.depthAttachment.texture = sheets.depth
            plan.depthAttachment.loadAction = .clear
            plan.depthAttachment.clearDepth = 1
            plan.depthAttachment.storeAction = .dontCare
            guard let encoder = buffer.makeRenderCommandEncoder(descriptor: plan) else { return }
            bind(encoder)
            encoder.setFragmentTexture(sheets.marks, index: 0)
            encoder.setFragmentTexture(kit.grain, index: 1)
            encoder.setDepthStencilState(kit.pipes.behind)
            if shot.bare {
                encoder.setRenderPipelineState(kit.pipes.stain)
                encoder.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 3)
            } else {
                encoder.setRenderPipelineState(kit.pipes.snow)
                encoder.drawPrimitives(type: .triangleStrip, vertexStart: 0, vertexCount: (Int(wide / Self.mesh) + 3) * 2, instanceCount: Int(high / Self.mesh) + 2)
                encoder.setRenderPipelineState(kit.pipes.glint)
                encoder.drawPrimitives(type: .triangleStrip, vertexStart: 0, vertexCount: 4, instanceCount: (Int(wide / Self.plot) + 3) * (Int(high / Self.plot) + 3))
            }
            if count > 0 {
                encoder.setVertexBuffer(rooms[0], offset: 0, index: 1)
                encoder.setFragmentTexture(kit.grain, index: 0)
                func flock(_ net: Net, _ from: Int, _ some: Int) {
                    guard some > 0 else { return }
                    encoder.setVertexBuffer(net.corners, offset: 0, index: 2)
                    encoder.drawIndexedPrimitives(type: .triangle, indexCount: net.count, indexType: .uint16, indexBuffer: net.faces, indexBufferOffset: 0, instanceCount: some, baseVertex: 0, baseInstance: from)
                }
                encoder.setRenderPipelineState(kit.pipes.bird)
                encoder.setDepthStencilState(kit.pipes.solid)
                flock(kit.fine, 0, big.count)
                flock(kit.coarse, big.count, min(small.count, count - big.count))
                let rest = count - big.count - small.count
                if rest > 0 {
                    // 先只比远近，再上颜色：透出来的只有雪地，没有自己的另一边。
                    encoder.setRenderPipelineState(kit.pipes.ghost)
                    flock(kit.fine, count - rest, rest)
                    encoder.setRenderPipelineState(kit.pipes.bird)
                    encoder.setDepthStencilState(kit.pipes.same)
                    flock(kit.fine, count - rest, rest)
                }
            }
            encoder.setDepthStencilState(kit.pipes.behind)
            if puffs > 0 {
                encoder.setRenderPipelineState(kit.pipes.powder)
                encoder.setVertexBuffer(rooms[2], offset: 0, index: 1)
                encoder.drawPrimitives(type: .triangleStrip, vertexStart: 0, vertexCount: 4, instanceCount: puffs * 10)
            }
            if !shot.bare {
                encoder.setRenderPipelineState(kit.pipes.flake)
                encoder.drawPrimitives(type: .triangleStrip, vertexStart: 0, vertexCount: 4, instanceCount: (Int(wide / 82) + 3) * (Int(high / 82) + 3) * 6)
            }
            encoder.endEncoding()
        }
    }

    // MARK: 照片

    /// 一只企鹅连影子，底下透明：小组件、换样子的卡片用的照片（`SkinStudio`）。脚踩着的地方是原点，`frame` 是取景，一单位画 `size` 点。
    package func portrait(_ stance: PenguinSkin.Stance, asleep: Bool, order: Int, in frame: CGRect, size: Double, scale: Double) -> CGImage? {
        var one = Bird(at: SIMD2(Float(-frame.minX), Float(-frame.minY)), size: Float(size), heading: Float(asleep ? stance.asleep : stance.heading))
        one.odd = Float(order) / 10
        if asleep {
            (one.nod, one.snow, one.flap) = (0.62, 1, -0.04)
        } else {
            (one.look, one.nod, one.roll, one.stride, one.flap) = (Float(stance.look), Float(stance.nod), Float(stance.roll), Float(stance.stride), Float(stance.flap))
        }
        let shot = Shot(size: frame.size, scroll: .zero, time: 0, night: 0, birds: [one], bare: true)
        return Easel.picture(shot.size, scale: scale, clear: true, kit.device) { draw(shot, to: $0) }
    }

    /// 一片没有企鹅的雪地，停在一刻。
    package func field(_ size: CGSize, night: Bool, scale: Double) -> CGImage? {
        let shot = Shot(size: size, scroll: SIMD2(0, 1200), clear: -4000...9000, time: 7, night: night ? 1 : 0, birds: [])
        return Easel.picture(size, scale: scale, kit.device) { draw(shot, to: $0) }
    }

    // MARK: 跟着画面大小走的几张

    private struct Sheets {
        /// 影子和印子，只有屏幕的一半细。
        var marks: MTLTexture
        /// 企鹅的边照一个像素四处算，画完合成一张。
        var fine: MTLTexture
        var depth: MTLTexture
    }

    private func sheets(for target: MTLTexture, fine: Bool) -> Sheets? {
        let share = fine ? 1 : 2, width = max(target.width / share, 1), height = max(target.height / share, 1)
        if let sheets, sheets.fine.width == target.width, sheets.fine.height == target.height, sheets.marks.width == width { return sheets }
        func sheet(_ format: MTLPixelFormat, _ width: Int, _ height: Int, samples: Int = 1) -> MTLTexture? {
            let plan = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: format, width: width, height: height, mipmapped: false)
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
        guard let marks = sheet(.rgba8Unorm, width, height), let fine = sheet(Easel.format, target.width, target.height, samples: Pipes.samples),
              let depth = sheet(.depth32Float, target.width, target.height, samples: Pipes.samples)
        else { return nil }
        let made = Sheets(marks: marks, fine: fine, depth: depth)
        sheets = made
        return made
    }

    // MARK: 一次备好的

    /// 编译好的着色器，怎么比远近。
    private struct Pipes: @unchecked Sendable {
        let shade, dent, snow, stain, glint, bird, ghost, flake, powder: MTLRenderPipelineState
        /// 不比远近；挡得住后面的；只画挡在最前面的那一层。
        let behind, solid, same: MTLDepthStencilState
        static let samples = 4

        init(_ library: MTLLibrary) throws {
            func pipe(_ vertex: String, _ fragment: String, _ blend: Easel.Blend = .over) throws -> MTLRenderPipelineState {
                try Easel.pipe(library, vertex, fragment, blend, samples: Self.samples, depth: true)
            }
            shade = try Easel.pipe(library, "cast_", "shade", .most, format: .rgba8Unorm)
            dent = try Easel.pipe(library, "dent", "pressed", .most, format: .rgba8Unorm)
            snow = try pipe("drifts", "snow", .cover)
            stain = try pipe("overall", "stain")
            glint = try pipe("glint", "fluff")
            bird = try pipe("bird", "plume")
            ghost = try pipe("bird", "plume", .none)
            flake = try pipe("flake", "fluff")
            powder = try pipe("powder", "fluff")
            func depth(_ compare: MTLCompareFunction, _ write: Bool) throws -> MTLDepthStencilState {
                let plan = MTLDepthStencilDescriptor()
                (plan.depthCompareFunction, plan.isDepthWriteEnabled) = (compare, write)
                guard let state = library.device.makeDepthStencilState(descriptor: plan) else { throw CocoaError(.featureUnsupported) }
                return state
            }
            (behind, solid, same) = (try depth(.always, false), try depth(.less, true), try depth(.equal, false))
        }
    }

    /// 企鹅的网：每个点站直时在哪、朝哪，三个点一片连起来。
    private struct Net: @unchecked Sendable {
        let corners, faces: MTLBuffer
        let count: Int

        /// 和 `snow.msl` 里的 `Patch` 一一对应。
        private struct Patch {
            var part: Int32
            var across: Int32
            var down: Int32
            var first: Int32
        }

        /// 照着泥翻一张。`rows` 是身子从脚到头几排，别的几块照它的几成。
        init?(_ library: MTLLibrary, _ queue: MTLCommandQueue, rows: Int) {
            let device = library.device, fine = rows > 30
            // 身子、嘴、两只翅膀、两只脚、尾巴：绕一圈几个点，从头到尾几排。
            let plan = [(rows * 3 / 4, rows), (fine ? 12 : 6, fine ? 9 : 5)] + Array(repeating: fine ? (14, 16) : (8, 10), count: 2) + Array(repeating: fine ? (12, 10) : (8, 6), count: 2) + [(fine ? 12 : 8, 5)]
            var patches: [Patch] = [], faces: [UInt16] = [], first = 0
            for (part, (across, down)) in plan.enumerated() {
                patches.append(Patch(part: Int32(part), across: Int32(across), down: Int32(down), first: Int32(first)))
                for y in 0..<down {
                    for x in 0..<across {
                        let next = (x + 1) % across, corners = [y * across + x, y * across + next, (y + 1) * across + x, (y + 1) * across + next].map { UInt16(first + $0) }
                        faces += [corners[0], corners[1], corners[2], corners[1], corners[3], corners[2]]
                    }
                }
                first += across * (down + 1)
            }
            guard let mold = library.makeFunction(name: "mold"), let state = try? device.makeComputePipelineState(function: mold),
                  let net = device.makeBuffer(length: first * 32, options: .storageModePrivate), let index = device.makeBuffer(bytes: faces, length: faces.count * 2, options: .storageModeShared),
                  let buffer = queue.makeCommandBuffer(), let encoder = buffer.makeComputeCommandEncoder()
            else { return nil }
            encoder.setComputePipelineState(state)
            encoder.setBuffer(net, offset: 0, index: 0)
            for patch in patches {
                var patch = patch
                encoder.setBytes(&patch, length: MemoryLayout<Patch>.stride, index: 1)
                encoder.dispatchThreadgroups(MTLSize(width: Int(patch.across), height: Int(patch.down) + 1, depth: 1), threadsPerThreadgroup: MTLSize(width: 1, height: 1, depth: 1))
            }
            encoder.endEncoding()
            buffer.commit()
            // 等网真的翻好，见 `Easel.grain`。
            buffer.waitUntilCompleted()
            (corners, self.faces, count) = (net, index, faces.count)
        }
    }

    /// 编译好的着色器、两张网和杂色。备好以后不再变，哪个线程都能用。
    private struct Kit: @unchecked Sendable {
        let device: MTLDevice
        let pipes: Pipes
        let fine, coarse: Net
        let grain: MTLTexture

        init?(_ device: MTLDevice) {
            do {
                let library = try Easel.library("snow", after: "wild", device)
                pipes = try Pipes(library)
                guard let queue = device.makeCommandQueue(), let fine = Net(library, queue, rows: 48), let coarse = Net(library, queue, rows: 28), let grain = try Easel.grain(library, device) else { return nil }
                (self.device, self.fine, self.coarse, self.grain) = (device, fine, coarse, grain)
            } catch {
                assertionFailure("\(error)")
                return nil
            }
        }
    }
}
