import BiteCore
import BiteSkins
import SwiftUI

/// 换皮肤：长按今天的画面，今天缩成一排卡片，左右滑着挑，像换表盘一样，停在中间的那张就是换上的样子，不用再点。
/// 点旁边露出的那张，它会挪到中间换上。最后一张是「每天随机」。
/// 每张卡片画的都是今天真实的份数和缺口，换了以后份数和金额不变。
///
/// 和设置、改钱数那几页一样是一页：换上以后页面不关，可以接着滑几种比一比。
/// 左上角返回、往右拖返回，回到打开它的地方（今天或设置）。换过以后底下出现「撤销」，回到进来时的样子。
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
    /// 进来时用的样子，撤销回到它。每次打开都是新的一页，所以记的总是这一次进来时的。
    @State private var original: SkinChoice
    /// 往右拖返回时页面走了几成：0 在这里，1 已经拖出屏幕右边。
    @State private var leave = Track()
    /// 这次拖动不算返回：先往别的方向走了，或者是从卡片那一排开始的（那里左右滑是挑卡片）。
    @State private var leaveIgnored = false
    /// 卡片那一排在整屏里的位置。
    @State private var strip: CGRect = .zero

    init(current: SkinChoice, today: Day, count: Int, spent: Set<Int>, width: CGFloat,
         choose: @escaping (SkinChoice) -> Void, close: @escaping () -> Void) {
        self.current = current
        self.today = today
        self.count = count
        self.spent = spent
        self.width = width
        self.choose = choose
        self.close = close
        _original = State(initialValue: current)
    }

    /// 换过了，撤销才有用。
    private var changed: Bool { current != original }

    private var cardWidth: CGFloat { min(width * 0.64, 300) }
    private var palette: Palette { Skins.skin(current.skin(on: today)).palette }
    private var ink: Color { palette.ink(scheme) }

    var body: some View {
        ZStack {
            // 空白处也接得到往右拖返回。
            Color.clear
                .contentShape(Rectangle())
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
                // 按中间量：停在中间的那张就是 `position`。
                .scrollPosition(id: $position, anchor: .center)
                // 手指松开、卡片停稳了，中间那张就换上。滑的路上不换，不然背景一路跟着闪。
                .onScrollPhaseChange { _, phase in if phase == .idle { settle() } }
                // 一打开就停在现在用的那张上。写成初始值时，排在前面的几张会被忽略，停在第一张。
                .onAppear { position = Self.choices.firstIndex(of: current) }
                .frame(height: cardWidth * 1.06 + 44)
                .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { strip = $0 }
                Text("picker.hint")
                    .font(.footnote.weight(.medium))
                    .opacity(0.55)
                // 没换过时不显示，位置先留着，换了以后出现时上面的卡片不会跟着挪。
                Button { undo() } label: {
                    Label("picker.undo", systemImage: "arrow.uturn.backward")
                        .font(.headline)
                        .frame(height: 52)
                        .padding(.horizontal, 26)
                        .background { Capsule().fill(ink.opacity(0.08)) }
                        .contentShape(Capsule())
                }
                .buttonStyle(.plain)
                .opacity(changed ? 1 : 0)
                .allowsHitTesting(changed)
                .accessibilityHidden(!changed)
                .accessibilityIdentifier("picker-undo")
            }
            .foregroundStyle(ink)
            .fontDesign(.rounded)
        }
        // 返回放在左上角，和设置页的同一个位置、同一个样子。
        .overlay(alignment: .topLeading) {
            Button(action: close) {
                Image(systemName: "chevron.left")
                    .font(.system(size: 18, weight: .semibold))
                    .frame(width: 48, height: 48)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .foregroundStyle(ink)
            .padding(.horizontal, 8)
            .accessibilityLabel("settings.close")
            .accessibilityIdentifier("picker-back")
        }
        // 和设置页一样：手指的距离按整屏量，页面跟着手指往右走，松手看拖了多远、甩得多快决定走不走。
        .modifier(Dragging(space: .global) { swipe($0) } ended: { endSwipe($0) } broken: {
            leaveIgnored = false
            if leave.held { leave.go(to: 0) }
        })
        .modifier(Leaving(track: leave, width: width))
        // 每过一张轻轻一下，像转表冠。
        .sensoryFeedback(.selection, trigger: position) { old, _ in old != nil }
    }

    /// 停在中间的那张换上。
    private func settle() {
        guard let position, Self.choices.indices.contains(position) else { return }
        let choice = Self.choices[position]
        if choice != current { choose(choice) }
    }

    /// 点一张（旁白也靠它）：马上换上，页面不关。点的是旁边露出的那张，就把它挪到中间来。
    private func pick(_ choice: SkinChoice) {
        choose(choice)
        if let index = Self.choices.firstIndex(of: choice), index != position {
            withAnimation(Motion.camera) { position = index }
        }
    }

    /// 回到进来时的样子，页面不关。
    private func undo() {
        pick(original)
    }

    /// 往右拖返回，像系统里的返回手势：先横着往右走才算。卡片那一排里左右滑是挑卡片，从那里开始的不算。
    private func swipe(_ value: DragGesture.Value) {
        guard !leaveIgnored else { return }
        if !leave.held {
            guard !strip.contains(value.startLocation), value.translation.width > abs(value.translation.height) else {
                return leaveIgnored = true
            }
        }
        leave.drag(value.translation.width, of: width, at: value.time)
    }

    private func endSwipe(_ value: DragGesture.Value) {
        leaveIgnored = false
        guard leave.held else { return }
        if leave.release(from: 0, at: value.time) == 1 {
            leave.go(to: 1)
            close()
        } else {
            leave.go(to: 0)
        }
    }

    private func card(_ choice: SkinChoice) -> some View {
        let skin = Skins.skin(choice.skin(on: today))
        let chosen = choice == current
        return Button { pick(choice) } label: {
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

/// 往右拖返回时，整页跟着 `track` 往右走。和别的页一样：拖动时每帧变的只有这里，卡片不用重算。
private struct Leaving: ViewModifier {
    var track: Track
    var width: CGFloat

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func body(content: Content) -> some View {
        // 减弱动态效果时，手指拖出来的照常跟手，自己走的只变淡。
        let still = reduceMotion && !track.riding
        content
            .compositingGroup()
            .transformEffect(CGAffineTransform(translationX: still ? 0 : track.at * width, y: 0))
            .opacity(1 - track.at * 0.6)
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
