import Foundation

/// 某一天的第几份，从 0 数起。
public struct Slot: Hashable, Codable, Sendable {
    public var day: Day
    public var index: Int

    public init(_ day: Day, _ index: Int) {
        self.day = day
        self.index = index
    }
}

/// 连着点掉的几份，算一次花钱。
public struct Purchase: Hashable, Sendable {
    /// 按点下去的先后。
    public var slots: [Slot]
    /// 第一份和最后一份点下去的时刻。
    public var start: Date
    public var end: Date
    /// 记了什么标签（`SpendTag.id`）。没记是 nil。
    public var tag: String?
}

/// 在 `until` 这天之前用的皮肤选择。
public struct PastSkin: Equatable, Codable, Sendable {
    public var until: Day
    public var choice: SkinChoice

    public init(until: Day, choice: SkinChoice) {
        self.until = until
        self.choice = choice
    }
}

/// 全部状态：用过的分法，和哪天的第几份在什么时候花掉了。其余数字都由此算出。
public struct Ledger: Equatable, Codable, Sendable {
    /// 第 2 版起分法按一天几份记，花掉的时刻精确到毫秒。第 1 版的账本照样读得懂，读进来就算第 2 版；
    /// 旧的 App 看到第 2 版会停下来，不会当成坏文件重写。
    public static let currentVersion = 2

    public internal(set) var version = Ledger.currentVersion
    public private(set) var plans: [Plan] = []
    /// 哪天的第几份、什么时候点掉的。一份平时占的是点的那天或者以后的日子；退过款以后，后来花的可能挪到前面空出来的日子里（见 `refund`），
    /// 所以哪天花的要看时刻，不能看它占的是哪天。
    public internal(set) var spent: [Day: [Int: Date]] = [:]
    /// 现在选的皮肤。换皮肤用 `choose(_:today:)`，好把以前的日子用过什么记下来。
    public private(set) var skin: SkinChoice = .fixed(.orange)
    /// 以前用过的皮肤：每一项是 `until` 这天之前用的选择，按日子从早到晚排。
    /// 旧账本里没有这一项，所以是可选的；没有记录的日子按现在的选择算。
    public private(set) var pastSkins: [PastSkin]?
    /// 零点结算动画已经播到哪一天（不含）。只影响画面，不影响账。
    public var settledBefore: Day?
    /// 不等零点、提前把剩下的存进存放处的日子，和存进去的时刻。那天剩下的从这时起就算存下，不能再花。
    /// 旧账本里没有这一项，所以是可选的。
    public private(set) var closedEarly: [Day: Date]?
    /// 最近一次回退的时刻。回退按钮退过一步以后再留一会儿，好接着往回退（见 `undoEnds(today:)`）。
    /// 旧账本里没有这一项，所以是可选的。
    public private(set) var lastUndo: Date?
    /// 回退按钮管的这一件是从哪一刻开始的，比它早的按钮退不到（见 `lastStep(today:)`）。花掉一份、提前存下时记。
    /// 旧账本里没有这一项，所以是可选的。
    public private(set) var undoFrom: Date?
    /// 哪个月（那个月的 1 号）的月初回顾已经点掉了，那个月不再出现（见 `recap(today:in:)`）。只影响画面，不影响账。
    /// 旧账本里没有这一项，所以是可选的。
    public internal(set) var recapSeen: Day?
    /// 消费标签，按显示的先后，删掉的也留着（见 `SpendTag`）。没动过是 nil，就是一开始就有的那几个。
    /// 旧账本里没有这一项，所以是可选的。
    public internal(set) var tags: [SpendTag]?
    /// 记过标签的几次花钱（见 `Mark`）。旧账本里没有这一项，所以是可选的。
    public internal(set) var marks: Marks?
    /// 有一遍新用户的引导等着走（见 App 里的 `Budget.lesson`）：第一次设置好时记上，走过了拿掉。只影响画面，不影响账。
    /// 旧账本里没有这一项，所以是可选的；没有就是不用走，早就在用的人更新以后不会突然看到它。
    public var guideDue: Bool?

    public init() {}

    // MARK: 某一天

    public func plan(on day: Day) -> Plan? {
        plans.last { $0.from <= day }
    }

    public func portions(on day: Day) -> Int {
        plan(on: day)?.portions(on: day) ?? 0
    }

    public func spentIndexes(on day: Day) -> Set<Int> {
        guard let slots = spent[day] else { return [] }
        let whole = portions(on: day)
        return Set(slots.keys.filter { $0 < whole })
    }

    /// 花过钱没有。刚开始用、一份都没点过时，今天的画面提示花了钱就点掉一份。放回到一份不剩又算没花过。
    public var hasSpent: Bool { !spent.isEmpty }

    public func left(on day: Day) -> Int {
        left(on: day, of: portions(on: day))
    }

    /// 已经知道那天一共 `whole` 份时，还剩几份。
    private func left(on day: Day, of whole: Int) -> Int {
        whole - (spent[day]?.keys.count { $0 < whole } ?? 0)
    }

    /// 这一天还能花多少钱。月底那天含这个月攒的零头。提前存下了就是 0，存下的算在 `saved(since:before:)` 里。
    public func leftAmount(on day: Day) -> Decimal {
        guard let plan = plan(on: day) else { return 0 }
        return kept(usable(on: day), on: day, plan: plan)
    }

    /// 那天下一份要花掉的是多少钱：一份的钱；月底那天只剩最后一份时含这个月的零头。一份都不剩是 0。
    public func nextPortion(on day: Day) -> Decimal {
        guard let plan = plan(on: day) else { return 0 }
        let left = usable(on: day)
        return left > 0 ? kept(left, on: day, plan: plan) - kept(left - 1, on: day, plan: plan) : 0
    }

    /// 那天还剩 `left` 份时，剩下的这几份一共多少钱。
    ///
    /// 每份都是整数（见 `Plan.portion(on:)`），每天除不尽的零头不当天存下，攒到这个月的最后一天，
    /// 并进那天的最后一份（12-21 Feong，见 `change(on:)`）。「最后一份」看的是那天剩下的最后一份，不是第几格：
    /// 还剩着份时零头在剩下的里面；花掉的那边，零头算在把那天花完的那一份上（见 `amount(of:)`）。
    /// 分不出份的日子（一份都不到）零头只能算存下，所以那天 0 份时也加上。
    func kept(_ left: Int, on day: Day, plan: Plan) -> Decimal {
        Decimal(left) * plan.portion(on: day) + (left > 0 || plan.portions(on: day) == 0 ? change(on: day) : 0)
    }

    /// 这一天带着多少零头：平时是 0；一种分法在一个月（发薪周期）里管的最后一天，是那些天每天除不尽的加起来（12-21 Feong）。
    /// 新的分法都从 1 号算，所以就是月底那天。月中改了分法，旧分法那几天的零头放在它管的最后一天（改分法前一天）。
    public func change(on day: Day) -> Decimal {
        guard let span = stretch(containing: day), day + 1 == span.end else { return 0 }
        return Decimal(span.end - span.start) * span.plan.change(on: day)
    }

    /// 一种分法在一个发薪周期里管的那几天，含头不含尾。这几天每天几份、一份多少钱都一样。
    func stretch(containing day: Day) -> (plan: Plan, start: Day, end: Day)? {
        guard let at = plans.lastIndex(where: { $0.from <= day }) else { return nil }
        let plan = plans[at], period = plan.period(containing: day)
        var end = period.end
        if at + 1 < plans.count { end = min(end, plans[at + 1].from) }
        return (plan, max(period.start, plan.from), end)
    }

    // MARK: 花和放回

    /// 最多往后借多远，只是防止没有份额时一直找下去。
    static let horizon = 366

    /// 现在能动的是哪一天：今天，或者今天花完（或提前存下）后最近一个还有剩的日子。
    public func openDay(today: Day) -> Day? {
        (0..<Self.horizon).lazy.map { today + $0 }.first { left(on: $0) > 0 && !isClosedEarly($0) }
    }

    /// 这一天还能花几份：提前存下了就是 0，否则和 `left(on:)` 一样。
    public func usable(on day: Day) -> Int {
        isClosedEarly(day) ? 0 : left(on: day)
    }

    /// 花掉指定的一份。前面的日子还有剩时不能动后面的，过去的日子已锁定。
    @discardableResult
    public mutating func spend(_ slot: Slot, today: Day, at now: Date) -> Bool {
        guard slot.day == openDay(today: today),
              (0..<portions(on: slot.day)).contains(slot.index),
              spent[slot.day]?[slot.index] == nil
        else { return false }
        let at = moment(now, today: today)
        if !joinsLast(at, today: today, now: now) { undoFrom = at }
        spent[slot.day, default: [:]][slot.index] = at
        return true
    }

    /// 记下的时刻一份比一份晚至少一毫秒，一次滑过几份也分得出先后，回退时才能倒着一份一份来。
    private func moment(_ now: Date, today: Day) -> Date {
        func whole(_ date: Date) -> Double { (date.timeIntervalSince1970 * 1000).rounded() }
        var latest = -Double.infinity
        // 刚花的可能因为退款挪到前面的日子去了，也不能和它们同一刻：标签、退款都靠时刻认是哪一份。
        // 前面的日子只看到现在为止的（一次滑过几份会记到几毫秒以后）：手机的钟拨快过一次的话，记错的那几份不会一直拖着后面的。
        let soon = now.addingTimeInterval(1)
        for (day, slots) in spent {
            for at in slots.values where day >= today || at <= soon { latest = max(latest, whole(at)) }
        }
        // 提前存下的时刻也排进去，回退时才分得清先存的还是先花的。
        for (day, at) in closedEarly ?? [:] where day >= today { latest = max(latest, whole(at)) }
        return Date(timeIntervalSince1970: max(whole(now), latest + 1) / 1000)
    }

    /// 连花几份，从今天起按顺序往后取。返回实际花掉的。
    @discardableResult
    public mutating func spend(_ count: Int = 1, today: Day, at now: Date) -> [Slot] {
        var taken: [Slot] = []
        while taken.count < count, let day = openDay(today: today) {
            let used = spentIndexes(on: day)
            guard let index = (0..<portions(on: day)).first(where: { !used.contains($0) }) else { break }
            let slot = Slot(day, index)
            guard spend(slot, today: today, at: now) else { break }
            taken.append(slot)
        }
        return taken
    }

    /// 放回一份。只能放回今天和之后的；提前存下的那天也不能放回，要先用回退把存进去的取回来。
    ///
    /// 板子上点的是哪一格，回来的就是哪一格；但记录上取消的是那天最后点下去的那一次（12-21 Feong）。
    /// 一天的份都一样大，点错了一份、再随手点一个空位放回，就该当作没花过：不然点错的那份留着刚才的时刻，
    /// 明细里多出一条，前几天的记录反倒少了一份。所以那天最近点下去的那一格接过被放回那格的时刻，被放回的那格空出来。
    @discardableResult
    public mutating func putBack(_ slot: Slot, today: Day) -> Bool {
        guard slot.day >= today, !isClosedEarly(slot.day), let times = spent[slot.day], let at = times[slot.index] else { return false }
        let latest = times.max { ($0.value, $0.key) < ($1.value, $1.key) }
        if let latest, latest.key != slot.index { spent[slot.day]?[latest.key] = at }
        spent[slot.day]?.removeValue(forKey: slot.index)
        if spent[slot.day]?.isEmpty == true { spent[slot.day] = nil }
        dropMark(at: latest?.value ?? at)
        return true
    }

    /// 最近花掉、还能放回的那一份。
    public func lastSpent(today: Day) -> Slot? {
        spent.filter { $0.key >= today }
            .flatMap { day, slots in slots.map { (slot: Slot(day, $0.key), at: $0.value) } }
            .max { ($0.at, $0.slot.day, $0.slot.index) < ($1.at, $1.slot.day, $1.slot.index) }?
            .slot
    }

    /// 已经提前用掉的以后几天的份数。
    public func borrowed(today: Day) -> Int {
        spent.keys.filter { $0 > today }.reduce(0) { $0 + spentIndexes(on: $1).count }
    }

    /// 以后某一天已经提前用掉几份。今天和以前、或者那天还没被提前动过，返回 nil。
    public func usedAhead(on day: Day, today: Day) -> Int? {
        guard day > today else { return nil }
        let used = spentIndexes(on: day).count
        return used > 0 ? used : nil
    }

    /// 已经提前用掉的以后几天一共多少钱，每份按它那天的钱算。
    public func borrowedAmount(today: Day) -> Decimal {
        amount(of: spent.keys.filter { $0 > today }.flatMap { day in spentIndexes(on: day).map { Slot(day, $0) } })
    }

    /// 提前用了几天：从明天数到提前用到的最远那天，那天只用了一份也算一天。没有提前用过是 0。
    public func daysAhead(today: Day) -> Int {
        lastBorrowedDay(today: today).map { $0 - today } ?? 0
    }

    /// 提前用到的最远一天。没有提前用过就是 nil。
    public func lastBorrowedDay(today: Day) -> Day? {
        spent.keys.filter { $0 > today && !spentIndexes(on: $0).isEmpty }.max()
    }

    /// 月历上套住这一天的圆圈：一共几份、还剩几份。没花是整圈，花一份缺一块。
    /// 过去和今天都有；以后的日子只有提前动过才有。没有分法或分不出份的日子返回 nil。
    public func ring(on day: Day, today: Day) -> (left: Int, whole: Int)? {
        let whole = portions(on: day)
        guard whole > 0, day <= today || usedAhead(on: day, today: today) != nil else { return nil }
        return (left(on: day), whole)
    }

    /// 回退按钮退的一步：放回花掉的一份，或者把今天提前存进去的取回来。
    public enum Step: Hashable, Sendable {
        case spend(Slot)
        case close(Day)
    }

    /// 回退按钮下一下会退的那一步：最近花掉的一份，或者今天提前存下，看哪个更晚。都没有就是 nil。
    ///
    /// 只管刚做的这一件：接连花掉的几份，或者提前存下的那一下。退完了就是 nil，再往前的不归它管（12-25 Feong：原来能一直点，
    /// 把之前的消费也退掉了）。怎样算接连花的，见 `joinsLast`。小组件上的按钮不看还在不在就叫 `undo`，所以拦在这里。
    public func lastStep(today: Day) -> Step? {
        newest(today: today)?.step
    }

    /// `lastStep`，和它是什么时候做的。
    private func newest(today: Day) -> (step: Step, at: Date)? {
        var last: (step: Step, at: Date)?
        if let slot = lastSpent(today: today), let at = spent[slot.day]?[slot.index] { last = (.spend(slot), at) }
        if let closed = closedEarly?[today], last.map({ $0.at <= closed }) ?? true { last = (.close(today), closed) }
        return last.flatMap { $0.at >= undoFrom ?? .distantPast ? $0 : nil }
    }

    /// `at` 这一刻又花一份：和前面的一起退，还是前面的到此为止、只退得到这一份。
    ///
    /// 回退按钮还在，才接得上：十秒到了、它收起来过，前面的就定了，不能因为又花了一份，又变得能退。
    /// 还得算同一次（`group`）：记过标签的那一次已经记完了；提前存下是另一件事。
    private func joinsLast(_ at: Date, today: Day, now: Date) -> Bool {
        guard canUndo(today: today, now: now), let last = newest(today: today), case .spend = last.step,
              at.timeIntervalSince(last.at) < Self.purchaseGap else { return false }
        return marks?.from(last.at).first.map { $0.start > last.at } ?? true
    }

    /// 回退一步：把最近花掉的那份放回去，或者把今天提前存进去的取回来。返回退了哪一步，没有可退的返回 nil。
    /// 给了 `now` 就记下这一刻，回退按钮从这时起再留 `undoWindow` 秒，连着点几下能把这一件退完。
    @discardableResult
    public mutating func undo(today: Day, at now: Date? = nil) -> Step? {
        let step: Step? = switch lastStep(today: today) {
        case .spend(let slot)?: putBack(slot, today: today) ? Step.spend(slot) : nil
        case .close(let day)?: reopen(today: day) ? Step.close(day) : nil
        case nil: nil
        }
        // 和花掉的时刻一样只到毫秒：存下再读回来还是同一刻，App 才认得出按钮是不是提早收起来过（`Budget.putUndoAway`）。
        if step != nil, let now { lastUndo = Date(timeIntervalSince1970: (now.timeIntervalSince1970 * 1000).rounded() / 1000) }
        return step
    }

    /// 前面的就定了，回退按钮再也退不到。十秒到了收起来的不用叫它，`joinsLast` 自己看得出来；
    /// App 里按钮还会提早收起来（离开过今天这一页），接着又花一份时先叫它。
    public mutating func settle(today: Day, at now: Date) {
        undoFrom = moment(now, today: today)
    }

    /// 回退按钮只在刚动过账的一小会儿里出现：刚花掉一份、刚提前存下，或者刚退过一步，过了这么多秒就收起来。
    /// 很久以后再点到它多半是误触（12-21 Feong）。
    public static let undoWindow: TimeInterval = 10

    /// 回退按钮到什么时候收起来：最近一步（花掉一份或提前存下）的时刻和最近一次回退，取晚的那个，再加 `undoWindow`。
    /// 没有可退的、这一件已经退完了是 nil。
    public func undoEnds(today: Day) -> Date? {
        newest(today: today).map { max($0.at, lastUndo ?? $0.at).addingTimeInterval(Self.undoWindow) }
    }

    /// 现在回退按钮在不在。
    public func canUndo(today: Day, now: Date) -> Bool {
        undoEnds(today: today).map { now < $0 } ?? false
    }

    // MARK: 提前存下

    /// 这一天剩下的已经提前存进存放处了。
    public func isClosedEarly(_ day: Day) -> Bool {
        closedEarly?[day] != nil
    }

    /// 现在能不能把今天剩下的提前存下：今天还轮得到、还有剩、还没存过。
    public func canCloseEarly(today: Day) -> Bool {
        openDay(today: today) == today && plan(on: today) != nil
    }

    /// 今天不再花了：剩下的几份马上算存下，今天就不能再花，接着轮到明天。返回存下几份，存不了返回 0。
    /// 刚存下时回退按钮能把它取回来；接着又用了明天的，就取不回来了。只能动今天的，过去的锁定，以后的还没轮到。
    @discardableResult
    public mutating func closeEarly(today: Day, at now: Date) -> Int {
        guard canCloseEarly(today: today) else { return 0 }
        let at = moment(now, today: today)
        closedEarly = (closedEarly ?? [:]).merging([today: at]) { $1 }
        undoFrom = at
        return left(on: today)
    }

    /// 把今天提前存进去的取回来，今天又能花了。以后的日子已经提前用了的不能取：今天又能花了，后面的就成了跳着花的。
    @discardableResult
    public mutating func reopen(today: Day) -> Bool {
        guard isClosedEarly(today), spent.keys.allSatisfy({ $0 <= today || spentIndexes(on: $0).isEmpty }) else { return false }
        closedEarly?[today] = nil
        if closedEarly?.isEmpty == true { closedEarly = nil }
        return true
    }

    /// 从 `start` 起 `count` 天里，照现在的账哪几天还剩钱、剩多少。晚上提醒「今天还剩 ¥30，存下来吗？」照这个提前排好。
    /// 提前存下了、花完了、被提前用光了的日子不在里面。以后的日子按没再花算，账一改就要重排。
    public func leftovers(from start: Day, count: Int) -> [(day: Day, amount: Decimal)] {
        (0..<max(count, 0)).map { start + $0 }.compactMap { day in
            usable(on: day) > 0 ? (day, leftAmount(on: day)) : nil
        }
    }

    /// `start` 到 `end`（不含）之间提前存下的几天一共存下多少。零点结算的动画不再播这几天，提前存的时候已经播过了。
    public func closedEarlySaving(since start: Day, before end: Day) -> (portions: Int, amount: Decimal) {
        (closedEarly ?? [:]).keys.filter { $0 >= start && $0 < end }.reduce(into: (portions: 0, amount: Decimal(0))) { total, day in
            guard let plan = self.plan(on: day) else { return }
            let kept = self.left(on: day)
            total.portions += kept
            total.amount += self.kept(kept, on: day, plan: plan)
        }
    }

    /// 存下的算到哪天（不含）：平时是今天，今天提前存下了就连今天也算上。
    public func savedEnd(today: Day) -> Day {
        isClosedEarly(today) ? today + 1 : today
    }

    // MARK: 一次花了多少

    /// 一次花钱常常要连着点好几份。连着点：每份离上一份不到这么多秒，就算同一次。
    public static let purchaseGap: TimeInterval = 60

    /// 这一天的份一份不剩、在前面的日子就被提前点掉了：最近那次是哪天点的（按 `timeZone`）。
    /// 存放处明细不再给这天写「存下」，写「这天的钱已在 12月19日 提前用掉」（12-21 Feong）。
    /// 还剩着份、提前存下了、或者没有一份是在前面的日子点的，是 nil。
    public func usedUpEarlier(_ day: Day, in timeZone: TimeZone = .current) -> Day? {
        guard portions(on: day) > 0, left(on: day) == 0, !isClosedEarly(day) else { return nil }
        return moments(on: day).map { Day($0.at, in: timeZone) }.filter { $0 < day }.max()
    }

    /// 某一天的份是在哪几次花掉的，从早到晚。连着点的几份合成一次（见 `purchaseGap`）。
    /// 提前用掉的那几份记的是真正点下去的时刻，可能在前面的日子。
    public func purchases(on day: Day) -> [Purchase] {
        group(moments(on: day))
    }

    /// 刚才这一次连着花掉的：今天和以后的份里最近的一次，最后一份离 `now` 也不到 `purchaseGap`。
    /// 回退的份已经不在账上，所以退一份这一次就少一份，全退完就没有了。
    /// 今天点的、因为退款挪到前面日子去的也算（按 `timeZone` 里今天零点以后点的）。
    public func currentPurchase(today: Day, now: Date, in timeZone: TimeZone = .current) -> Purchase? {
        let midnight = today.start(in: timeZone)
        guard let last = group(taps { $0 >= today || $1 >= midnight }).last,
              now.timeIntervalSince(last.end) < Self.purchaseGap else { return nil }
        return last
    }

    /// 账上点掉的每一份和点下去的时刻，只要 `wanted`（占的是哪天、什么时刻点的）的那些。
    func taps(where wanted: (Day, Date) -> Bool) -> [(slot: Slot, at: Date)] {
        var found: [(slot: Slot, at: Date)] = []
        for (day, slots) in spent {
            // 一天几份要算一次除法，有要的才算。
            var whole: Int?
            for (index, at) in slots where wanted(day, at) {
                let count = whole ?? portions(on: day)
                whole = count
                if index < count { found.append((slot: Slot(day, index), at: at)) }
            }
        }
        return found
    }

    /// 那天花掉的每一份和点下去的时刻。
    private func moments(on day: Day) -> [(slot: Slot, at: Date)] {
        guard let times = spent[day] else { return [] }
        return spentIndexes(on: day).compactMap { index in
            guard let at = times[index] else { return nil }
            return (slot: Slot(day, index), at: at)
        }
    }

    /// 几份一共多少钱。每份按它那天一份的钱算：跨了发薪日的两天，一份不一样大。
    /// 月底那天，把那天花完的那一份含这个月的零头（见 `kept(_:on:plan:)`）。
    public func amount(of slots: [Slot]) -> Decimal {
        slots.reduce(0) { $0 + amount(of: $1) }
    }

    /// 一份多少钱：一份的钱；月底那天把那天花完的那一份再加上这个月的零头。
    public func amount(of slot: Slot) -> Decimal {
        guard let plan = plan(on: slot.day) else { return 0 }
        let extra = change(on: slot.day)
        return plan.portion(on: slot.day) + (extra != 0 && finishesDay(slot) ? extra : 0)
    }

    /// 这一份是不是把那天花完的那一份：那天的份都花掉了，它是最后点下去的。
    func finishesDay(_ slot: Slot) -> Bool {
        let whole = portions(on: slot.day)
        guard slot.index < whole, let times = spent[slot.day], let at = times[slot.index], left(on: slot.day, of: whole) == 0 else { return false }
        return !times.contains { $0.key < whole && ($0.value, $0.key) > (at, slot.index) }
    }

    /// 点下去的先后。
    static func earlier(_ a: (slot: Slot, at: Date), _ b: (slot: Slot, at: Date)) -> Bool {
        (a.at, a.slot.day, a.slot.index) < (b.at, b.slot.day, b.slot.index)
    }

    /// 按时刻排好，离上一份不到 `purchaseGap` 的并进上一次。
    /// 记过标签的照记的起止算一次（见 `Mark`），隔多久都不拆开，也不和前后的并在一起。
    func group(_ taps: [(slot: Slot, at: Date)]) -> [Purchase] {
        let taps = taps.sorted(by: Self.earlier)
        var result: [Purchase] = [], marks = marks?.from(taps.first?.at) ?? [], open: Mark?
        for (slot, at) in taps {
            while let next = marks.first, next.end < at { marks.removeFirst() }
            let mark = marks.first.flatMap { $0.start <= at ? $0 : nil }
            if let last = result.last, mark == open, mark != nil || at.timeIntervalSince(last.end) < Self.purchaseGap {
                result[result.count - 1].slots.append(slot)
                result[result.count - 1].end = at
            } else {
                result.append(Purchase(slots: [slot], start: at, end: at, tag: mark?.tag))
            }
            open = mark
        }
        return result
    }

    // MARK: 引导

    /// 跟着引导练手用的一本：以前的日子照旧，今天和以后的当作一份都没动过。只在内存里用，不写进文件。
    public func practice(today: Day) -> Ledger {
        var copy = self
        copy.spent = spent.filter { $0.key < today }
        copy.closedEarly = closedEarly?.filter { $0.key < today }
        copy.lastUndo = nil
        copy.undoFrom = nil
        return copy
    }

    // MARK: 皮肤

    /// 某一天用的是哪种选择（固定一种，或者每天随机）。
    public func skinChoice(on day: Day) -> SkinChoice {
        pastSkins?.first { day < $0.until }?.choice ?? skin
    }

    /// 某一天看到的是哪个皮肤。过去的日子按那时的选择算，今天和以后按现在的。
    public func skin(on day: Day) -> SkinID {
        skinChoice(on: day).skin(on: day)
    }

    /// 换皮肤：从今天起用新的，今天以前的日子记住原来的。同一天换几次，今天以前的照旧。
    public mutating func choose(_ choice: SkinChoice, today: Day) {
        guard choice != skin else { return }
        if pastSkins?.last.map({ $0.until < today }) ?? true {
            pastSkins = (pastSkins ?? []) + [PastSkin(until: today, choice: skin)]
        }
        skin = choice
    }

    // MARK: 存下的

    /// 过去某一天存下几份。今天和以后返回 nil，因为还没结算；今天提前存下了就算。
    public func savedPortions(on day: Day, today: Day) -> Int? {
        day < savedEnd(today: today) && plan(on: day) != nil ? left(on: day) : nil
    }

    /// 从 `start`（缺省为第一天）到昨天一共存下多少。每份都是整数，零头攒到月底并进那天的最后一份，
    /// 所以月底那天还剩着份才含零头，份都花完了零头也跟着花掉了：钱和份数总对得上（12-21 Feong）。
    /// 以前的日子也按这个算，账上没另记零头。
    ///
    /// 同一种分法、同一个发薪周期里，每天几份、一份多少钱、零头多少都一样，所以一段只算一次，一天天只数还剩几份。
    /// 金额的除法很慢，每天都算的话，一年的账要算十毫秒。
    public func saved(since start: Day? = nil, before end: Day) -> (portions: Int, amount: Decimal) {
        guard let first = plans.first?.from else { return (0, 0) }
        var portions = 0, amount: Decimal = 0
        var day = max(first, start ?? first)
        while day < end, let at = plans.lastIndex(where: { $0.from <= day }) {
            let plan = plans[at]
            var stop = min(end, plan.period(containing: day).end)
            if at + 1 < plans.count { stop = min(stop, plans[at + 1].from) }
            let whole = plan.portions(on: day)
            var left = 0, last = 0
            for number in day.number..<stop.number {
                last = self.left(on: Day(number: number), of: whole)
                left += last
            }
            portions += left
            amount += Decimal(left) * plan.portion(on: day)
            // 零头只在这一段的最后一天（那种分法这个月管的最后一天）才有，跟着那天剩下的份走。
            if last > 0 || whole == 0 { amount += change(on: stop - 1) }
            day = stop
        }
        return (portions, amount)
    }

    // MARK: 改分法

    /// 新分法从哪天起生效：今天及以后都没动过就是今天，否则是最后一个动过的日子的第二天。提前存下也算动过。
    public func nextPlanStart(today: Day) -> Day {
        let touched = spent.keys.filter { $0 >= today } + (closedEarly ?? [:]).keys.filter { $0 >= today }
        guard let last = touched.max() else { return today }
        return last + 1
    }

    public mutating func adopt(_ plan: Plan, today: Day) {
        var plan = plan
        plan.from = nextPlanStart(today: today)
        if let currency { plan.currency = currency }
        plans.removeAll { $0.from >= plan.from }
        // 和正在用的一样（点进去什么都没改，或者改了又改回来）：接着用原来的。另起一段的话，这个月攒的零头
        // 会提前落在原来那段的最后一天，什么都没改，今天的钱、存下的钱却变了（12-25）。
        if plans.last.map({ $0.splits(like: plan) }) != true { plans.append(plan) }
        if settledBefore == nil { settledBefore = today }
    }

    // MARK: 货币

    /// 金额用哪种货币显示，所有分法共用一种。还没设置时是 nil。
    public var currency: String? { plans.last?.currency }

    /// 换一种货币。只换显示的符号，金额不换算；以前的日子也跟着换，整本账始终是同一种货币。
    public mutating func use(currency code: String) {
        for index in plans.indices { plans[index].currency = code }
    }
}
