import CoreGraphics
import Foundation
import Metal
import simd

/// 把那片海（`Sea`）画出来：海水、光、水母。着色器在 `sea.msl`，头一次用时在后台现编译，用着别的皮肤时先编好（`prepare`）。
/// 只管画：水母在哪、歪了多少、收得多紧、触手拖在哪都是 `Sea` 算好给的（`Shot`）。没有标本照片，样子都是照着形状一点一点算出来的。
@MainActor package final class SeaPaint {
    /// 这一帧的海。和 `sea.msl` 里的 `Deep` 一一对应，改一边要改另一边。下面两个也是。
    struct Deep {
        var size: SIMD2<Float>
        var scroll: SIMD2<Float>
        var dusk: SIMD2<Float>
        var turned: Float
        var first: Float
        var fold: Float
        var time: Float
        var night: Float
        var tall: Float
        var bare: Float
        var fine: Float
    }

    struct Bell {
        typealias Knot = SIMD2<Float>
        /// 伞口正中在屏幕上哪里，伞的半径几点，伞顶往右歪多少。
        var at: SIMD2<Float>
        var size: Float
        var turn: Float
        /// 收紧几成，亮几成。
        var pulse: Float = 0
        var lit: Float = 1
        var seen: Float = 1
        var odd: Float = 0
        /// 触手拖着的那条线，一节一节离伞口正中多远，点。
        var tail: (Knot, Knot, Knot, Knot, Knot, Knot, Knot, Knot)
        /// 猛地亮一下还剩几成；游得多快，触手拉得多直。
        var flash: Float = 0
        var taut: Float = 0
        /// 哪种颜色，0 到 5。
        var look: Int32
        private var pad: Int32 = 0

        init(at: SIMD2<Float>, size: Float, turn: Float, look: Int32, tail: SIMD16<Float>) {
            (self.at, self.size, self.turn, self.look) = (at, size, turn, look)
            func knot(_ k: Int) -> Knot { Knot(tail[2 * k], tail[2 * k + 1]) }
            self.tail = (knot(0), knot(1), knot(2), knot(3), knot(4), knot(5), knot(6), knot(7))
        }
    }

    /// 一串气泡。
    struct Puff {
        var at: SIMD2<Float>
        var age: Float
        var size: Float = 1
        var seen: Float = 1
        /// 哪一串：几个气泡多大、偏在哪边照它挑。
        var odd: Float
    }

    /// 一帧里要画的全部。
    struct Shot {
        var size: CGSize
        /// 镜头走了多远，点。
        var scroll: SIMD2<Double>
        /// 镜头左右的两天各有多黑，从左边那天往右边那天走了几成，左边那天的左边在屏幕上哪里。
        var dusk = SIMD2<Float>.zero
        var turned = 0.0
        var first = 0.0
        /// 减弱动态效果时两页叠着换：到存放处几成。平时没有。
        var fold: Double?
        var time: Double
        /// 0 是白天，1 是夜里。
        var night: Double
        /// 小的在后面，大的在前面，画的时候自己排。
        var fleet: [Bell]
        var puffs: [Puff] = []
        /// 今天那一页多高，水的深浅照它分。平时就是整块屏幕。
        var tall: Double?
        /// 照片：只要水母，不画水，底下透明，夜里的光晕收在伞心外面多远以内（几个半径）。
        var bare: Double?
    }

    /// 最多几只水母、几串气泡一起画。
    static let most = 96, mostPuffs = 14
    /// 一只几根触手、几条口腕，一串几个气泡，隔几点算一次水色。和 `sea.msl` 的一样。
    private static let threads = 18, arms = 4, bubbles = 7, mesh = 4.0

    private let kit: Kit
    private let reel: Reel

    private init?(kit: Kit) {
        guard let reel = Reel(kit.device, rooms: [Self.most * MemoryLayout<Bell>.stride, Self.mostPuffs * MemoryLayout<Puff>.stride]) else { return nil }
        (self.kit, self.reel) = (kit, reel)
    }

    /// 在后台编译着色器。这台机器画不了就是 nil。
    package static func make(_ device: MTLDevice) async -> SeaPaint? {
        await Task.detached(priority: .userInitiated) { Kit(device) }.value.flatMap(SeaPaint.init)
    }

    /// 只编译一遍着色器（`Wild.Kind.prepare`）。
    nonisolated static func prepare() { _ = prepared }
    private nonisolated static let prepared: Void = {
        if let device = MTLCreateSystemDefaultDevice() { _ = Kit(device) }
    }()

    /// 画一帧到 `target`，交给 GPU 就返回。画不了返回 nil。
    @discardableResult func draw(_ shot: Shot, to target: MTLTexture) -> MTLCommandBuffer? {
        guard shot.size.width > 0 else { return nil }
        let wide = Double(shot.size.width), high = Double(shot.size.height), pipes = kit.pipes
        var deep = Deep(size: SIMD2(Float(wide), Float(high)), scroll: SIMD2<Float>(shot.scroll), dusk: shot.dusk, turned: Float(shot.turned), first: Float(shot.first), fold: Float(shot.fold ?? -1),
                        time: Float(shot.time), night: Float(shot.night), tall: Float(shot.tall ?? high), bare: Float(shot.bare ?? 0), fine: Float(Double(target.width) / wide))
        let fleet = shot.fleet.sorted { $0.size < $1.size }
        return reel.roll { buffer, rooms in
            let count = rooms[0].fill(fleet), puffs = rooms[1].fill(Array(shot.puffs.suffix(Self.mostPuffs)))
            let plan = MTLRenderPassDescriptor()
            plan.colorAttachments[0].texture = target
            plan.colorAttachments[0].loadAction = shot.bare == nil ? .dontCare : .clear
            plan.colorAttachments[0].clearColor = MTLClearColor(red: 0, green: 0, blue: 0, alpha: 0)
            guard let encoder = buffer.makeRenderCommandEncoder(descriptor: plan) else { return }
            encoder.setVertexBytes(&deep, length: MemoryLayout<Deep>.stride, index: 0)
            encoder.setFragmentBytes(&deep, length: MemoryLayout<Deep>.stride, index: 0)
            encoder.setVertexBuffer(rooms[0], offset: 0, index: 1)
            encoder.setFragmentBuffer(rooms[0], offset: 0, index: 1)
            encoder.setFragmentTexture(kit.grain, index: 0)
            func quads(_ pipe: MTLRenderPipelineState, _ count: Int) {
                guard count > 0 else { return }
                encoder.setRenderPipelineState(pipe)
                encoder.drawPrimitives(type: .triangleStrip, vertexStart: 0, vertexCount: 4, instanceCount: count)
            }
            if shot.bare == nil {
                encoder.setRenderPipelineState(pipes.water)
                encoder.drawPrimitives(type: .triangleStrip, vertexStart: 0, vertexCount: (Int(wide / Self.mesh) + 2) * 2, instanceCount: Int(high / Self.mesh) + 1)
                // 三层细粒，格子最小的一层 60 点一格。
                quads(pipes.mote, 3 * (Int(wide / 60) + 3) * (Int(high / 60) + 3))
            }
            if shot.night > 0 { quads(pipes.halo, count) }
            // 触手、口腕是一条条带子：小的少分几节，看不出来。
            let small = fleet.prefix(count).prefix { $0.size < 25 }.count
            for (pipe, each) in [(pipes.strand, Self.threads), (pipes.arm, Self.arms)] {
                encoder.setRenderPipelineState(pipe)
                for (range, links) in [(0..<small, 13), (small..<count, 30)] where !range.isEmpty {
                    var links = Int32(links)
                    encoder.setVertexBytes(&links, length: 4, index: 2)
                    encoder.drawPrimitives(type: .triangleStrip, vertexStart: 0, vertexCount: (Int(links) + 1) * 2, instanceCount: range.count * each, baseInstance: range.lowerBound * each)
                }
            }
            quads(pipes.bell, count)
            if puffs > 0 {
                encoder.setVertexBuffer(rooms[1], offset: 0, index: 1)
                quads(pipes.bubble, puffs * Self.bubbles)
            }
            encoder.endEncoding()
        }
    }

    // MARK: 照片

    /// 一只水母，底下透明：小组件、换样子的卡片用的照片（`SkinStudio`）。伞口正中是原点，`frame` 是取景，`size` 是伞的半径。
    /// `night` 是夜里亮着的，光晕不出取景的边；`asleep` 是还没轮到、没亮的。`whole` 是连海水一起拍：App 图标用。
    package func portrait(_ stance: JellyfishSkin.Stance, night: Bool, asleep: Bool = false, order: Int, in frame: CGRect, size: Double, scale: Double, whole: Bool = false) -> CGImage? {
        var one = Bell(at: SIMD2(Float(-frame.minX), Float(-frame.minY)), size: Float(size), turn: Float(stance.turn), look: Int32(stance.look),
                       tail: Jelly.hanging(turn: stance.turn, bend: stance.bend, size: size, share: JellyfishSkin.trail))
        (one.pulse, one.lit, one.odd) = (asleep ? 0.1 : Float(stance.pulse), asleep ? 0 : 1, Float(order) * 0.11 + 0.04)
        let up = SIMD2(sin(stance.turn), -cos(stance.turn)) * 0.25 * size
        let room = min(up.x - frame.minX, frame.maxX - up.x, up.y - frame.minY) / size
        let shot = Shot(size: frame.size, scroll: .zero, time: 0.6 * Double(order), night: night ? 1 : 0, fleet: [one], tall: whole ? frame.height * 1.1 : 900, bare: whole ? nil : max(room, 0.01))
        return Easel.picture(shot.size, scale: scale, clear: !whole, kit.device) { draw(shot, to: $0) }
    }

    /// 一片没有水母的海，停在一刻。
    package func sea(_ size: CGSize, night: Bool, scale: Double) -> CGImage? {
        let shot = Shot(size: size, scroll: .zero, time: 9, night: night ? 1 : 0, fleet: [], tall: Double(size.height) * 1.1)
        return Easel.picture(size, scale: scale, kit.device) { draw(shot, to: $0) }
    }

    // MARK: 一次备好的

    /// 编译好的着色器。
    private struct Pipes: @unchecked Sendable {
        let water, mote, halo, strand, arm, bell, bubble: MTLRenderPipelineState

        init(_ library: MTLLibrary) throws {
            water = try Easel.pipe(library, "water", "tide", .cover)
            mote = try Easel.pipe(library, "mote", "fleck")
            halo = try Easel.pipe(library, "halo", "bloom", .add)
            strand = try Easel.pipe(library, "strand", "string")
            arm = try Easel.pipe(library, "arm", "lace")
            bell = try Easel.pipe(library, "dome", "bell")
            bubble = try Easel.pipe(library, "bubble", "film")
        }
    }

    /// 编译好的着色器和一张杂色。备好以后不再变，哪个线程都能用。
    private struct Kit: @unchecked Sendable {
        let device: MTLDevice
        let pipes: Pipes
        let grain: MTLTexture

        init?(_ device: MTLDevice) {
            do {
                let library = try Easel.library("sea", after: ["wild"], device)
                pipes = try Pipes(library)
                guard let grain = try Easel.grain(library, device) else { return nil }
                (self.device, self.grain) = (device, grain)
            } catch {
                assertionFailure("\(error)")
                return nil
            }
        }
    }
}
