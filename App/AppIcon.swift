import BiteCore
import UIKit

/// App 图标，每种皮肤一款。橘子那款是默认的，别的在 Assets.xcassets 里叫 `AppIcon-<皮肤>`，都由 Design/AppIcon/make_icon.py 画。
///
/// 用着哪款由系统记着，账本里不存：删了重装，系统自己回到默认那款，再记一份就会对不上。
/// 每换一次，系统自己弹一条「图标已更改」，关不掉，所以不做跟着样子一起换、每天随机。
@MainActor @Observable final class AppIcon {
    static let shared = AppIcon()

    /// 选中的是哪款。点了马上变，系统没换成就退回去。
    private(set) var current: SkinID
    /// 系统正在换。
    @ObservationIgnored private var changing = false

    /// 这台设备上能不能换。
    static var changeable: Bool { UIApplication.shared.supportsAlternateIcons }

    private init() { current = Self.used }

    /// 换成 `id`，返回换没换成。要等人点掉系统那条提示才算完，这之前再点别的不算，也不能读 `used`：主线程会一直卡到提示点掉。
    ///
    /// 不看系统报不报错，看它现在用着哪款：提示还没点就离开、又直接回到 App，系统会报错，其实已经换好了，之后也能接着换。
    /// 名字要真的有（`BoardTests.everySkinHasAnIcon` 查图在不在）：给过一次没有的，系统从此哪款都不让换，重启才好（iOS 27.2 模拟器）。
    func use(_ id: SkinID) async -> Bool {
        guard !changing, id != current else { return true }
        changing = true
        defer { changing = false }
        current = id
        try? await UIApplication.shared.setAlternateIconName(Self.name(id))
        current = Self.used
        return current == id
    }

    /// 系统现在用的那款。
    private static var used: SkinID {
        SkinID.allCases.first { name($0) == UIApplication.shared.alternateIconName } ?? .orange
    }

    /// 在系统那里叫什么。默认那款没有名字。
    private static func name(_ id: SkinID) -> String? {
        id == .orange ? nil : "AppIcon-" + id.rawValue
    }
}
