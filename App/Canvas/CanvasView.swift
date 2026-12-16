import BiteCore
import BiteSkins
import SwiftUI

/// 整个 App 的画布：中间是今天，右边露出明天，下面露出存放处。
struct CanvasView: View {
    @Environment(Budget.self) private var budget
    @Environment(\.colorScheme) private var scheme
    @Environment(\.scenePhase) private var phase

    /// 镜头对着今天往后第几天。
    @State private var focus = 0
    @State private var goHome: Task<Void, Never>?
    /// 今天还没花完就去点明天时，今天的轻轻晃一下。
    @State private var nudge = 0
    /// 设置的最后一步正在试的分法。今天的橘子先按它来画，点"开始"后还是同一个橘子。
    @State private var draft: Plan?
    /// 设置最后一步正在试的皮肤。点"开始"时才记进账本。
    @State private var draftSkin: SkinChoice?
    /// 长按今天的画面后，正在挑皮肤。
    @State private var picking = false

    private var skin: any Skin { Skins.skin((draftSkin ?? budget.ledger.skin).skin(on: budget.today)) }
    private var focusDay: Day { budget.today + focus }

    var body: some View {
        @Bindable var budget = budget
        GeometryReader { proxy in
            let size = proxy.size
            let side = min(size.width * 0.88, size.height * 0.46)
            ZStack {
                skin.palette.backdrop(scheme).ignoresSafeArea()
                if budget.unreadable {
                    Text("problem.unreadable")
                        .font(.system(size: 17, weight: .medium, design: .rounded))
                        .foregroundStyle(skin.palette.ink(scheme))
                        .multilineTextAlignment(.center)
                        .padding(40)
                } else {
                    days(side: side, in: size)
                        // 挑皮肤时，今天的画面缩小退开，让位给一排卡片。
                        .scaleEffect(picking ? 0.82 : 1)
                        .opacity(picking ? 0 : 1)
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
                        // 等设置里的按钮退场了再出来。
                        .transition(.opacity.animation(Motion.camera.delay(0.16)))
                    storePeek(in: size)
                        .transition(.offset(y: 160))
                }
            }
        }
        .ignoresSafeArea(.keyboard)
        .onChange(of: phase) { _, phase in if phase == .active { budget.refresh() } }
        .onReceive(NotificationCenter.default.publisher(for: .NSCalendarDayChanged).receive(on: RunLoop.main)) { _ in
            budget.refresh()
        }
        .onChange(of: budget.today) { focus = 0 }
        .sensoryFeedback(.impact(weight: .medium), trigger: picking) { _, now in now }
        .alert("problem.title", isPresented: $budget.saveFailed) {
            Button("problem.ok") {}
        } message: {
            Text("problem.message")
        }
    }

    // MARK: 几天并排

    private func days(side: CGFloat, in size: CGSize) -> some View {
        let settingUp = budget.needsSetup
        return ForEach(max(0, focus - 1)...(focus + 2), id: \.self) { ahead in
            let place = CGFloat(ahead - focus)
            let day = budget.today + ahead
            DayBoard(skin: skin, day: day, side: side, active: ahead == focus, spendable: spendable(day), draft: draft,
                     longPressed: ahead == 0 ? { pickSkin() } : nil) {
                afterSpending(on: ahead)
            } blocked: {
                refuse()
            }
            .phaseAnimator([0, -7, 6, -3, 0], trigger: ahead == 0 ? nudge : 0) { view, x in
                view.offset(x: x)
            } animation: { _ in .spring(duration: 0.14, bounce: 0) }
            .overlay {
                if abs(ahead - focus) == 1 {
                    Button { look(towards: ahead) } label: { Color.clear.contentShape(Rectangle()) }
                        .accessibilityLabel(ahead > focus ? "board.next" : "board.back")
                        .accessibilityIdentifier(ahead > focus ? "next-day" : "previous-day")
                }
            }
            .scaleEffect(abs(place) < 0.5 ? 1 : 0.66)
            .opacity(abs(place) < 0.5 ? 1 : 0.8)
            .opacity(settingUp && (ahead > 0 || draft == nil) ? 0 : 1)
            .offset(x: settingUp && draft == nil ? size.width : 0)
            .allowsHitTesting(!settingUp)
            .accessibilityHidden(settingUp)
            .position(x: x(of: place, side: side, width: size.width), y: size.height * 0.385)
        }
    }

    /// 相邻的一天缩小后只露出约 30 点的边。
    private func x(of place: CGFloat, side: CGFloat, width: CGFloat) -> CGFloat {
        let neighbour = width / 2 + side * 0.33 - 30
        return width / 2 + place * neighbour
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
        // 今天没花完，后面的先不能动。
        guard let open = budget.ledger.openDay(today: budget.today), open > focusDay else { return refuse() }
        withAnimation(Motion.camera) { focus = open - budget.today }
    }

    private func pickSkin() {
        goHome?.cancel()
        withAnimation(Motion.camera) {
            focus = 0
            picking = true
        }
    }

    private func refuse() {
        nudge += 1
        if focus != 0 { withAnimation(Motion.camera) { focus = 0 } }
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

    // MARK: 数字

    private var reading: some View {
        let ledger = budget.ledger
        let left = ledger.left(on: focusDay)
        let ink = skin.palette.ink(scheme)
        return VStack(spacing: 0) {
            Text(left, format: .number)
                .font(.system(size: 92, weight: .semibold, design: .rounded))
                .foregroundStyle(ink)
                .contentTransition(.numericText(value: Double(left)))
                .accessibilityIdentifier("left")
            Text(ledger.leftAmount(on: focusDay).money(ledger.plan(on: focusDay)?.currency ?? "CNY"))
                .font(.system(size: 19, weight: .medium, design: .rounded))
                .foregroundStyle(ink.opacity(0.55))
                .contentTransition(.numericText())
            caption
                .font(.system(size: 15, weight: .medium, design: .rounded))
                .foregroundStyle(ink.opacity(0.55))
                .frame(height: 22)
                .padding(.top, 6)
        }
        .animation(Motion.portion, value: left)
        .accessibilityHidden(true)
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

    private func storePeek(in size: CGSize) -> some View {
        let period = budget.ledger.plan(on: budget.today)?.period(containing: budget.today)
        let saved = budget.ledger.saved(since: period?.start, before: budget.today)
        return StoreView(skin: skin, portions: saved.portions)
            .scaleEffect(0.86)
            .position(x: size.width / 2, y: size.height + 78)
            .accessibilityHidden(true)
    }
}

private extension Date.FormatStyle {
    init(timeZone: TimeZone) {
        self.init()
        self.timeZone = timeZone
    }
}
