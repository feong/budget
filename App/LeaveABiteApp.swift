import SwiftUI
import UserNotifications
import WidgetKit

@main
struct LeaveABiteApp: App {
    @UIApplicationDelegateAdaptor private var reminders: Reminders
    @State private var budget = Budget()

    var body: some Scene {
        WindowGroup {
            CanvasView()
                .environment(budget)
        }
    }
}

/// 晚上提醒那条通知（`Evening`）：登记「存下」按钮，点了在后台把今天剩下的存下；App 开着时通知照样从上面出来。
/// 点按钮时 App 可能根本没开，系统在后台叫醒它，界面不一定在，所以直接改账本文件，再告诉开着的画面重读。
///
/// 两个回调都留在主线程上：写成 `nonisolated` 的话，处理完是在后台线程上告诉系统的，系统接着要在主线程上存画面，
/// 当场就闪退：点一下通知，App 刚打开就没了（12-25 推一条、点它才发现，现在有 `ReminderTests`）。
final class Reminders: NSObject, UIApplicationDelegate, @preconcurrency UNUserNotificationCenterDelegate {
    func application(_ application: UIApplication, didFinishLaunchingWithOptions options: [UIApplication.LaunchOptionsKey: Any]?) -> Bool {
        UNUserNotificationCenter.current().delegate = self
        Evening.register()
        #if DEBUG
        DebugLaunch.remind()
        #endif
        return true
    }

    func userNotificationCenter(_ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse) async {
        switch response.actionIdentifier {
        case UNNotificationDefaultActionIdentifier:
            NotificationCenter.default.post(name: .openedReminder, object: nil)
        case Evening.saveAction:
            let day = response.notification.request.content.userInfo[Evening.dayKey] as? String
            guard Evening.save(day: day) > 0 else { return }
            WidgetCenter.shared.reloadAllTimelines()
            NotificationCenter.default.post(name: .savedFromReminder, object: nil)
        default: break
        }
    }

    func userNotificationCenter(_ center: UNUserNotificationCenter, willPresent notification: UNNotification) async -> UNNotificationPresentationOptions {
        [.banner, .list, .sound]
    }
}
