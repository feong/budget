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
        let halves = try (0..<2).map { _ in try (0..<3).map { _ in try buffer(width * height) } }
        let half = max(1, samples / 2)
        for (side, films) in halves.enumerated() {
            // 先试一小轮量出速度，再决定每一轮放多少，免得一次占着 GPU 太久被系统打断。
            var done = 0, each = 1
            while done < half {
                shot.spp = UInt32(min(each, half - done))
                shot.pass = UInt32(side * half + done)
                let took = try run(pipeline, width, height) { encoder in
                    encoder.setBytes(&shot, length: MemoryLayout<Shot>.stride, index: 0)
                    encoder.setBuffer(dots, offset: 0, index: 1)
                    for (index, film) in films.enumerated() { encoder.setBuffer(film, offset: 0, index: index + 2) }
                }
                done += Int(shot.spp)
                guard !steady else { continue }
                if took < 0.25 { each = min(each * 2, 64) } else if took > 0.9 { each = max(each / 2, 1) }
            }
        }
        let layers = try (0..<3).map { try clean(halves[0][$0], halves[1][$0], width, height, share: 1 / Float(half)) }
        return Negative(width: width, height: height, portion: layers[0], holder: layers[1], table: layers[2])
    }

    /// 两半合成一张，去掉噪点。
    private func clean(_ a: MTLBuffer, _ b: MTLBuffer, _ width: Int, _ height: Int, share: Float) throws -> [SIMD4<Float>] {
        let count = width * height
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
