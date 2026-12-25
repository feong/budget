import CoreGraphics
import Foundation
import Metal
import simd

/// 把那片沙滩（`Beach`）画出来：沙子、海水、贝壳、脚印、影子、螃蟹、泡泡。着色器在 `beach.msl`，头一次用时在后台现编译，用着别的皮肤时先编好（`prepare`）。
/// 只管画：螃蟹在哪、什么姿势都是 `Beach` 算好给的（`Shot`）。没有标本照片：一只螃蟹是一个壳、两只眼睛、两只钳子、八条腿，一节一节都由 GPU 照着姿势摆。
@MainActor package final class BeachPaint {
    /// 一只螃蟹。和 `beach.msl` 里的一一对应，改一边要改另一边。下面三个也是。
    struct Shape {
        /// 身子正中踩在屏幕上哪里，一个单位几点，脸朝哪边（0 朝右，往画面深处转为正）。
        var at: SIMD2<Float>
        var size: Float
        var heading: Float
        /// 往哪边走（它自己的坐标），步子走到哪，迈多大。
        var way = SIMD2<Float>(0, 1)
        var stride: Float = 0
        var going: Float = 0
        /// 左右两只钳子举多高，往嘴里送几成，张开多少；哪只大；离地多高。
        var left: Float = 0
        var right: Float = 0
        var leftFeed: Float = 0
        var rightFeed: Float = 0
        var leftOpen: Float = 0.18
        var rightOpen: Float = 0.18
        var big: Float = 1
        var hop: Float = 0
        /// 两只眼睛各竖起来几成，往哪边看；埋进沙里几成。
        var leftEye: Float = 1
        var rightEye: Float = 1
        var look: Float = 0
        var bury: Float = 0
        /// 前仰、左边翘起来，身子抬高多少，腿往里收几成。
        var lean: Float = 0
        var roll: Float = 0
        var up: Float = 0
        var tuck: Float = 0
        /// 有多实，哪一只，它待的那天有多黑。
        var seen: Float = 1
        var odd: Float = 0
        var dusk: Float = 0
        private var pad: Float = 0

        init(at: SIMD2<Float>, size: Float, heading: Float) { (self.at, self.size, self.heading) = (at, size, heading) }
    }

    /// 沙上的印子：一步踩下的四个小坑（`kind` 是 1、-1 两组脚），眼睛四周拱起来的一圈沙（0），或者挖出来的一个洞（2）。
    struct Print {
        var at: SIMD2<Float>
        var size: Float
        var heading: Float
        var way: SIMD2<Float>
        var deep: Float
        var kind: Float
    }

    /// 一蓬沙，十来粒：跑起来蹬起来的，钻进钻出时溅起来的。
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
        var crabs: [Shape]
        var prints: [Print] = []
        /// 手指按出来的坑。
        var pits: [Ground.Track] = []
        var puffs: [Puff] = []
        var bubbles: [Ground.Bubble] = []
    }

    /// 最多几只螃蟹、几步脚印、几个坑、几蓬沙、几个泡泡一起画。
    static let most = 96, mostPrints = 700, mostPits = 96, mostPuffs = 72, mostBubbles = 90
    /// 沙面隔几点算一次；一格里最多一样贝壳、石子，一格多大。和 `beach.msl` 的 `MESH`、`LOT` 一样。
    private static let mesh = 4.0, lot = 118.0
    /// 画得比这个大（一个单位几点）的用细的那张网。
    private static let near: Float = 0.62

    private let kit: Kit
    private let reel: Reel
    private var sheets: Ground.Sheets?

    private init?(kit: Kit) {
        guard let reel = Reel(kit.device, rooms: [Self.most * MemoryLayout<Shape>.stride, Self.mostPrints * MemoryLayout<Print>.stride, Self.mostPits * MemoryLayout<Ground.Track>.stride, Self.mostPuffs * MemoryLayout<Puff>.stride, Self.mostBubbles * MemoryLayout<Ground.Bubble>.stride]) else { return nil }
        (self.kit, self.reel) = (kit, reel)
    }

    /// 在后台编译着色器。这台机器画不了就是 nil。
    package static func make(_ device: MTLDevice) async -> BeachPaint? {
        await Task.detached(priority: .userInitiated) { Kit(device) }.value.flatMap(BeachPaint.init)
    }

    /// 只编译一遍着色器（`Wild.Kind.prepare`）。
    nonisolated static func prepare() { _ = prepared }
    private nonisolated static let prepared: Void = {
        if let device = MTLCreateSystemDefaultDevice() { _ = Kit(device) }
    }()

    /// 画一帧到 `target`，交给 GPU 就返回。画不了返回 nil。
    @discardableResult func draw(_ shot: Shot, to target: MTLTexture) -> MTLCommandBuffer? {
        let stage = shot.stage, wide = Double(stage.size.width), high = Double(stage.size.height)
        guard wide > 0, let sheets = Ground.Sheets.fit(target, share: stage.bare ? 1 : 2, kit.device, old: sheets) else { return nil }
        self.sheets = sheets
        var field = Ground.Field(stage)
        // 近的、大的用细的网，存放处里小的一群用粗的；埋着的、正淡出淡入的另画，不然看得见身子里面。
        func solid(_ one: Shape) -> Bool { one.seen > 0.996 && one.bury < 0.001 }
        let whole = shot.crabs.filter(solid), big = whole.filter { $0.size > Self.near }, small = whole.filter { $0.size <= Self.near }, faint = shot.crabs.filter { !solid($0) }
        let pipes = kit.pipes, order = pipes.order
        return reel.roll { buffer, rooms in
            let count = rooms[0].fill(big + small + faint), prints = rooms[1].fill(Array(shot.prints.suffix(Self.mostPrints))), pits = rooms[2].fill(Array(shot.pits.suffix(Self.mostPits)))
            let puffs = rooms[3].fill(Array(shot.puffs.suffix(Self.mostPuffs))), bubbles = rooms[4].fill(Array(shot.bubbles.suffix(Self.mostBubbles)))
            let close = min(big.count, count), far = min(small.count, count - close), rest = count - close - far
            func bind(_ encoder: MTLRenderCommandEncoder) {
                encoder.setVertexBytes(&field, length: MemoryLayout<Ground.Field>.stride, index: 0)
                encoder.setFragmentBytes(&field, length: MemoryLayout<Ground.Field>.stride, index: 0)
            }
            func sprites(_ encoder: MTLRenderCommandEncoder, _ pipe: MTLRenderPipelineState, _ room: MTLBuffer?, _ some: Int) {
                guard some > 0 else { return }
                encoder.setRenderPipelineState(pipe)
                if let room { encoder.setVertexBuffer(room, offset: 0, index: 1) }
                encoder.drawPrimitives(type: .triangleStrip, vertexStart: 0, vertexCount: 4, instanceCount: some)
            }
            // 影子、脚印先画在一张上：几个影子叠在一起不会更黑。
            guard let encoder = buffer.makeRenderCommandEncoder(descriptor: sheets.marking) else { return }
            bind(encoder)
            sprites(encoder, pipes.print, rooms[1], prints)
            sprites(encoder, pipes.dent, rooms[2], pits)
            if count > 0 {
                encoder.setRenderPipelineState(pipes.shade)
                encoder.setVertexBuffer(rooms[0], offset: 0, index: 1)
                kit.fine.draw(encoder, from: 0, close)
                kit.coarse.draw(encoder, from: close, far)
                kit.fine.draw(encoder, from: close + far, rest)
            }
            encoder.endEncoding()

            guard let encoder = buffer.makeRenderCommandEncoder(descriptor: sheets.painting(target, bare: stage.bare)) else { return }
            bind(encoder)
            encoder.setFragmentTexture(sheets.marks, index: 0)
            encoder.setFragmentTexture(kit.grain, index: 1)
            encoder.setDepthStencilState(order.behind)
            if stage.bare {
                encoder.setRenderPipelineState(pipes.stain)
                encoder.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 3)
            } else {
                encoder.setRenderPipelineState(pipes.sand)
                encoder.drawPrimitives(type: .triangleStrip, vertexStart: 0, vertexCount: (Int(wide / Self.mesh) + 3) * 2, instanceCount: Int(high / Self.mesh) + 2)
                sprites(encoder, pipes.find, nil, (Int(wide / Self.lot) + 3) * (Int(high / Self.lot) + 3))
            }
            if count > 0 {
                encoder.setVertexBuffer(rooms[0], offset: 0, index: 1)
                encoder.setFragmentTexture(kit.grain, index: 0)
                encoder.setRenderPipelineState(pipes.crab)
                encoder.setDepthStencilState(order.solid)
                kit.fine.draw(encoder, from: 0, close)
                kit.coarse.draw(encoder, from: close, far)
                if rest > 0 {
                    // 先只比远近，再上颜色：透出来的只有沙子，没有自己的另一边。
                    encoder.setRenderPipelineState(pipes.ghost)
                    kit.fine.draw(encoder, from: close + far, rest)
                    encoder.setRenderPipelineState(pipes.faint)
                    encoder.setDepthStencilState(order.same)
                    kit.fine.draw(encoder, from: close + far, rest)
                }
            }
            encoder.setDepthStencilState(order.behind)
            sprites(encoder, pipes.spray, rooms[3], puffs * 10)
            sprites(encoder, pipes.bubble, rooms[4], bubbles)
            encoder.endEncoding()
        }
    }

    // MARK: 照片

    /// 一只螃蟹连影子，底下透明：小组件、换样子的卡片用的照片（`SkinStudio`）。正中踩着的地方是原点，`frame` 是取景，一单位画 `size` 点。
    /// 给了 `night`（天有多黑，0 到 1）就连沙滩一起拍：App 图标用。
    package func portrait(_ stance: CrabSkin.Stance, asleep: Bool = false, order: Int, in frame: CGRect, size: Double, scale: Double, night: Double? = nil) -> CGImage? {
        var one = Shape(at: SIMD2(Float(-frame.minX), Float(-frame.minY)), size: Float(size), heading: Float(stance.heading)), mounds: [Print] = []
        (one.odd, one.big, one.look) = ((Float(order) + 0.5) / 10, Float(stance.big), Float(stance.look))
        if asleep {
            // 只露着两只眼睛，四周拱起来一圈沙。
            (one.bury, one.tuck, one.heading) = (1, 0.5, -.pi / 2 + 0.4 * Float(stance.look))
            mounds = [Print(at: one.at, size: one.size, heading: one.heading, way: .zero, deep: 1, kind: 0)]
        } else {
            (one.left, one.right, one.leftOpen, one.rightOpen) = (Float(stance.left), Float(stance.right), Float(stance.open), Float(stance.open))
            (one.leftFeed, one.rightFeed) = (stance.feed > 0 ? 1 : 0, stance.feed < 0 || stance.feed > 1 ? 1 : 0)
            (one.roll, one.up) = (Float(stance.roll), Float(stance.up))
            if let stride = stance.stride { (one.stride, one.going) = (Float(stride), 1) }
        }
        let shot = Shot(stage: .still(frame.size, night: night), crabs: [one], prints: mounds)
        return Easel.picture(frame.size, scale: scale, clear: night == nil, kit.device) { draw(shot, to: $0) }
    }

    /// 一片没有螃蟹的沙滩，停在一刻。
    package func field(_ size: CGSize, night: Bool, scale: Double) -> CGImage? {
        let shot = Shot(stage: .still(size, night: night ? 1 : 0), crabs: [])
        return Easel.picture(size, scale: scale, kit.device) { draw(shot, to: $0) }
    }

    // MARK: 一次备好的

    /// 编译好的着色器，怎么比远近。
    private struct Pipes: @unchecked Sendable {
        let shade, print, dent, sand, stain, find, crab, faint, ghost, spray, bubble: MTLRenderPipelineState
        let order: Ground.Order

        init(_ library: MTLLibrary) throws {
            func pipe(_ vertex: String, _ fragment: String, _ blend: Easel.Blend = .over) throws -> MTLRenderPipelineState {
                try Easel.pipe(library, vertex, fragment, blend, samples: Ground.Sheets.samples, depth: true)
            }
            shade = try Easel.pipe(library, "cast_", "shade", .most, format: .rgba8Unorm)
            print = try Easel.pipe(library, "prints", "stepped", .most, format: .rgba8Unorm)
            dent = try Easel.pipe(library, "dent", "pressed", .most, format: .rgba8Unorm)
            sand = try pipe("dunes", "sand", .cover)
            stain = try pipe("overall", "stain")
            find = try pipe("finds", "treasure")
            crab = try pipe("crab", "chitin", .cover)
            faint = try pipe("crab", "buried")
            ghost = try pipe("crab", "buried", .none)
            spray = try pipe("spray", "grit")
            bubble = try pipe("bubble", "film")
            order = try Ground.Order(library.device)
        }
    }

    /// 螃蟹的网：壳、两根眼柄、两只眼睛、两只钳子（各四节）、八条腿（各两节）。
    private nonisolated static func net(fine: Bool, _ library: MTLLibrary, _ queue: MTLCommandQueue) -> Ground.Net? {
        let limb = fine ? (10, 12) : (6, 6), leg = fine ? (8, 9) : (5, 5), eye = fine ? (14, 10) : (8, 6)
        return Ground.Net(library, queue, [fine ? (72, 26) : (36, 12)] + Array(repeating: fine ? (8, 5) : (5, 3), count: 2) + Array(repeating: eye, count: 2) + Array(repeating: limb, count: 8) + Array(repeating: leg, count: 16))
    }

    /// 编译好的着色器、两张网和杂色。备好以后不再变，哪个线程都能用。
    private struct Kit: @unchecked Sendable {
        let device: MTLDevice
        let pipes: Pipes
        let fine, coarse: Ground.Net
        let grain: MTLTexture

        init?(_ device: MTLDevice) {
            do {
                let library = try Easel.library("beach", after: ["wild", "ground"], device)
                pipes = try Pipes(library)
                guard let queue = device.makeCommandQueue(), let fine = BeachPaint.net(fine: true, library, queue), let coarse = BeachPaint.net(fine: false, library, queue), let grain = try Easel.grain(library, device) else { return nil }
                (self.device, self.fine, self.coarse, self.grain) = (device, fine, coarse, grain)
            } catch {
                assertionFailure("\(error)")
                return nil
            }
        }
    }
}
