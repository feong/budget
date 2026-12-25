import CoreGraphics
import Foundation
import Metal
import simd

/// 把那片落叶地（`Grove`）画出来：一地银杏叶、草坪、一片片单独的叶子、橡果、苹果、影子、刺猬。着色器在 `grove.msl`，头一次用时在后台现编译，用着别的皮肤时先编好（`prepare`）。
/// 只管画：刺猬在哪、什么姿势，叶子飞到哪，都是 `Grove` 算好给的（`Shot`）。没有标本照片：一只刺猬是一个身子、一个头、几百根刺，都由 GPU 照着姿势摆；地上那一层叶子开始时由 GPU 一片一片叠好。
@MainActor package final class GrovePaint {
    /// 一只刺猬。和 `grove.msl` 里的 `Hog` 一一对应，改一边要改另一边。下面两个也是。
    struct Shape {
        /// 肚子底下的地在屏幕上哪里，一个单位几点，脸朝哪边（0 朝右，往画面深处转为正）。
        var at: SIMD2<Float>
        var size: Float
        var heading: Float
        /// 头往左扭、往上抬，身子左边翘起来，用后腿站起来几成。
        var look: Float = 0
        var nod: Float = 0
        var roll: Float = 0
        var rear: Float = 0
        /// 团起来几成，滚了多少，离地多高，刺竖起来几成。
        var curl: Float = 0
        var spin: Float = 0
        var hop: Float = 0
        var puff: Float = 0
        /// 步子走到哪，迈多大，鼻尖往哪边嗅，眼皮合上几成。
        var stride: Float = 0
        var going: Float = 0
        var sniff: Float = 0
        var lid: Float = 0
        /// 有多实，哪一只，它待的那天有多黑，身上粘着几片叶子。
        var seen: Float = 1
        var odd: Float = 0
        var dusk: Float = 0
        var stuck: Float = 0
        /// 嘴张成一个小圆几成，站着时左手、右手举起来几成。
        var sing: Float = 0
        var left: Float = 0
        var right: Float = 0
        private let none: Float = 0

        init(at: SIMD2<Float>, size: Float, heading: Float) { (self.at, self.size, self.heading) = (at, size, heading) }
    }

    /// 一片叶子：正中底下的地在屏幕上哪里，离地多高，多大（点）；怎么转的；弯多少，什么颜色，有多实，它待的那天有多黑。
    struct Leaf {
        var at: SIMD2<Float>
        var high: Float
        var size: Float
        var turn: simd_quatf
        var bend: Float
        var tone: Float
        var seen: Float
        var dusk: Float
    }

    /// 一颗橡果（`kind` 是 0）或者一个小苹果（1），`high` 是正中离地多高。
    struct Nut {
        var at: SIMD2<Float>
        var high: Float
        var size: Float
        var turn: simd_quatf
        var kind: Float
        var odd: Float
        var seen: Float
        var dusk: Float
    }

    /// 合唱时飘起来的一个音符：正中在哪，多大，歪多少；0 是一个头的，1 是两个连着的。
    struct Note {
        var at: SIMD2<Float>
        var size: Float
        var turn: Float
        var kind: Float
        var seen: Float
        var dusk: Float
        private let none: Float = 0

        init(at: SIMD2<Float>, size: Float, turn: Float, kind: Float, seen: Float, dusk: Float) { (self.at, self.size, self.turn, self.kind, self.seen, self.dusk) = (at, size, turn, kind, seen, dusk) }
    }

    /// 一帧里要画的全部。`leaves` 从远到近排好。
    struct Shot {
        var stage: Ground.Stage
        var hogs: [Shape]
        var leaves: [Leaf] = []
        var nuts: [Nut] = []
        var notes: [Note] = []
    }

    /// 最多几只刺猬、几片叶子、几颗果子一起画。
    static let most = 96, mostLeaves = 640, mostNuts = 40, mostNotes = 48
    /// 地面隔几点算一次天色。和 `grove.msl` 的 `MESH` 一样。
    private static let mesh = 12.0
    /// 画得比这个大（一个单位几点）的用细的那张网；一只多少根刺。
    private static let near: Float = 0.62
    private nonisolated static let quills = (near: Int32(340), far: Int32(170))
    /// 一片叶子几个角，身上最多粘几片。
    private nonisolated static let leaf = 54, badges = 6

    private let kit: Kit
    private let reel: Reel
    private var sheets: Ground.Sheets?

    private init?(kit: Kit) {
        guard let reel = Reel(kit.device, rooms: [Self.most * MemoryLayout<Shape>.stride, Self.mostLeaves * MemoryLayout<Leaf>.stride, Self.mostNuts * MemoryLayout<Nut>.stride, Self.mostNotes * MemoryLayout<Note>.stride]) else { return nil }
        (self.kit, self.reel) = (kit, reel)
    }

    /// 在后台编译着色器、叠好一地叶子。这台机器画不了就是 nil。
    package static func make(_ device: MTLDevice) async -> GrovePaint? {
        await Task.detached(priority: .userInitiated) { Kit(device) }.value.flatMap(GrovePaint.init)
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
        // 近的、大的用细的网，存放处里小的一群用粗的；正淡出、淡入的另画，不然看得见身子里面。
        let solid = shot.hogs.filter { $0.seen > 0.996 }, big = solid.filter { $0.size > Self.near }, small = solid.filter { $0.size <= Self.near }, faint = shot.hogs.filter { $0.seen <= 0.996 }
        let pipes = kit.pipes, order = pipes.order
        return reel.roll { buffer, rooms in
            let count = rooms[0].fill(big + small + faint), leaves = rooms[1].fill(shot.leaves), nuts = rooms[2].fill(shot.nuts), notes = rooms[3].fill(shot.notes)
            let close = min(big.count, count), far = min(small.count, count - close), rest = count - close - far
            func bind(_ encoder: MTLRenderCommandEncoder) {
                encoder.setVertexBytes(&field, length: MemoryLayout<Ground.Field>.stride, index: 0)
                encoder.setFragmentBytes(&field, length: MemoryLayout<Ground.Field>.stride, index: 0)
            }
            /// 从第 `from` 只起的 `some` 只：身子，再一根一根的刺。
            func drove(_ encoder: MTLRenderCommandEncoder, _ skin: MTLRenderPipelineState, _ spine: MTLRenderPipelineState, from: Int, _ some: Int, fine: Bool) {
                guard some > 0 else { return }
                var many = fine ? Self.quills.near : Self.quills.far
                encoder.setRenderPipelineState(skin)
                (fine ? kit.fine : kit.coarse).draw(encoder, from: from, some)
                encoder.setRenderPipelineState(spine)
                encoder.setVertexBytes(&many, length: MemoryLayout<Int32>.stride, index: 3)
                encoder.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: Int(many) * 9, instanceCount: some, baseInstance: from)
            }
            func scatter(_ encoder: MTLRenderCommandEncoder, _ pipe: MTLRenderPipelineState) {
                guard leaves > 0 else { return }
                encoder.setRenderPipelineState(pipe)
                encoder.setVertexBuffer(rooms[1], offset: 0, index: 1)
                encoder.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: Self.leaf, instanceCount: leaves)
            }
            func fruit(_ encoder: MTLRenderCommandEncoder, _ pipe: MTLRenderPipelineState) {
                guard nuts > 0 else { return }
                encoder.setRenderPipelineState(pipe)
                encoder.setVertexBuffer(rooms[2], offset: 0, index: 1)
                kit.nut.draw(encoder, from: 0, nuts)
            }
            // 影子先画在一张上：几个影子叠在一起不会更黑。
            guard let encoder = buffer.makeRenderCommandEncoder(descriptor: sheets.marking) else { return }
            bind(encoder)
            if count > 0 {
                encoder.setRenderPipelineState(pipes.hogShade)
                encoder.setVertexBuffer(rooms[0], offset: 0, index: 1)
                kit.fine.draw(encoder, from: 0, close)
                kit.coarse.draw(encoder, from: close, far)
                kit.fine.draw(encoder, from: close + far, rest)
            }
            fruit(encoder, pipes.nutShade)
            scatter(encoder, pipes.leafShade)
            encoder.endEncoding()

            guard let encoder = buffer.makeRenderCommandEncoder(descriptor: sheets.painting(target, bare: stage.bare)) else { return }
            bind(encoder)
            encoder.setFragmentTexture(sheets.marks, index: 0)
            encoder.setFragmentTexture(kit.grain, index: 1)
            encoder.setFragmentTexture(kit.litter, index: 2)
            encoder.setFragmentTexture(kit.lawn, index: 3)
            encoder.setDepthStencilState(order.behind)
            if stage.bare {
                encoder.setRenderPipelineState(pipes.stain)
                encoder.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 3)
            } else {
                encoder.setRenderPipelineState(pipes.carpet)
                encoder.drawPrimitives(type: .triangleStrip, vertexStart: 0, vertexCount: (Int(wide / Self.mesh) + 3) * 2, instanceCount: Int(high / Self.mesh) + 2)
            }
            encoder.setFragmentTexture(kit.grain, index: 0)
            encoder.setDepthStencilState(order.solid)
            fruit(encoder, pipes.nut)
            if count > 0 {
                encoder.setVertexBuffer(rooms[0], offset: 0, index: 1)
                drove(encoder, pipes.hog, pipes.quill, from: 0, close, fine: true)
                drove(encoder, pipes.hog, pipes.quill, from: close, far, fine: false)
                if rest > 0 {
                    // 先只比远近，再上颜色：透出来的只有地，没有自己的另一边。
                    drove(encoder, pipes.hogGhost, pipes.quillGhost, from: close + far, rest, fine: true)
                    encoder.setDepthStencilState(order.same)
                    drove(encoder, pipes.hogFaint, pipes.quillFaint, from: close + far, rest, fine: true)
                    encoder.setDepthStencilState(order.solid)
                }
                // 粘在身上的叶子。
                encoder.setRenderPipelineState(pipes.badge)
                encoder.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: Self.leaf, instanceCount: count * Self.badges)
            }
            encoder.setDepthStencilState(order.faint)
            scatter(encoder, pipes.leaf)
            if notes > 0 {
                encoder.setRenderPipelineState(pipes.note)
                encoder.setVertexBuffer(rooms[3], offset: 0, index: 1)
                encoder.drawPrimitives(type: .triangleStrip, vertexStart: 0, vertexCount: 4, instanceCount: notes)
            }
            encoder.endEncoding()
        }
    }

    // MARK: 照片

    /// 一只刺猬连影子，底下透明：小组件、换样子的卡片用的照片（`SkinStudio`）。肚子底下的地是原点，`frame` 是取景，一单位画 `size` 点。
    /// 给了 `night`（天有多黑，0 到 1）就连落叶地一起拍：App 图标用。
    package func portrait(_ stance: HedgehogSkin.Stance, asleep: Bool = false, order: Int, in frame: CGRect, size: Double, scale: Double, night: Double? = nil) -> CGImage? {
        var dice = Dice(state: UInt64(order) &* 77 &+ 5), pose = Hedgehog.Pose()
        let at = SIMD2(Double(-frame.minX), Double(-frame.minY))
        var one = Hedgehog(home: .store, at: at, size: size, heading: asleep ? stance.asleep : stance.heading, dice: &dice)
        (one.odd, one.stuck) = ((Double(order) + 0.5) / 10, asleep ? 3 : stance.stuck)
        if asleep {
            pose = Grove.curled(one)
        } else {
            (pose.look, pose.nod, pose.rear, pose.curl, pose.puff) = (stance.look, stance.nod, stance.rear, stance.curl, stance.rear * 0.35)
            (pose.left, pose.right, pose.sing, pose.lid) = (stance.left, stance.right, stance.sing, stance.sing)
        }
        one.hold(pose)
        var shape = one.drawn(at: at, seen: 1, dusk: 0, time: 0)
        if !asleep, let stride = stance.stride { (shape.stride, shape.going) = (Float(stride), 1) }
        let quilt = asleep ? Grove.quilt(one).map { $0.drawn(at: $0.at, seen: 1, dusk: 0) } : []
        let shot = Shot(stage: .still(frame.size, night: night), hogs: [shape], leaves: quilt.sorted { $0.at.y < $1.at.y })
        return Easel.picture(frame.size, scale: scale, clear: night == nil, kit.device) { draw(shot, to: $0) }
    }

    /// 一地没有刺猬的落叶，停在一刻。整片都像字底下那样压平一点：垫在小东西、小字底下，太花就看不清了。
    package func field(_ size: CGSize, night: Bool, scale: Double) -> CGImage? {
        var litter = Litter()
        litter.sow([.store], size: CGSize(width: size.width, height: size.height + 20)) { _ in [] }
        let leaves = litter.leaves.enumerated().filter { $0.offset % 3 == 0 }.map { $0.element.drawn(at: $0.element.at - SIMD2(0, 14), seen: 1, dusk: 0) }.sorted { $0.at.y < $1.at.y }
        let shot = Shot(stage: .init(size: size, scroll: SIMD2(0, 1200), clear: 8000...9000, time: 7, night: night ? 1 : 0), hogs: [], leaves: leaves)
        return Easel.picture(size, scale: scale, kit.device) { draw(shot, to: $0) }
    }

    // MARK: 一次备好的

    /// 编译好的着色器，怎么比远近。
    private struct Pipes: @unchecked Sendable {
        let hogShade, leafShade, nutShade, carpet, stain, hog, quill, hogGhost, quillGhost, hogFaint, quillFaint, badge, leaf, nut, note: MTLRenderPipelineState
        let order: Ground.Order

        init(_ library: MTLLibrary) throws {
            func pipe(_ vertex: String, _ fragment: String, _ blend: Easel.Blend = .over) throws -> MTLRenderPipelineState {
                try Easel.pipe(library, vertex, fragment, blend, samples: Ground.Sheets.samples, depth: true)
            }
            func mark(_ vertex: String) throws -> MTLRenderPipelineState { try Easel.pipe(library, vertex, "shade", .most, format: .rgba8Unorm) }
            (hogShade, leafShade, nutShade) = (try mark("hogShade"), try mark("leafShade"), try mark("nutShade"))
            carpet = try pipe("carpet", "floor_", .cover)
            stain = try pipe("overall", "stain")
            (hog, quill) = (try pipe("hog", "fur", .cover), try pipe("quill", "spine", .cover))
            (hogGhost, quillGhost) = (try pipe("hog", "fur", .none), try pipe("quill", "spine", .none))
            (hogFaint, quillFaint) = (try pipe("hog", "fur"), try pipe("quill", "spine"))
            badge = try pipe("badge", "petal")
            leaf = try pipe("leaf", "petal")
            nut = try pipe("nut", "rind")
            note = try pipe("note", "tune")
            order = try Ground.Order(library.device)
        }
    }

    /// 编译好的着色器、几张网、杂色、一地的叶子和一格草坪。备好以后不再变，哪个线程都能用。
    private struct Kit: @unchecked Sendable {
        let device: MTLDevice
        let pipes: Pipes
        let fine, coarse, nut: Ground.Net
        let grain, litter, lawn: MTLTexture

        init?(_ device: MTLDevice) {
            /// 刺猬的网：身子、头、鼻头、两只耳朵、两只眼睛、四只脚。
            func net(_ body: (Int, Int), _ head: (Int, Int), _ bit: (Int, Int), _ eye: (Int, Int), _ library: MTLLibrary, _ queue: MTLCommandQueue) -> Ground.Net? {
                Ground.Net(library, queue, [body, head, bit, bit, bit, eye, eye, bit, bit, bit, bit])
            }
            do {
                let library = try Easel.library("grove", after: ["wild", "ground"], device)
                pipes = try Pipes(library)
                guard let queue = device.makeCommandQueue(), let fine = net((32, 20), (28, 24), (12, 9), (16, 12), library, queue), let coarse = net((18, 12), (16, 14), (8, 5), (10, 7), library, queue),
                      let nut = Ground.Net(library, queue, [(22, 16), (6, 4)], mold: "kernelOf"), let grain = try Easel.grain(library, device),
                      let litter = try GrovePaint.tile(library, queue, ("litter", "scrap"), side: 1024, points: 360, strip: 4, many: 2300 * 4, base: MTLClearColor(red: 0.30, green: 0.19, blue: 0.05, alpha: 1)),
                      let lawn = try GrovePaint.tile(library, queue, ("lawn", "sprout"), side: 512, points: 170, strip: 8, many: 2600 * 2 * 3, base: MTLClearColor(red: 0.05, green: 0.12, blue: 0.03, alpha: 0))
                else { return nil }
                (self.device, self.fine, self.coarse, self.nut, self.grain, self.litter, self.lawn) = (device, fine, coarse, nut, grain, litter, lawn)
            } catch {
                assertionFailure("\(error)")
                return nil
            }
        }
    }

    /// 四面接得上的一张：一地的叶子、一格草坪，由 GPU 一片一片、一根一根叠起来。多大（`points` 点）、几个，和 `grove.msl` 的 `TILE`、`LITTER`、`LAWN`、`BLADES` 对应。
    private nonisolated static func tile(_ library: MTLLibrary, _ queue: MTLCommandQueue, _ parts: (vertex: String, fragment: String), side: Int, points: Float, strip: Int, many: Int, base: MTLClearColor) throws -> MTLTexture? {
        let format = MTLPixelFormat.rgba8Unorm_srgb, plan = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: format, width: side, height: side, mipmapped: true)
        plan.usage = [.renderTarget, .shaderRead]
        plan.storageMode = .private
        // 草自己带着高矮（`a`），一根盖住一根，不透；叶子的边是软的，要叠。
        let pipe = try Easel.pipe(library, parts.vertex, parts.fragment, strip > 4 ? .cover : .over, format: format), pass = MTLRenderPassDescriptor()
        guard let sheet = library.device.makeTexture(descriptor: plan), let buffer = queue.makeCommandBuffer() else { return nil }
        pass.colorAttachments[0].texture = sheet
        pass.colorAttachments[0].loadAction = .clear
        pass.colorAttachments[0].clearColor = base
        guard let encoder = buffer.makeRenderCommandEncoder(descriptor: pass) else { return nil }
        var points = points
        encoder.setRenderPipelineState(pipe)
        encoder.setVertexBytes(&points, length: MemoryLayout<Float>.stride, index: 0)
        encoder.drawPrimitives(type: .triangleStrip, vertexStart: 0, vertexCount: strip, instanceCount: many)
        encoder.endEncoding()
        guard let blit = buffer.makeBlitCommandEncoder() else { return nil }
        blit.generateMipmaps(for: sheet)
        blit.endEncoding()
        buffer.commit()
        // 等它真的画好，见 `Easel.grain`。
        buffer.waitUntilCompleted()
        return sheet
    }
}
