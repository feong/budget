import BiteCore
import BiteSkins
import SwiftUI

/// 设置里点进来的标签一页（12-23 Feong：预置几个，但可以自己定）：点一个改名，右边的叉删掉，按住三道杠上下拖换先后，最下面加新的。
/// 删掉以后底下出来一条，十秒里能撤销（12-25）。
/// 今天的画面上那一排照这里的先后摆，常用的挪到前面。
struct TagsView: View {
    var skin: any Skin
    var close: () -> Void

    @Environment(Budget.self) private var budget
    @Environment(\.colorScheme) private var scheme
    @State private var naming: TagNaming.Request?
    /// 正拖着的是哪个，拖开了多远。
    @State private var dragging: (id: String, away: CGFloat)?

    private static let height: CGFloat = 56, gap: CGFloat = 8

    var body: some View {
        let ink = skin.palette.ink(scheme), tags = budget.ledger.tagChoices
        VStack(spacing: 0) {
            HStack {
                Button(action: close) {
                    Image(systemName: "chevron.left")
                        .font(.system(size: 18, weight: .semibold))
                        .frame(width: 48, height: 48)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.steady)
                .accessibilityLabel("setup.back")
                .accessibilityIdentifier("tags-close")
                Spacer()
            }
            .padding(.horizontal, 8)
            Text("settings.tags")
                .font(.title2.weight(.semibold))
                .accessibilityAddTraits(.isHeader)
                .padding(.bottom, 20)
            ScrollView {
                VStack(spacing: Self.gap) {
                    ForEach(Array(tags.enumerated()), id: \.element.id) { index, tag in
                        row(tag, at: index, of: tags.count, ink: ink)
                            .offset(y: shift(of: index, tags: tags))
                            .zIndex(dragging?.id == tag.id ? 1 : 0)
                    }
                    Button { naming = .new(mark: nil) } label: {
                        Label("tag.new", systemImage: "plus")
                            .font(.headline)
                            .frame(maxWidth: .infinity, minHeight: Self.height)
                            .background { RoundedRectangle(cornerRadius: 18, style: .continuous).strokeBorder(ink.opacity(0.14), lineWidth: 1.5) }
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.steady)
                    .accessibilityIdentifier("tags-new")
                    Text("tags.note")
                        .font(.footnote.weight(.medium))
                        .opacity(0.45)
                        .multilineTextAlignment(.center)
                        .padding(.horizontal, 16)
                        .padding(.top, 12)
                }
                .padding(.horizontal, 20)
                // 删掉以后底下那一条不挡住最后一行。
                .padding(.bottom, 110)
            }
            .modifier(SoftTop())
        }
        .overlay(alignment: .bottom) {
            UndoNote(skin: skin, id: "tag") {
                $0.removedTag.map { UndoNote.Words(title: String(localized: "tag.deleted \($0.done)"), ends: $0.ends) }
            } undo: {
                withAnimation(Motion.portion) { budget.undoRemoveTag() }
            }
        }
        .foregroundStyle(ink)
        .fontDesign(.rounded)
        .dynamicTypeSize(...DynamicTypeSize.xxLarge)
        .modifier(TagNaming(request: $naming))
        .sensoryFeedback(.selection, trigger: target(tags))
    }

    private func row(_ tag: SpendTag, at index: Int, of count: Int, ink: Color) -> some View {
        let held = dragging?.id == tag.id
        return HStack(spacing: 0) {
            Text(verbatim: tag.title)
                .font(.headline)
                .lineLimit(1)
                .frame(maxWidth: .infinity, minHeight: Self.height, alignment: .leading)
                .contentShape(Rectangle())
                .onTapGesture { naming = .rename(tag) }
                .accessibilityAddTraits(.isButton)
                .accessibilityHint("tag.rename")
                .accessibilityAction(.default) { naming = .rename(tag) }
                .accessibilityIdentifier("tags-\(tag.id)")
            Button { withAnimation(Motion.portion) { budget.removeTag(tag) } } label: {
                Image(systemName: "xmark")
                    .font(.system(size: 13, weight: .bold))
                    .opacity(0.4)
                    .frame(width: 44, height: Self.height)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.steady)
            .accessibilityLabel(Text("tag.delete \(tag.title)"))
            .accessibilityIdentifier("tags-delete-\(tag.id)")
            Image(systemName: "line.3.horizontal")
                .font(.system(size: 15, weight: .semibold))
                .opacity(0.4)
                .frame(width: 44, height: Self.height)
                .contentShape(Rectangle())
                .highPriorityGesture(drag(tag))
                .accessibilityElement()
                .accessibilityLabel(Text("tag.move \(tag.title)"))
                .accessibilityAdjustableAction { direction in
                    withAnimation(Motion.portion) { budget.moveTag(tag.id, to: direction == .increment ? index - 1 : index + 1) }
                }
                .accessibilityIdentifier("tags-move-\(tag.id)")
        }
        .padding(.leading, 18)
        .padding(.trailing, 4)
        .background {
            // 拿起来的那个要盖得住底下的。
            RoundedRectangle(cornerRadius: 18, style: .continuous)
                .fill(held ? skin.palette.backdrop(scheme) : .clear)
                .overlay { RoundedRectangle(cornerRadius: 18, style: .continuous).fill(skin.palette.plate(scheme, held ? 0.12 : 0.06)) }
                .shadow(color: .black.opacity(held ? 0.15 : 0), radius: 10, y: 4)
        }
    }

    /// 按着三道杠上下拖：它跟着手指，别的让开；松手就停在那里。
    private func drag(_ tag: SpendTag) -> some Gesture {
        DragGesture(minimumDistance: 0, coordinateSpace: .global)
            .onChanged { value in
                withAnimation(Motion.touch) { dragging = (tag.id, value.translation.height) }
            }
            .onEnded { _ in
                let tags = budget.ledger.tagChoices
                withAnimation(Motion.portion) {
                    if let place = target(tags) { budget.moveTag(tag.id, to: place) }
                    dragging = nil
                }
            }
    }

    /// 正拖着的那个这会儿该排第几。没在拖是 nil。
    private func target(_ tags: [SpendTag]) -> Int? {
        guard let dragging, let from = tags.firstIndex(where: { $0.id == dragging.id }) else { return nil }
        return min(max(from + Int((dragging.away / (Self.height + Self.gap)).rounded()), 0), tags.count - 1)
    }

    /// 第 `index` 行这会儿挪开多少：拖着的跟着手指，它经过的让出一格。
    private func shift(of index: Int, tags: [SpendTag]) -> CGFloat {
        guard let dragging, let from = tags.firstIndex(where: { $0.id == dragging.id }), let to = target(tags) else { return 0 }
        if index == from { return dragging.away }
        let step = Self.height + Self.gap
        if index > from && index <= to { return -step }
        if index < from && index >= to { return step }
        return 0
    }
}
