import BiteCore
import BiteSkins
import SwiftUI

/// 换皮肤：长按今天的画面，今天缩成一排卡片，左右滑着挑，像换表盘一样，停在中间的那张就是换上的样子，不用再点。
/// 点旁边露出的那张，它会挪到中间换上。最后一张是「每天随机」。
/// 每张卡片画的都是今天真实的份数和缺口，换了以后份数和金额不变。
/// 卡片一次只看得到一张多一点，十几种要滑很久才知道都有什么：底下把全部的样子排成两排小圆按钮，点哪个，卡片就挪到哪张（12-25）。
///
/// 和设置、改钱数那几页一样是一页：换上以后页面不关，可以接着滑几种比一比。
/// 左上角返回、往右拖返回，回到打开它的地方（今天或设置）。进出、跟手由画布的 `stage` 管，和改钱数那一页一样，
/// 拖动时打开它的那一页跟着从后面出来。换过以后底下出现「撤销」，回到进来时的样子。
struct SkinPicker: View {
    /// 全部可选的样子，按这个顺序排。小圆按钮（`SkinChips`）也用它。
    static let choices: [SkinChoice] = SkinID.allCases.map { .fixed($0) } + [.daily]
    /// 卡片上离 `current` 那张从近到远的皮肤，不算它自己。一打开看得到的先是挨着的，照片也从它们读起。
    static func nearest(to current: SkinChoice) -> [SkinID] {
        let here = choices.firstIndex(of: current) ?? 0
        return choices.indices.sorted { abs($0 - here) < abs($1 - here) }.compactMap { index in
            guard index != here, case .fixed(let id) = choices[index] else { return nil }
            return id
        }
    }

    var current: SkinChoice
    var today: Day
    var count: Int
    var spent: Set<Int>
    /// 屏幕宽度，用来算卡片多大、两边留多少。
    var width: CGFloat
    var choose: (SkinChoice) -> Void
    var close: () -> Void
    /// 画布上进出这一页的镜头线（1 是停在这一页）。只用来在页面一动时藏起左边露出的卡片。
    var stage: Track
    /// 往右拖返回交给画布：它同时挪这一页和后面打开它的那一页。带上卡片那一排在整屏里的位置，从那里开始的拖动不算。
    var swipe: (DragGesture.Value, CGRect) -> Void
    var ended: (DragGesture.Value) -> Void
    var broken: () -> Void

    @Environment(\.colorScheme) private var scheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var position: Int?
    /// 进来时用的样子，撤销回到它。每次打开都是新的一页，所以记的总是这一次进来时的。
    @State private var original: SkinChoice
    /// 卡片那一排在整屏里的位置。那里左右滑是挑卡片，不是返回。
    @State private var strip: CGRect = .zero

    init(current: SkinChoice, today: Day, count: Int, spent: Set<Int>, width: CGFloat,
         choose: @escaping (SkinChoice) -> Void, close: @escaping () -> Void, stage: Track,
         swipe: @escaping (DragGesture.Value, CGRect) -> Void, ended: @escaping (DragGesture.Value) -> Void,
         broken: @escaping () -> Void) {
        self.current = current
        self.today = today
        self.count = count
        self.spent = spent
        self.width = width
        self.choose = choose
        self.close = close
        self.stage = stage
        self.swipe = swipe
        self.ended = ended
        self.broken = broken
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
                                // 左边露出的一截是被这一排的边裁出来的，页面一往右走就看得出断口：页面一动就很快藏起来。
                                .modifier(Peeking(stage: stage, left: index < (position ?? 0)))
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
                // 圈跟着停在中间的卡片走，滑的时候看得出滑到第几种了。
                SkinChips(palette: palette, chosen: position.map { Self.choices[$0] } ?? current, id: "chip") { pick($0) }
                Text("picker.hint")
                    .font(.footnote.weight(.medium))
                    .opacity(0.55)
                    .multilineTextAlignment(.center)
                    .padding(.horizontal, 32)
                // 没换过时不画，位置先留着，换了以后出现时上面的卡片不会跟着挪。
                // 不用透明藏着（12-19）：藏着的按钮在 iOS 27 上测试还找得到，和今天画面上的回退按钮一样不画。
                ZStack {
                    if changed {
                        Button { undo() } label: {
                            Label("picker.undo", systemImage: "arrow.uturn.backward")
                                .font(.headline)
                                .frame(height: 52)
                                .padding(.horizontal, 26)
                                .background { Capsule().fill(palette.plate(scheme, 0.08)) }
                                .contentShape(Capsule())
                        }
                        .buttonStyle(.steady)
                        .accessibilityIdentifier("picker-undo")
                        .transition(.opacity)
                    }
                }
                .frame(height: 52)
            }
            .foregroundStyle(ink)
            .fontDesign(.rounded)
            // 字再大，卡片底下的名字就放不下了（12-25：原来只有这一页没管，最大的字号时名字被切掉）。
            .dynamicTypeSize(...DynamicTypeSize.xxLarge)
        }
        // 返回放在左上角，和设置页的同一个位置、同一个样子。
        .overlay(alignment: .topLeading) {
            Button(action: close) {
                Image(systemName: "chevron.left")
                    .font(.system(size: 18, weight: .semibold))
                    .frame(width: 48, height: 48)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.steady)
            .foregroundStyle(ink)
            .padding(.horizontal, 8)
            .accessibilityLabel("settings.close")
            .accessibilityIdentifier("picker-back")
        }
        // 和设置页一样：手指的距离按整屏量，页面跟着手指往右走，松手看拖了多远、甩得多快决定走不走。
        .contentShape(Rectangle())
        .modifier(Dragging(space: .global, changed: { swipe($0, strip) }, ended: ended, broken: broken))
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
    /// 点底下的小圆按钮可能要一口气滑过十几张，减弱动态效果时直接换到那张。
    private func pick(_ choice: SkinChoice) {
        choose(choice)
        if let index = Self.choices.firstIndex(of: choice), index != position {
            withAnimation(reduceMotion ? nil : Motion.camera) { position = index }
        }
    }

    /// 回到进来时的样子，页面不关。
    private func undo() {
        pick(original)
    }

    private func card(_ choice: SkinChoice) -> some View {
        let skin = Skins.skin(choice.skin(on: today))
        let chosen = choice == current
        return Button { pick(choice) } label: {
            VStack(spacing: 12) {
                ZStack(alignment: .topTrailing) {
                    Backdrop(skin: skin)
                        .clipShape(RoundedRectangle(cornerRadius: 30, style: .continuous))
                        .background {
                            RoundedRectangle(cornerRadius: 30, style: .continuous)
                                .fill(skin.palette.backdrop(scheme))
                                .shadow(color: .black.opacity(scheme == .dark ? 0.4 : 0.10), radius: 14, y: 6)
                        }
                    // 今天花完了，照今天的样子画就是一张张空盘子、空钱包，看不出哪个好看：花完了就画满的。
                    Board(skin: skin, count: count, spent: spent.count >= count ? [] : spent, size: cardWidth * 0.86)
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
        .buttonStyle(.steady)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(choice.name)
        .accessibilityAddTraits(chosen ? [.isButton, .isSelected] : .isButton)
        .accessibilityIdentifier("skin-\(choice.tag)")
    }
}

/// 中间那张左边的卡片：页面停在这里时照常露出一截，页面一动（往右拖返回、点返回、刚推进来）就很快淡掉，停稳了再淡回来。
/// 只读 `stage`，拖动时卡片本身不用重算。
private struct Peeking: ViewModifier {
    var stage: Track
    var left: Bool

    func body(content: Content) -> some View {
        let hidden = left && stage.at < 0.999
        content
            .opacity(hidden ? 0 : 1)
            .animation(.easeOut(duration: hidden ? 0.08 : 0.2), value: hidden)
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
