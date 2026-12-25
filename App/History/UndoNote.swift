import BiteCore
import BiteSkins
import SwiftUI

/// 刚做完一步，底下出来一条说一句，十秒里能撤销，过了自己收起来。退款、删标签用它（`Budget.Undoable`）。
struct UndoNote: View {
    /// 说什么，说到什么时候。
    struct Words {
        var title: String
        /// 底下一行小字，没有就只有一行。
        var detail: String?
        var ends: Date
    }

    var skin: any Skin
    /// 标识的前半截：`refund-note`、`refund-undo`。
    var id: String
    /// 现在该说的，没有可撤销的是 nil。写成一问一答：到点时账没变，画面不会自己重算，要在这里再问一次。
    var words: (Budget) -> Words?
    var undo: () -> Void

    @Environment(Budget.self) private var budget
    @Environment(\.colorScheme) private var scheme
    /// 到点了再看一次。
    @State private var check = 0

    var body: some View {
        let _ = check
        // 反过来的颜色：底下的行从它后面滑过去，一眼分得开。
        let ink = skin.palette.ink(scheme), paper = skin.palette.backdrop(scheme), now = words(budget), ends = now?.ends
        ZStack {
            if let now {
                HStack(spacing: 12) {
                    VStack(alignment: .leading, spacing: 3) {
                        Text(verbatim: now.title).font(.headline)
                        if let detail = now.detail { Text(verbatim: detail).font(.subheadline.weight(.medium)).opacity(0.65) }
                    }
                    .lineLimit(2)
                    .minimumScaleFactor(0.8)
                    .accessibilityElement(children: .combine)
                    .accessibilityIdentifier("\(id)-note")
                    Spacer(minLength: 0)
                    Button(action: undo) {
                        Text("picker.undo")
                            .font(.subheadline.weight(.semibold))
                            .padding(.horizontal, 16)
                            .frame(height: 38)
                            .background { Capsule().fill(paper.opacity(0.18)) }
                            .contentShape(Capsule())
                    }
                    .buttonStyle(.steady)
                    .accessibilityIdentifier("\(id)-undo")
                }
                .padding(.leading, 20)
                .padding(.trailing, 14)
                .padding(.vertical, 14)
                .foregroundStyle(paper)
                .background {
                    RoundedRectangle(cornerRadius: 24, style: .continuous)
                        .fill(ink)
                        .shadow(color: .black.opacity(0.18), radius: 16, y: 6)
                }
                .padding(.horizontal, 16)
                .padding(.bottom, 12)
                .transition(.opacity.combined(with: .move(edge: .bottom)))
            }
        }
        .animation(Motion.portion, value: ends)
        // 十秒就收起来，旁白不会自己走到这里，念一遍。
        .onChange(of: ends) {
            if let now { AccessibilityNotification.Announcement([now.title, now.detail].compactMap(\.self).joined(separator: String(localized: "refund.join"))).post() }
        }
        .task(id: ends) {
            guard let ends else { return }
            try? await Task.sleep(for: .seconds(max(0, budget.seconds(until: ends)) + 0.05))
            if !Task.isCancelled { withAnimation(Motion.portion) { check += 1 } }
        }
    }
}
