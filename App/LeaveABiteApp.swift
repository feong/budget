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
final class Reminders: NSObject, UIApplicationDelegate, UNUserNotificationCenterDelegate {
    func application(_ application: UIApplication, didFinishLaunchingWithOptions options: [UIApplication.LaunchOptionsKey: Any]?) -> Bool {
        UNUserNotificationCenter.current().delegate = self
        Evening.register()
        return true
    }

    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse) async {
        guard response.actionIdentifier == Evening.saveAction else { return }
        let day = response.notification.request.content.userInfo[Evening.dayKey] as? String
        guard Evening.save(day: day) > 0 else { return }
        await MainActor.run {
            WidgetCenter.shared.reloadAllTimelines()
            NotificationCenter.default.post(name: .savedFromReminder, object: nil)
        }
    }

    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter, willPresent notification: UNNotification) async -> UNNotificationPresentationOptions {
        [.banner, .list, .sound]
    }
}
