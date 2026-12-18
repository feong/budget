import BiteCore
import BiteSkins
import SwiftUI

/// 设置：只从存放处的齿轮进来。四行：每天的钱（工资、发薪日）、分成几份、货币、样子，各改各的。
/// 改分法从第一个还没动过的日子起生效，已经花过的日子不变。
struct SettingsView: View, Equatable {
    var skin: any Skin
    var editMoney: () -> Void
    var editCount: () -> Void
    var pickSkin: () -> Void
    var close: () -> Void

    @Environment(Budget.self) private var budget
    @Environment(\.colorScheme) private var scheme
    @State private var pickingCurrency = false

    /// 画布每次重算都会给一套新的回调，样子没变就不用跟着重算。账本变了它自己会知道。
    nonisolated static func == (a: SettingsView, b: SettingsView) -> Bool { a.skin.id == b.skin.id }

    var body: some View {
        let ledger = budget.ledger, today = budget.today
        let start = ledger.nextPlanStart(today: today)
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
                if let plan = ledger.plan(on: start) {
                    row(title: "settings.money", id: "settings-money", action: editMoney) {
                        Text("settings.money.value \(plan.spendable.money(plan.currency)) \(plan.payday) \(plan.dailyAmount(on: start).about(plan.currency))")
                    }
                    row(title: "settings.count", id: "settings-count", action: editCount) {
                        Text("settings.count.value \(plan.portions(on: start)) \(plan.portion(on: start).money(plan.currency))")
                    }
                }
                if let currency = ledger.currency {
                    row(title: "settings.currency", id: "settings-currency", action: { pickingCurrency = true }) {
                        Text(verbatim: "\(CurrencyPicker.name(currency)) · \(CurrencyPicker.symbol(currency))")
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
        .sheet(isPresented: $pickingCurrency) {
            CurrencyPicker(selected: ledger.currency ?? CurrencyPicker.regional, note: "currency.note") { code in
                withAnimation(Motion.touch) { budget.useCurrency(code) }
            }
        }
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
