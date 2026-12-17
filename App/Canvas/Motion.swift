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
    /// 和 `camera` 同一种弹簧（0.55 秒、回弹 0.08）走到第 `time` 秒时，从 0 到 1 走到了哪里；`settled` 表示已经停稳。
    /// `speed` 是出发时每秒走完全程的几成，0 就是从静止出发。给 `Glide` 一帧一帧推进用。
    static func cameraCurve(at time: Double, speed: Double = 0) -> (progress: Double, settled: Bool) {
        let damping = 1 - 0.08, natural = 2 * Double.pi / 0.55
        let damped = natural * (1 - damping * damping).squareRoot()
        let decay = exp(-damping * natural * time)
        let lean = (damping * natural - speed) / damped
        let left = decay * (cos(damped * time) + lean * sin(damped * time))
        return (1 - left, decay * (1 + abs(lean)) < 0.001)
    }
    /// 零点结算：盖上盖子、关上栅栏、关门转拨盘。稍沉一点，几乎不回弹。
    static let close = Animation.spring(duration: 0.6, bounce: 0.1)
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

/// 松手后接着走的那一段，自己一帧一帧推进：每一帧直接把值改掉，和手指拖动时走同一条路。
/// 不交给 SwiftUI 的动画去插值：录屏里松手那一帧，罐子（往上进存放处、从设置返回）和存放处的月历
/// 会直接跳到终点附近，旁边的画面却还在正常走；拖动时一帧一帧改值从来没出过这种错。
@MainActor
final class Glide: NSObject {
    private var link: CADisplayLink?
    private var begin: CFTimeInterval?
    private var frame: (@MainActor (Double) -> Bool)?

    /// 开始走。`frame` 每一帧收到从开始算起的秒数，把值改好；返回 true 表示走完了。之前没走完的那一段直接停掉。
    func run(_ frame: @escaping @MainActor (Double) -> Bool) {
        stop()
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
        let begin = self.begin ?? link.timestamp
        self.begin = begin
        guard let frame else { return stop() }
        if frame(link.targetTimestamp - begin) { stop() }
    }
}
