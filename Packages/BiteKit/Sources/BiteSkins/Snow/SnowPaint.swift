import CoreGraphics
import Foundation
import Metal
import simd

/// 把那片雪地（`Snow`）画出来：雪、脚印、滑痕、影子、企鹅、飘着的雪。着色器在 `snow.msl`，头一次用时在后台现编译，用着别的皮肤时先编好（`prepare`）。
/// 只管画：企鹅在哪、什么姿势都是 `Snow` 算好给的（`Shot`）。企鹅没有标本照片：GPU 照着一团泥（`snow.msl` 的 `trunk` 那几个）翻出一张网（`Ground.Net`），
/// 每一只都是这张网，各自扭头、迈步、趴下。
@MainActor package final class SnowPaint {
    /// 一只企鹅。和 `snow.msl` 里的一一对应，改一边要改另一边。下面的 `Puff` 也是。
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
        var stage: Ground.Stage
        var birds: [Bird]
        var tracks: [Ground.Track] = []
        var puffs: [Puff] = []
    }

    /// 最多几只企鹅、几个印子、几团雪末一起画。
    static let most = 96, mostTracks = 760, mostPuffs = 24
    /// 雪面隔几点算一次；一格里最多闪一粒，一格多大；最多飘几片。和 `snow.msl` 的 `MESH`、`PLOT`、`flake` 一样。
    private static let mesh = 4.0, plot = 16.0
    /// 画得比这个大（一个单位几点）的用细的那张网。
    private static let near: Float = 0.86

    private let kit: Kit
    private let reel: Reel
    private var sheets: Ground.Sheets?

    private init?(kit: Kit) {
        guard let reel = Reel(kit.device, rooms: [Self.most * MemoryLayout<Bird>.stride, Self.mostTracks * MemoryLayout<Ground.Track>.stride, Self.mostPuffs * MemoryLayout<Puff>.stride]) else { return nil }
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
        guard shot.stage.size.width > 0, let sheets = Ground.Sheets.fit(target, share: shot.stage.bare ? 1 : 2, kit.device, old: sheets) else { return nil }
        self.sheets = sheets
        let wide = Double(shot.stage.size.width), high = Double(shot.stage.size.height), order = kit.pipes.order
        var field = Ground.Field(shot.stage)
        // 近的、大的用细的网，存放处里小的一群用粗的；正淡出、淡入的另画，不然看得见身子里面。
        let solid = shot.birds.filter { $0.seen > 0.996 }, big = solid.filter { $0.size > Self.near }, small = solid.filter { $0.size <= Self.near }, faint = shot.birds.filter { $0.seen <= 0.996 }
        return reel.roll { buffer, rooms in
            let count = rooms[0].fill(big + small + faint), tracks = rooms[1].fill(Array(shot.tracks.suffix(Self.mostTracks))), puffs = rooms[2].fill(Array(shot.puffs.suffix(Self.mostPuffs)))
            func bind(_ encoder: MTLRenderCommandEncoder) {
                encoder.setVertexBytes(&field, length: MemoryLayout<Ground.Field>.stride, index: 0)
                encoder.setFragmentBytes(&field, length: MemoryLayout<Ground.Field>.stride, index: 0)
            }
            // 影子、脚印先画在一张上：几个影子叠在一起不会更黑。
            guard let encoder = buffer.makeRenderCommandEncoder(descriptor: sheets.marking) else { return }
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

            guard let encoder = buffer.makeRenderCommandEncoder(descriptor: sheets.painting(target, bare: shot.stage.bare)) else { return }
            bind(encoder)
            encoder.setFragmentTexture(sheets.marks, index: 0)
            encoder.setFragmentTexture(kit.grain, index: 1)
            encoder.setDepthStencilState(order.behind)
            if shot.stage.bare {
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
                encoder.setRenderPipelineState(kit.pipes.bird)
                encoder.setDepthStencilState(order.solid)
                kit.fine.draw(encoder, from: 0, big.count)
                kit.coarse.draw(encoder, from: big.count, min(small.count, count - big.count))
                let rest = count - big.count - small.count
                if rest > 0 {
                    // 先只比远近，再上颜色：透出来的只有雪地，没有自己的另一边。
                    encoder.setRenderPipelineState(kit.pipes.ghost)
                    kit.fine.draw(encoder, from: count - rest, rest)
                    encoder.setRenderPipelineState(kit.pipes.bird)
                    encoder.setDepthStencilState(order.same)
                    kit.fine.draw(encoder, from: count - rest, rest)
                }
            }
            encoder.setDepthStencilState(order.behind)
            if puffs > 0 {
                encoder.setRenderPipelineState(kit.pipes.powder)
                encoder.setVertexBuffer(rooms[2], offset: 0, index: 1)
                encoder.drawPrimitives(type: .triangleStrip, vertexStart: 0, vertexCount: 4, instanceCount: puffs * 10)
            }
            if !shot.stage.bare {
                encoder.setRenderPipelineState(kit.pipes.flake)
                encoder.drawPrimitives(type: .triangleStrip, vertexStart: 0, vertexCount: 4, instanceCount: (Int(wide / 82) + 3) * (Int(high / 82) + 3) * 6)
            }
            encoder.endEncoding()
        }
    }

    // MARK: 照片

    /// 一只企鹅连影子，底下透明：小组件、换样子的卡片用的照片（`SkinStudio`）。脚踩着的地方是原点，`frame` 是取景，一单位画 `size` 点。
    /// 给了 `night`（天有多黑，0 到 1）就连雪地一起拍：App 图标用。
    package func portrait(_ stance: PenguinSkin.Stance, asleep: Bool = false, order: Int, in frame: CGRect, size: Double, scale: Double, night: Double? = nil) -> CGImage? {
        var one = Bird(at: SIMD2(Float(-frame.minX), Float(-frame.minY)), size: Float(size), heading: Float(asleep ? stance.asleep : stance.heading))
        one.odd = Float(order) / 10
        if asleep {
            (one.nod, one.snow, one.flap) = (0.62, 1, -0.04)
        } else {
            (one.look, one.nod, one.roll, one.stride, one.flap) = (Float(stance.look), Float(stance.nod), Float(stance.roll), Float(stance.stride), Float(stance.flap))
        }
        let shot = Shot(stage: .still(frame.size, night: night), birds: [one])
        return Easel.picture(frame.size, scale: scale, clear: night == nil, kit.device) { draw(shot, to: $0) }
    }

    /// 一片没有企鹅的雪地，停在一刻。
    package func field(_ size: CGSize, night: Bool, scale: Double) -> CGImage? {
        let shot = Shot(stage: .still(size, night: night ? 1 : 0), birds: [])
        return Easel.picture(size, scale: scale, kit.device) { draw(shot, to: $0) }
    }

    // MARK: 一次备好的

    /// 编译好的着色器，怎么比远近。
    private struct Pipes: @unchecked Sendable {
        let shade, dent, snow, stain, glint, bird, ghost, flake, powder: MTLRenderPipelineState
        let order: Ground.Order

        init(_ library: MTLLibrary) throws {
            func pipe(_ vertex: String, _ fragment: String, _ blend: Easel.Blend = .over) throws -> MTLRenderPipelineState {
                try Easel.pipe(library, vertex, fragment, blend, samples: Ground.Sheets.samples, depth: true)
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
            order = try Ground.Order(library.device)
        }
    }

    /// 企鹅的网。`rows` 是身子从脚到头几排，别的几块照它的几成。
    private nonisolated static func net(rows: Int, _ library: MTLLibrary, _ queue: MTLCommandQueue) -> Ground.Net? {
        let fine = rows > 30
        // 身子、嘴、两只翅膀、两只脚、尾巴。
        return Ground.Net(library, queue, [(rows * 3 / 4, rows), (fine ? 12 : 6, fine ? 9 : 5)] + Array(repeating: fine ? (14, 16) : (8, 10), count: 2) + Array(repeating: fine ? (12, 10) : (8, 6), count: 2) + [(fine ? 12 : 8, 5)])
    }

    /// 编译好的着色器、两张网和杂色。备好以后不再变，哪个线程都能用。
    private struct Kit: @unchecked Sendable {
        let device: MTLDevice
        let pipes: Pipes
        let fine, coarse: Ground.Net
        let grain: MTLTexture

        init?(_ device: MTLDevice) {
            do {
                let library = try Easel.library("snow", after: ["wild", "ground"], device)
                pipes = try Pipes(library)
                guard let queue = device.makeCommandQueue(), let fine = SnowPaint.net(rows: 48, library, queue), let coarse = SnowPaint.net(rows: 28, library, queue), let grain = try Easel.grain(library, device) else { return nil }
                (self.device, self.fine, self.coarse, self.grain) = (device, fine, coarse, grain)
            } catch {
                assertionFailure("\(error)")
                return nil
            }
        }
    }
}
