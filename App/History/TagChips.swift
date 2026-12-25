import BiteCore
import BiteSkins
import SwiftUI

extension SpendTag {
    /// 给人看的名字：自己起的，或者一开始就有的那几个在当前语言里的名字。
    var title: String { name ?? String(localized: String.LocalizationValue("tag." + id)) }
}

extension Ledger {
    /// 一次花钱记的标签叫什么，删掉了的也叫得出来。没记是 nil。
    func title(ofTag id: String?) -> String? {
        id.flatMap { id in allTags.first { $0.id == id }?.title }
    }
}

/// 一个标签，选中的是实心的。用点按手势而不用 Button：从它上面开始拖，照常是拖画面（理由同 `Steady`）。
struct TagChip: View {
    /// nil 是最后面那个加号：新标签。
    var title: String?
    var chosen = false
    var skin: any Skin
    var height: CGFloat = 34
    var id: String
    var tap: () -> Void

    @Environment(\.colorScheme) private var scheme

    var body: some View {
        let ink = skin.palette.ink(scheme)
        Group {
            if let title {
                Text(verbatim: title).padding(.horizontal, height * 0.38)
            } else {
                Image(systemName: "plus").frame(width: height)
            }
        }
        .font(.system(size: height * 0.44, weight: .semibold, design: .rounded))
        .lineLimit(1)
        .foregroundStyle(chosen ? skin.palette.backdrop(scheme) : ink.opacity(0.75))
        .frame(height: height)
        .background { Capsule().fill(chosen ? ink.opacity(0.9) : skin.palette.plate(scheme)) }
        // 按得到的地方比看得见的高一点。
        .contentShape(Rectangle().inset(by: -4))
        .onTapGesture(perform: tap)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(title.map { Text(verbatim: $0) } ?? Text("tag.new"))
        .accessibilityAddTraits(chosen ? [.isButton, .isSelected] : .isButton)
        .accessibilityAction(.default, tap)
        .accessibilityIdentifier(id)
    }
}

/// 今天的画面上「这一次花了 ¥252」底下的一排：点一个就给这一次记上，再点一下拿掉，最后的加号是新标签。放不下就能左右滑。
struct TagBar: View {
    var tags: [SpendTag]
    var chosen: String?
    var skin: any Skin
    var height: CGFloat
    /// 这一排正在左右滑得动的样子：从它上面左右拖就不翻页。
    @Binding var slides: Bool
    var choose: (String) -> Void
    var add: () -> Void

    var body: some View {
        ViewThatFits(in: .horizontal) {
            row.padding(.horizontal, 12)
            ScrollView(.horizontal) { row.padding(.horizontal, 20).frame(maxHeight: .infinity) }
                .scrollIndicators(.hidden)
                .onAppear { slides = true }
                .onDisappear { slides = false }
        }
        .frame(maxWidth: .infinity)
        .frame(height: height + 8)
    }

    private var row: some View {
        HStack(spacing: 8) {
            ForEach(tags) { tag in
                TagChip(title: tag.title, chosen: tag.id == chosen, skin: skin, height: height, id: "tag-\(tag.id)") { choose(tag.id) }
            }
            TagChip(skin: skin, height: height, id: "tag-new", tap: add)
        }
        .fixedSize()
    }
}

/// 一行放不下就换行的排法。间距按一开始就有的那五个加一个加号正好一行放得下来定。
struct Flow: Layout {
    var spacing: CGFloat = 6

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let places = arrange(subviews, width: proposal.width ?? .infinity)
        return CGSize(width: places.map(\.maxX).max() ?? 0, height: places.map(\.maxY).max() ?? 0)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        for (view, place) in zip(subviews, arrange(subviews, width: bounds.width)) {
            view.place(at: CGPoint(x: bounds.minX + place.minX, y: bounds.minY + place.minY), proposal: ProposedViewSize(place.size))
        }
    }

    private func arrange(_ subviews: Subviews, width: CGFloat) -> [CGRect] {
        var x: CGFloat = 0, y: CGFloat = 0, line: CGFloat = 0
        return subviews.map { view in
            let size = view.sizeThatFits(ProposedViewSize(width: width.isFinite ? width : nil, height: nil))
            if x > 0, x + size.width > width {
                x = 0
                y += line + spacing
                line = 0
            }
            defer {
                x += size.width + spacing
                line = max(line, size.height)
            }
            return CGRect(origin: CGPoint(x: x, y: y), size: size)
        }
    }
}

/// 给标签起名字的小窗：加一个新的，或者改名。
struct TagNaming: ViewModifier {
    enum Request: Equatable {
        /// 新标签。`mark` 有的话，加好了马上给这一次花钱记上。
        case new(mark: Purchase?)
        case rename(SpendTag)
    }

    @Binding var request: Request?
    @Environment(Budget.self) private var budget
    @State private var text = ""

    private var renaming: Bool { if case .rename? = request { true } else { false } }

    /// 名字能不能用：空的、已经有别的标签在用的不行。原来照样能点「加上」「改好了」，点了却什么都没变（12-25）。
    private func fits(_ request: Request) -> Bool {
        guard let name = Budget.tagName(text) else { return false }
        return switch request {
        // 给刚花的这一次加的，和已经有的同名也行，就是记上那一个。
        case .new(.some): true
        case .new: !budget.ledger.tagChoices.contains { $0.title == name }
        case .rename(let tag): !budget.ledger.tagChoices.contains { $0.title == name && $0.id != tag.id }
        }
    }

    func body(content: Content) -> some View {
        content
            .alert(renaming ? "tag.rename" : "tag.new", isPresented: Binding { request != nil } set: { if !$0 { request = nil } }, presenting: request) { request in
                TextField("tag.name", text: $text)
                    .accessibilityIdentifier("tag-name")
                Button("tag.cancel", role: .cancel) {}
                Button(renaming ? "settings.save" : "tag.add") { finish(request) }
                    .disabled(!fits(request))
            } message: { request in
                // 按钮为什么是灰的，一开始就写明：弹出来以后这行字就不会再变了。
                if case .new(.some) = request { Text("tag.length") } else { Text("tag.rules") }
            }
            .onChange(of: request) { _, request in
                guard let request else { return }
                text = if case .rename(let tag) = request { tag.title } else { "" }
            }
    }

    private func finish(_ request: Request) {
        withAnimation(Motion.portion) {
            switch request {
            case .new(let purchase):
                guard let id = budget.addTag(named: text) else { return }
                if let purchase { budget.mark(purchase, as: id) }
            case .rename(let tag):
                budget.renameTag(tag, to: text)
            }
        }
    }
}
