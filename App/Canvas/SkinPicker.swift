import BiteCore
import BiteSkins
import SwiftUI

/// 换皮肤：长按今天的画面，今天缩成一排卡片，左右滑着挑，点一张就换上。最后一张是「每天随机」。
/// 每张卡片画的都是今天真实的份数和缺口，换了以后份数和金额不变。
struct SkinPicker: View {
    /// 全部可选的样子，按这个顺序排。设置里的小圆按钮也用它。
    static let choices: [SkinChoice] = SkinID.allCases.map { .fixed($0) } + [.daily]

    var current: SkinChoice
    var today: Day
    var count: Int
    var spent: Set<Int>
    /// 屏幕宽度，用来算卡片多大、两边留多少。
    var width: CGFloat
    var choose: (SkinChoice) -> Void
    var close: () -> Void

    @Environment(\.colorScheme) private var scheme
    @State private var position: Int?

    init(current: SkinChoice, today: Day, count: Int, spent: Set<Int>, width: CGFloat,
         choose: @escaping (SkinChoice) -> Void, close: @escaping () -> Void) {
        self.current = current
        self.today = today
        self.count = count
        self.spent = spent
        self.width = width
        self.choose = choose
        self.close = close
        // 一打开就停在现在用的那张上。
        _position = State(initialValue: Self.choices.firstIndex(of: current))
    }

    private var cardWidth: CGFloat { min(width * 0.64, 300) }
    private var palette: Palette { Skins.skin(current.skin(on: today)).palette }
    private var ink: Color { palette.ink(scheme) }

    var body: some View {
        ZStack {
            // 点卡片外面也能关掉。
            Color.clear
                .contentShape(Rectangle())
                .onTapGesture(perform: close)
                .accessibilityHidden(true)
            VStack(spacing: 22) {
                Text("picker.title")
                    .font(.title2.weight(.semibold))
                    .accessibilityAddTraits(.isHeader)
                ScrollView(.horizontal) {
                    LazyHStack(spacing: 16) {
                        ForEach(Self.choices.indices, id: \.self) { index in
                            card(Self.choices[index])
                                .id(index)
                                .scrollTransition(axis: .horizontal) { content, phase in
                                    content
                                        .scaleEffect(phase.isIdentity ? 1 : 0.88)
                                        .opacity(phase.isIdentity ? 1 : 0.6)
                                }
                        }
                    }
                    .scrollTargetLayout()
                }
                .scrollIndicators(.hidden)
                .contentMargins(.horizontal, (width - cardWidth) / 2, for: .scrollContent)
                .scrollTargetBehavior(.viewAligned)
                .scrollPosition(id: $position)
                .frame(height: cardWidth * 1.06 + 44)
                Text("picker.hint")
                    .font(.footnote.weight(.medium))
                    .opacity(0.55)
                Button(action: close) {
                    Text("picker.done")
                        .font(.headline)
                        .foregroundStyle(palette.backdrop(scheme))
                        .frame(width: 200, height: 52)
                        .background { Capsule().fill(ink) }
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("picker-done")
            }
            .foregroundStyle(ink)
            .fontDesign(.rounded)
        }
        .sensoryFeedback(.selection, trigger: position)
    }

    private func card(_ choice: SkinChoice) -> some View {
        let skin = Skins.skin(choice.skin(on: today))
        let chosen = choice == current
        return Button { choose(choice) } label: {
            VStack(spacing: 12) {
                ZStack(alignment: .topTrailing) {
                    RoundedRectangle(cornerRadius: 30, style: .continuous)
                        .fill(skin.palette.backdrop(scheme))
                        .shadow(color: .black.opacity(scheme == .dark ? 0.4 : 0.10), radius: 14, y: 6)
                    Board(skin: skin, count: count, spent: spent, size: cardWidth * 0.86)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                    if choice == .daily {
                        // 每天随机：卡片上画的是今天轮到的那一种，角上标一个随机的记号。
                        Image(systemName: "shuffle")
                            .font(.system(size: 17, weight: .semibold))
                            .foregroundStyle(skin.palette.ink(scheme).opacity(0.6))
                            .padding(18)
                    }
                }
                .frame(width: cardWidth, height: cardWidth * 1.06)
                .overlay {
                    RoundedRectangle(cornerRadius: 30, style: .continuous)
                        .strokeBorder(ink, lineWidth: chosen ? 2.5 : 0)
                }
                Text(choice.name)
                    .font(.headline)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(choice.name)
        .accessibilityAddTraits(chosen ? [.isButton, .isSelected] : .isButton)
        .accessibilityIdentifier("skin-\(choice.tag)")
    }
}

extension SkinChoice {
    /// 给人看的名字。
    var name: LocalizedStringKey {
        switch self {
        case .daily: "skin.daily"
        case .fixed(let id): LocalizedStringKey("skin." + id.rawValue)
        }
    }

    /// 测试和无障碍里用的标识。
    var tag: String {
        switch self {
        case .daily: "daily"
        case .fixed(let id): id.rawValue
        }
    }
}
