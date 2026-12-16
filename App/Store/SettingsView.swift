import BiteCore
import BiteSkins
import SwiftUI

/// 设置：只从存放处的齿轮进来。两行：分法（工资、发薪日、一份多少钱）和样子。
/// 改分法从第一个还没动过的日子起生效，已经花过的日子不变。
struct SettingsView: View {
    var skin: any Skin
    var editPlan: () -> Void
    var pickSkin: () -> Void
    var close: () -> Void

    @Environment(Budget.self) private var budget
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        let ledger = budget.ledger, today = budget.today
        let plan = ledger.plan(on: ledger.nextPlanStart(today: today)) ?? ledger.plan(on: today)
        let ink = skin.palette.ink(scheme)
        VStack(spacing: 0) {
            HStack {
                Button(action: close) {
                    Image(systemName: "chevron.left")
                        .font(.system(size: 18, weight: .semibold))
                        .frame(width: 48, height: 48)
                        .contentShape(Rectangle())
                }
                .accessibilityLabel("settings.close")
                .accessibilityIdentifier("settings-close")
                Spacer()
            }
            .padding(.horizontal, 8)
            Text("settings.title")
                .font(.title2.weight(.semibold))
                .accessibilityAddTraits(.isHeader)
                .padding(.bottom, 28)

            VStack(spacing: 12) {
                if let plan {
                    row(title: "settings.plan", id: "settings-plan", action: editPlan) {
                        Text("settings.plan.value \(plan.income.money(plan.currency)) \(plan.payday) \(plan.portion.money(plan.currency))")
                    }
                }
                row(title: "settings.skin", id: "settings-skin", action: pickSkin) {
                    Text(ledger.skin.name)
                }
            }
            .padding(.horizontal, 20)

            Text("settings.footnote")
                .font(.footnote.weight(.medium))
                .opacity(0.45)
                .multilineTextAlignment(.center)
                .padding(.horizontal, 36)
                .padding(.top, 20)
            Spacer()
        }
        .foregroundStyle(ink)
        .fontDesign(.rounded)
        .dynamicTypeSize(...DynamicTypeSize.xxLarge)
    }

    private func row(title: LocalizedStringKey, id: String, action: @escaping () -> Void, @ViewBuilder value: () -> Text) -> some View {
        Button(action: action) {
            HStack(spacing: 12) {
                VStack(alignment: .leading, spacing: 3) {
                    Text(title).font(.headline)
                    value().font(.subheadline.weight(.medium)).opacity(0.6)
                        .lineLimit(1)
                        .minimumScaleFactor(0.75)
                }
                Spacer()
                Image(systemName: "chevron.right").font(.system(size: 14, weight: .semibold)).opacity(0.35)
            }
            .padding(.horizontal, 18)
            .frame(minHeight: 64)
            .background { RoundedRectangle(cornerRadius: 18, style: .continuous).fill(skin.palette.ink(scheme).opacity(0.06)) }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier(id)
    }
}
