import BiteCore
import BiteSkins
import SwiftUI

/// 一天的份额板，加上手指：点一下花一份，滑过几份一次花几份，点空位放回。
struct DayBoard: View {
    var skin: any Skin
    var day: Day
    var side: CGFloat
    var active: Bool
    /// 现在能不能花这一天的。
    var spendable: Bool
    /// 还没有正式的分法时，先按这个画。
    var draft: Plan?
    var spent: () -> Void
    var blocked: () -> Void

    @Environment(Budget.self) private var budget
    /// 手指按着的几份，按经过的先后排。
    @State private var held: [Int] = []
    @State private var gesture = Gesturing.idle
    @State private var returned = 0

    private enum Gesturing { case idle, collecting, returning(Int), ignored }

    var body: some View {
        let ledger = budget.ledger
        let count = (ledger.plan(on: day) ?? draft)?.portions(on: day) ?? 0, gone = ledger.spentIndexes(on: day)
        let money = ledger.leftAmount(on: day).money(ledger.plan(on: day)?.currency ?? "CNY")
        ZStack {
            Board(skin: skin, count: count, spent: gone, held: Set(held), size: side)
                // 份数变了就整块换掉，不让每一瓣各自变形。旧的等新的盖上来再退，中间不会变淡。
                .id(count)
                .transition(.asymmetric(insertion: .opacity.animation(.easeOut(duration: 0.2)),
                                        removal: .opacity.animation(.easeOut(duration: 0.12).delay(0.16))))
        }
            .contentShape(Rectangle())
            .gesture(touch(count: count, gone: gone), isEnabled: active)
            .sensoryFeedback(.selection, trigger: held.count) { old, new in new > 0 && new != old }
            .sensoryFeedback(.impact(flexibility: .soft), trigger: gone.count) { old, new in active && new > old }
            .sensoryFeedback(.impact(flexibility: .soft, intensity: 0.6), trigger: returned)
            .accessibilityElement()
            .accessibilityLabel("board.label")
            .accessibilityValue("board.value \(count - gone.count) \(money)")
            .accessibilityAdjustableAction(adjust)
            .accessibilityIdentifier(active ? "board" : "board-\(day)")
            .accessibilityHidden(!active)
    }

    private func touch(count: Int, gone: Set<Int>) -> some Gesture {
        let spots = skin.spots(count: count), reach = skin.reach(count: count)
        func board(_ point: CGPoint) -> CGPoint {
            CGPoint(x: point.x * Board.side / side, y: point.y * Board.side / side)
        }
        return DragGesture(minimumDistance: 0)
            .onChanged { value in
                let point = board(value.location)
                switch gesture {
                case .idle:
                    switch Touch.target(at: point, spots: spots, spent: gone, reach: reach) {
                    case .spend(let index) where spendable:
                        gesture = .collecting
                        withAnimation(Motion.touch) { held = [index] }
                    case .putBack(let index): gesture = .returning(index)
                    case .spend:
                        gesture = .ignored
                        blocked()
                    case nil: gesture = .ignored
                    }
                case .collecting: collect(point, spots: spots, gone: gone)
                case .returning, .ignored: break
                }
            }
            .onEnded { value in
                let moved = hypot(value.translation.width, value.translation.height)
                let inside = CGRect(x: 0, y: 0, width: side, height: side).insetBy(dx: -40, dy: -40).contains(value.location)
                finish(gesture, confirmed: inside, moved: moved)
            }
    }

    /// 滑进一份就加上它；往回滑到上一份就松开最后那份。
    private func collect(_ point: CGPoint, spots: [CGPoint], gone: Set<Int>) {
        let near = spots.indices.min { a, b in
            hypot(spots[a].x - point.x, spots[a].y - point.y) < hypot(spots[b].x - point.x, spots[b].y - point.y)
        }
        guard let near, !gone.contains(near), near != held.last else { return }
        withAnimation(Motion.touch) {
            if held.count > 1, held[held.count - 2] == near {
                held.removeLast()
            } else if !held.contains(near) {
                held.append(near)
            }
        }
    }

    private func finish(_ ending: Gesturing, confirmed: Bool, moved: CGFloat) {
        let taken = held
        gesture = .idle
        switch ending {
        // 手指滑到外面再松开就算取消。
        case .collecting where confirmed:
            withAnimation(Motion.portion) {
                held = []
                if budget.spend(taken.map { Slot(day, $0) }) > 0 { spent() }
            }
        case .returning(let index) where confirmed && moved < 24:
            returned += 1
            withAnimation(Motion.portion) { budget.putBack(Slot(day, index)) }
            spent()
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
