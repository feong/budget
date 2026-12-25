import CoreGraphics
import Metal
import simd

/// 从斜上方看一片平地的几处（企鹅的雪地、螃蟹的沙滩、水豚的温泉、刺猬的落叶地）画起来共用的几样：这一帧镜头在哪，地上的印子，跟着画面大小走的几张，
/// 动物的网，怎么比远近。着色器那边共用的在 `ground.msl`。
enum Ground {
    /// 这一帧的地。和 `ground.msl` 里的 `Field` 一一对应，改一边要改另一边。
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
        var store: Float
        var lift: Float
        var fold: SIMD2<Float>
        var plain: (SIMD4<Float>, SIMD4<Float>, SIMD4<Float>, SIMD4<Float>)

        init(_ stage: Stage) {
            (size, scroll) = (SIMD2(Float(stage.size.width), Float(stage.size.height)), SIMD2<Float>(stage.scroll))
            (dusk, turned, first) = (stage.dusk, Float(stage.turned), Float(stage.first))
            func corners(_ block: CGRect?) -> SIMD4<Float> { block.map { SIMD4(Float($0.minX), Float($0.minY), Float($0.maxX), Float($0.maxY)) } ?? .zero }
            words = corners(stage.words)
            clear = SIMD2(Float(stage.clear.lowerBound), Float(stage.clear.upperBound))
            (store, lift, fold) = (Float(stage.store), Float(stage.lift), SIMD2<Float>(stage.fold))
            let plain = stage.plain + [CGRect?](repeating: nil, count: 4)
            self.plain = (corners(plain[0]), corners(plain[1]), corners(plain[2]), corners(plain[3]))
            (time, night, tall, bare) = (Float(stage.time), Float(stage.night), Float(stage.size.height), stage.bare ? 1 : 0)
        }
    }

    /// 一帧里除了动物以外的：镜头在哪，天有多黑。
    struct Stage {
        var size: CGSize
        /// 镜头走了多远，点。
        var scroll = SIMD2<Double>.zero
        /// 每天那一页上写字的一块；存放处里空着的那一块从哪到哪。这两处以外的地平一点，字才读得清。
        var words = CGRect.zero
        var clear = 212.0...474.0
        /// 每天那一页上，什么时候会有按钮、有字的几块，最多四处，也平一点。
        var plain: [CGRect] = []
        /// 今天那一页最上面的海、石头、草坪往上挪多少：没有刘海的手机状态栏矮，不挪的话会压到标题和按钮。
        var lift = 0.0
        /// 存放处那一页的左边在哪，和 `scroll` 一样量；再往右一页是设置，整页都平。
        var store = -1e5
        /// 减弱动态效果时镜头不动，原地淡成了存放处几成、再往右的几页几成。
        var fold = SIMD2<Double>.zero
        /// 镜头左右的两天各有多黑，从左边那天往右边那天走了几成，左边那天的左边在屏幕上哪里。
        var dusk = SIMD2<Float>.zero
        var turned = 0.0
        var first = 0.0
        var time = 0.0
        /// 0 是白天，1 是夜里。
        var night = 0.0
        /// 照片：只要动物和影子，不画地，底下透明。
        var bare = false

        /// 停在一刻的照片：`night` 是天有多黑（0 到 1），不给就不要地。没有字，整片都平一点。
        static func still(_ size: CGSize, night: Double?) -> Stage {
            guard let night else { return Stage(size: size, bare: true) }
            return Stage(size: size, scroll: SIMD2(0, 1200), clear: -4000...9000, time: 7, night: night)
        }
    }

    /// 地上的一个印子：正中在屏幕上哪里，前后左右各多宽，点；朝哪边，前头、后头各多深，是不是滑出来的一条里的一截。
    struct Track {
        var at: SIMD2<Float>
        var half: SIMD2<Float>
        var heading: Float
        var deep: Float
        var tail: Float
        var groove: Float

        init(at: SIMD2<Float>, half: SIMD2<Float>, heading: Float, deep: Float, tail: Float? = nil, groove: Bool = false) {
            (self.at, self.half, self.heading, self.deep, self.tail, self.groove) = (at, half, heading, deep, tail ?? deep, groove ? 1 : 0)
        }
    }

    /// 一个泡泡：螃蟹嘴边吐出来的，水豚鼻子上的。
    struct Bubble {
        var at: SIMD2<Float>
        var size: Float
        var seen: Float
    }

    // MARK: 跟着画面大小走的几张

    struct Sheets {
        static let samples = 4
        /// 影子和印子，平时只有屏幕的一半细。
        let marks: MTLTexture
        /// 动物的边照一个像素四处算，画完合成一张。
        let fine: MTLTexture
        let depth: MTLTexture
        /// 四处的那两张占不占内存（`Reel.overflowed`）。
        let kept: Bool

        /// 照 `target` 的大小备好。和上次的一样大就还用上次的（`old`）。`share` 是影子那张小几倍。
        static func fit(_ target: MTLTexture, share: Int, marks format: MTLPixelFormat = .rgba8Unorm, _ device: MTLDevice, old: Sheets?) -> Sheets? {
            let width = max(target.width / share, 1), height = max(target.height / share, 1), kept = Reel.overflowed.load(ordering: .relaxed)
            if let old, old.fine.width == target.width, old.fine.height == target.height, old.marks.width == width, old.kept == kept { return old }
            func sheet(_ format: MTLPixelFormat, _ width: Int, _ height: Int, samples: Int = 1) -> MTLTexture? {
                let plan = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: format, width: width, height: height, mipmapped: false)
                plan.usage = samples > 1 ? .renderTarget : [.renderTarget, .shaderRead]
                plan.storageMode = .private
                if samples > 1 {
                    plan.textureType = .type2DMultisample
                    plan.sampleCount = samples
                    #if !targetEnvironment(simulator)
                    // 画完就合成了，不用占内存。
                    if !kept, device.supportsFamily(.apple1) { plan.storageMode = .memoryless }
                    #endif
                }
                return device.makeTexture(descriptor: plan)
            }
            guard let marks = sheet(format, width, height), let fine = sheet(Easel.format, target.width, target.height, samples: samples),
                  let depth = sheet(.depth32Float, target.width, target.height, samples: samples)
            else { return nil }
            return Sheets(marks: marks, fine: fine, depth: depth, kept: kept)
        }

        /// 先画影子和印子的那一遍。
        var marking: MTLRenderPassDescriptor {
            let pass = MTLRenderPassDescriptor()
            pass.colorAttachments[0].texture = marks
            pass.colorAttachments[0].loadAction = .clear
            pass.colorAttachments[0].clearColor = MTLClearColor(red: 0, green: 0, blue: 0, alpha: 0)
            return pass
        }

        /// 真正画到 `target` 上的那一遍。照片（`bare`）底下透明。
        func painting(_ target: MTLTexture, bare: Bool) -> MTLRenderPassDescriptor {
            let pass = MTLRenderPassDescriptor()
            pass.colorAttachments[0].texture = fine
            pass.colorAttachments[0].resolveTexture = target
            pass.colorAttachments[0].loadAction = bare ? .clear : .dontCare
            pass.colorAttachments[0].clearColor = MTLClearColor(red: 0, green: 0, blue: 0, alpha: 0)
            pass.colorAttachments[0].storeAction = .multisampleResolve
            pass.depthAttachment.texture = depth
            pass.depthAttachment.loadAction = .clear
            pass.depthAttachment.clearDepth = 1
            pass.depthAttachment.storeAction = .dontCare
            return pass
        }
    }

    // MARK: 怎么比远近

    /// 不比远近；挡得住后面的；只画挡在最前面的那一层；比远近，可是不挡别的。
    struct Order: @unchecked Sendable {
        let behind, solid, same, faint: MTLDepthStencilState

        init(_ device: MTLDevice) throws {
            func depth(_ compare: MTLCompareFunction, _ write: Bool) throws -> MTLDepthStencilState {
                let plan = MTLDepthStencilDescriptor()
                (plan.depthCompareFunction, plan.isDepthWriteEnabled) = (compare, write)
                guard let state = device.makeDepthStencilState(descriptor: plan) else { throw CocoaError(.featureUnsupported) }
                return state
            }
            (behind, solid, same, faint) = (try depth(.always, false), try depth(.less, true), try depth(.equal, false), try depth(.less, false))
        }
    }

    // MARK: 动物的网

    /// 每个点站直时在哪、朝哪，三个点一片连起来。GPU 照着着色器里的泥（`mold`）翻出来，备好以后不再变。
    struct Net: @unchecked Sendable {
        let corners, faces: MTLBuffer
        let count: Int

        /// 和 `ground.msl` 里的 `Patch` 一一对应。
        private struct Patch {
            var part: Int32
            var across: Int32
            var down: Int32
            var first: Int32
        }

        /// `plan` 是一块一块的：绕一圈几个点，从头到尾几排。`stride` 是一个点多少字节，`mold` 是哪一团泥。
        init?(_ library: MTLLibrary, _ queue: MTLCommandQueue, _ plan: [(across: Int, down: Int)], stride: Int = 32, mold: String = "mold") {
            let device = library.device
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
            guard let mold = library.makeFunction(name: mold), let state = try? device.makeComputePipelineState(function: mold),
                  let net = device.makeBuffer(length: first * stride, options: .storageModePrivate), let index = device.makeBuffer(bytes: faces, length: faces.count * 2, options: .storageModeShared),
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

        /// 画第 `from` 只起的 `some` 只。
        func draw(_ encoder: MTLRenderCommandEncoder, from: Int, _ some: Int) {
            guard some > 0 else { return }
            encoder.setVertexBuffer(corners, offset: 0, index: 2)
            encoder.drawIndexedPrimitives(type: .triangle, indexCount: count, indexType: .uint16, indexBuffer: faces, indexBufferOffset: 0, instanceCount: some, baseVertex: 0, baseInstance: from)
        }
    }
}

extension Colony {
    /// 平地上的几处（`Ground`）：镜头在哪，天有多黑。
    var stage: Ground.Stage {
        let layout = roster.layout, clear = layout?.clear ?? .zero, sides = horizon, aside = min(lens.aside, 1)
        return Ground.Stage(size: layout?.size ?? .zero, scroll: scroll, words: layout?.daily.words ?? .zero, clear: Double(clear.minY)...Double(clear.maxY),
                            plain: layout?.daily.plain ?? [], lift: 0.75 * max(62 - Double(layout?.daily.roof ?? 62), 0), store: scroll.x - (lens.flat ? 0 : lens.aside) * Double(layout?.size.width ?? 0),
                            fold: lens.flat ? lens.rise * SIMD2(1 - aside, aside) : .zero, dusk: sides.dusk, turned: sides.turned, first: sides.first, time: roster.time, night: night)
    }
}
