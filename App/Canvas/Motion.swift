import QuartzCore
import SwiftUI

/// 全 App 只用这几种弹簧。
enum Motion {
    /// 手指碰到时抬起：快，不回弹。
    static let touch = Animation.spring(duration: 0.18, bounce: 0)
    /// 一份离开或回来。
    static let portion = Animation.spring(duration: 0.5, bounce: 0.18)
    /// 镜头在几天之间、或在今天和存放处之间移动。
    static let camera = Animation.spring(duration: 0.55, bounce: 0.08)
    /// 手指拖过以后，镜头自己走完剩下的路：第 `time` 秒走到了哪里（从 0 到 1），`settled` 表示已经停稳。给 `Track` 一帧一帧推进用。
    /// `speed` 是出发时每秒走几个全程。从这个速度接着走，先匀匀地加速，再慢慢停下，不会冲过头。
    ///
    /// 普通弹簧从松手那一刻就是最大的加速度，画面会猛地一窜。这里把它串了一级，一开始的加速度是零。
    static func settle(at time: Double, speed: Double = 0) -> (progress: Double, settled: Bool) {
        let pull = 15.0
        // 比这还快就会冲过头。
        let start = min(max(speed, 0), pull)
        // 来得很快时不用再加速，马上就开始减速。
        let ease = max(pull * pull / 2 - pull * start, 0)
        let left = exp(-pull * time) * (1 + (pull - start) * time + ease * time * time)
        return (1 - left, left < 0.0003)
    }
    /// 零点结算：盖上盖子、关上栅栏、关门转拨盘。稍沉一点，几乎不回弹。
    static let close = Animation.spring(duration: 0.6, bounce: 0.1)
    /// 换月：上个月的罐子走开、这个月的进来。不回弹，`swapTime` 秒差不多走完。
    static let swap = Animation.spring(duration: 0.7, bounce: 0)
    static let swapTime = 0.7
}

extension Decimal {
    /// 界面上的金额：有零头就写两位小数，没有就只写整数。
    func money(_ currency: String) -> String {
        var source = self, cents = Decimal(), whole = Decimal()
        NSDecimalRound(&cents, &source, 2, .bankers)
        NSDecimalRound(&whole, &source, 0, .bankers)
        return formatted(.currency(code: currency).presentation(.narrow).precision(.fractionLength(cents == whole ? 0 : 2)))
    }

    /// 大约多少钱：十块以上只写到整数。
    func about(_ currency: String) -> String {
        self < 10 ? money(currency) : formatted(.currency(code: currency).presentation(.narrow).precision(.fractionLength(0)))
    }
}

/// 跟着屏幕刷新一帧一帧地叫，松手后镜头自己走的那一段靠它推。要到 120Hz，Info.plist 里得有 `CADisableMinimumFrameDurationOnPhone`。
@MainActor
final class Glide: NSObject {
    private var link: CADisplayLink?
    private var begin: CFTimeInterval?
    private var moved: CFTimeInterval = 0
    private var frame: (@MainActor (Double) -> Bool)?

    /// 开始走。`moved` 是手指最后一次挪动画面的时刻（`CACurrentMediaTime`）。
    /// `frame` 每一帧收到从开始算起的秒数，把值改好；返回 true 表示走完了。之前没走完的那一段直接停掉。
    func run(after moved: CFTimeInterval = 0, _ frame: @escaping @MainActor (Double) -> Bool) {
        stop()
        self.moved = moved
        self.frame = frame
        let link = CADisplayLink(target: self, selector: #selector(tick(_:)))
        link.preferredFrameRateRange = CAFrameRateRange(minimum: 60, maximum: 120, preferred: 120)
        link.add(to: .main, forMode: .common)
        self.link = link
    }

    /// 停在当前的位置，比如手指又按上来接着拖。
    func stop() {
        link?.invalidate()
        link = nil
        begin = nil
        frame = nil
    }

    @objc private func tick(_ link: CADisplayLink) {
        // 松手和第一次回调常常落在同一帧。手指在这一帧已经挪过画面了，就从下一帧算起，不然一帧走两步，画面一窜。
        let begin = self.begin ?? (link.timestamp < moved ? link.targetTimestamp : link.timestamp)
        self.begin = begin
        guard let frame else { return stop() }
        if frame(link.targetTimestamp - begin) { stop() }
    }
}
