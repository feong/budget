import SwiftUI

/// 全 App 只用这几种弹簧。
enum Motion {
    /// 手指碰到时抬起：快，不回弹。
    static let touch = Animation.spring(duration: 0.18, bounce: 0)
    /// 一份离开或回来。
    static let portion = Animation.spring(duration: 0.5, bounce: 0.18)
    /// 镜头在几天之间、或在今天和存放处之间移动。
    static let camera = Animation.spring(duration: 0.55, bounce: 0.08)
    /// 拖动松手后的镜头（上下进出存放处、设置页往右拖返回）：和 `camera` 同一种弹簧，带着手指的速度出发。`speed` 是每秒走完剩下这段的几成。
    static func release(speed: CGFloat) -> Animation {
        .interpolatingSpring(duration: 0.55, bounce: 0.08, initialVelocity: speed)
    }
    /// 零点结算：一份从上面落进存放处。越落越快，不是弹簧。
    static let drop = Animation.easeIn(duration: 0.45)
    /// 零点结算：盖上盖子、关上栅栏、关门转拨盘。稍沉一点，几乎不回弹。
    static let close = Animation.spring(duration: 0.6, bounce: 0.1)
}

extension Decimal {
    /// 界面上的金额：有分就显示分，没有就只写整数。
    func money(_ currency: String) -> String {
        formatted(.currency(code: currency).presentation(.narrow).precision(.fractionLength(0...2)))
    }
}
