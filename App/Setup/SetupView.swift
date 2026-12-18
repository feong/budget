import BiteCore
import BiteSkins
import SwiftUI

/// 第一次打开：每月能花多少钱，几号发，每天分成几份，挑一个样子。
/// 从设置里进来改的时候也用它：先填好现在的，只走要改的那几步，最后一步存下。
struct SetupView: View {
    var skin: any Skin
    /// 今天的份额板底边在哪里。最后一步的按钮排在它下面，板本身由画布来画。
    var boardBottom: CGFloat
    /// 正在试的分法，走到"分成几份"才有。
    @Binding var draft: Plan?
    /// 正在试的皮肤。今天的画面跟着它换，点"开始"时才记进账本。
    @Binding var skinDraft: SkinChoice?
    /// 从设置里进来时，传进现在用的分法和要改哪一部分。nil 表示第一次设置。
    var editing: Editing?
    /// 从设置里进来时，返回或存下以后回到设置。
    var close: (() -> Void)?

    @Environment(Budget.self) private var budget
    @Environment(\.colorScheme) private var scheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    struct Editing {
        /// 每天的钱（工资、发薪日），或者每天分成几份。
        enum Part { case money, count }
        var plan: Plan
        var part: Part
        /// 现在每天几份。
        var count: Int
    }

    private enum Step: Int { case money, payday, count, skin }

    /// 走到哪一步。nil 是还没动过，停在第一步。
    @State private var step: Step?
    @State private var forward = true
    /// 每月能花的钱，只填这一个数：房租等固定开支已经减掉了。
    @State private var amount: String
    @State private var payday: Int?
    @State private var count: Int
    /// 用哪种货币记。第一次设置默认按手机地区，可以在第一步换；从设置里进来时沿用现在的。
    @State private var currency: String
    @State private var pickingCurrency = false
    @FocusState private var typing: Bool

    init(skin: any Skin, boardBottom: CGFloat, draft: Binding<Plan?>, skinDraft: Binding<SkinChoice?>,
         editing: Editing? = nil, close: (() -> Void)? = nil) {
        self.skin = skin
        self.boardBottom = boardBottom
        _draft = draft
        _skinDraft = skinDraft
        self.editing = editing
        self.close = close
        // 从设置里进来时先填上现在的。一开始就填好，页面滑进来时才是完整的，不会半路才冒出来。
        let plan = editing?.plan
        // 以前的分法可能还分开记着收入和先留出来的，这里填的是两者相减、真正拿来分的那个数。
        _amount = State(initialValue: plan.map { Self.digits($0.spendable) } ?? "")
        _payday = State(initialValue: plan?.payday)
        _count = State(initialValue: editing.map { min(max($0.count, Plan.portionRange.lowerBound), Plan.portionRange.upperBound) } ?? 6)
        _currency = State(initialValue: plan?.currency ?? CurrencyPicker.regional)
    }

    private var ink: Color { skin.palette.ink(scheme) }

    private var spendable: Decimal { Decimal(string: amount) ?? 0 }

    /// 这次要走的几步。
    private var steps: [Step] {
        switch editing?.part {
        case nil: [.money, .payday, .count, .skin]
        case .money: [.money, .payday]
        case .count: [.count]
        }
    }
    private var current: Step { step ?? steps[0] }

    /// 新分法从哪天起用：今天没动过（第一次设置也是）就是今天，否则是最后一个动过的日子的第二天。
    private var start: Day { budget.ledger.nextPlanStart(today: budget.today) }

    private var plan: Plan? {
        guard let payday, Plan.canSplit(spendable: spendable) else { return nil }
        // 只填一个数，就当它是全部收入，不再另外留。
        return Plan(from: start, income: spendable, reserved: 0, payday: payday, split: .count(count), currency: currency)
    }

    var body: some View {
        ZStack(alignment: .topLeading) {
            Group {
                switch current {
                case .money: money
                case .payday: paydayPicker
                case .count: countPicker
                case .skin: skinPicker
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
            .transition(slide)

            if current != steps[0] || editing != nil {
                Button {
                    if let before = steps.last(where: { $0.rawValue < current.rawValue }) { go(to: before) } else { close?() }
                } label: {
                    Image(systemName: "chevron.left")
                        .font(.system(size: 18, weight: .semibold))
                        .frame(width: 48, height: 48)
                        .contentShape(Rectangle())
                }
                .accessibilityLabel("setup.back")
                .padding(.leading, 8)
            }
        }
        .foregroundStyle(ink)
        .fontDesign(.rounded)
        .dynamicTypeSize(...DynamicTypeSize.xxLarge)
    }

    private static func digits(_ amount: Decimal) -> String {
        String(NSDecimalNumber(decimal: amount).int64Value)
    }

    private var slide: AnyTransition {
        guard !reduceMotion else { return .opacity }
        let (from, to): (Edge, Edge) = forward ? (.trailing, .leading) : (.leading, .trailing)
        return .asymmetric(insertion: .move(edge: from).combined(with: .opacity), removal: .move(edge: to).combined(with: .opacity))
    }

    private func go(to next: Step) {
        typing = false
        forward = next.rawValue > current.rawValue
        // 先让方向生效，再换页，离开的那一页才会往对的方向走。
        Task { withAnimation(Motion.camera) {
            step = next
            draft = next.rawValue >= Step.count.rawValue ? plan : nil
        } }
    }

    // MARK: 每月能花多少钱

    private var money: some View {
        VStack(spacing: 24) {
            VStack(spacing: 8) {
                title("setup.money.title")
                Text("setup.money.hint")
                    .font(.subheadline.weight(.medium))
                    .opacity(0.6)
                    .multilineTextAlignment(.center)
                    .padding(.horizontal, 32)
            }
            VStack(spacing: 0) {
                amountField(size: 52)
                // 第一次设置时在这里换货币。从设置里进来时，货币在设置里单独一行。
                if editing == nil { currencyButton }
            }
            next("setup.next", enabled: Plan.canSplit(spendable: spendable)) { go(to: .payday) }
        }
        .padding(.top, 56)
        .onAppear { typing = true }
        .sheet(isPresented: $pickingCurrency, onDismiss: { if amount.isEmpty { typing = true } }) {
            CurrencyPicker(selected: currency) { currency = $0 }
        }
    }

    private var currencyButton: some View {
        Button {
            typing = false
            pickingCurrency = true
        } label: {
            HStack(spacing: 4) {
                Text("setup.currency \(CurrencyPicker.name(currency))")
                Image(systemName: "chevron.down").font(.system(size: 11, weight: .semibold))
            }
            .font(.subheadline.weight(.medium))
            .opacity(0.6)
            .frame(minHeight: 44)
            .padding(.horizontal, 16)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("setup-currency")
    }

    private func amountField(size: CGFloat) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 4) {
            Text(verbatim: symbol).font(.system(size: size * 0.6, weight: .semibold, design: .rounded)).opacity(0.5)
            TextField("", text: $amount, prompt: Text(verbatim: "0").foregroundStyle(ink.opacity(0.25)))
                .font(.system(size: size, weight: .semibold, design: .rounded))
                .keyboardType(.numberPad)
                .focused($typing)
                .fixedSize()
                .tint(skin.palette.accent)
                .accessibilityLabel("setup.money.title")
                .accessibilityIdentifier("amount")
                .onChange(of: amount) { _, value in
                    let digits = value.compactMap(\.wholeNumberValue).map(String.init).joined()
                    let clean = String(digits.drop { $0 == "0" }.prefix(9))
                    if clean != value { amount = clean }
                }
        }
        .padding(.horizontal, 24)
        .frame(minWidth: 200, minHeight: 48)
        .contentShape(Rectangle())
        .onTapGesture { typing = true }
    }

    private var symbol: String { CurrencyPicker.symbol(currency) }

    // MARK: 几号发薪

    private var paydayPicker: some View {
        VStack(spacing: 28) {
            title("setup.payday.title")
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 0), count: 7), spacing: 4) {
                ForEach(1...31, id: \.self) { day in
                    Button { withAnimation(Motion.touch) { payday = day } } label: {
                        Text(day, format: .number)
                            .font(.system(size: 19, weight: .medium, design: .rounded))
                            .foregroundStyle(payday == day ? skin.palette.backdrop(scheme) : ink)
                            .frame(maxWidth: .infinity, minHeight: 46)
                            .background { Circle().fill(payday == day ? ink : .clear) }
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityAddTraits(payday == day ? .isSelected : [])
                    .accessibilityIdentifier("payday-\(day)")
                }
            }
            .padding(.horizontal, 20)
            Text("setup.payday.short")
                .font(.footnote.weight(.medium))
                .opacity((payday ?? 0) > 28 ? 0.6 : 0)
                .accessibilityHidden((payday ?? 0) <= 28)
            VStack(spacing: 14) {
                // 挑好发薪日，每天的预算就定了。从设置里改时份数不变，顺便写出一份变成多少。
                if let plan {
                    if editing != nil {
                        summary(plan)
                    } else {
                        Text("setup.daily \(plan.dailyAmount(on: start).about(currency))")
                            .font(.title3.weight(.semibold))
                            .contentTransition(.numericText())
                            .accessibilityIdentifier("summary")
                    }
                } else {
                    Text(verbatim: " ").font(.title3)
                }
                if editing != nil { effective }
                if let plan, editing != nil {
                    next("settings.save", enabled: true) { save(plan) }
                } else {
                    next("setup.next", enabled: payday != nil) { go(to: .count) }
                }
            }
        }
        .padding(.top, 56)
        .sensoryFeedback(.selection, trigger: payday)
    }

    // MARK: 每天分成几份

    private var countPicker: some View {
        ZStack(alignment: .top) {
            title("setup.count.title").padding(.top, 56)
            if let plan {
                VStack(spacing: 14) {
                    // 第一次设置时，上面画布里的今天就是预览。从设置里改时画布不在，自己画一块小的。
                    if editing != nil {
                        Board(skin: skin, count: count, spent: [], size: 180)
                            .id(count)
                            .transition(.opacity)
                            .padding(.bottom, 8)
                            .accessibilityHidden(true)
                    }
                    summary(plan)
                    HStack(spacing: 2) {
                        ForEach(Array(Plan.portionRange), id: \.self) { value in
                            Button { withAnimation(Motion.portion) {
                                count = value
                                draft = self.plan
                            } } label: {
                                Text(value, format: .number)
                                    .font(.system(size: 19, weight: .semibold, design: .rounded))
                                    .foregroundStyle(count == value ? skin.palette.backdrop(scheme) : ink)
                                    .frame(maxWidth: .infinity, minHeight: 46)
                                    .background { Circle().fill(count == value ? ink : .clear) }
                                    .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                            .accessibilityLabel("setup.count.choice \(value)")
                            .accessibilityAddTraits(count == value ? .isSelected : [])
                            .accessibilityIdentifier("count-\(value)")
                        }
                    }
                    .padding(.horizontal, 16)
                    if editing != nil {
                        effective
                        next("settings.save", enabled: true) { save(plan) }
                            .padding(.top, 6)
                    } else {
                        Text("setup.count.hint")
                            .font(.footnote.weight(.medium))
                            .opacity(0.45)
                            .multilineTextAlignment(.center)
                            .padding(.horizontal, 32)
                        next("setup.next", enabled: true) { go(to: .skin) }
                    }
                }
                .frame(maxWidth: .infinity)
                .padding(.top, editing == nil ? boardBottom + 20 : 116)
            }
        }
        .sensoryFeedback(.selection, trigger: count)
    }

    /// 每天约多少钱，分成几份，一份多少。
    private func summary(_ plan: Plan) -> some View {
        Text("setup.count.summary \(plan.dailyAmount(on: start).about(currency)) \(count) \(plan.portion(on: start).money(currency))")
            .font(.subheadline.weight(.medium))
            .opacity(0.6)
            .contentTransition(.numericText())
            .accessibilityIdentifier("summary")
    }

    private var effective: some View {
        Group {
            if start == budget.today {
                Text("settings.from.today")
            } else {
                Text("settings.from \(Text(start.utcDate, format: Date.FormatStyle(timeZone: .gmt).month().day()))")
            }
        }
        .font(.footnote.weight(.medium))
        .opacity(0.55)
        .multilineTextAlignment(.center)
        .padding(.horizontal, 32)
        .accessibilityIdentifier("effective")
    }

    private func save(_ plan: Plan) {
        withAnimation(Motion.camera) { budget.adopt(plan) }
        close?()
    }

    // MARK: 挑一个样子

    /// 画布上的今天就是预览：点哪个圆，上面的板就换成哪种。
    private var skinPicker: some View {
        ZStack(alignment: .top) {
            title("setup.skin.title").padding(.top, 56)
            if let plan {
                let chosen = skinDraft ?? budget.ledger.skin
                VStack(spacing: 14) {
                    HStack(spacing: 6) {
                        ForEach(SkinPicker.choices, id: \.self) { choice in
                            Button { withAnimation(Motion.portion) { skinDraft = choice } } label: {
                                chip(choice)
                                    .frame(width: 44, height: 44)
                                    .background { Circle().fill(ink.opacity(chosen == choice ? 0.14 : 0.05)) }
                                    .overlay { Circle().strokeBorder(ink, lineWidth: chosen == choice ? 2 : 0) }
                                    .contentShape(Circle())
                            }
                            .buttonStyle(.plain)
                            .accessibilityLabel(choice.name)
                            .accessibilityAddTraits(chosen == choice ? .isSelected : [])
                            .accessibilityIdentifier("skin-\(choice.tag)")
                        }
                    }
                    Text(chosen.name)
                        .font(.subheadline.weight(.medium))
                        .opacity(0.6)
                    Text("setup.skin.hint")
                        .font(.footnote.weight(.medium))
                        .opacity(0.45)
                        .multilineTextAlignment(.center)
                        .padding(.horizontal, 32)
                    next("setup.start", enabled: true) {
                        withAnimation(Motion.camera) {
                            if let choice = skinDraft { budget.choose(choice) }
                            budget.adopt(plan)
                            skinDraft = nil
                        }
                    }
                    .padding(.top, 6)
                }
                .frame(maxWidth: .infinity)
                .padding(.top, boardBottom + 24)
            }
        }
        .sensoryFeedback(.selection, trigger: skinDraft)
    }

    @ViewBuilder private func chip(_ choice: SkinChoice) -> some View {
        switch choice {
        case .fixed(let id): TokenView(skin: Skins.skin(id), size: 28)
        case .daily: Image(systemName: "shuffle").font(.system(size: 16, weight: .semibold))
        }
    }

    // MARK: 共用

    private func title(_ key: LocalizedStringKey) -> some View {
        Text(key)
            .font(.title2.weight(.semibold))
            .multilineTextAlignment(.center)
            .padding(.horizontal, 32)
            .accessibilityAddTraits(.isHeader)
    }

    private func next(_ key: LocalizedStringKey, enabled: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(key)
                .font(.headline)
                .foregroundStyle(enabled ? skin.palette.backdrop(scheme) : ink.opacity(0.4))
                .frame(width: 200, height: 52)
                .background { Capsule().fill(ink.opacity(enabled ? 1 : 0.08)) }
        }
        .buttonStyle(.plain)
        .disabled(!enabled)
        .accessibilityIdentifier("next")
    }
}
