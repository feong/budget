import CoreGraphics
import Foundation
import Metal
import simd

/// 把那片天（`Sky`）画出来：天空、云、谷地、球。着色器在 `sky.msl`，头一次用时在后台现编译，用着别的皮肤时先编好（`prepare`）。
/// 只管画：球在哪、歪了多少、火多大都是 `Sky` 算好给的（`Shot`）。球没有标本照片，伞是照着形状一点一点算出来的，花样见 `Livery`。
@MainActor package final class SkyPaint {
    /// 这一帧的天。和 `sky.msl` 里的 `Air` 一一对应，改一边要改另一边。下面两个也是。
    struct Air {
        var size: SIMD2<Float>
        var scroll: SIMD2<Float>
        var dusk: SIMD2<Float>
        var turned: Float
        var first: Float
        var fold: Float
        var time: Float
        var night: Float
        var horizon: Float
        var unit: Float
        var tall: Float
        var bare: Float
    }

    struct Basket {
        /// 球伞正中在屏幕上哪里，半径几点；吊篮往右偏多少；伞转到哪儿；从多高往下看它。
        var at: SIMD2<Float>
        var size: Float
        var sway: Float
        var yaw: Float
        var tilt: Float = 0
        /// 火多大，里面亮了几成。
        var fire: Float = 0
        var lit: Float = 1
        var seen: Float = 1
        /// 罩上几成天色；埋在云里几成。
        var fog: Float = 0
        var cloud: Float = 0
        /// 它底下的地在屏幕上多高，没有地是 -9999。
        var ground: Float = -9999
        var odd: Float = 0
        var look: Int32

        init(at: SIMD2<Float>, size: Float, sway: Float = 0, yaw: Float, look: Int32) {
            (self.at, self.size, self.sway, self.yaw, self.look) = (at, size, sway, yaw, look)
        }
    }

    /// 一小朵云。
    struct Puff {
        var at: SIMD2<Float>
        var age: Float
        var size: Float
        var seen: Float = 1
        /// 哪一朵：长什么样照它挑。
        var odd: Float
    }

    /// 一帧里要画的全部。
    struct Shot {
        var size: CGSize
        /// 镜头走了多远，点。
        var scroll: SIMD2<Double>
        /// 地平线离存放处那一页的顶多远，谷地照平常的屏幕放大几倍。
        var horizon = 218.0
        var unit = 1.0
        /// 镜头左右的两天各有多少云，从左边那天往右边那天走了几成，左边那天的左边在屏幕上哪里。
        var dusk = SIMD2<Float>.zero
        var turned = 0.0
        var first = 0.0
        /// 减弱动态效果时两页叠着换：到存放处几成。平时没有。
        var fold: Double?
        var time: Double
        /// 0 是白天，1 是夜里。
        var night: Double
        /// 从远的画起。
        var fleet: [Basket]
        /// 点出来的几朵，在球前面；一直停着的几朵，在球后面。
        var puffs: [Puff] = []
        var banks: [Puff] = []
        /// 今天那一页多高，天的颜色照它分。平时就是整块屏幕。
        var tall: Double?
        /// 照片：只要球，不画天，底下透明，夜里的光晕收在球外面多远以内（几个半径）。
        var bare: Double?
    }

    /// 最多几只球、几朵点出来的小云、几朵停着的一起画。
    static let most = 96, mostPuffs = 8, mostBanks = 12
    /// 天、地隔几点算一次；一格里最多一颗星，一格多大。和 `sky.msl` 的 `MESH`、`PLOT` 一样。
    private static let mesh = 4.0, plot = 13.0

    private let kit: Kit
    private let reel: Reel

    private init?(kit: Kit) {
        guard let reel = Reel(kit.device, rooms: [Self.most * MemoryLayout<Basket>.stride, (Self.mostPuffs + Self.mostBanks) * MemoryLayout<Puff>.stride]) else { return nil }
        (self.kit, self.reel) = (kit, reel)
    }

    /// 在后台编译着色器。这台机器画不了就是 nil。
    package static func make(_ device: MTLDevice) async -> SkyPaint? {
        await Task.detached(priority: .userInitiated) { Kit(device) }.value.flatMap(SkyPaint.init)
    }

    /// 只编译一遍着色器（`Wild.Kind.prepare`）。
    nonisolated static func prepare() { _ = prepared }
    private nonisolated static let prepared: Void = {
        if let device = MTLCreateSystemDefaultDevice() { _ = Kit(device) }
    }()

    /// 画一帧到 `target`，交给 GPU 就返回。画不了返回 nil。
    @discardableResult func draw(_ shot: Shot, to target: MTLTexture) -> MTLCommandBuffer? {
        guard shot.size.width > 0 else { return nil }
        let tall = shot.tall ?? Double(shot.size.height)
        var air = Air(size: SIMD2(Float(shot.size.width), Float(shot.size.height)), scroll: SIMD2<Float>(shot.scroll), dusk: shot.dusk, turned: Float(shot.turned), first: Float(shot.first),
                      fold: Float(shot.fold ?? -1), time: Float(shot.time), night: Float(shot.night), horizon: Float(shot.horizon), unit: Float(shot.unit), tall: Float(tall), bare: Float(shot.bare ?? 0))
        return reel.roll { buffer, rooms in
            let count = rooms[0].fill(shot.fleet), banks = min(shot.banks.count, Self.mostBanks), puffs = rooms[1].fill(shot.banks.prefix(banks) + shot.puffs.suffix(Self.mostPuffs)) - banks
            let plan = MTLRenderPassDescriptor()
            plan.colorAttachments[0].texture = target
            plan.colorAttachments[0].loadAction = shot.bare == nil ? .dontCare : .clear
            plan.colorAttachments[0].clearColor = MTLClearColor(red: 0, green: 0, blue: 0, alpha: 0)
            guard let encoder = buffer.makeRenderCommandEncoder(descriptor: plan) else { return }
            encoder.setVertexBytes(&air, length: MemoryLayout<Air>.stride, index: 0)
            encoder.setFragmentBytes(&air, length: MemoryLayout<Air>.stride, index: 0)
            encoder.setVertexBuffer(rooms[0], offset: 0, index: 1)
            encoder.setFragmentBuffer(rooms[0], offset: 0, index: 1)
            encoder.setFragmentTexture(kit.grain, index: 0)
            let wide = Double(shot.size.width), high = Double(shot.size.height)
            func wisps(_ count: Int, from first: Int) {
                guard count > 0 else { return }
                encoder.setRenderPipelineState(kit.pipes.wisp)
                encoder.setVertexBuffer(rooms[1], offset: 0, index: 1)
                encoder.setFragmentTexture(kit.grain, index: 1)
                encoder.drawPrimitives(type: .triangleStrip, vertexStart: 0, vertexCount: 4, instanceCount: count, baseInstance: first)
                encoder.setVertexBuffer(rooms[0], offset: 0, index: 1)
            }
            if shot.bare == nil {
                // 地平线在屏幕上哪里：地盖住的那一截，天就不用画了。
                let line = shot.fold == nil ? tall + shot.horizon - shot.scroll.y : shot.horizon, land = shot.fold.map { $0 > 0 } ?? (line < high + 60)
                encoder.setRenderPipelineState(kit.pipes.heaven)
                let across = Int(wide / Self.mesh) + 2, down = Int(min(shot.fold == nil && land ? max(line + 14 * shot.unit, 0) : high, high) / Self.mesh) + 2
                encoder.drawPrimitives(type: .triangleStrip, vertexStart: 0, vertexCount: (across + 1) * 2, instanceCount: down)
                if shot.night > 0 {
                    encoder.setRenderPipelineState(kit.pipes.star)
                    encoder.drawPrimitives(type: .triangleStrip, vertexStart: 0, vertexCount: 4, instanceCount: (Int(wide / Self.plot) + 3) * (Int(high / Self.plot) + 3))
                }
                if land {
                    encoder.setRenderPipelineState(kit.pipes.ridge)
                    encoder.drawPrimitives(type: .triangleStrip, vertexStart: 0, vertexCount: (Int(wide / 3) + 2) * 2, instanceCount: 4)
                    encoder.setRenderPipelineState(kit.pipes.land)
                    encoder.drawPrimitives(type: .triangleStrip, vertexStart: 0, vertexCount: (Int(wide / 8) + 2) * 2, instanceCount: max(Int((high - line) / Self.mesh) + 2, 1))
                }
            }
            wisps(banks, from: 0)
            if count > 0 {
                encoder.setRenderPipelineState(kit.pipes.pool)
                encoder.drawPrimitives(type: .triangleStrip, vertexStart: 0, vertexCount: 4, instanceCount: count)
                if shot.night > 0 {
                    encoder.setRenderPipelineState(kit.pipes.halo)
                    encoder.drawPrimitives(type: .triangleStrip, vertexStart: 0, vertexCount: 4, instanceCount: count)
                }
                encoder.setRenderPipelineState(kit.pipes.balloon)
                encoder.setFragmentTexture(kit.cloth, index: 0)
                encoder.setFragmentTexture(kit.grain, index: 1)
                encoder.drawPrimitives(type: .triangleStrip, vertexStart: 0, vertexCount: 4, instanceCount: count * 2)
            }
            wisps(puffs, from: banks)
            encoder.endEncoding()
        }
    }

    // MARK: 照片

    /// 一只球，底下透明：小组件、换样子的卡片用的照片（`SkinStudio`）。连吊篮的正中是原点，`frame` 是取景，`size` 是球伞的半径。
    /// `night` 是夜里亮着的，光晕不出取景的边；`cloud` 是还没轮到、埋在云里的。`whole` 是连天一起拍：App 图标用。
    package func portrait(_ stance: (look: Int, yaw: Double, sway: Double), night: Bool, cloud: Bool = false, in frame: CGRect, size: Double, scale: Double, whole: Bool = false) -> CGImage? {
        var one = Basket(at: SIMD2(Float(-frame.minX), Float(-frame.minY - 0.595 * size)), size: Float(size), sway: Float(stance.sway), yaw: Float(stance.yaw), look: Int32(stance.look))
        one.tilt = 0.10
        one.odd = Float(stance.look) / Float(Livery.count)
        (one.cloud, one.lit) = cloud ? (1, 0) : (0, 1)
        let room = min(-frame.minX / size, 0.86 * (-frame.minY / size - 0.595)) - 0.95
        let shot = Shot(size: frame.size, scroll: .zero, time: whole ? 12 : 0, night: night ? 1 : 0, fleet: [one], tall: whole ? frame.height * 1.12 : 900, bare: whole ? nil : max(room, 0.01))
        return Easel.picture(shot.size, scale: scale, clear: !whole, kit.device) { draw(shot, to: $0) }
    }

    /// 一片没有球的天，停在一刻。
    package func sky(_ size: CGSize, night: Bool, scale: Double) -> CGImage? {
        let shot = Shot(size: size, scroll: .zero, time: 12, night: night ? 1 : 0, fleet: [], tall: Double(size.height) * 1.12)
        return Easel.picture(size, scale: scale, kit.device) { draw(shot, to: $0) }
    }

    // MARK: 一次备好的

    /// 编译好的着色器。
    private struct Pipes: @unchecked Sendable {
        let heaven, star, ridge, land, pool, halo, balloon, wisp: MTLRenderPipelineState

        init(_ library: MTLLibrary) throws {
            heaven = try Easel.pipe(library, "heaven", "haze", .cover)
            star = try Easel.pipe(library, "spark", "twinkle")
            ridge = try Easel.pipe(library, "ridge", "slope")
            land = try Easel.pipe(library, "land", "stubble")
            pool = try Easel.pipe(library, "pool", "ground")
            halo = try Easel.pipe(library, "halo", "bloom", .add)
            balloon = try Easel.pipe(library, "rise", "balloon")
            wisp = try Easel.pipe(library, "wisp", "vapor")
        }
    }

    /// 编译好的着色器和两张贴图。备好以后不再变，哪个线程都能用。
    private struct Kit: @unchecked Sendable {
        let device: MTLDevice
        let pipes: Pipes
        let cloth, grain: MTLTexture

        init?(_ device: MTLDevice) {
            do {
                let library = try Easel.library("sky", after: ["wild"], device)
                pipes = try Pipes(library)
                guard let grain = try Easel.grain(library, device), let cloth = Self.sewn(device) else { return nil }
                (self.device, self.grain, self.cloth) = (device, grain, cloth)
            } catch {
                assertionFailure("\(error)")
                return nil
            }
        }

        /// 每种花样一页，一格一块布。
        private static func sewn(_ device: MTLDevice) -> MTLTexture? {
            let plan = MTLTextureDescriptor()
            (plan.textureType, plan.pixelFormat, plan.width, plan.height, plan.arrayLength) = (.type2DArray, .rgba8Unorm_srgb, Livery.gores, Livery.rows, Livery.count)
            guard let album = device.makeTexture(descriptor: plan) else { return nil }
            for look in 0..<Livery.count {
                let bytes = (0..<Livery.rows).flatMap { row in
                    (0..<Livery.gores).flatMap { gore -> [UInt8] in
                        let color = Livery.color(look, gore: gore, row: row)
                        return [UInt8(color >> 16 & 255), UInt8(color >> 8 & 255), UInt8(color & 255), 255]
                    }
                }
                album.replace(region: MTLRegionMake2D(0, 0, Livery.gores, Livery.rows), mipmapLevel: 0, slice: look, withBytes: bytes, bytesPerRow: Livery.gores * 4, bytesPerImage: bytes.count)
            }
            return album
        }
    }
}
