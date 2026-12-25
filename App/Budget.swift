import BiteCore
import Foundation
import Observation
import UserNotifications
import WidgetKit

/// 界面看到的账本。所有改动都经过文件，再把文件里的结果拿回来显示。
@MainActor @Observable
final class Budget {
    /// 平时是文件里那本，跟着引导练的时候是练手的那本（见 `lesson`）。
    var ledger: Ledger { practice?.ledger ?? real }
    /// 文件里那本。
    private var real = Ledger()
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
        self.store = store ?? DebugLaunch.store ?? .shared
        #else
        self.store = store ?? .shared
        #endif
        #if DEBUG
        DebugLaunch.seed(self.store, today: today, now: clock.now)
        #endif
        refresh()
    }

    /// 回到前台、跨过零点，或者小组件改过账本之后调用。
    func refresh() {
        let day = Day(clock.now)
        // 练着练着过了零点：不练了，新的一天照常开始。没走完的引导等新一天那一段播完再从头来。
        if day != today { practice = nil }
        today = day
        guard let store else { return }
        do {
            real = try store.read()
            unreadable = false
            planEvening()
        } catch {
            unreadable = real.plans.isEmpty
        }
    }

    @discardableResult
    func spend(_ slots: [Slot]) -> Int {
        change { [today, now = clock.now, undoPutAway] ledger in
            // 回退按钮提早收起来过，前面花的就定了：就算还没到十秒，再花一份也只退得到这一份。
            if let undoPutAway, undoPutAway == ledger.undoEnds(today: today) { ledger.settle(today: today, at: now) }
            return slots.count { ledger.spend($0, today: today, at: now) }
        } ?? 0
    }

    /// 从第一个还没动过的日子起用新的分法。第一次设置好，接着走一遍引导。
    func adopt(_ plan: Plan) {
        change { [today] in
            if $0.plans.isEmpty { $0.guideDue = true }
            $0.adopt(plan, today: today)
        }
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

    /// 上个月的回顾：新的一个月第一次打开时那张卡片。这个月点掉过、或者上个月还没开始记账，是 nil。
    var recap: MonthRecap? { needsSetup ? nil : ledger.recap(today: today) }

    /// 点掉了上个月的回顾，这个月不再出现。只影响画面，不影响账。
    func dismissRecap() {
        change { [today] in $0.dismissRecap(today: today) }
    }

    /// 今天不再花了：剩下的马上存进存放处。返回存下几份。
    @discardableResult
    func closeEarly() -> Int {
        change { [today, now = clock.now] in $0.closeEarly(today: today, at: now) } ?? 0
    }

    /// 现在能不能把今天剩下的提前存下。
    var canCloseEarly: Bool { !needsSetup && ledger.canCloseEarly(today: today) }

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
    var currentPurchase: (purchase: Purchase, amount: Decimal, last: Date, ends: Date)? {
        guard let purchase = ledger.currentPurchase(today: today, now: clock.now) else { return nil }
        return (purchase, ledger.amount(of: purchase.slots), purchase.end, purchase.end.addingTimeInterval(Ledger.purchaseGap))
    }

    // MARK: 标签

    /// 给一次花钱记上标签，nil 是拿掉。
    func mark(_ purchase: Purchase, as tag: String?) {
        change { $0.mark(purchase, as: tag) }
    }

    /// 加一个标签，返回它的编号。名字和已经有的一样就用那一个，删掉过的再拿回来；空的、没存成是 nil。
    @discardableResult
    func addTag(named text: String) -> String? {
        guard let name = Self.tagName(text) else { return nil }
        let same = ledger.allTags.filter { $0.title == name }
        if let old = same.first(where: { $0.removed != true }) ?? same.first {
            if old.removed == true { change { $0.restoreTag(old.id) } }
            return old.id
        }
        let tag = SpendTag(id: UUID().uuidString, name: name)
        return change { $0.addTag(tag) } == nil ? nil : tag.id
    }

    /// 改名。空的、和别的重名的不改。
    func renameTag(_ tag: SpendTag, to text: String) {
        guard let name = Self.tagName(text), name != tag.title, !ledger.tagChoices.contains(where: { $0.title == name }) else { return }
        change { $0.renameTag(tag.id, to: name) }
    }

    /// 删掉一个标签，十秒里能撤销：叉就在拖动的三道杠旁边，容易碰到，删了再加一个也回不到原来的位置（12-25）。
    func removeTag(_ tag: SpendTag) {
        let title = tag.title
        lastRemoved = undoable { ledger in
            ledger.removeTag(tag.id)
            return title
        }
    }

    private var lastRemoved: Undoable<String>?

    /// 刚删掉、还能撤销的那个标签叫什么。
    var removedTag: Undoable<String>? { fresh(lastRemoved) }

    func undoRemoveTag() {
        takeBack(removedTag)
        lastRemoved = nil
    }

    func moveTag(_ id: String, to place: Int) { change { $0.moveTag(id, to: place) } }

    /// 标签的名字去掉两头的空格，太长的截掉：一排要放得下好几个。空的是 nil。
    static func tagName(_ text: String) -> String? {
        let name = String(text.trimmingCharacters(in: .whitespacesAndNewlines).prefix(12))
        return name.isEmpty ? nil : name
    }

    // MARK: 做完还能撤销的

    /// 刚做完、还能撤销的一步（退款、删标签）：做了什么，到什么时候为止。只记在内存里。
    struct Undoable<Done> {
        var done: Done
        var ends: Date
        fileprivate var before: Ledger
        fileprivate var after: Ledger
    }

    /// 改账，记下改之前、改之后的样子。`body` 返回做了什么；什么都没做成、没存成是 nil。
    private func undoable<Done>(_ body: (inout Ledger) -> Done?) -> Undoable<Done>? {
        let made = change { ledger in
            let before = ledger
            return body(&ledger).map { (done: $0, before: before) }
        } ?? nil
        return made.map { Undoable(done: $0.done, ends: clock.now.addingTimeInterval(Ledger.undoWindow), before: $0.before, after: ledger) }
    }

    /// 还能撤销的才算。过了 `Ledger.undoWindow` 秒，或者后来账又动过，是 nil。跟着时间变的那一下要画面自己到点再看一次（`UndoNote`）。
    private func fresh<Done>(_ last: Undoable<Done>?) -> Undoable<Done>? {
        last.flatMap { $0.after == ledger && clock.now < $0.ends ? $0 : nil }
    }

    /// 账本回到那一步之前的样子。文件里的账要是后来又动过（在小组件上花了一份），就不动它。
    private func takeBack<Done>(_ last: Undoable<Done>?) {
        guard let last else { return }
        change { if $0 == last.after { $0 = last.before } }
    }

    // MARK: 退款

    private var lastRefund: Undoable<Refund>?

    /// 刚退过、还能撤销的那一次。
    var refunded: Undoable<Refund>? { fresh(lastRefund) }

    /// 退掉一次花钱里的几份，见 `Ledger.refund`。账上已经没有这一次、或者没存成是 nil。
    @discardableResult
    func refund(_ purchase: Purchase, count: Int) -> Refund? {
        guard let made = undoable({ [today] in $0.refund(purchase, count: count, today: today) }) else { return nil }
        lastRefund = made
        return made.done
    }

    /// 撤销刚才的退款。
    func undoRefund() {
        takeBack(refunded)
        lastRefund = nil
    }

    /// 离 `date` 还有几秒，按这里的钟（调试时可能调过）。
    func seconds(until date: Date) -> TimeInterval { date.timeIntervalSince(clock.now) }

    /// 回退按钮下一下退的那一步：放回最近花掉的一份，或者取回今天提前存进去的。没有可退的、刚做的这一件已经退完了是 nil。
    var lastStep: Ledger.Step? { ledger.lastStep(today: today) }

    /// 回退按钮到什么时候收起来（`Ledger.undoEnds`）。没有可退的、退完了是 nil。跟着时间变的那一下要画布自己到点再看一次。
    var undoEnds: Date? { ledger.undoEnds(today: today) }

    /// 回退按钮提早收起来时，它本来到什么时候收。再花一份或退一步，收起时间就换了，按钮照样出来。
    private var undoPutAway: Date?

    /// 现在回退按钮在不在：刚花完、刚存下或刚退过一步的 `Ledger.undoWindow` 秒里，还没提早收起来。
    var canUndo: Bool { ledger.canUndo(today: today, now: clock.now) && undoEnds != undoPutAway }

    /// 离开今天这一页或者退到后台：回退按钮提早收起来，回来也不再出现，直到又花了一份或者存下。
    func putUndoAway() { undoPutAway = undoEnds }

    /// 回退一步：把最近花掉的那份放回去，或者把今天提前存进去的取回来。记下这一刻，按钮再留一会儿好接着退。
    func undo() {
        change { [today, now = clock.now] in $0.undo(today: today, at: now) }
    }

    // MARK: 引导

    /// 新用户的引导（12-24 Feong）：第一次设置好以后，在真的今天上练三步。
    enum Lesson {
        /// 花了钱，点掉一份。
        case spend
        /// 点错了，放回去。
        case putBack
        /// 没花完的，零点存下。
        case save
    }

    /// 练手的那本账，和练到哪一步。只在内存里：花、放回、存下都照平时的规矩，可是不写文件、不动小组件、不重排提醒。
    private struct Practice {
        var lesson = Lesson.spend
        var ledger: Ledger
    }

    private var practice: Practice?

    /// 引导练到哪一步。没在练是 nil。
    var lesson: Lesson? { practice?.lesson }

    /// 有一遍引导等着走：第一次设置好，或者在设置里点了问号。今天一份都分不出来（很旧的分法）就先不走。
    var guideDue: Bool { practice == nil && real.guideDue == true && real.portions(on: today) > 0 }

    /// 在设置里点了问号：回到今天再走一遍。
    func askForGuide() {
        change { $0.guideDue = true }
    }

    func beginGuide() {
        guard guideDue else { return }
        practice = Practice(ledger: real.practice(today: today))
    }

    /// 练完了，或者跳过：回到真的账。
    func endGuide() {
        guard practice != nil else { return }
        practice = nil
        guideSeen()
    }

    /// 引导走过了，不再自己出来。没写成也不要紧，大不了下次打开再走一遍。
    private func guideSeen() {
        guard real.guideDue == true else { return }
        real.guideDue = nil
        if let fresh = try? store?.update({ $0.guideDue = nil }).ledger { real = fresh }
    }

    /// 练的时候改的是练手的那本。真点掉了一份、真放回了一份，就到下一步；看到最后一步就算走过了，这时关掉 App，下次不再从头来。
    private func practise<Result>(_ body: (inout Ledger) -> Result) -> Result? {
        guard var next = practice else { return nil }
        let before = next.ledger.left(on: today), result = body(&next.ledger), after = next.ledger.left(on: today)
        switch next.lesson {
        case .spend where after < before: next.lesson = .putBack
        case .putBack where after > before: next.lesson = .save
        default: break
        }
        practice = next
        if next.lesson == .save { guideSeen() }
        return result
    }

    @discardableResult
    private func change<Result>(_ body: (inout Ledger) -> Result) -> Result? {
        if practice != nil { return practise(body) }
        guard let store, let (fresh, result) = try? store.update(body) else {
            saveFailed = true
            return nil
        }
        real = fresh
        reloadWidgets()
        planEvening()
        return result
    }

    /// 按现在的账重排晚上的提醒（`Evening`）。账一改、设置里开关或改时刻时都要排一次。
    func planEvening() {
        Evening.plan(real, now: clock.now)
    }

    @ObservationIgnored private var widgetsDue: Task<Void, Never>?

    /// 账改了，小组件跟着重画。连着点好几份时，停下来半秒再叫一次。小组件改的账，App 回到前台时 `refresh` 读回来。
    private func reloadWidgets() {
        widgetsDue?.cancel()
        widgetsDue = Task {
            try? await Task.sleep(for: .seconds(0.5))
            guard !Task.isCancelled else { return }
            sendWidgets()
        }
    }

    /// 还没叫的那一次现在就叫。退到后台时用：花完马上回桌面，等不到那半秒 App 就停了，小组件还是旧的。
    func sendWidgets() {
        guard let due = widgetsDue else { return }
        due.cancel()
        widgetsDue = nil
        WidgetCenter.shared.reloadAllTimelines()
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
/// `-now 2026-12-16T12:00:00+08:00` 指定时刻，`-ledger 名字` 用独立的临时账本（`shared` 是小组件读的那本），`-seed 1` 重建示例数据，`-reset 1` 清空。
/// 示例数据默认已经结算到今天；加 `-unsettled 3` 就是最近 3 天还没播结算。`-hold 8` 让结算先停 8 秒再开始落。
/// `-skin cash` 让示例数据用这种皮肤。
/// 示例数据默认已经看过这个月的月初回顾；加 `-recap 1` 就还没看过，`-now` 在下个月时打开就有上个月的那张卡片。
/// 示例数据默认不走引导；加 `-guide 1` 一打开就是引导的第一步。
/// `-remind 12` 过 12 秒推一条晚上提醒，不用等到晚上。通知上的「存下」只认 `shared` 那本账。
enum DebugLaunch {
    static var clock: Clock {
        guard let text = UserDefaults.standard.string(forKey: "now"), let date = try? Date(text, strategy: .iso8601) else { return Clock() }
        return Clock(offset: date.timeIntervalSinceNow)
    }

    /// 用了 `-now`：时钟是假的，过它的零点要自己读一次（`CanvasView.debugMidnight`）。
    static var faked: Bool { UserDefaults.standard.string(forKey: "now") != nil }

    /// 结算先停几秒。UI 测试启动后要三四秒才看得见画面，不停一下就已经播完了。
    static var hold: Double { UserDefaults.standard.double(forKey: "hold") }

    /// 没有容器的几种（锦鲤、小羊、热气球、螃蟹……）都待在原处，每一只的位置报给 UI 测试（`animal-0`、`animal-1`……）。
    static var calm: Bool { UserDefaults.standard.bool(forKey: "calm") }

    /// 模拟器里没有手机的动静：存放处的玻璃罐照着一段写好的动作来回斜、倒过来、摇一摇（见 `Tilt`）。
    static var tilt: Bool { UserDefaults.standard.bool(forKey: "tilt") }

    /// 几秒后推一条晚上提醒，和到点推的一模一样，数是假的。没让发通知的先问。
    static func remind() {
        let seconds = UserDefaults.standard.double(forKey: "remind")
        guard seconds > 0 else { return }
        Task {
            guard await Evening.ask() else { return }
            try? await UNUserNotificationCenter.current().add(UNNotificationRequest(
                identifier: "debug-reminder", content: Evening.content(Day(clock.now), left: "¥189"),
                trigger: UNTimeIntervalNotificationTrigger(timeInterval: seconds, repeats: false)))
        }
    }

    /// `-ledger shared` 用 App Group 里真的那本：小组件只读得到它，小组件的测试用。加上 `-seed`、`-reset` 会把它清掉。
    static var store: LedgerStore? {
        UserDefaults.standard.string(forKey: "ledger").flatMap {
            $0 == "shared" ? .shared : LedgerStore(url: URL.documentsDirectory.appending(path: "debug-\($0).json"))
        }
    }

    static func seed(_ store: LedgerStore?, today: Day, now: Date) {
        let options = UserDefaults.standard
        guard let store, options.string(forKey: "ledger") != nil else { return }
        guard options.bool(forKey: "seed") || options.bool(forKey: "reset") else { return }
        try? FileManager.default.removeItem(at: store.url)
        // 小组件读的那本（`-ledger shared`）换了，小组件跟着重画。
        defer { WidgetCenter.shared.reloadAllTimelines() }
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
            if !options.bool(forKey: "recap") { ledger.dismissRecap(today: today) }
            if options.bool(forKey: "guide") { ledger.guideDue = true }
            // `-skin koi` 选一种，`-skin daily` 每天随机。
            if let name = options.string(forKey: "skin"), let choice = name == "daily" ? .daily : SkinID(rawValue: name).map(SkinChoice.fixed) {
                ledger.choose(choice, today: today - history.count)
            }
        }
    }
}
#endif
