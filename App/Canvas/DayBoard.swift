import BiteCore
import BiteSkins
import SwiftUI

/// 一天的份额板，加上手指：点一下花一份，滑过几份一次花几份，点空位放回，按住不动打开换皮肤。
/// 钞票不一样：点和往上抽都是花一张，放回只靠数字旁边的回退按钮。
struct DayBoard: View, Equatable {
    var skin: any Skin
    var day: Day
    var side: CGFloat
    /// 屏幕上横着从哪到哪归正看着的这一天，两边剩下的是露出旁边几天的地方（见 `passing`）。
    var lane: ClosedRange<CGFloat>
    var active: Bool
    /// 现在能不能花这一天的。
    var spendable: Bool
    /// 还没有正式的分法时，先按这个画。
    var draft: Plan?
    /// 第一次设置还没走完，份数、皮肤都还在试。
    var settling = false
    /// 盖着（整个的橘子、合上的皮夹……）：还没轮到这一天，或者轮到了、镜头还没过来。变成 false 时打开。
    /// 只管样子：正看着的那天要是还盖着（刚移过来，还没来得及打开），照样能花，一花就打开。
    var closed = false
    /// 新一天开始时，这一天（昨天）剩下的几份收进存放处。
    var stow: Stow? = nil
    /// 整块屏幕的水、草地、天、雪地、海（`Skin.wild`）：几份不在板子上，在里面到处走，整块屏幕都点得到。这里只画锦鲤盖着的荷叶。
    var wild: (any Habitat)? = nil
    /// 按住不动一会儿能不能换皮肤：正看着的那天都能，跟着引导练的时候不能。
    var holds = false
    var longPressed: () -> Void
    var spent: () -> Void
    var blocked: () -> Void

    @Environment(Budget.self) private var budget
    /// 手指按着的几份，按经过的先后排。
    @State private var held: [Int] = []
    @State private var gesture = Gesturing.idle
    @State private var returned = 0
    /// 上一个触点，画布坐标。
    @State private var last = CGPoint.zero
    /// 手指按下时，板子在屏幕上的位置。
    @State private var frame = CGRect.zero
    @State private var touched = false
    /// 正把一份往中心推，或者没往上抽钞票。按住的那份先落回去，这时松手不花。
    @State private var pushedIn = false
    /// 按住不动的计时。手指走远了或者松开了就取消。
    @State private var pressing: Task<Void, Never>? = nil
    /// 手指还在屏幕上。手势被系统打断时不会有松手事件，靠它收尾。
    @GestureState private var touching = false

    /// `blocking`：按在一份上，可这一天现在不能花。松手时没怎么动才算点了一下，告诉画布；拖开了是翻页，什么都不说。
    private enum Gesturing { case idle, collecting, returning(Int), blocking(Int), ignored }

    /// 画布每次重算都会给一套新的回调，样子没变就不用跟着重算。账本变了它自己会知道。
    nonisolated static func == (a: DayBoard, b: DayBoard) -> Bool {
        a.skin.id == b.skin.id && a.day == b.day && a.side == b.side && a.lane == b.lane && a.active == b.active
            && a.spendable == b.spendable && a.draft == b.draft && a.settling == b.settling && a.closed == b.closed && a.stow == b.stow && a.wild === b.wild
            && a.holds == b.holds
    }

    var body: some View {
        let ledger = budget.ledger
        let count = (ledger.plan(on: day) ?? draft)?.portions(on: day) ?? 0, gone = ledger.spentIndexes(on: day)
        GeometryReader { proxy in
            board(count: count, gone: gone)
                // 去存放处、换样子时整页跟着变淡：当成一整张来淡，不然盖子和底下切开的那面各自半透明，盖着的橘子里透出一瓣瓣（12-25）。
                .compositingGroup()
                .contentShape(.interaction, Rectangle().inset(by: active && wild != nil ? -2000 : 0))
                .gesture(touch(count: count, gone: gone, in: proxy), isEnabled: active)
        }
        .frame(width: side, height: side)
        .onChange(of: held) { _, held in if active { wild?.held = Set(held) } }
        .onChange(of: touching) { _, touching in
            guard !touching else { return }
            Task { if !self.touching, !held.isEmpty { finish(.ignored, moved: 0) } }
        }
        .modifier(Taps(held: held.count, gone: gone.count, returned: returned, active: active, ahead: day > budget.today))
        // 水里、草地上点得到的是整块屏幕，旁白框住的还是板子那一块。
        .contentShape(.accessibility, Rectangle())
        .accessibilityElement()
        .accessibilityLabel(name)
        // 提前存下了的一天，剩下的已经抛进存放处，读 0 份。
        .accessibilityValue(reading(left: stow?.gone == true ? 0 : count - gone.count))
        .accessibilityAdjustableAction(adjust)
        .accessibilityActions {
            // 不靠长按也能换皮肤。
            if holds { Button("board.action.skin", action: longPressed) }
        }
        .accessibilityIdentifier(active ? "board" : "board-\(day)")
        // 只读正看着的那天；第一次设置时板子只是个样子，也不读。外面不要再套一层 `accessibilityHidden`：外面写的会盖掉这里的，
        // 原来就是这样，旁边的、屏幕外面的那几天一直读得到（12-25）。
        .accessibilityHidden(!active || settling)
    }

    private func board(count: Int, gone: Set<Int>) -> some View {
        ZStack {
            if settling {
                // 试份数：几份跟着挪、飞进来、飞走；换一种样子试，整块淡过去。没有容器的在整块屏幕里，这里什么都不画。
                ZStack {
                    if wild == nil { TrialBoard(skin: skin, count: count, size: side).id(skin.id).transition(Self.swap) }
                }
                // 设置好了，换成平时的那块：停着时两块一模一样，直接换，看不出来。
                .transition(.identity)
            } else {
                ZStack {
                    Board(skin: skin, count: count, spent: gone, held: pushedIn ? [] : Set(held), size: side, closed: closed, stow: stow,
                          bare: wild != nil)
                        // 份数变了就整块换掉，不让每一瓣各自变形。
                        .id(count)
                        .transition(Self.swap)
                }
                .transition(.identity)
            }
        }
    }

    /// 整块换掉：旧的等新的盖上来再退，中间不会变淡。
    private static let swap = AnyTransition.asymmetric(insertion: .opacity.animation(.easeOut(duration: 0.2)),
                                                       removal: .opacity.animation(.easeOut(duration: 0.12).delay(0.16)))

    /// 旁白怎么叫这块板：今天还剩、明天还剩、12月18日还剩。
    private var name: Text {
        switch day - budget.today {
        case ...0: Text("board.label")
        case 1: Text("board.label.tomorrow")
        default: Text("board.label.day \(Text(day.utcDate, format: Date.FormatStyle(timeZone: .gmt).month().day()))")
        }
    }

    private func reading(left: Int) -> Text {
        let ledger = budget.ledger
        let money = ledger.leftAmount(on: day).money(ledger.plan(on: day)?.currency ?? "CNY")
        return Text("board.value \(left) \(money)")
    }

    private func touch(count: Int, gone: Set<Int>, in proxy: GeometryProxy) -> some Gesture {
        // 用整屏的坐标量手指。从空位上左右拖是翻页，板子跟着手指走，按板子自己的坐标量手指几乎没动，
        // 松手时会当成点了空位，多放回一份。
        DragGesture(minimumDistance: 0, coordinateSpace: .global)
            .updating($touching) { _, touching, _ in touching = true }
            .onChanged { value in
                // 板子在哪只看按下的那一刻。
                if case .idle = gesture { frame = proxy.frame(in: .global) }
                let start = onCanvas(value.startLocation), point = onCanvas(value.location)
                let spots = skin.spots(count: count), reach = skin.reach(count: count)
                switch gesture {
                case .idle:
                    // 点在空白处什么都不发生，碰到还在的就花，碰到空位就放回。
                    if passing(value.startLocation.x) {
                        begin(nil)
                    } else if let wild {
                        begin(animal(in: wild, at: value.startLocation, start, count: count, gone: gone))
                    } else {
                        begin(Touch.target(at: start, on: skin, count: count, spent: gone))
                    }
                    waitForLongPress()
                case .collecting, .returning, .blocking, .ignored: break
                }
                // 手指挪开超过 10 点就不算长按了。
                if hypot(point.x - start.x, point.y - start.y) > 10 { pressing?.cancel() }
                if wild != nil {
                    // 它们到处都是，点一下才花：手指一拖开就放了它，是翻页、进存放处（画布那边也是走开 12 点算拖）。
                    if case .collecting = gesture, hypot(value.translation.width, value.translation.height) >= Track.slack {
                        gesture = .ignored
                        withAnimation(Motion.touch) { held = [] }
                    }
                } else if case .collecting = gesture {
                    slide(from: touched ? last : start, to: point, start: start, spots: spots, reach: reach, gone: gone)
                }
                touched = true
                last = point
            }
            .onEnded { value in
                finish(gesture, moved: hypot(value.translation.width, value.translation.height))
            }
    }

    /// 手指点在整块屏幕的水里、草地上、天上……：点中的鱼、羊、热气球（还没轮到的那天它们也待在那里，点得到）。
    /// 鱼还盖着的话，点荷叶算点它底下的一条。都没点中，水面荡开一圈，草往外倒一圈。
    private func animal(in wild: any Habitat, at point: CGPoint, _ local: CGPoint, count: Int, gone: Set<Int>) -> Touch? {
        if closed, skin.wild == .water {
            let middle = Board.side / 2
            guard hypot(local.x - middle, local.y - middle) < middle * 0.95 else { return nil }
            return (0..<count).first { !gone.contains($0) }.map { .spend($0) }
        }
        if let slot = wild.touch(point, on: day) { return .spend(slot) }
        wild.stir(at: point, on: day)
        return nil
    }

    /// 屏幕上的一点换成画布坐标。
    private func onCanvas(_ point: CGPoint) -> CGPoint {
        let scale = Board.side / max(frame.width, 1)
        return CGPoint(x: (point.x - frame.minX) * scale, y: (point.y - frame.minY) * scale)
    }

    /// 镜头还没停稳、板子正从边上过来，手指按在屏幕边上：这是在露出的那天上连点了两下，只是过来看，不花这一天的。
    /// 停稳了就不管这一条，板子最边上的一份照样点得到。
    private func passing(_ x: CGFloat) -> Bool {
        abs(frame.midX - (lane.lowerBound + lane.upperBound) / 2) > 2 && !lane.contains(x)
    }

    private func begin(_ target: Touch?) {
        // 剩下的已经抛进存放处了（提前存下的今天）：板子上点哪都不算，左右拖照样翻页。
        guard stow?.gone != true else { return gesture = .ignored }
        switch target {
        case .spend(let index) where spendable:
            gesture = .collecting
            withAnimation(Motion.touch) { held = [index] }
        case .putBack(let index): gesture = .returning(index)
        case .spend(let index): gesture = .blocking(index)
        case nil: gesture = .ignored
        }
    }

    /// 按住不动 0.5 秒：抬起的那份落回去，这次触摸作废，打开换皮肤。松手时什么都不花。
    private func waitForLongPress() {
        guard holds else { return }
        pressing?.cancel()
        pressing = Task {
            try? await Task.sleep(for: .seconds(0.5))
            guard !Task.isCancelled, touching else { return }
            gesture = .ignored
            withAnimation(Motion.touch) {
                held = []
                pushedIn = false
            }
            longPressed()
        }
    }

    private func slide(from: CGPoint, to point: CGPoint, start: CGPoint, spots: [CGPoint], reach: CGFloat, gone: Set<Int>) {
        if skin.drawsUp {
            // 钞票一次只抽按住的那张，上面经过的不带走。没往上抽就落回去。
            let back = !Touch.drawsOut(from: start, to: point)
            if back != pushedIn { withAnimation(Motion.touch) { pushedIn = back } }
            return
        }
        // 进了中心，这次就什么都不花，抬起的都落回去。
        if Touch.enters(skin.hub, from: from, to: point) {
            gesture = .ignored
            withAnimation(Motion.portion) { held = [] }
            return
        }
        for index in Touch.passed(from: from, to: point, spots: spots, reach: reach) { collect(index, gone: gone) }
        let inward = held.count == 1 && Touch.pushesIn(from: start, to: point, hub: skin.hub)
        if inward != pushedIn { withAnimation(Motion.touch) { pushedIn = inward } }
    }

    /// 滑进一份就加上它；往回滑到上一份就松开最后那份。
    private func collect(_ near: Int, gone: Set<Int>) {
        guard !gone.contains(near), near != held.last else { return }
        withAnimation(Motion.touch) {
            if held.count > 1, held[held.count - 2] == near {
                held.removeLast()
            } else if !held.contains(near) {
                held.append(near)
            }
        }
    }

    private func finish(_ ending: Gesturing, moved: CGFloat) {
        pressing?.cancel()
        let taken = pushedIn ? [] : held
        gesture = .idle
        touched = false
        withAnimation(Motion.touch) { pushedIn = false }
        switch ending {
        // 往外甩、滑出橘子再松手都算花掉。花错了点空位或者数字旁边的按钮放回。
        case .collecting where !taken.isEmpty:
            withAnimation(Motion.portion) {
                held = []
                if budget.spend(taken.map { Slot(day, $0) }) > 0 { spent() }
            }
        case .returning(let index) where moved < 24:
            returned += 1
            withAnimation(Motion.portion) { budget.putBack(Slot(day, index)) }
            spent()
        case .blocking(let index) where moved < 24:
            wild?.refuse(index, on: day)
            blocked()
        default:
            withAnimation(Motion.touch) { held = [] }
        }
    }

    private func adjust(_ direction: AccessibilityAdjustmentDirection) {
        let ledger = budget.ledger, gone = ledger.spentIndexes(on: day)
        withAnimation(Motion.portion) {
            switch direction {
            case .decrement:
                guard let next = (0..<ledger.portions(on: day)).first(where: { !gone.contains($0) }) else { return }
                if budget.spend([Slot(day, next)]) > 0 { spent() } else { blocked() }
            case .increment:
                if let last = ledger.spent[day]?.max(by: { ($0.value, $0.key) < ($1.value, $1.key) })?.key {
                    budget.putBack(Slot(day, last))
                }
            @unknown default: break
            }
        }
    }
}

/// 手感：按住时轻轻一格，花掉时一下，放回时轻一点。
/// 花的是以后的日子（提前用）时，按住那格和花掉那下都换成重的，不看屏幕也知道在提前用（12-21 Feong）。
private struct Taps: ViewModifier {
    var held: Int
    var gone: Int
    var returned: Int
    var active: Bool
    /// 这块板子是今天以后的日子。
    var ahead: Bool

    func body(content: Content) -> some View {
        content
            .sensoryFeedback(.selection, trigger: held) { old, new in !ahead && new > 0 && new != old }
            .sensoryFeedback(.impact(weight: .medium, intensity: 0.8), trigger: held) { old, new in ahead && new > 0 && new != old }
            .sensoryFeedback(.impact(flexibility: .soft), trigger: gone) { old, new in !ahead && active && new > old }
            .sensoryFeedback(.impact(weight: .heavy), trigger: gone) { old, new in ahead && active && new > old }
            .sensoryFeedback(.impact(flexibility: .soft, intensity: 0.6), trigger: returned)
    }
}
