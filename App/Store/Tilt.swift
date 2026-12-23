import BiteSkins
import CoreMotion
import QuartzCore

/// 存放处里的东西跟着手机动：一帧一帧读手机怎么斜、怎么晃，交给 `Jostle` 去算玻璃罐里的东西滚到哪、羊圈里的羊走到哪。
/// 水里的鱼（锦鲤）归 `Lagoon` 管，画水的那边自己来问（`water`）。
///
/// 只在看着存放处的时候读手机（`begin`）。离开存放处、退到后台（`end`）就不再读，
/// 罐子里的东西照竖着拿的样子落稳了、羊都站住了，屏幕刷新也不再叫。都停稳了就只偶尔看一眼手机动没动，几乎不花电；
/// 羊圈里隔一会儿有一只自己走两步，走的时候才一帧一帧地算。
@MainActor
final class Tilt: NSObject {
    let jostle = Jostle()
    /// 用到时才建：`@State` 每次重建画布都会先建一个新的 `Tilt` 再扔掉，只留第一个。
    private lazy var motion = CMMotionManager()
    private var link: CADisplayLink?
    /// 正看着存放处，跟着手机动。
    private var listening = false
    /// 看着的是整块屏幕的水：鱼归 `Lagoon` 管，画水的那边一帧一帧来问（`water`），这里不用自己跟着屏幕刷新。
    private var wet = false
    #if DEBUG
    /// 模拟器里没有手机的动静：`-tilt 1` 时照着一段写好的动作来回斜、倒过来、摇一摇，从哪一刻开始的。
    private var script: (start: Double?, on: Bool) = (nil, false)
    #endif

    /// 看着存放处了：罐子里装的是这种皮肤的 `count` 份。保险柜里的不动。
    func begin(_ skin: any Skin, count: Int) {
        guard skin.store.moves else { return end() }
        wet = skin.openWater
        if wet {
            if link != nil { stop() }
        } else {
            jostle.fill(skin, count: count)
        }
        listening = true
        #if DEBUG
        if DebugLaunch.tilt {
            if !script.on { script = (nil, true) }
            return run()
        }
        #endif
        // 模拟器里读不到手机，当作竖着拿着不动：罐子里的不会滚，羊照样隔一会儿自己走两步。
        guard motion.isDeviceMotionAvailable else { return run() }
        if !motion.isDeviceMotionActive {
            motion.deviceMotionUpdateInterval = 1.0 / 100
            motion.startDeviceMotionUpdates()
        }
        run()
    }

    /// 水里的鱼这会儿觉得手机怎么样，见 `feeling`。没在看存放处的水时是 nil。
    func water(at time: Double) -> (pull: CGVector, shake: CGVector)? {
        listening && wet ? feeling(at: time).map { ($0.pull, $0.shake) } : nil
    }

    /// 不看存放处了：不再读手机，罐子里的东西竖着落稳了、羊站住了就停。
    func end() {
        guard listening else { return }
        listening = false
        jostle.leave()
        if motion.isDeviceMotionActive { motion.stopDeviceMotionUpdates() }
        #if DEBUG
        script = (nil, false)
        #endif
        guard !wet else { return }
        if jostle.settled { stop() } else { run() }
    }

    private func run() {
        guard !wet else { return }
        if link == nil {
            let link = CADisplayLink(target: self, selector: #selector(tick(_:)))
            link.add(to: .main, forMode: .common)
            self.link = link
        }
        pace()
    }

    private func stop() {
        link?.invalidate()
        link = nil
    }

    /// 滚着的时候跟着屏幕刷新一帧一帧地算（要到 120Hz，Info.plist 里得有 `CADisableMinimumFrameDurationOnPhone`）；
    /// 羊走得慢，60 次就够（`Jostle.pace`）。停稳了只要一秒看二十来次手机动没动。
    private func pace() {
        let pace = Float(jostle.pace)
        let range = jostle.resting ? CAFrameRateRange(minimum: 10, maximum: 30, preferred: 20)
                                   : CAFrameRateRange(minimum: min(pace, 60), maximum: pace, preferred: pace)
        if link?.preferredFrameRateRange != range { link?.preferredFrameRateRange = range }
    }

    @objc private func tick(_ link: CADisplayLink) {
        // 算到这一帧显示出来的那一刻。
        let time = link.targetTimestamp
        guard listening else {
            jostle.step(to: time, pull: CGVector(dx: 0, dy: 1), press: 0)
            if jostle.settled { stop() } else { pace() }
            return
        }
        if let now = feeling(at: time) {
            jostle.step(to: time, pull: now.pull, press: now.press, shake: now.shake)
        }
        pace()
    }

    /// 手机晃的那一下，在罐子里放大几倍。罐子里的重力是照一个大罐子算的（从罐口落到底要小半秒，看得清），
    /// 手机真晃的那一两厘米照同样的比例算，里面的东西几乎不动；放大一点，摇起来才哗啦啦地撞。斜着拿不受影响。
    static let lively = 3.0

    /// 罐子里的东西这会儿觉得往哪边重（单位是 g，屏幕上往右、往下为正），压在前后壁上有多重：屏幕朝上为正，朝下为负。
    ///
    /// 手机自己晃的那一下也算在里面：手机往右一甩，里面的东西就往左撞。CoreMotion 给的 `gravity + userAcceleration`
    /// 正好是罐子里觉得的重力（自由落体时是 0）。手稳不住的那一点点晃不算，不然停着的东西会一直轻轻抖。
    /// `shake` 是 `pull` 里晃的那一下（放大以后的），羊圈和水里要把斜和晃分开。
    private func feeling(at time: Double) -> (pull: CGVector, press: Double, shake: CGVector)? {
        #if DEBUG
        if script.on {
            if script.start == nil { script.start = time }
            return Self.scripted(time - script.start!)
        }
        #endif
        guard motion.isDeviceMotionAvailable else { return (CGVector(dx: 0, dy: 1), 0, .zero) }
        guard let reading = motion.deviceMotion else { return nil }
        let gravity = reading.gravity, shake = reading.userAcceleration
        let sway = (shake.x * shake.x + shake.y * shake.y).squareRoot()
        let kept = sway > 0.04 ? (sway - 0.04) / sway * Self.lively : 0
        // 手机的 y 轴朝上，屏幕上的 y 往下。只竖着用，不用管横过来的情况。
        let jolt = CGVector(dx: shake.x * kept, dy: -shake.y * kept)
        let pull = CGVector(dx: gravity.x + jolt.dx, dy: -gravity.y + jolt.dy)
        // 手机的 z 轴从屏幕里朝外：屏幕朝上平放时重力是 (0, 0, -1)。
        return (pull, -(gravity.z + shake.z), jolt)
    }

    #if DEBUG
    /// 写好的一段动作，16 秒一轮：竖着、往右斜、往左斜、一路转到倒过来、转回来、使劲摇几下、竖着停住。
    private static func scripted(_ elapsed: Double) -> (pull: CGVector, press: Double, shake: CGVector) {
        let time = elapsed.truncatingRemainder(dividingBy: 16)
        /// 往右转了几度（0 是竖着，180 是倒过来），中间平滑地过渡。
        func ease(_ from: Double, _ to: Double, _ start: Double, _ length: Double) -> Double {
            let progress = min(max((time - start) / length, 0), 1)
            return from + (to - from) * progress * progress * (3 - 2 * progress)
        }
        let degrees: Double = switch time {
        case ..<1.5: 0
        case ..<4: ease(0, 50, 1.5, 0.6)
        case ..<6.5: ease(50, -50, 4, 0.9)
        case ..<9: ease(-50, -180, 6.5, 1.6)
        case ..<11: ease(-180, 0, 9, 1.6)
        default: 0
        }
        let angle = degrees * .pi / 180
        var shake = CGVector.zero
        if time >= 11, time < 13 {
            // 一秒来回摇四五下，放大以后（`lively`）的样子。
            shake = CGVector(dx: 3 * sin(2 * .pi * 4.5 * time), dy: 2 * sin(2 * .pi * 3.5 * time + 1))
        }
        return (CGVector(dx: sin(angle) + shake.dx, dy: cos(angle) + shake.dy), 0.3, shake)
    }
    #endif
}
