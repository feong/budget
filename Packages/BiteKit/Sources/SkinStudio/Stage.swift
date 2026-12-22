import BiteSkins
import CoreGraphics
import Foundation
import Metal

/// 拍一张要用的参数。字段和 `head.msl` 里的 `Shot` 一一对应，改一边要改另一边。
struct Shot {
    var width: UInt32 = 0, height: UInt32 = 0, pass: UInt32 = 0, spp: UInt32 = 1
    var scale: Float = 1, midX: Float = 0, midY: Float = 0, elevation: Float = .pi / 2
    var count: Int32 = 0, variant: Int32 = 0, flags: UInt32 = 0, backdrop: Float = -1
    var a: Float = 0, b: Float = 0, c: Float = 0, d: Float = 0, e: Float = 0, f: Float = 0, g: Float = 0, h: Float = 0
}

/// 拍完的底片：每个像素带回来多少光（线性，已乘上覆盖的比例），按第一眼看到的是什么分三层。
struct Negative {
    var width: Int
    var height: Int
    /// 会被花掉的一份、垫在下面的容器、承接影子的桌面。
    var portion: [SIMD4<Float>]
    var holder: [SIMD4<Float>]
    var table: [SIMD4<Float>]
}

/// 还没去噪点的底片：两半分开曝光，每一半三层，每个像素累加着带回来的光。
struct Film {
    var width: Int
    var height: Int
    /// 每一半拍了几遍。
    var half: Int
    var halves: [[MTLBuffer]]
    /// 每一半只拍了前 `Stage.glance` 遍时的样子。`steady` 才有。
    var early: [[MTLBuffer]] = []
}

/// 影棚：把场景编译好，交给 GPU 一轮一轮地曝光。
@MainActor final class Stage {
    private let device: MTLDevice
    private let queue: MTLCommandQueue
    private let shaders: URL
    private var scenes: [String: MTLComputePipelineState] = [:]

    init() throws {
        guard let device = MTLCreateSystemDefaultDevice(), let queue = device.makeCommandQueue() else {
            throw Trouble("这台机器没有能用的 GPU")
        }
        self.device = device
        self.queue = queue
        shaders = URL(filePath: #filePath).deletingLastPathComponent().appending(path: "Shaders")
    }

    private func scene(_ name: String) throws -> MTLComputePipelineState {
        if let ready = scenes[name] { return ready }
        // 木纹好几个场景都用，所以总是带上。
        let source = try ["head", "wood", name, "tail"]
            .map { "#line 1 \"\($0).msl\"\n" + (try String(contentsOf: shaders.appending(path: "\($0).msl"), encoding: .utf8)) }
            .joined(separator: "\n")
        let library = try device.makeLibrary(source: source, options: nil)
        guard let function = library.makeFunction(name: "expose") else { throw Trouble("\(name) 里没有 expose") }
        let pipeline = try device.makeComputePipelineState(function: function)
        scenes[name] = pipeline
        return pipeline
    }

    /// `frame` 用皮肤画布的坐标（左上角是原点，y 往下）；场景里的原点在画布正中。
    ///
    /// 随机数每一轮从 `pass` 起头，一轮里的几遍接着往下用；一轮放几遍平时看 GPU 快慢定，所以 GPU 忙一点，
    /// 同一张重拍出来噪点就不一样。`steady` 是每轮只放一遍：第几遍用哪串随机数只看第几遍，
    /// 几张要用同一串随机数的照片（草地上的羊头那几格和平时那张）这样拍。慢不了多少。
    func shoot(_ name: String, frame: CGRect, scale: Double, samples: Int, shot: Shot, spots: [SIMD4<Float>] = [],
               steady: Bool = false) throws -> Negative {
        try develop(expose(name, frame: frame, scale: scale, samples: samples, shot: shot, spots: spots, steady: steady))
    }

    /// 只曝光，先不去噪点。
    ///
    /// `base` 是同一个取景、只有一小块不一样的另一张（羊头挪开以前的那张）。随机数只看像素和第几遍（`steady`），
    /// 所以光线碰不到那一块的像素，两张一模一样：先整张拍几遍（`glance`）和它比，不一样的地方才接着拍满，别处从它搬过来。
    func expose(_ name: String, frame: CGRect, scale: Double, samples: Int, shot: Shot, spots: [SIMD4<Float>] = [],
                steady: Bool = false, like base: Film? = nil) throws -> Film {
        let pipeline = try scene(name)
        var shot = shot
        let width = Int((frame.width * scale).rounded()), height = Int((frame.height * scale).rounded())
        shot.width = UInt32(width)
        shot.height = UInt32(height)
        shot.scale = Float(scale)
        shot.midX = Float(frame.midX - Board.side / 2)
        shot.midY = Float(Board.side / 2 - frame.midY)
        let places = spots.isEmpty ? [SIMD4<Float>.zero] : spots
        let dots = try buffer(places.count)
        dots.contents().copyMemory(from: places, byteCount: places.count * MemoryLayout<SIMD4<Float>>.stride)
        // 两半分开曝光，去噪点时互相当参考。
        let half = max(1, samples / 2)
        var film = Film(width: width, height: height, half: half, halves: try (0..<2).map { _ in try (0..<3).map { _ in try buffer(width * height) } })
        /// 哪些像素还要拍，0 是不用。
        guard let mask = device.makeBuffer(length: width * height, options: .storageModeShared) else { throw Trouble("显存不够") }
        memset(mask.contents(), 1, mask.length)
        func round(_ side: Int, from done: Int, _ count: Int) throws -> Double {
            shot.spp = UInt32(count)
            shot.pass = UInt32(side * half + done)
            return try run(pipeline, width, height) { encoder in
                encoder.setBytes(&shot, length: MemoryLayout<Shot>.stride, index: 0)
                encoder.setBuffer(dots, offset: 0, index: 1)
                for (index, layer) in film.halves[side].enumerated() { encoder.setBuffer(layer, offset: 0, index: index + 2) }
                encoder.setBuffer(mask, offset: 0, index: 5)
            }
        }
        if steady {
            let first = min(Self.glance, half)
            for side in 0..<2 { for done in 0..<first { _ = try round(side, from: done, 1) } }
            film.early = try film.halves.map { try $0.map(copy) }
            if let base {
                guard base.width == width, base.height == height, base.half == half, !base.early.isEmpty else { throw Trouble("两张底片对不上") }
                changed(film, from: base, passes: first, into: mask)
            }
            for side in 0..<2 { for done in first..<half { _ = try round(side, from: done, 1) } }
            if let base { fill(film, from: base, where: mask) }
            return film
        }
        for side in 0..<2 {
            // 先试一小轮量出速度，再决定每一轮放多少，免得一次占着 GPU 太久被系统打断。
            var done = 0, each = 1
            while done < half {
                let count = min(each, half - done), took = try round(side, from: done, count)
                done += count
                if took < 0.25 { each = min(each * 2, 64) } else if took > 0.9 { each = max(each / 2, 1) }
            }
        }
        return film
    }

    /// 去掉噪点，两半合成一张。
    func develop(_ film: Film) throws -> Negative {
        let share = 1 / Float(film.half)
        let layers = try (0..<3).map { try clean(film.halves[0][$0], film.halves[1][$0], film.width, film.height, share: share) }
        return Negative(width: film.width, height: film.height, portion: layers[0], holder: layers[1], table: layers[2])
    }

    /// 先整张拍几遍再比。太少了，暗一点点的地方比不出来。
    private static let glance = 8

    /// 和 `base` 比前几遍，标出变了的像素。一条光线碰巧换了路，差有正有负，四周一片加起来就抵掉了；抵不掉的才是真的变亮、
    /// 变暗了（`tone`）。轮廓、毛卷挪了地方，一边多一边少，也会抵掉，所以不管正负的差（`loud`）大了、东西的边（`cover`）动了也算。
    /// 几个数是和整张重拍比着定的（羊头挪到底的那一格）：没圈进来的地方，一千个像素里有 999 个差不到 4 档，看不出来。
    private func changed(_ film: Film, from base: Film, passes: Int, into mask: MTLBuffer) {
        let width = film.width, height = film.height, share = 1 / Float(passes * 2)
        var tone = [Float](repeating: 0, count: width * height), loud = tone, cover = tone
        for side in 0..<2 {
            for layer in 0..<3 {
                let now = film.early[side][layer].contents().bindMemory(to: SIMD4<Float>.self, capacity: tone.count)
                let then = base.early[side][layer].contents().bindMemory(to: SIMD4<Float>.self, capacity: tone.count)
                for index in tone.indices {
                    let gap = (now[index] - then[index]) * share
                    tone[index] += (gap.x + gap.y + gap.z) / 3
                    loud[index] += (abs(gap.x) + abs(gap.y) + abs(gap.z)) / 3
                    cover[index] += abs(gap.w)
                }
            }
        }
        /// 每个像素四周 `reach` 个像素以内的平均。先一行行加起来，任何一块方框里的总数，四个角加加减减就有了。
        func around(_ values: [Float], _ reach: Int) -> [Float] {
            var sums = [Double](repeating: 0, count: (width + 1) * (height + 1)), means = values
            for y in 0..<height {
                var line = 0.0
                for x in 0..<width {
                    line += Double(values[y * width + x])
                    sums[(y + 1) * (width + 1) + x + 1] = sums[y * (width + 1) + x + 1] + line
                }
            }
            for y in 0..<height {
                let top = max(y - reach, 0) * (width + 1), bottom = min(y + reach + 1, height) * (width + 1)
                for x in 0..<width {
                    let left = max(x - reach, 0), right = min(x + reach + 1, width)
                    let all = sums[bottom + right] - sums[top + right] - sums[bottom + left] + sums[top + left]
                    means[y * width + x] = Float(all) / Float((bottom - top) / (width + 1) * (right - left))
                }
            }
            return means
        }
        tone = around(tone, 8)
        loud = around(loud, 4)
        cover = around(cover, 4)
        let marks = mask.contents().bindMemory(to: UInt8.self, capacity: tone.count)
        for index in tone.indices { marks[index] = abs(tone[index]) > 0.003 || loud[index] > 0.02 || cover[index] > 0.002 ? 1 : 0 }
    }

    /// 没接着拍的像素从 `base` 搬过来。
    private func fill(_ film: Film, from base: Film, where mask: MTLBuffer) {
        let count = film.width * film.height, marks = mask.contents().bindMemory(to: UInt8.self, capacity: count)
        for side in 0..<2 {
            for layer in 0..<3 {
                let now = film.halves[side][layer].contents().bindMemory(to: SIMD4<Float>.self, capacity: count)
                let then = base.halves[side][layer].contents().bindMemory(to: SIMD4<Float>.self, capacity: count)
                for index in 0..<count where marks[index] == 0 { now[index] = then[index] }
            }
        }
    }

    private func copy(_ film: MTLBuffer) throws -> MTLBuffer {
        guard let copy = device.makeBuffer(bytes: film.contents(), length: film.length, options: .storageModeShared) else { throw Trouble("显存不够") }
        return copy
    }

    /// 两半合成一张，去掉噪点。
    private func clean(_ a: MTLBuffer, _ b: MTLBuffer, _ width: Int, _ height: Int, share: Float) throws -> [SIMD4<Float>] {
        let count = width * height
        // 底片可能还要给别的几格用（`expose` 的 `base`），不在原来的上面改。
        let a = try copy(a), b = try copy(b)
        for film in [a, b] {
            let values = film.contents().bindMemory(to: SIMD4<Float>.self, capacity: count)
            for index in 0..<count { values[index] *= share }
        }
        let noise = try buffer(count), first = try buffer(count), second = try buffer(count)
        func wipe(_ name: String, _ buffers: [MTLBuffer]) throws {
            let pipeline = try cleaner(name)
            // 一次只做几行，也是怕占着 GPU 太久。
            for top in stride(from: 0, to: height, by: 128) {
                let size = [UInt32(width), UInt32(height), UInt32(top)]
                try run(pipeline, width, min(128, height - top)) { encoder in
                    encoder.setBytes(size, length: size.count * MemoryLayout<UInt32>.stride, index: 0)
                    for (index, buffer) in buffers.enumerated() { encoder.setBuffer(buffer, offset: 0, index: index + 1) }
                }
            }
        }
        try wipe("spread", [a, b, noise])
        try wipe("clean", [a, b, noise, first])
        try wipe("clean", [b, a, noise, second])
        let x = first.contents().bindMemory(to: SIMD4<Float>.self, capacity: count)
        let y = second.contents().bindMemory(to: SIMD4<Float>.self, capacity: count)
        return (0..<count).map { (x[$0] + y[$0]) / 2 }
    }

    private func cleaner(_ name: String) throws -> MTLComputePipelineState {
        if let ready = scenes[name] { return ready }
        let library = try device.makeLibrary(source: String(contentsOf: shaders.appending(path: "clean.msl"), encoding: .utf8), options: nil)
        for kernel in ["spread", "clean"] {
            guard let function = library.makeFunction(name: kernel) else { throw Trouble("clean.msl 里没有 \(kernel)") }
            scenes[kernel] = try device.makeComputePipelineState(function: function)
        }
        guard let ready = scenes[name] else { throw Trouble("clean.msl 里没有 \(name)") }
        return ready
    }

    private func buffer(_ count: Int) throws -> MTLBuffer {
        guard let buffer = device.makeBuffer(length: max(count, 1) * MemoryLayout<SIMD4<Float>>.stride, options: .storageModeShared) else {
            throw Trouble("显存不够")
        }
        return buffer
    }

    /// 跑一遍，等它做完，返回用了多少秒。
    @discardableResult
    private func run(_ pipeline: MTLComputePipelineState, _ width: Int, _ rows: Int,
                     _ setUp: (MTLComputeCommandEncoder) -> Void) throws -> Double {
        guard let buffer = queue.makeCommandBuffer(), let encoder = buffer.makeComputeCommandEncoder() else { throw Trouble("GPU 不接活") }
        encoder.setComputePipelineState(pipeline)
        setUp(encoder)
        let side = min(Int(Double(pipeline.maxTotalThreadsPerThreadgroup).squareRoot()), 16)
        encoder.dispatchThreads(MTLSize(width: width, height: rows, depth: 1), threadsPerThreadgroup: MTLSize(width: side, height: side, depth: 1))
        encoder.endEncoding()
        buffer.commit()
        buffer.waitUntilCompleted()
        if let error = buffer.error { throw error }
        return buffer.gpuEndTime - buffer.gpuStartTime
    }
}

struct Trouble: Error, CustomStringConvertible {
    var description: String
    init(_ description: String) { self.description = description }
}
