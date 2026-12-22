import BiteSkins
import QuartzCore

/// 今天草地上的羊闲着时自己吃草、抬头，盆里的鱼摆尾：看着今天的时候让 `Graze` 往前走。
///
/// 头在动的时候跟着屏幕刷新一帧一帧地算，一秒 30 帧就够：头挪得慢，两格照片之间还淡入淡出。鱼尾巴甩得快，要 60 帧。
/// 头都停着的时候（低着头没在扯草、还没轮到下一只）不叫屏幕刷新，睡到该动的时候。
/// 不看今天了（`end`），正在动的很快回到平时的样子，然后就停。
@MainActor
final class Pasture: NSObject {
    let graze = Graze()
    private var link: CADisplayLink?
    private var nap: Task<Void, Never>?

    /// 看着今天了：草地上是这种皮肤的 `count` 只。
    func begin(_ skin: any Skin, count: Int) {
        // 鱼被按住、花掉的那一下马上就动，不等睡醒。
        graze.roused = { [weak self] in self?.advance(to: CACurrentMediaTime()) }
        graze.fill(skin, count: count)
        graze.begin(at: CACurrentMediaTime())
        advance(to: CACurrentMediaTime())
    }

    /// 不看今天了。
    func end() {
        graze.end(at: CACurrentMediaTime())
        advance(to: CACurrentMediaTime())
    }

    private func advance(to time: Double) {
        nap?.cancel()
        nap = nil
        guard let wake = graze.step(to: time) else { return stop() }
        // 正在动，或者下一帧之前就要动：一帧一帧地算。
        if wake <= time + 1.0 / 30 { return run() }
        stop()
        nap = Task { [weak self] in
            try? await Task.sleep(for: .seconds(max(wake - CACurrentMediaTime(), 0)))
            guard !Task.isCancelled, let self else { return }
            self.advance(to: CACurrentMediaTime())
        }
    }

    @objc private func tick(_ link: CADisplayLink) {
        // 算到这一帧显示出来的那一刻。
        advance(to: link.targetTimestamp)
    }

    private func run() {
        let link = self.link ?? {
            let link = CADisplayLink(target: self, selector: #selector(tick(_:)))
            link.add(to: .main, forMode: .common)
            self.link = link
            return link
        }()
        let range = graze.swimming ? CAFrameRateRange(minimum: 30, maximum: 60, preferred: 60)
                                   : CAFrameRateRange(minimum: 20, maximum: 30, preferred: 30)
        if link.preferredFrameRateRange != range { link.preferredFrameRateRange = range }
    }

    private func stop() {
        link?.invalidate()
        link = nil
    }
}
