import CoreGraphics
import Foundation
import Metal
import simd

/// 把那片草地（`Meadow`）画出来：草皮、风、小花、羊。着色器在 `meadow.msl`，和水一样头一次用时在后台现编译，用着别的皮肤时先编好（`prepare`）。
/// 只管画：羊在哪、腿摆到哪、镜头在哪都是 `Meadow` 算好给的（`Shot`）。
@MainActor public final class MeadowPaint {
    /// 这一帧的草地。和 `meadow.msl` 里的 `Field` 一一对应，改一边要改另一边。下面两个也是。
    struct Field {
        var size: SIMD2<Float>
        var scroll: SIMD2<Float>
        var words: SIMD4<Float>
        var clear: SIMD4<Float>
        var signs: (SIMD4<Float>, SIMD4<Float>, SIMD4<Float>, SIMD4<Float>)
        var dusk: SIMD2<Float>
        var turned: Float
        var first: Float
        var fold: Float
        var time: Float
        var night: Float
        var clump: Float
        var aside: Float
        var rings: Int32
    }

    struct Ring {
        var at: SIMD2<Float>
        var age: Float
        var force: Float
    }

    struct Sheep {
        /// 身子正中底下那一点在屏幕上哪里；一单位几点；朝哪边。
        var at: SIMD2<Float>
        var size: Float
        var heading: Float
        /// 离地多高，前后仰多少。
        var lift: Float = 0
        var pitch: Float = 0
        /// 头左右扭多少，低下去几成。
        var turn: Float = 0
        var nod: Float = 0
        var ears = SIMD2<Float>.zero
        var wag: Float = 0
        var puff: Float = 0
        var seen: Float = 1
        var odd: Float = 0
        /// 四条腿前后摆多少、抬多高：左后、右后、左前、右前。
        var swing = SIMD4<Float>.zero
        var raise = SIMD4<Float>.zero
    }

    /// 一帧里要画的全部。
    public struct Shot {
        var size: CGSize
        /// 镜头走了多远，点。
        var scroll: SIMD2<Double>
        /// 今天那一页上的字、存放处里空着的那一块；每天那一页上按钮会出来的地方，最多四处。
        var words: CGRect
        var clear: CGRect
        var signs: [CGRect] = []
        /// 镜头左右的两天各有多黑，从左边那天往右边那天走了几成，左边那天的左边在屏幕上哪里。
        var dusk: SIMD2<Float>
        var turned: Double
        var first: Double
        /// 减弱动态效果时两页叠着换：到存放处几成。平时没有。
        var fold: Double?
        var time: Double
        /// 0 是白天，1 是夜里。
        var night: Double
        /// 每天那一页最底下长不长那丛高草（`Meadow.clump`）。
        var clump: Bool
        /// 从存放处往右边那一页走了几成。
        var aside = 0.0
        /// 从远的画起。
        var sheep: [Sheep]
        var rings: [Ring]
        /// 只要羊和影子，不画草地，底下透明。
        var bare = false
    }

    /// 最多几圈风、几只羊一起画。
    static let mostRings = 8, mostSheep = 96
    /// 小花一格最多一朵，一格多大。和 `meadow.msl` 的 `PLOT` 一样。
    private static let plot = 25.0
    /// 草上变得慢的几样隔几点算一次。和 `meadow.msl` 的 `MESH` 一样。
    private static let mesh = 8.0
    /// 一丛高草几根（连花），一根几个拐点。和 `meadow.msl` 的 `BLADES`、`BENDS` 一样。
    private static let blades = 230, bends = 7

    private let kit: Kit
    private let queue: MTLCommandQueue
    /// 画着上一帧时已经在备下一帧，三份轮着用。
    private var flocks: [MTLBuffer] = []
    private var turn = 0
    private let slots = DispatchSemaphore(value: 3)

    private init?(kit: Kit) {
        guard let queue = kit.device.makeCommandQueue() else { return nil }
        self.kit = kit
        self.queue = queue
        flocks = (0..<3).compactMap { _ in
            kit.device.makeBuffer(length: Self.mostSheep * MemoryLayout<Sheep>.stride, options: .storageModeShared)
        }
        guard flocks.count == 3 else { return nil }
    }

    /// 在后台编译着色器、读好照片。这台机器画不了就是 nil。
    public static func make(_ device: MTLDevice) async -> MeadowPaint? {
        await Task.detached(priority: .userInitiated) { Kit(device) }.value.flatMap(MeadowPaint.init)
    }

    /// 只编译一遍着色器（`Wild.Kind.prepare`）。
    nonisolated static func prepare() { _ = prepared }
    private nonisolated static let prepared: Void = {
        if let device = MTLCreateSystemDefaultDevice() { _ = Pipes(device) }
    }()

    /// 画一帧到 `target`，交给 GPU 就返回。画不了返回 nil。
    @discardableResult public func draw(_ shot: Shot, to target: MTLTexture) -> MTLCommandBuffer? {
        guard shot.size.width > 0, let buffer = queue.makeCommandBuffer() else { return nil }
        slots.wait()
        let slots = slots
        buffer.addCompletedHandler { _ in slots.signal() }
        turn = (turn + 1) % flocks.count
        let flock = flocks[turn], count = min(shot.sheep.count, Self.mostSheep), rings = Array(shot.rings.suffix(Self.mostRings))
        shot.sheep.withUnsafeBytes { sheep in
            if let start = sheep.baseAddress, count > 0 { flock.contents().copyMemory(from: start, byteCount: count * MemoryLayout<Sheep>.stride) }
        }
        func sides(_ room: CGRect) -> SIMD4<Float> { SIMD4(Float(room.minX), Float(room.minY), Float(room.maxX), Float(room.maxY)) }
        /// 没有这一处的，放到老远。
        func sign(_ index: Int) -> SIMD4<Float> { shot.signs.indices.contains(index) ? sides(shot.signs[index]) : SIMD4(repeating: -9999) }
        var field = Field(size: SIMD2(Float(shot.size.width), Float(shot.size.height)), scroll: SIMD2(Float(shot.scroll.x), Float(shot.scroll.y)),
                          words: sides(shot.words), clear: sides(shot.clear), signs: (sign(0), sign(1), sign(2), sign(3)), dusk: shot.dusk, turned: Float(shot.turned), first: Float(shot.first), fold: Float(shot.fold ?? -1),
                          time: Float(shot.time), night: Float(shot.night), clump: shot.clump ? 1 : 0, aside: Float(shot.aside),
                          rings: Int32(rings.count))
        let circles = rings.isEmpty ? [Ring(at: .zero, age: 0, force: 0)] : rings
        let plan = MTLRenderPassDescriptor()
        plan.colorAttachments[0].texture = target
        plan.colorAttachments[0].loadAction = shot.bare ? .clear : .dontCare
        plan.colorAttachments[0].clearColor = MTLClearColor(red: 0, green: 0, blue: 0, alpha: 0)
        plan.colorAttachments[0].storeAction = .store
        if let encoder = buffer.makeRenderCommandEncoder(descriptor: plan) {
            encoder.setVertexBytes(&field, length: MemoryLayout<Field>.stride, index: 0)
            encoder.setFragmentBytes(&field, length: MemoryLayout<Field>.stride, index: 0)
            encoder.setVertexBytes(circles, length: circles.count * MemoryLayout<Ring>.stride, index: 1)
            encoder.setFragmentBytes(circles, length: circles.count * MemoryLayout<Ring>.stride, index: 1)
            encoder.setVertexBuffer(flock, offset: 0, index: 2)
            encoder.setFragmentBuffer(flock, offset: 0, index: 2)

            if !shot.bare {
                encoder.setRenderPipelineState(kit.pipes.grass)
                encoder.setFragmentTexture(kit.turf, index: 0)
                // 格子钉在地上，镜头停在两格中间时，两头各露半格，所以多铺一格。
                let across = Int(shot.size.width / Self.mesh) + 2, down = Int(shot.size.height / Self.mesh) + 2
                encoder.drawPrimitives(type: .triangleStrip, vertexStart: 0, vertexCount: (across + 1) * 2, instanceCount: down)

                let plots = (Int(shot.size.width / Self.plot) + 3) * (Int(shot.size.height / Self.plot) + 3)
                encoder.setRenderPipelineState(kit.pipes.bloom)
                encoder.setFragmentTexture(kit.blooms, index: 0)
                encoder.drawPrimitives(type: .triangleStrip, vertexStart: 0, vertexCount: 4, instanceCount: plots)
            }

            if count > 0 {
                encoder.setRenderPipelineState(kit.pipes.shade)
                encoder.drawPrimitives(type: .triangleStrip, vertexStart: 0, vertexCount: 4, instanceCount: count)
                encoder.setRenderPipelineState(kit.pipes.sheep)
                encoder.setFragmentTexture(kit.turf, index: 0)
                encoder.setFragmentTexture(kit.wool, index: 1)
                encoder.setFragmentTexture(kit.tuft, index: 2)
                encoder.drawPrimitives(type: .triangleStrip, vertexStart: 0, vertexCount: 4, instanceCount: count)
            }
            if shot.clump {
                encoder.setRenderPipelineState(kit.pipes.clump)
                encoder.setFragmentTexture(kit.blooms, index: 0)
                encoder.drawPrimitives(type: .triangleStrip, vertexStart: 0, vertexCount: (Self.bends + 1) * 2, instanceCount: 2 * Self.blades)
            }
            encoder.endEncoding()
        }
        buffer.commit()
        return buffer
    }

    // MARK: 不会动的地方用的照片

    /// 小组件、换样子的卡片用的一只羊，连影子，底下透明。`frame` 是取景，身子正中是原点；一单位画 `size` 点，1 点拍 `scale` 个像素。
    /// 给了 `night`（天有多黑，0 到 1）就连草地一起拍：App 图标用。
    package func portrait(_ stance: SheepSkin.Stance, asleep: Bool = false, order: Int, in frame: CGRect, size: Double, scale: Double, night: Double? = nil) -> CGImage? {
        var dice = Dice(state: UInt64(order) + 7)
        var ewe = Ewe(home: .store, tag: nil, size: size, at: .zero, heading: stance.heading, dice: &dice)
        // 走着的先走几步，腿才迈开。
        if stance.walking && !asleep { for _ in 0..<(60 + order * 5) { ewe.go(.init(way: stance.heading, pace: 20, nod: stance.nod), over: 1.0 / 60, time: 0, dice: &dice) } }
        else { ewe.pose(nod: asleep ? 0.5 : stance.nod, turn: asleep ? 0.3 : 0, lying: asleep ? 1 : 0) }
        ewe.at = .zero
        let at = -SIMD2(Double(frame.minX), Double(frame.minY)) - ewe.middle
        // 每只脚底下的草各不一样。
        let shot = Shot(size: frame.size, scroll: SIMD2(97, 61) * Double(order), words: .zero, clear: .zero, dusk: .zero, turned: 0, first: 0, time: 0, night: night ?? 0,
                        clump: false, sheep: [ewe.drawn(at: at, seen: 1, time: 0)], rings: [], bare: night == nil)
        return Easel.picture(shot.size, scale: scale, clear: night == nil, kit.device) { draw(shot, to: $0) }
    }

    /// 一片没有羊的草地，停在一刻。`plain` 这几块不开花，按整张的几成算。
    package func lawn(_ size: CGSize, plain: [CGRect] = [], night: Double, scale: Double) -> CGImage? {
        let plain = plain.map { CGRect(x: $0.minX * size.width, y: $0.minY * size.height, width: $0.width * size.width, height: $0.height * size.height) }
        let shot = Shot(size: size, scroll: .zero, words: .zero, clear: .zero, signs: plain, dusk: .zero, turned: 0, first: 0, time: 12, night: night,
                        clump: false, sheep: [], rings: [])
        return Easel.picture(size, scale: scale, kit.device) { draw(shot, to: $0) }
    }

    // MARK: 一次备好的

    /// 编译好的着色器。
    private struct Pipes: @unchecked Sendable {
        let grass, bloom, shade, sheep, clump: MTLRenderPipelineState

        init?(_ device: MTLDevice) {
            do {
                let library = try Easel.library("meadow", device)
                func pipeline(_ vertex: String, _ fragment: String, over: Bool = true) throws -> MTLRenderPipelineState {
                    let plan = MTLRenderPipelineDescriptor()
                    plan.vertexFunction = library.makeFunction(name: vertex)
                    plan.fragmentFunction = library.makeFunction(name: fragment)
                    let color: MTLRenderPipelineColorAttachmentDescriptor = plan.colorAttachments[0]
                    color.pixelFormat = Easel.format
                    color.isBlendingEnabled = over
                    color.destinationRGBBlendFactor = .oneMinusSourceAlpha
                    color.destinationAlphaBlendFactor = .oneMinusSourceAlpha
                    return try device.makeRenderPipelineState(descriptor: plan)
                }
                grass = try pipeline("lawn", "grass", over: false)
                bloom = try pipeline("sprout", "petals")
                shade = try pipeline("cast_", "shade")
                sheep = try pipeline("stand", "sheep")
                clump = try pipeline("clump", "frond")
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
        let wool, tuft, blooms, turf: MTLTexture

        init?(_ device: MTLDevice) {
            let turns = (0..<Fleece.turns).map { Cell("\(Fleece.wool)-\($0 / Fleece.row)", $0 % Fleece.row, of: Fleece.row) }
            guard let pipes = Pipes(device),
                  let wool = Easel.album(turns, device),
                  let tuft = Easel.album((0..<Fleece.puffs).map { Cell(Fleece.tuft, $0, of: Fleece.puffs) }, device),
                  let blooms = Easel.album((0..<Fleece.blooms).map { Cell(Fleece.flower, $0, of: Fleece.blooms) }, device),
                  let turf = Self.lawn(device), Easel.shrink([wool, tuft, blooms, turf], device)
            else { return nil }
            self.device = device
            self.pipes = pipes
            self.wool = wool
            self.tuft = tuft
            self.blooms = blooms
            self.turf = turf
        }

        /// 草皮：颜色和每一处的高度拼成一张，高度放在透明度那一格里。
        private static func lawn(_ device: MTLDevice) -> MTLTexture? {
            let cells = (0..<2).map { Cell(Fleece.grass, $0, of: 2) }
            defer { Darkroom.forget(cells) }
            guard let color = Darkroom.photo(cells[0]), let level = Darkroom.photo(cells[1]), color.width == level.width, color.height == level.height,
                  let one = color.dataProvider?.data, let other = level.dataProvider?.data,
                  let paint = CFDataGetBytePtr(one), let high = CFDataGetBytePtr(other)
            else { return nil }
            let width = color.width, height = color.height
            var bytes = [UInt8](repeating: 0, count: width * height * 4)
            for y in 0..<height {
                for x in 0..<width {
                    let to = (y * width + x) * 4, from = y * color.bytesPerRow + x * 4, up = y * level.bytesPerRow + x * 4
                    for channel in 0..<3 { bytes[to + channel] = paint[from + channel] }
                    bytes[to + 3] = high[up + 1]
                }
            }
            let plan = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: Easel.format, width: width, height: height, mipmapped: true)
            guard let sheet = device.makeTexture(descriptor: plan) else { return nil }
            sheet.replace(region: MTLRegionMake2D(0, 0, width, height), mipmapLevel: 0, withBytes: bytes, bytesPerRow: width * 4)
            return sheet
        }
    }
}
