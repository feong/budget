import BiteCore
import BiteSkins
import SwiftUI

/// 整个 App 的画布：中间是今天，右边露出明天，下面露出存放处。往上就是存放处，设置从那里进。
struct CanvasView: View {
    @Environment(Budget.self) private var budget
    @Environment(\.colorScheme) private var scheme
    @Environment(\.scenePhase) private var phase
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private enum Screen { case today, store, settings, editMoney, editCount }

    /// 镜头对着今天往后第几天。
    @State private var focus = 0
    @State private var goHome: Task<Void, Never>?
    /// 手指正在左右拖，或刚拖完一小会儿。这时两边露出的几天不当作被点了：快速一甩手指可能还停在旁边那块上，
    /// 按钮会以为是点，跳到能花的那天，和拖动的换一天叠在一起，镜头就多跳一格。
    @State private var paging = false
    /// 往后去不了时，被拒的那一天轻轻晃一下。按第几天各记各的次数，只有被拒的那块会晃。
    @State private var nudges: [Int: Int] = [:]
    /// 点数字旁边的按钮回退了几次，只用来触发手感。
    @State private var undone = 0
    /// 设置的最后一步正在试的分法。今天的橘子先按它来画，点"开始"后还是同一个橘子。
    @State private var draft: Plan?
    /// 设置最后一步正在试的皮肤。点"开始"时才记进账本。
    @State private var draftSkin: SkinChoice?
    /// 长按今天的画面后，正在挑皮肤。
    @State private var picking = false
    /// 镜头停在哪：今天、存放处、设置、改每天的钱、改分成几份。
    @State private var screen = Screen.today
    /// 正在播的零点结算。
    @State private var settling: Settling?
    /// 镜头在今天（0）和存放处（1）之间的位置。今天、存放处和罐子都只看它。
    @State private var rise = Track()
    /// 镜头在存放处（0）和设置（1）之间的位置，像镜头往右移：存放处整页往左走，设置从右边跟进来。
    @State private var side = Track()
    /// 左右拖着看几天时，镜头离正看着的那天几格，往后为正。
    @State private var pan = Track(-1...1)
    /// 存放处、设置两页摆出来了没有，见 `setUpPages`。
    @State private var storeReady = false
    @State private var settingsReady = false
    /// 存放处画面里罐子该放的位置，由存放处报上来。
    @State private var storeSlot: CGRect?
    /// 这次在设置页的拖动先往别的方向走了，不算返回，一直到松手都不管它。
    @State private var swipeIgnored = false

    private var skin: any Skin { Skins.skin((draftSkin ?? budget.ledger.skin).skin(on: budget.today)) }
    /// 今天和后面两天的份数。照片按它们提前读好。
    private var counts: [Int] { (0...2).map { budget.ledger.portions(on: budget.today + $0) } }
    private var focusDay: Day { budget.today + focus }

    var body: some View {
        @Bindable var budget = budget
        GeometryReader { proxy in
            let size = proxy.size
            let side = min(size.width * 0.88, size.height * 0.46)
            // 今天和存放处上下错开整块屏幕的高度（连上下安全区）。只错开安全区里的高度时，
            // 回到今天后存放处的顶栏（返回和齿轮）还露在屏幕最底下的那条安全区里。
            // 两边错开得一样多，罐子的位置照样是 `rise` 的一次函数，算法不用变。
            let travel = size.height + proxy.safeAreaInsets.top + proxy.safeAreaInsets.bottom
            ZStack {
                skin.palette.backdrop(scheme).ignoresSafeArea()
                if budget.unreadable {
                    Text("problem.unreadable")
                        .font(.system(size: 17, weight: .medium, design: .rounded))
                        .foregroundStyle(skin.palette.ink(scheme))
                        .multilineTextAlignment(.center)
                        .padding(40)
                } else {
                    ZStack { days(side: side, in: size) }
                        // 挑皮肤时，今天的画面缩小退开，让位给一排卡片。
                        .scaleEffect(picking ? 0.82 : 1)
                        .opacity(picking ? 0 : 1)
                        .modifier(Page(rise: rise, side: self.side) { rise, _ in (CGSize(width: 0, height: -rise * travel), 1 - rise) })
                        .present(!away)
                    // 存放处一直留着，平时就等在今天底下。手指一动才去摆的话，第一下会卡住。
                    if storeReady {
                        StoreScreen(skin: skin, rise: rise) { go(.today) } settings: { go(.settings) } placed: { storeSlot = $0 }
                            .equatable()
                            .modifier(Page(rise: rise, side: self.side) { rise, side in
                                (CGSize(width: -side * size.width, height: (1 - rise) * travel), rise * (1 - side))
                            })
                            .present(screen == .store, hushed: true)
                            .zIndex(1)
                    }
                    // 设置页也一直等在存放处右边，点齿轮或往右拖返回时两页一起走。只有从这里去改分法、换样子时才让开。
                    if settingsReady && screen != .editMoney && screen != .editCount && !(picking && screen == .settings) {
                        SettingsView(skin: skin) { go(.editMoney) } editCount: { go(.editCount) } pickSkin: { pickSkin() } close: { go(.store) }
                            .equatable()
                            // 点得到的范围和返回手势要放在位移和 present 里面：放在外面时，
                            // 按的是没挪开的整屏，等在画面外的设置页会把存放处（连齿轮）整个挡住。
                            .contentShape(Rectangle())
                            // 用整屏的坐标量手指走了多远：手势挂在设置页上，设置页又跟着手指移，
                            // 按设置页自己的坐标量的话，页面一挪，量出来的距离就变小，页面又被拉回去，来回抖。
                            .modifier(Dragging(space: .global) { swipeBack($0, width: size.width) } ended: { endSwipe($0) } broken: {
                                swipeIgnored = false
                                if self.side.held { turn(to: .settings) }
                            })
                            .modifier(Page(rise: rise, side: self.side) { _, side in (CGSize(width: (1 - side) * size.width, height: 0), side) })
                            .present(screen == .settings, hushed: true)
                            // 去改分法时往左让开，回来时从左边回来；进出存放处不靠它，靠 `side`。
                            .transition(sideways(.leading))
                            .zIndex(1)
                    }
                }
                if budget.needsSetup {
                    SetupView(skin: skin, boardBottom: size.height * 0.385 + side / 2, draft: $draft, skinDraft: $draftSkin)
                        .transition(.opacity.animation(.easeOut(duration: 0.18)))
                        .zIndex(1)
                } else if picking {
                    SkinPicker(current: budget.ledger.skin, today: budget.today,
                               count: budget.ledger.portions(on: budget.today),
                               spent: budget.ledger.spentIndexes(on: budget.today), width: size.width) { choice in
                        withAnimation(Motion.camera) {
                            budget.choose(choice)
                            picking = false
                        }
                    } close: {
                        withAnimation(Motion.camera) { picking = false }
                    }
                    .transition(.opacity.combined(with: .scale(scale: 1.12)))
                    .zIndex(2)
                } else if !budget.unreadable {
                    reading.position(x: size.width / 2, y: size.height * 0.385 + side / 2 + size.height * 0.115)
                        .modifier(Page(rise: rise, side: self.side) { rise, _ in (CGSize(width: 0, height: -rise * travel), 1 - rise) })
                        // 等设置里的按钮退场了再出来。
                        .transition(.opacity.animation(Motion.camera.delay(0.16)))
                        .present(!away)
                    // 只有一个罐子：今天底下露出的那截，和存放处里的是同一个，跟着手指从一个位置平滑移到另一个位置。
                    // 去设置时跟着存放处一起往左走。
                    jar(in: size)
                        .transition(.asymmetric(insertion: .offset(y: 160), removal: .opacity))
                        .zIndex(1.5)
                    if screen == .editMoney || screen == .editCount {
                        let start = budget.ledger.nextPlanStart(today: budget.today)
                        if let plan = budget.ledger.plan(on: start) {
                            SetupView(skin: skin, boardBottom: 0, draft: .constant(nil), skinDraft: .constant(nil),
                                      editing: .init(plan: plan, part: screen == .editMoney ? .money : .count,
                                                     count: plan.portions(on: start))) { go(.settings) }
                                .transition(sideways(.trailing))
                                .zIndex(1)
                        }
                    }
                }
                if let settling {
                    SettleView(skin: skin, dropped: settling.dropped, days: settling.days, after: settling.after,
                               amount: settling.amount) {
                        withAnimation(.easeOut(duration: 0.25)) {
                            budget.settle()
                            self.settling = nil
                        }
                    }
                    .transition(.opacity)
                    .zIndex(3)
                }
            }
            // 上下拖：今天往上拖出存放处，存放处往下拖回今天，画面跟着手指走，松手看拖了多远、甩得多快决定去留。
            // 在今天的板子上拖是花钱，所以上下只认板子以外开始的；左右只要没按在还能花的一份上就是翻页。
            .modifier(Dragging {
                drag($0, size: size, side: side, travel: travel)
            } ended: {
                endDrag($0, size: size, side: side)
            } broken: {
                // 被系统打断：从当时的位置退回原来的画面。
                paging = false
                if rise.held { move(to: screen) }
                if pan.held { pan.go(to: 0) }
            })
        }
        .ignoresSafeArea(.keyboard)
        .onChange(of: phase) { _, phase in if phase == .active { budget.refresh() } }
        .onReceive(NotificationCenter.default.publisher(for: .NSCalendarDayChanged).receive(on: RunLoop.main)) { _ in
            budget.refresh()
        }
        .onChange(of: budget.today) {
            focus = 0
            checkSettlement()
        }
        .onAppear(perform: checkSettlement)
        .sensoryFeedback(.impact(weight: .medium), trigger: picking) { _, now in now }
        .sensoryFeedback(.impact(flexibility: .soft, intensity: 0.6), trigger: undone)
        // 退到后台时系统可能把读好的照片清掉，回来再读一遍；都还在的话几乎不花时间。
        .task(id: [skin.id.rawValue, "\(scheme)", "\(phase == .background)"] + counts.map(String.init)) {
            if phase != .background { await warmUp() }
        }
        .task(id: picking) { if picking { await warmUpStores() } }
        .task(id: settling == nil && !budget.needsSetup) { await setUpPages() }
        .alert("problem.title", isPresented: $budget.saveFailed) {
            Button("problem.ok") {}
        } message: {
            Text("problem.message")
        }
    }

    /// 在后台把照片读好：先读正在用的皮肤，歇一下再读别的，长按换皮肤时一排卡片才能马上出来。
    private func warmUp() async {
        let mine = skin, counts = counts, scheme = scheme
        await Task.detached(priority: .userInitiated) { Skins.load(mine, counts: counts, scheme: scheme, store: true) }.value
        try? await Task.sleep(for: .seconds(1))
        for id in SkinID.allCases where id != mine.id && !Task.isCancelled {
            await Task.detached(priority: .utility) { Skins.load(Skins.skin(id), counts: [counts[0]], scheme: scheme, store: false) }.value
        }
    }

    /// 卡片一打开，就在后台把每种皮肤的存放处也读好。平时不读，省内存；等点了卡片再读的话，换的那一下会卡住。
    private func warmUpStores() async {
        let count = counts[0], scheme = scheme
        for id in SkinID.allCases where !Task.isCancelled {
            await Task.detached(priority: .userInitiated) { Skins.load(Skins.skin(id), counts: [count], scheme: scheme, store: true) }.value
        }
    }

    /// 刚打开时先只画今天，歇一会儿再摆存放处，再歇一会儿摆设置：不耽误打开，也不和设置流程、零点结算的动画抢时间。
    /// 还没摆好就要用到的，`drag`、`move`、`turn` 会马上摆。
    private func setUpPages() async {
        guard settling == nil, !budget.needsSetup else { return }
        for ready in [$storeReady, $settingsReady] where !ready.wrappedValue {
            repeat { try? await Task.sleep(for: .milliseconds(700)) } while rise.moving && !Task.isCancelled
            if Task.isCancelled { return }
            ready.wrappedValue = true
        }
    }

    // MARK: 几天并排

    private func days(side: CGFloat, in size: CGSize) -> some View {
        let settingUp = budget.needsSetup
        return ForEach(max(0, focus - 1)...(focus + 2), id: \.self) { ahead in
            let day = budget.today + ahead
            DayBoard(skin: skin, day: day, side: side, active: ahead == focus, spendable: spendable(day), draft: draft,
                     longPressed: ahead == 0 ? { pickSkin() } : nil) {
                afterSpending(on: ahead)
            } blocked: {
                refuse()
            }
            .equatable()
            .phaseAnimator([0, -7, 6, -3, 0], trigger: nudges[ahead, default: 0]) { view, x in
                view.offset(x: x)
            } animation: { _ in .spring(duration: 0.14, bounce: 0) }
            .overlay {
                if abs(ahead - focus) == 1 {
                    Button { if !paging { look(towards: ahead) } } label: { Color.clear.contentShape(Rectangle()) }
                        .accessibilityLabel(ahead > focus ? "board.next" : "board.back")
                        .accessibilityIdentifier(ahead > focus ? "next-day" : "previous-day")
                }
            }
            .opacity(settingUp && (ahead > 0 || draft == nil) ? 0 : 1)
            .allowsHitTesting(!settingUp)
            .accessibilityHidden(settingUp)
            .modifier(Berth(ahead: ahead - focus, pan: pan, step: step(side: side, width: size.width),
                            middle: CGPoint(x: size.width / 2, y: size.height * 0.385)))
            .offset(x: settingUp && draft == nil ? size.width : 0)
        }
    }

    /// 相邻两天中心的距离。相邻的一天缩小后只露出约 30 点的边。左右拖时，拖满这么远正好换一天。
    private func step(side: CGFloat, width: CGFloat) -> CGFloat {
        width / 2 + side * 0.33 - 30
    }

    /// 能不能从这里开始左右拖。两边露出的几天和板子上下的空白都算。
    /// 正看着的板子上是花钱的地方，还有剩的时候不算；花完了，上面没什么可花，就和空白一样能左右拖。
    private func canSlide(from start: CGPoint, size: CGSize, side: CGFloat) -> Bool {
        guard screen == .today, !picking, settling == nil, !budget.needsSetup, !budget.unreadable else { return false }
        return !touchesPortion(start, size: size, side: side)
    }

    /// 这一点按在正看着的板子上一份还能花的东西上（橘子的一瓣、一张钞票……）。按在这里拖是花钱；
    /// 板子上的空白、已经花掉的空位、两边露出的几天都不算，从那里左右拖就是翻页。判断和板子自己的一样。
    private func touchesPortion(_ point: CGPoint, size: CGSize, side: CGFloat) -> Bool {
        guard onBoard(point, size: size, side: side) else { return false }
        let scale = Board.side / side
        let local = CGPoint(x: (point.x - (size.width - side) / 2) * scale, y: (point.y - (size.height * 0.385 - side / 2)) * scale)
        let ledger = budget.ledger, day = focusDay
        let count = (ledger.plan(on: day) ?? draft)?.portions(on: day) ?? 0
        guard case .spend? = Touch.target(at: local, on: skin, count: count, spent: ledger.spentIndexes(on: day)) else { return false }
        return true
    }

    /// 这一点在正看着的那块板子上。
    private func onBoard(_ point: CGPoint, size: CGSize, side: CGFloat) -> Bool {
        abs(point.x - size.width / 2) < side / 2 && abs(point.y - size.height * 0.385) < side / 2
    }

    /// 往这个方向能不能真的换一天：往前要等前面的花完（同点明天），往回最多回到今天。过去的日子锁定，不显示。
    private func canMove(forward: Bool) -> Bool {
        guard forward else { return focus > 0 }
        guard let open = budget.ledger.openDay(today: budget.today) else { return false }
        return open > focusDay
    }

    private func spendable(_ day: Day) -> Bool {
        budget.ledger.openDay(today: budget.today) == day
    }

    private func look(towards ahead: Int) {
        goHome?.cancel()
        guard ahead > focus else {
            withAnimation(Motion.camera) { focus = ahead }
            return
        }
        // 前面的没花完，后面的先不能动。镜头留在原处轻晃一下，不跳回今天。
        guard let open = budget.ledger.openDay(today: budget.today), open > focusDay else { return stay() }
        withAnimation(Motion.camera) { focus = open - budget.today }
    }

    private func pickSkin() {
        goHome?.cancel()
        withAnimation(Motion.camera) {
            focus = 0
            picking = true
        }
    }

    /// 镜头离开了今天。
    private var away: Bool { screen != .today }

    /// 能不能从这里开始上下拖。今天的板子上是花钱的地方，不算。
    private func canPull(from start: CGPoint, size: CGSize, side: CGFloat) -> Bool {
        guard !picking, settling == nil, !budget.needsSetup, !budget.unreadable else { return false }
        switch screen {
        case .today:
            let center = size.height * 0.385
            return start.y < center - side / 2 || start.y > center + side / 2
        case .store:
            return true
        case .settings, .editMoney, .editCount:
            return false
        }
    }

    private func drag(_ value: DragGesture.Value, size: CGSize, side: CGFloat, travel: CGFloat) {
        let start = value.startLocation, dx = value.translation.width, dy = value.translation.height
        if !paging && abs(dx) > 8 { paging = true }
        // 一次拖动只走一个方向：先竖着走就是上下，先横着走就是左右看几天。
        if rise.held || !pan.held && abs(dy) > abs(dx) && canPull(from: start, size: size, side: side) {
            if !rise.held {
                goHome?.cancel()
                storeReady = true
            }
            rise.drag(-dy, of: travel, at: value.time)
        } else if pan.held || abs(dx) > abs(dy) && canSlide(from: start, size: size, side: side) {
            pan.drag(-dx, of: step(side: side, width: size.width), ahead: canMove(forward: true) ? 1 : 0.25,
                     back: canMove(forward: false) ? 1 : 0.25, at: value.time)
        }
    }

    private func endDrag(_ value: DragGesture.Value, size: CGSize, side: CGFloat) {
        if paging {
            // 等按钮那边的松手也过去了，再让两边的几天能点。
            Task { @MainActor in
                try? await Task.sleep(for: .milliseconds(350))
                paging = false
            }
        }
        if rise.held {
            return move(to: rise.release(from: screen == .today ? 0 : 1, at: value.time) == 0 ? .today : .store)
        }
        guard pan.held else { return }
        let (way, flung) = pan.release(at: value.time), step = step(side: side, width: size.width)
        // 从板子上开始的，至少要拖开 24 点：按在空位上短于这个，板子会当作点空位放回一份，两件事不能一起发生。
        let brief = onBoard(value.startLocation, size: size, side: side) && abs(value.translation.width) < 24
        guard !brief, abs(way + flung) * step > size.width * 0.25 || abs(way) * step > size.width * 0.4 else { return pan.go(to: 0) }
        // 拖只走一天。中间提前花完的日子也要一天天翻过去，不像点那样直接跳到能花的那天，
        // 否则几天一起跟着手指走到一半，镜头突然多跳一格。往回最多到今天。
        let turn = way + flung > 0 ? 1 : -1
        if canMove(forward: turn > 0) {
            goHome?.cancel()
            withAnimation(Motion.camera) {
                focus += turn
                pan.rebase(by: -CGFloat(turn))
            }
        } else if turn > 0 {
            // 已经在最后一个能去的日子上，就留在这里，橡皮筋弹回原处，不跳回今天。
            stay()
        }
        pan.go(to: 0)
    }

    /// 在今天和存放处之间走一段：松手、被打断、点按钮都走这里，都从镜头现在的位置出发。
    private func move(to next: Screen) {
        goHome?.cancel()
        if next == .store && focus != 0 { withAnimation(Motion.camera) { focus = 0 } }
        storeReady = true
        screen = next
        rise.go(to: next == .store ? 1 : 0)
    }

    private func go(_ next: Screen) {
        if (screen == .today && next == .store) || (screen == .store && next == .today) {
            return move(to: next)
        }
        if (screen == .store && next == .settings) || (screen == .settings && next == .store) {
            return turn(to: next)
        }
        goHome?.cancel()
        withAnimation(Motion.camera) {
            if next == .store { focus = 0 }
            screen = next
        }
    }

    // MARK: 存放处和设置之间

    /// 在存放处和设置之间走一段：点齿轮、点返回、往右拖松手、被打断都走这里，都从镜头现在的位置出发。
    private func turn(to next: Screen) {
        goHome?.cancel()
        settingsReady = true
        screen = next
        side.go(to: next == .settings ? 1 : 0)
    }

    /// 设置页往右拖返回，像系统里的返回手势：先横着往右走才算，设置页跟着手指往右走，存放处从左边跟出来；
    /// 松手看拖了多远、甩得多快决定回存放处还是留在设置。先往别的方向走的这一次就不管了，按钮照常能点。
    private func swipeBack(_ value: DragGesture.Value, width: CGFloat) {
        guard screen == .settings, !picking, !swipeIgnored else { return }
        let dx = value.translation.width
        if !side.held {
            guard dx > abs(value.translation.height) else { return swipeIgnored = true }
            goHome?.cancel()
        }
        side.drag(-dx, of: width, at: value.time)
    }

    private func endSwipe(_ value: DragGesture.Value) {
        swipeIgnored = false
        if side.held { turn(to: side.release(from: 1, at: value.time) == 0 ? .store : .settings) }
    }

    /// 设置和改分法两页之间像镜头左右移：改分法页从右边进出，设置页从左边进出。减弱动态效果时只淡入淡出。
    private func sideways(_ edge: Edge) -> AnyTransition {
        reduceMotion ? .opacity : .move(edge: edge).combined(with: .opacity)
    }

    // MARK: 零点结算

    private struct Settling {
        var dropped: Int
        var days: Int
        var after: Int
        var amount: String
    }

    /// 新一天第一次打开时播结算。这几天什么都没存下，就不播，直接记下。
    private func checkSettlement() {
        guard settling == nil, let pending = budget.unsettled else { return }
        let since = pending.since, dropped = pending.portions
        guard dropped > 0 else { return budget.settle() }
        let ledger = budget.ledger, today = budget.today
        let start = ledger.plan(on: today)?.period(containing: today).start
        let amount = ledger.saved(since: since, before: today).amount
        settling = Settling(dropped: dropped, days: today - since,
                            after: ledger.saved(since: start, before: today).portions,
                            amount: amount.money(ledger.plan(on: today)?.currency ?? "CNY"))
    }

    private func refuse() {
        nudges[0, default: 0] += 1
        if focus != 0 { withAnimation(Motion.camera) { focus = 0 } }
    }

    /// 往后去不了：镜头停在正看着的这一天，它轻轻晃一下。
    private func stay() {
        nudges[focus, default: 0] += 1
    }

    /// 用了后面的日子，停一会儿让人看清缺口，再回到今天。
    private func afterSpending(on ahead: Int) {
        goHome?.cancel()
        guard ahead > 0 else { return }
        goHome = Task {
            try? await Task.sleep(for: .seconds(1.8))
            guard !Task.isCancelled else { return }
            withAnimation(Motion.camera) { focus = 0 }
        }
    }

    /// 回退一份：最近花掉的那份回到原处。它在以后的某天时，镜头先过去，看着它回来，停一会儿再回今天。
    private func undo() {
        guard !paging, let last = budget.lastSpent else { return }
        let ahead = last.day - budget.today, far = ahead != focus
        if far { withAnimation(Motion.camera) { focus = ahead } }
        // 账马上就改，连着点几下也不会算错；只是要换一天时画面晚一点，等镜头快到了那份再回来。
        withAnimation(far ? Motion.portion.delay(0.25) : Motion.portion) { budget.undo() }
        undone += 1
        afterSpending(on: ahead)
    }

    // MARK: 数字

    private var reading: some View {
        let ledger = budget.ledger
        let left = ledger.left(on: focusDay)
        let ink = skin.palette.ink(scheme)
        // 旁白已经在板子上读过份数和金额，这里的字都不再读，只留回退按钮。
        return VStack(spacing: 0) {
            HStack(spacing: 10) {
                // 左边空出和按钮一样宽的地方，数字才在正中间。数字占的宽度固定，从 10 变成 9 时按钮不动。
                Color.clear.frame(width: 48, height: 48)
                Text(left, format: .number)
                    .font(.system(size: 92, weight: .semibold, design: .rounded))
                    .foregroundStyle(ink)
                    .contentTransition(.numericText(value: Double(left)))
                    .frame(width: 124)
                    .accessibilityHidden(true)
                undoButton(ink)
            }
            Text(ledger.leftAmount(on: focusDay).money(ledger.plan(on: focusDay)?.currency ?? "CNY"))
                .font(.system(size: 19, weight: .medium, design: .rounded))
                .foregroundStyle(ink.opacity(0.55))
                .contentTransition(.numericText())
                .accessibilityHidden(true)
            caption
                .font(.system(size: 15, weight: .medium, design: .rounded))
                .foregroundStyle(ink.opacity(0.55))
                .frame(height: 22)
                .padding(.top, 6)
                .accessibilityHidden(true)
        }
        .animation(Motion.portion, value: left)
    }

    /// 数字旁边的回退按钮：点一下，最近花掉的那份放回去，再点再退一份。没有可回退的就不出现，地方照样留着。
    private func undoButton(_ ink: Color) -> some View {
        let shown = budget.lastSpent != nil
        return ZStack {
            if shown {
                // 和罐口一样用点按手势而不用 Button：从这里开始往上拖时，按钮跟着画面一起走，一直在手指底下，
                // Button 会在松手时当成点了一下。
                Image(systemName: "arrow.uturn.backward")
                    .font(.system(size: 18, weight: .semibold))
                    .foregroundStyle(ink.opacity(0.7))
                    .frame(width: 48, height: 48)
                    .background { Circle().fill(ink.opacity(0.07)) }
                    .contentShape(Circle())
                    .onTapGesture(perform: undo)
                    .accessibilityElement(children: .ignore)
                    .accessibilityAddTraits(.isButton)
                    .accessibilityAction { undo() }
                    .accessibilityLabel("undo")
                    .accessibilityIdentifier("undo")
                    .transition(.opacity.combined(with: .scale(scale: 0.6)))
            }
        }
        .frame(width: 48, height: 48)
        .animation(Motion.portion, value: shown)
    }

    @ViewBuilder private var caption: some View {
        let ledger = budget.ledger
        let used = ledger.borrowed(today: budget.today)
        if focus == 1 {
            Text("day.tomorrow")
        } else if focus > 1 {
            Text(focusDay.utcDate, format: Date.FormatStyle(timeZone: .gmt).month().day().weekday())
        } else if used > 0 {
            if ledger.spentIndexes(on: budget.today + 1).count == used {
                Text("borrowed.tomorrow \(used)")
            } else {
                Text("borrowed.later \(used)")
            }
        } else if ledger.left(on: budget.today) == 0, ledger.portions(on: budget.today) > 0 {
            Text("hint.next")
        }
    }

    // MARK: 存放处露出的一截

    /// 存放处的罐子（羊圈、保险柜）。镜头在今天时只在画面底下露出一截，在存放处时停在那一页的空位里，中间按比例走。
    private func jar(in size: CGSize) -> some View {
        let period = budget.ledger.plan(on: budget.today)?.period(containing: budget.today)
        let saved = budget.ledger.saved(since: period?.start, before: budget.today)
        // 点罐口也能进存放处。用点按手势而不用 Button：从罐子上开始拖时，Button 会在松手时再算一次点按，
        // 又调一次 `go(.store)`，打断松手后那段动画；按下时还会变暗。点按手势一拖动就不算了。
        return StoreView(skin: skin, portions: saved.portions)
            .contentShape(Rectangle())
            .onTapGesture { go(.store) }
            .accessibilityElement(children: .ignore)
            .accessibilityAddTraits(.isButton)
            .accessibilityAction { go(.store) }
            .modifier(Haul(rise: rise, side: side, size: size, slot: storeSlot ?? StoreScreen.estimatedSlot(in: size)))
            .allowsHitTesting(screen == .today)
            .accessibilityLabel("store.open")
            .accessibilityIdentifier("store")
            .accessibilityHidden(away)
    }
}

/// 几天并排时每一天的位置：离镜头几格就往旁边挪几格，远一点的小一点、淡一点。
/// 左右拖时只有它跟着镜头重算，板子本身不动。
private struct Berth: ViewModifier {
    /// 是正看着的那天往后第几天。
    var ahead: Int
    var pan: Track
    var step: CGFloat
    var middle: CGPoint

    func body(content: Content) -> some View {
        let place = CGFloat(ahead) - pan.at, near = min(1, abs(place))
        content
            .scaleEffect(1 - 0.34 * near)
            .opacity(1 - 0.2 * near)
            .position(x: middle.x + place * step, y: middle.y)
    }
}

/// 罐子跟着镜头从今天底下走到存放处的空位里。露出的位置随今天往上走，空位随存放处从下面升上来，
/// 两者的差是固定的，所以它的位置和大小都是 `rise` 的一次函数，和两边的画面始终对得上。
private struct Haul: ViewModifier {
    var rise: Track
    var side: Track
    var size: CGSize
    /// 存放处里的空位。
    var slot: CGRect

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func body(content: Content) -> some View {
        // 减弱动态效果时，点按钮进出不移动，直接换位置。
        let at = reduceMotion && !rise.riding ? rise.end : rise.at
        let aside = reduceMotion && !side.riding ? 0 : side.at * size.width
        let peek: CGFloat = 0.86, full = slot.height / StoreView.size.height
        content
            // 罐子里的每一份、玻璃、盖子合成一层来挪，和 `Page` 一样。
            .compositingGroup()
            .scaleEffect(peek + (full - peek) * at)
            .position(x: size.width / 2, y: size.height + 78)
            .transformEffect(CGAffineTransform(translationX: (slot.midX - size.width / 2) * at - aside, y: (slot.midY - 78 - size.height) * at))
            .opacity(reduceMotion ? 1 - side.at : 1)
    }
}
