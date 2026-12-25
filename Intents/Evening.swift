import BiteCore
import Foundation
import UserNotifications

/// 晚上提醒：到了设好的时刻（默认 21:00）今天还剩钱，就推一条「今天还剩 ¥30，存下来吗？」，
/// 通知上的「存下」点一下就把今天剩下的提前存下（`Ledger.closeEarly`），不用打开 App。点通知本身照常打开 App。
///
/// 本地通知要提前排好，内容排的时候就定了，所以账一改就重排：App 每次改账、回到前台，小组件上花一份、放回一份都叫 `plan`。
/// 往后排两周，每天一条，以后的日子按现在的账算（没再花的话剩多少）。花完了、提前存下了、被提前用光了的那天不排。
/// 两周里一次都没打开 App、没点小组件，后面就没有了，打开一次又续上。
///
/// 开关和时刻存在 App Group 里（App 和小组件都要读），只在设置里改。默认关着：打开时才问能不能发通知。
/// 这个文件 App 和小组件都编译一份（在 Intents 里）。
enum Evening {
    static let onKey = "evening.on"
    static let minutesKey = "evening.minutes"
    /// 默认晚上 9 点，从零点起算的分钟。
    static let defaultMinutes = 21 * 60
    /// 往后排几天。系统一个 App 最多排 64 条，两周远够。
    static let days = 14

    static let category = "evening"
    static let saveAction = "evening.save"
    static let dayKey = "day"
    private static let prefix = "evening-"

    /// App Group 里的设置。和账本放在一起，小组件也读得到。
    static var defaults: UserDefaults? {
        (Bundle.main.object(forInfoDictionaryKey: "AppGroup") as? String).flatMap(UserDefaults.init(suiteName:))
    }

    static var isOn: Bool { defaults?.bool(forKey: onKey) ?? false }

    static var minutes: Int {
        guard let value = defaults?.object(forKey: minutesKey) as? Int, (0..<24 * 60).contains(value) else { return defaultMinutes }
        return value
    }

    static func identifier(_ day: Day) -> String { prefix + day.description }

    /// 按现在的账重排以后的提醒。没开、还没设置好，就把排着的都撤掉。
    static func plan(_ ledger: Ledger, now: Date = .now) {
        let center = UNUserNotificationCenter.current()
        let today = Day(now)
        // 今天已经存下或花完了：已经推出来的那条「还剩 ¥30」也收掉，免得点了没反应。
        if ledger.usable(on: today) == 0 { center.removeDeliveredNotifications(withIdentifiers: [identifier(today)]) }
        // 前几天推出来、没理它的也收掉（12-25）：那天剩下的早就自己存下了，不然通知中心里攒着一排「今天还剩 ¥30」，点「存下」都没反应。
        center.getDeliveredNotifications { shown in
            let old = shown.map(\.request).filter {
                $0.content.categoryIdentifier == category && $0.content.userInfo[dayKey] as? String != today.description
            }
            UNUserNotificationCenter.current().removeDeliveredNotifications(withIdentifiers: old.map(\.identifier))
        }
        guard isOn, let currency = ledger.currency else { return clear(center) }
        let at = Self.minutes, calendar = Calendar.current
        let left = ledger.leftovers(from: today, count: days)
        var keep = Set<String>()
        for (day, amount) in left {
            let parts = day.parts
            let when = DateComponents(calendar: calendar, year: parts.year, month: parts.month, day: parts.day,
                                      hour: at / 60, minute: at % 60)
            guard let date = calendar.date(from: when), date > now else { continue }
            let id = identifier(day)
            keep.insert(id)
            // 同一个名字再排一次就是换掉原来那条。
            center.add(UNNotificationRequest(identifier: id, content: content(day, left: amount.money(currency)),
                                             trigger: UNCalendarNotificationTrigger(dateMatching: when, repeats: false)))
        }
        // 不再剩钱的日子（花完了、存下了、被提前用了）撤掉。
        let gone = (-1...days).map { identifier(today + $0) }.filter { !keep.contains($0) }
        center.removePendingNotificationRequests(withIdentifiers: gone)
    }

    /// `day` 那天推的一条：「今天还剩 ¥30，存下来吗？」。
    static func content(_ day: Day, left money: String) -> UNNotificationContent {
        let content = UNMutableNotificationContent()
        content.body = String(localized: "evening.body \(money)")
        content.categoryIdentifier = category
        content.threadIdentifier = category
        content.userInfo = [dayKey: day.description]
        content.sound = .default
        return content
    }

    private static func clear(_ center: UNUserNotificationCenter) {
        center.getPendingNotificationRequests { pending in
            let ids = pending.map(\.identifier).filter { $0.hasPrefix(prefix) }
            UNUserNotificationCenter.current().removePendingNotificationRequests(withIdentifiers: ids)
        }
    }

    enum Permission: Sendable { case allowed, denied, notAsked }

    /// 现在能不能发通知。
    static func permission() async -> Permission {
        switch await UNUserNotificationCenter.current().notificationSettings().authorizationStatus {
        case .authorized, .provisional, .ephemeral: .allowed
        case .notDetermined: .notAsked
        default: .denied
        }
    }

    /// 打开提醒时问一次。以前拒绝过就不再弹，直接返回 false。
    static func ask() async -> Bool {
        switch await permission() {
        case .allowed: return true
        case .denied: return false
        case .notAsked: return (try? await UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound])) ?? false
        }
    }

    /// 通知上「存下」那个按钮。App 启动时登记一次。按钮不打开 App，在后台存下。
    static func register() {
        let save = UNNotificationAction(identifier: saveAction, title: String(localized: "evening.save"), options: [])
        UNUserNotificationCenter.current().setNotificationCategories([
            UNNotificationCategory(identifier: category, actions: [save], intentIdentifiers: []),
        ])
    }

    /// 点了通知上的「存下」：通知是今天的、今天还能存，就把今天剩下的提前存下。过了零点才点的不算（那天已经自己存下了）。
    /// 返回存下几份。
    @discardableResult
    static func save(day text: String?, now: Date = .now) -> Int {
        guard let text, let day = Day(text), day == Day(now), let store = LedgerStore.shared,
              let (fresh, kept) = try? store.update({ $0.closeEarly(today: day, at: now) })
        else { return 0 }
        plan(fresh, now: now)
        return kept
    }
}

extension Notification.Name {
    /// 从通知上存下了。画布收到就重读账本。
    static let savedFromReminder = Notification.Name("savedFromReminder")
    /// 点了通知本身。画布收到就回到今天：上次停在存放处、设置里的话，「存下来吗」问的那一页不在眼前。
    static let openedReminder = Notification.Name("openedReminder")
}
