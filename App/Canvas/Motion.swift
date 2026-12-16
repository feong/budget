import SwiftUI

/// 全 App 只用这几种弹簧。
enum Motion {
    /// 手指碰到时抬起：快，不回弹。
    static let touch = Animation.spring(duration: 0.18, bounce: 0)
    /// 一份离开或回来。
    static let portion = Animation.spring(duration: 0.5, bounce: 0.18)
    /// 镜头在几天之间、或在今天和存放处之间移动。
    static let camera = Animation.spring(duration: 0.55, bounce: 0.08)
}

extension Decimal {
    /// 界面上的金额：有分就显示分，没有就只写整数。
    func money(_ currency: String) -> String {
        formatted(.currency(code: currency).presentation(.narrow).precision(.fractionLength(0...2)))
    }
}
