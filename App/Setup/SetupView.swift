import BiteCore
import BiteSkins
import SwiftUI

/// 第一次打开：每月多少钱，几号发，一份多少钱，挑一个样子。
struct SetupView: View {
    var skin: any Skin
    /// 今天的份额板底边在哪里。最后一步的按钮排在它下面，板本身由画布来画。
    var boardBottom: CGFloat
    /// 正在试的分法，走到"一份多少钱"才有。
    @Binding var draft: Plan?
    /// 正在试的皮肤。今天的画面跟着它换，点"开始"时才记进账本。
    @Binding var skinDraft: SkinChoice?

    @Environment(Budget.self) private var budget
    @Environment(\.colorScheme) private var scheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private enum Step: Int { case money, payday, portion, skin }
    private enum Field { case income, reserved }

    @State private var step = Step.money
    @State private var forward = true
    @State private var income = ""
    @State private var reserved = ""
    @State private var payday: Int?
    @State private var portion: Decimal?
    @FocusState private var field: Field?

    private let currency = Locale.current.currency?.identifier ?? "CNY"
    private var ink: Color { skin.palette.ink(scheme) }

    private var incomeAmount: Decimal { Decimal(string: income) ?? 0 }
    private var reservedAmount: Decimal { Decimal(string: reserved) ?? 0 }
    private var choices: [Decimal] { Plan.portionChoices(spendable: max(0, incomeAmount - reservedAmount)) }

    private var plan: Plan? {
        guard let payday, let value = portion.flatMap({ choices.contains($0) ? $0 : nil }) ?? choices.first else { return nil }
        return Plan(from: budget.today, income: incomeAmount, reserved: reservedAmount, payday: payday, portion: value, currency: currency)
    }

    var body: some View {
        ZStack(alignment: .topLeading) {
            Group {
                switch step {
                case .money: money
                case .payday: paydayPicker
                case .portion: portionPicker
                case .skin: skinPicker
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
            .transition(slide)

            if step != .money {
                Button { go(to: Step(rawValue: step.rawValue - 1) ?? .money) } label: {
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

    private var slide: AnyTransition {
        guard !reduceMotion else { return .opacity }
        let (from, to): (Edge, Edge) = forward ? (.trailing, .leading) : (.leading, .trailing)
        return .asymmetric(insertion: .move(edge: from).combined(with: .opacity), removal: .move(edge: to).combined(with: .opacity))
    }

    private func go(to next: Step) {
        field = nil
        forward = next.rawValue > step.rawValue
        // 先让方向生效，再换页，离开的那一页才会往对的方向走。
        Task { withAnimation(Motion.camera) {
            step = next
            draft = next.rawValue >= Step.portion.rawValue ? plan : nil
        } }
    }

    // MARK: 每月多少钱

    private var money: some View {
        VStack(spacing: 24) {
            title("setup.income.title")
            amountField($income, focus: .income, size: 52, label: "setup.income.title")
            VStack(spacing: 6) {
                Text("setup.reserved").font(.subheadline.weight(.medium)).opacity(0.6)
                amountField($reserved, focus: .reserved, size: 30, label: "setup.reserved")
            }
            Text("setup.reserved.tooMuch")
                .font(.footnote.weight(.medium))
                .opacity(incomeAmount > 0 && reservedAmount >= incomeAmount ? 0.6 : 0)
                .accessibilityHidden(reservedAmount < incomeAmount)
            next("setup.next", enabled: !choices.isEmpty) { go(to: .payday) }
        }
        .padding(.top, 56)
        .onAppear { field = .income }
    }

    private func amountField(_ text: Binding<String>, focus: Field, size: CGFloat, label: LocalizedStringKey) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 4) {
            Text(verbatim: symbol).font(.system(size: size * 0.6, weight: .semibold, design: .rounded)).opacity(0.5)
            TextField("", text: text, prompt: Text(verbatim: "0").foregroundStyle(ink.opacity(0.25)))
                .font(.system(size: size, weight: .semibold, design: .rounded))
                .keyboardType(.numberPad)
                .focused($field, equals: focus)
                .fixedSize()
                .tint(skin.palette.accent.base)
                .accessibilityLabel(label)
                .accessibilityIdentifier(focus == .income ? "income" : "reserved")
                .onChange(of: text.wrappedValue) { _, value in
                    let digits = value.compactMap(\.wholeNumberValue).map(String.init).joined()
                    let clean = String(digits.drop { $0 == "0" }.prefix(9))
                    if clean != value { text.wrappedValue = clean }
                }
        }
        .padding(.horizontal, 24)
        .frame(minWidth: 200, minHeight: 48)
        .contentShape(Rectangle())
        .onTapGesture { field = focus }
    }

    private var symbol: String {
        Decimal(0).money(currency).filter { !$0.isNumber && !$0.isWhitespace }
    }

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
            next("setup.next", enabled: payday != nil) { go(to: .portion) }
        }
        .padding(.top, 56)
        .sensoryFeedback(.selection, trigger: payday)
    }

    // MARK: 一份多少钱

    private var portionPicker: some View {
        ZStack(alignment: .top) {
            title("setup.portion.title").padding(.top, 56)
            if let plan {
                let count = plan.portions(on: budget.today)
                VStack(spacing: 14) {
                    Text("setup.portion.summary \(count) \(plan.dailyAmount(on: budget.today).money(currency))")
                        .font(.subheadline.weight(.medium))
                        .opacity(0.6)
                        .contentTransition(.numericText())
                        .accessibilityIdentifier("summary")
                    HStack(spacing: 10) {
                        ForEach(choices, id: \.self) { value in
                            Button { withAnimation(Motion.portion) {
                                portion = value
                                draft = self.plan
                            } } label: {
                                Text(value.money(currency))
                                    .font(.system(size: 19, weight: .semibold, design: .rounded))
                                    .foregroundStyle(plan.portion == value ? skin.palette.backdrop(scheme) : ink)
                                    .padding(.horizontal, 20)
                                    .frame(minHeight: 46)
                                    .background { Capsule().fill(ink.opacity(plan.portion == value ? 1 : 0.07)) }
                            }
                            .buttonStyle(.plain)
                            .accessibilityAddTraits(plan.portion == value ? .isSelected : [])
                        }
                    }
                    next("setup.next", enabled: true) { go(to: .skin) }
                        .padding(.top, 6)
                }
                .frame(maxWidth: .infinity)
                .padding(.top, boardBottom + 24)
            }
        }
        .sensoryFeedback(.selection, trigger: portion)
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
