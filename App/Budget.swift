import BiteCore
import Foundation
import Observation

/// 界面看到的账本。所有改动都经过文件，再把文件里的结果拿回来显示。
@MainActor @Observable
final class Budget {
    private(set) var ledger = Ledger()
    private(set) var today: Day
    /// 最近一次保存失败。界面弹提示后清掉。
    var saveFailed = false
    /// 账本文件在，但打不开。这时不能当成新用户重新设置。
    private(set) var unreadable = false
    var needsSetup: Bool { ledger.plans.isEmpty && !unreadable }

    @ObservationIgnored private let store: LedgerStore?
    @ObservationIgnored private let clock: Clock

    init(store: LedgerStore? = nil, clock: Clock = .launch) {
        self.clock = clock
        today = Day(clock.now)
        #if DEBUG
        self.store = store ?? DebugLaunch.store ?? Self.sharedStore
        #else
        self.store = store ?? Self.sharedStore
        #endif
        #if DEBUG
        DebugLaunch.seed(self.store, today: today, now: clock.now)
        #endif
        refresh()
    }

    private static var sharedStore: LedgerStore? {
        guard let group = Bundle.main.object(forInfoDictionaryKey: "AppGroup") as? String else { return nil }
        return try? LedgerStore(appGroup: group)
    }

    /// 回到前台、跨过零点，或者小组件改过账本之后调用。
    func refresh() {
        today = Day(clock.now)
        guard let store else { return }
        do {
            ledger = try store.read()
            unreadable = false
        } catch {
            unreadable = ledger.plans.isEmpty
        }
    }

    @discardableResult
    func spend(_ slots: [Slot]) -> Int {
        change { [today, now = clock.now] ledger in
            slots.count { ledger.spend($0, today: today, at: now) }
        } ?? 0
    }

    /// 从第一个还没动过的日子起用新的分法。
    func adopt(_ plan: Plan) {
        change { [today] in $0.adopt(plan, today: today) }
    }

    /// 换货币。只换显示的符号，金额不换算，以前的日子也一起换。
    func useCurrency(_ code: String) {
        change { $0.use(currency: code) }
    }

    /// 换皮肤。只换样子，不影响账。
    func choose(_ skin: SkinChoice) {
        change { [today] in $0.choose(skin, today: today) }
    }

    /// 零点结算还没播的几天：从哪天起，一共存下几份。隔了几天也合成一次。没有要播的返回 nil。
    /// 提前存下的那几天不算，存的时候已经看着它们落进去了。
    var unsettled: (since: Day, portions: Int)? {
        guard !needsSetup, let since = ledger.settledBefore, since < today else { return nil }
        let early = ledger.closedEarlySaving(since: since, before: today).portions
        return (since, ledger.saved(since: since, before: today).portions - early)
    }

    /// 今天不再花了：剩下的马上存进存放处。返回存下几份。
    @discardableResult
    func closeEarly() -> Int {
        change { [today, now = clock.now] in $0.closeEarly(today: today, at: now) } ?? 0
    }

    /// 现在能不能把今天剩下的提前存下。
    var canCloseEarly: Bool { !needsSetup && ledger.canCloseEarly(today: today) }

    /// 傍晚几点起才摆出「提前存下」。它的意思是「今天不再花了」，早上摆着没有用，刚开始用的人还看不懂。
    static let evening = 18

    /// 今天的画面上摆不摆「提前存下」：能存，到了傍晚，也不是第一次设置的那天。
    var offersCloseEarly: Bool {
        canCloseEarly && untilEvening == 0 && ledger.plans.first?.from != today
    }

    /// 离今天傍晚还有几秒，按这里的钟（调试时可能调过）。已经到了是 0。
    var untilEvening: TimeInterval {
        let now = clock.now
        guard let evening = Calendar.current.date(bySettingHour: Self.evening, minute: 0, second: 0, of: now) else { return 0 }
        return max(0, evening.timeIntervalSince(now))
    }

    /// 结算播完了，或者被点掉了。只记播到哪天，不影响账。
    func settle() {
        change { [today] in $0.settledBefore = today }
    }

    func putBack(_ slot: Slot) {
        change { [today] in $0.putBack(slot, today: today) }
    }

    /// 最近花掉、还能放回的那一份。今天和以后都没花过就是 nil。
    var lastSpent: Slot? { ledger.lastSpent(today: today) }

    /// 刚才这一次连着点掉的一共多少钱，和过了什么时候就不算这一次了。最后一份过了一分钟，或者这一次全退回去了，是 nil。
    /// 跟着时间变，不跟着账变的那一下要画布自己到点再看一次（见 `CanvasView.reading`）。
    /// `last` 是最后一份点下去的时刻。
    var currentPurchase: (amount: Decimal, last: Date, ends: Date)? {
        guard let purchase = ledger.currentPurchase(today: today, now: clock.now) else { return nil }
        return (ledger.amount(of: purchase.slots), purchase.end, purchase.end.addingTimeInterval(Ledger.purchaseGap))
    }

    /// 离 `date` 还有几秒，按这里的钟（调试时可能调过）。
    func seconds(until date: Date) -> TimeInterval { date.timeIntervalSince(clock.now) }

    /// 回退按钮下一下退的那一步：放回最近花掉的一份，或者取回今天提前存进去的。没有可退的就是 nil。
    var lastStep: Ledger.Step? { ledger.lastStep(today: today) }

    /// 回退一步：把最近花掉的那份放回去，或者把今天提前存进去的取回来。
    func undo() {
        change { [today] in $0.undo(today: today) }
    }

    @discardableResult
    private func change<Result>(_ body: (inout Ledger) -> Result) -> Result? {
        guard let store, let (fresh, result) = try? store.update(body) else {
            saveFailed = true
            return nil
        }
        ledger = fresh
        return result
    }
}

/// 现在几点。调试时可以从指定的时刻开始走。
struct Clock: Sendable {
    var offset: TimeInterval = 0
    var now: Date { Date().addingTimeInterval(offset) }

    static var launch: Clock {
        #if DEBUG
        DebugLaunch.clock
        #else
        Clock()
        #endif
    }
}

#if DEBUG
/// 调试启动参数，只在 Debug 构建里有：
/// `-now 2026-12-16T12:00:00+08:00` 指定时刻，`-ledger 名字` 用独立的临时账本，`-seed 1` 重建示例数据，`-reset 1` 清空。
/// 示例数据默认已经结算到今天；加 `-unsettled 3` 就是最近 3 天还没播结算。`-hold 8` 让结算先停 8 秒再开始落。
/// `-skin cash` 让示例数据用这种皮肤。
enum DebugLaunch {
    static var clock: Clock {
        guard let text = UserDefaults.standard.string(forKey: "now"), let date = try? Date(text, strategy: .iso8601) else { return Clock() }
        return Clock(offset: date.timeIntervalSinceNow)
    }

    /// 结算先停几秒。UI 测试启动后要三四秒才看得见画面，不停一下就已经播完了。
    static var hold: Double { UserDefaults.standard.double(forKey: "hold") }

    /// 模拟器里没有手机的动静：存放处的玻璃罐照着一段写好的动作来回斜、倒过来、摇一摇（见 `Tilt`）。
    static var tilt: Bool { UserDefaults.standard.bool(forKey: "tilt") }

    static var store: LedgerStore? {
        UserDefaults.standard.string(forKey: "ledger").map {
            LedgerStore(url: URL.documentsDirectory.appending(path: "debug-\($0).json"))
        }
    }

    static func seed(_ store: LedgerStore?, today: Day, now: Date) {
        let options = UserDefaults.standard
        guard let store, options.string(forKey: "ledger") != nil else { return }
        guard options.bool(forKey: "seed") || options.bool(forKey: "reset") else { return }
        try? FileManager.default.removeItem(at: store.url)
        guard options.bool(forKey: "seed") else { return }
        let history = [3, 6, 4, 9, 2, 5, 7, 3, 6, 8, 4, 5, 9, 6, 2]
        _ = try? store.update { ledger in
            // 故意用以前分开记收入和先留出来的样子，测试改设置时旧账填的是相减以后的数。
            let plan = Plan(from: today, income: 8000, reserved: 2000, payday: 1, split: .count(9), currency: "CNY")
            ledger.adopt(plan, today: today - history.count)
            for (offset, count) in history.enumerated() {
                let day = today - history.count + offset
                ledger.spend(count, today: day, at: day.start().addingTimeInterval(43_200))
            }
            ledger.settledBefore = today - options.integer(forKey: "unsettled")
            if let skin = options.string(forKey: "skin").flatMap(SkinID.init) { ledger.choose(.fixed(skin), today: today - history.count) }
        }
    }
}
#endif
