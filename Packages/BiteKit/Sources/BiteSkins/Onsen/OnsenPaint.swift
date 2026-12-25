import CoreGraphics
import Foundation
import Metal
import simd

/// 把那片温泉（`Onsen`）画出来：水面、石头岸、倒影、水豚、橘子、水花、热气。着色器在 `onsen.msl`，头一次用时在后台现编译，用着别的皮肤时先编好（`prepare`）。
/// 只管画：水豚在哪、什么姿势都是 `Onsen` 算好给的（`Shot`）。
///
/// 一帧分三遍：谁动起来的涟漪先加在一张上，影子、倒影、白沫画在另一张上，最后画水面时照着涟漪把倒影晃开，再画水豚。水是乳白的，水面以下的一截越深越看不见。
@MainActor package final class OnsenPaint {
    /// 一只水豚。和 `onsen.msl` 里的一一对应，改一边要改另一边。下面几个也是。
    struct Shape {
        /// 脖子底下的水面在屏幕上哪里，一个单位几点，脸朝哪边（0 朝右，往画面深处转为正）。
        var at: SIMD2<Float>
        var size: Float
        var heading: Float
        /// 头往左扭、往上抬，身子左边翘起来、船头翘起来。
        var look: Float = 0
        var nod: Float = 0
        var roll: Float = 0
        var pitch: Float = 0
        /// 浮起来多少（负的是沉下去），两只眼皮合上几成，下巴往哪边嚼。
        var up: Float = 0
        var leftLid: Float = 0.45
        var rightLid: Float = 0.45
        var jaw: Float = 0
        /// 两只耳朵往后甩多少，头上有没有毛巾、有没有橘子压着。
        var leftEar: Float = 0
        var rightEar: Float = 0
        var towel: Float = 0
        var fruit: Float = 0
        /// 有多实，哪一只，它待的那天有多黑。
        var seen: Float = 1
        var odd: Float = 0
        var dusk: Float = 0
        private var pad: Float = 0

        init(at: SIMD2<Float>, size: Float, heading: Float) { (self.at, self.size, self.heading) = (at, size, heading) }
    }

    /// 一个橘子（`kind` 是 0）、柚子（1）：底下水面上那一点在屏幕上哪里，正中离水面多高，半径，都是点；往哪边歪，转到哪。
    struct Ball {
        var at: SIMD2<Float>
        var high: Float
        var size: Float
        var lean = SIMD2<Float>.zero
        var turn: Float = 0
        var kind: Float = 0
        var seen: Float = 1
        var dusk: Float = 0
        var odd: Float = 0
        private var pad: Float = 0

        init(at: SIMD2<Float>, high: Float, size: Float) { (self.at, self.high, self.size) = (at, high, size) }
    }

    /// 一圈涟漪：`half` 是中间那个东西半长、半宽，朝哪边；波走到多远、一圈多宽、多高；`kind` 是 0 往外荡开的一圈，1 围着身子一圈圈的，`beat` 是走到哪一拍。
    struct Ring {
        var at: SIMD2<Float>
        var half = SIMD2<Float>.zero
        var heading: Float = 0
        var front: Float = 0
        var wide: Float
        var amp: Float
        var kind: Float = 0
        var beat: Float = 0
        private var pad = SIMD2<Float>.zero

        init(at: SIMD2<Float>, front: Float, wide: Float, amp: Float) { (self.at, self.front, self.wide, self.amp) = (at, front, wide, amp) }
        init(around at: SIMD2<Float>, half: SIMD2<Float>, heading: Float, wide: Float, amp: Float, beat: Float) {
            (self.at, self.half, self.heading, self.wide, self.amp, self.kind, self.beat) = (at, half, heading, wide, amp, 1, beat)
        }
    }

    /// 水面上的一片白沫。
    struct Foam {
        var at: SIMD2<Float>
        var size: Float
        var seen: Float
    }

    /// 溅起来的一蓬水，十来滴。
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
        var capys: [Shape]
        var balls: [Ball] = []
        var rings: [Ring] = []
        var foams: [Foam] = []
        var puffs: [Puff] = []
        var bubbles: [Ground.Bubble] = []
    }

    /// 最多几只水豚、几个橘子、几圈涟漪、几片白沫、几蓬水、几个泡泡一起画。
    static let most = 96, mostBalls = 200, mostRings = 260, mostFoams = 260, mostPuffs = 120, mostBubbles = 180
    /// 水面隔几点算一次天色。和 `onsen.msl` 的 `MESH` 一样。
    private static let mesh = 12.0
    /// 画得比这个大（一个单位几点）的用细的那张网。
    private static let near: Float = 0.62

    private let kit: Kit
    private let reel: Reel
    private var sheets: Ground.Sheets?
    private var swells: MTLTexture?

    private init?(kit: Kit) {
        let rooms = [Self.most * MemoryLayout<Shape>.stride, Self.mostBalls * MemoryLayout<Ball>.stride, Self.mostRings * MemoryLayout<Ring>.stride, Self.mostFoams * MemoryLayout<Foam>.stride,
                     Self.mostPuffs * MemoryLayout<Puff>.stride, Self.mostBubbles * MemoryLayout<Ground.Bubble>.stride]
        guard let reel = Reel(kit.device, rooms: rooms) else { return nil }
        (self.kit, self.reel) = (kit, reel)
    }

    /// 在后台编译着色器。这台机器画不了就是 nil。
    package static func make(_ device: MTLDevice) async -> OnsenPaint? {
        await Task.detached(priority: .userInitiated) { Kit(device) }.value.flatMap(OnsenPaint.init)
    }

    /// 只编译一遍着色器（`Wild.Kind.prepare`）。
    nonisolated static func prepare() { _ = prepared }
    private nonisolated static let prepared: Void = {
        if let device = MTLCreateSystemDefaultDevice() { _ = Kit(device) }
    }()

    /// 涟漪那一张，和影子那张一样大。
    private func swells(like marks: MTLTexture) -> MTLTexture? {
        if let swells, swells.width == marks.width, swells.height == marks.height { return swells }
        let plan = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .rg16Float, width: marks.width, height: marks.height, mipmapped: false)
        plan.usage = [.renderTarget, .shaderRead]
        plan.storageMode = .private
        swells = kit.device.makeTexture(descriptor: plan)
        return swells
    }

    /// 画一帧到 `target`，交给 GPU 就返回。画不了返回 nil。
    @discardableResult func draw(_ shot: Shot, to target: MTLTexture) -> MTLCommandBuffer? {
        let stage = shot.stage, wide = Double(stage.size.width), high = Double(stage.size.height)
        guard wide > 0, let sheets = Ground.Sheets.fit(target, share: stage.bare ? 1 : 2, kit.device, old: sheets), let swells = swells(like: sheets.marks) else { return nil }
        self.sheets = sheets
        var field = Ground.Field(stage)
        // 近的、大的用细的网，存放处里小的一群用粗的。
        let big = shot.capys.filter { $0.size > Self.near }, small = shot.capys.filter { $0.size <= Self.near }
        let pipes = kit.pipes, order = pipes.order
        let across = (Int(wide / Self.mesh) + 3) * 2, down = Int(high / Self.mesh) + 2
        return reel.roll { buffer, rooms in
            let count = rooms[0].fill(big + small), close = min(big.count, count), balls = rooms[1].fill(shot.balls), rings = rooms[2].fill(Array(shot.rings.suffix(Self.mostRings)))
            let foams = rooms[3].fill(Array(shot.foams.suffix(Self.mostFoams))), puffs = rooms[4].fill(Array(shot.puffs.suffix(Self.mostPuffs))), bubbles = rooms[5].fill(Array(shot.bubbles.suffix(Self.mostBubbles)))
            func bind(_ encoder: MTLRenderCommandEncoder) {
                encoder.setVertexBytes(&field, length: MemoryLayout<Ground.Field>.stride, index: 0)
                encoder.setFragmentBytes(&field, length: MemoryLayout<Ground.Field>.stride, index: 0)
            }
            func sprites(_ encoder: MTLRenderCommandEncoder, _ pipe: MTLRenderPipelineState, _ room: MTLBuffer, _ some: Int) {
                guard some > 0 else { return }
                encoder.setRenderPipelineState(pipe)
                encoder.setVertexBuffer(room, offset: 0, index: 1)
                encoder.drawPrimitives(type: .triangleStrip, vertexStart: 0, vertexCount: 4, instanceCount: some)
            }
            func herd(_ encoder: MTLRenderCommandEncoder, _ pipe: MTLRenderPipelineState, rough: Bool = false) {
                guard count > 0 else { return }
                encoder.setRenderPipelineState(pipe)
                encoder.setVertexBuffer(rooms[0], offset: 0, index: 1)
                (rough ? kit.coarse : kit.fine).draw(encoder, from: 0, close)
                kit.coarse.draw(encoder, from: close, count - close)
            }
            func fruit(_ encoder: MTLRenderCommandEncoder, _ pipe: MTLRenderPipelineState) {
                guard balls > 0 else { return }
                encoder.setRenderPipelineState(pipe)
                encoder.setVertexBuffer(rooms[1], offset: 0, index: 1)
                kit.ball.draw(encoder, from: 0, balls)
            }
            // 涟漪：一圈一圈往一张上加，记的是水面往哪边斜。
            let waving = MTLRenderPassDescriptor()
            waving.colorAttachments[0].texture = swells
            waving.colorAttachments[0].loadAction = .clear
            waving.colorAttachments[0].clearColor = MTLClearColor(red: 0, green: 0, blue: 0, alpha: 0)
            guard let encoder = buffer.makeRenderCommandEncoder(descriptor: waving) else { return }
            bind(encoder)
            sprites(encoder, pipes.ring, rooms[2], rings)
            encoder.endEncoding()

            // 影子、倒影、白沫。
            guard let encoder = buffer.makeRenderCommandEncoder(descriptor: sheets.marking) else { return }
            bind(encoder)
            sprites(encoder, pipes.foam, rooms[3], foams)
            herd(encoder, pipes.shade, rough: true)
            herd(encoder, pipes.mirror, rough: true)
            fruit(encoder, pipes.ballShade)
            fruit(encoder, pipes.ballMirror)
            encoder.endEncoding()

            guard let encoder = buffer.makeRenderCommandEncoder(descriptor: sheets.painting(target, bare: stage.bare)) else { return }
            bind(encoder)
            encoder.setFragmentTexture(sheets.marks, index: 0)
            encoder.setFragmentTexture(kit.grain, index: 1)
            encoder.setFragmentTexture(swells, index: 2)
            encoder.setDepthStencilState(order.behind)
            func pool(_ pipe: MTLRenderPipelineState) {
                encoder.setRenderPipelineState(pipe)
                encoder.drawPrimitives(type: .triangleStrip, vertexStart: 0, vertexCount: across, instanceCount: down)
            }
            if stage.bare {
                encoder.setRenderPipelineState(pipes.stain)
                encoder.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 3)
            } else {
                pool(pipes.water)
            }
            // 先只比远近，再上颜色：水面以下透出来的只有水，没有自己的另一边。
            encoder.setFragmentTexture(kit.grain, index: 0)
            encoder.setDepthStencilState(order.solid)
            herd(encoder, pipes.ghost)
            fruit(encoder, pipes.ballGhost)
            encoder.setDepthStencilState(order.same)
            herd(encoder, pipes.capy)
            fruit(encoder, pipes.ball)
            encoder.setDepthStencilState(order.behind)
            sprites(encoder, pipes.spray, rooms[4], puffs * 10)
            sprites(encoder, pipes.bubble, rooms[5], bubbles)
            if !stage.bare { pool(pipes.mist) }
            encoder.endEncoding()
        }
    }

    // MARK: 照片

    /// 一只水豚连它四周的水纹，底下透明：小组件、换样子的卡片用的照片（`SkinStudio`）。脖子底下的水面是原点，`frame` 是取景，一单位画 `size` 点。
    /// 给了 `night`（天有多黑，0 到 1）就连一池水一起拍：App 图标用。
    package func portrait(_ stance: CapybaraSkin.Stance, asleep: Bool = false, order: Int, in frame: CGRect, size: Double, scale: Double, night: Double? = nil) -> CGImage? {
        var dice = Dice(state: UInt64(order) &* 77 &+ 5), pose = Capybara.Pose()
        let at = SIMD2(Double(-frame.minX), Double(-frame.minY))
        var one = Capybara(home: .store, at: at, size: size, heading: asleep ? stance.asleep : stance.heading, dice: &dice)
        (one.hat, one.odd) = (stance.hat, (Double(order) + 0.5) / 10)
        if asleep {
            (pose.up, pose.lids, pose.nod, one.fruit.place) = (-11, 1, -0.05, .none)
        } else {
            (pose.look, pose.nod, pose.roll, pose.pitch, pose.lids, pose.jaw) = (stance.look, stance.nod, stance.roll, stance.pitch, stance.lids, stance.jaw)
        }
        one.hold(pose)
        let shape = one.drawn(at: at, seen: 1, dusk: 0, time: 0)
        var shot = Shot(stage: .still(frame.size, night: night), capys: [shape], balls: one.fruits(at: at, origin: .zero, seen: 1, dusk: 0, time: 0))
        shot.rings = [.init(around: shape.at, half: SIMD2(53, 22) * shape.size, heading: shape.heading, wide: 11 * shape.size, amp: 0.34, beat: Float(order))]
        return Easel.picture(frame.size, scale: scale, clear: night == nil, kit.device) { draw(shot, to: $0) }
    }

    /// 一池没有水豚的水，停在一刻。
    package func field(_ size: CGSize, night: Bool, scale: Double) -> CGImage? {
        let shot = Shot(stage: .still(size, night: night ? 1 : 0), capys: [])
        return Easel.picture(size, scale: scale, kit.device) { draw(shot, to: $0) }
    }

    // MARK: 一次备好的

    /// 编译好的着色器，怎么比远近。
    private struct Pipes: @unchecked Sendable {
        let ring, foam, shade, mirror, ballShade, ballMirror, water, stain, ghost, capy, ballGhost, ball, spray, bubble, mist: MTLRenderPipelineState
        let order: Ground.Order

        init(_ library: MTLLibrary) throws {
            func pipe(_ vertex: String, _ fragment: String, _ blend: Easel.Blend = .over) throws -> MTLRenderPipelineState {
                try Easel.pipe(library, vertex, fragment, blend, samples: Ground.Sheets.samples, depth: true)
            }
            func mark(_ vertex: String, _ fragment: String) throws -> MTLRenderPipelineState { try Easel.pipe(library, vertex, fragment, .most, format: .rgba8Unorm) }
            ring = try Easel.pipe(library, "ring", "swell", .add, format: .rg16Float)
            foam = try mark("foam", "suds")
            shade = try mark("capyShade", "shade")
            mirror = try mark("capyMirror", "shade")
            ballShade = try mark("ballShade", "shade")
            ballMirror = try mark("ballMirror", "shade")
            water = try pipe("pool", "water", .cover)
            stain = try pipe("overall", "stain")
            ghost = try pipe("capy", "furless", .none)
            capy = try pipe("capy", "fur")
            ballGhost = try pipe("ball", "peeled", .none)
            ball = try pipe("ball", "zest")
            spray = try pipe("spray", "drop")
            bubble = try pipe("bubble", "film")
            mist = try pipe("pool", "mist")
            order = try Ground.Order(library.device)
        }
    }

    /// 编译好的着色器、几张网和杂色。备好以后不再变，哪个线程都能用。
    private struct Kit: @unchecked Sendable {
        let device: MTLDevice
        let pipes: Pipes
        let fine, coarse, ball: Ground.Net
        let grain: MTLTexture

        init?(_ device: MTLDevice) {
            /// 水豚的网：一整根身子连头、两只耳朵、两只眼睛、毛巾。
            func net(_ body: (Int, Int), _ ear: (Int, Int), _ eye: (Int, Int), _ towel: (Int, Int), _ library: MTLLibrary, _ queue: MTLCommandQueue) -> Ground.Net? {
                Ground.Net(library, queue, [body, ear, ear, eye, eye, towel])
            }
            do {
                let library = try Easel.library("onsen", after: ["wild", "ground"], device)
                pipes = try Pipes(library)
                guard let queue = device.makeCommandQueue(), let fine = net((36, 56), (12, 8), (14, 10), (24, 8), library, queue), let coarse = net((18, 26), (8, 5), (8, 6), (12, 4), library, queue),
                      let ball = Ground.Net(library, queue, [(20, 14), (10, 6)], mold: "rind"), let grain = try Easel.grain(library, device)
                else { return nil }
                (self.device, self.fine, self.coarse, self.ball, self.grain) = (device, fine, coarse, ball, grain)
            } catch {
                assertionFailure("\(error)")
                return nil
            }
        }
    }
}
