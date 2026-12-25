import BiteCore
import BiteSkins
import SwiftUI

/// 设置：只从存放处的齿轮进来。右上角的问号回到今天，再走一遍新用户的引导（12-24）。七行：每月能花多少（右边写每天约多少）、分成几份、货币、样子、
/// 主屏上的图标（12-25）、标签（12-23），各改各的；最后是晚上提醒，一个开关，开着时旁边能改几点（`Evening`）。
/// 平时一屏放得下，不滚；iPhone SE 上字调大了放不下才滚。
/// 改分法从第一个还没动过的日子起生效，已经花过的日子不变：从哪天起写在点进去的那一页上，
/// 原来这里底下也写一遍，挨着的却是晚上提醒，看不出说的是哪一行（12-25 去掉）。
struct SettingsView: View, Equatable {
    var skin: any Skin
    var editMoney: () -> Void
    var editCount: () -> Void
    var pickCurrency: () -> Void
    var pickSkin: () -> Void
    var pickIcon: () -> Void
    var editTags: () -> Void
    var guide: () -> Void
    var close: () -> Void

    @Environment(Budget.self) private var budget
    @Environment(\.colorScheme) private var scheme
    @Environment(\.openURL) private var openURL

    /// 晚上提醒开没开、几点（从零点起的分钟）。存在 App Group 里，小组件重排提醒时也读。
    @AppStorage(Evening.onKey, store: Evening.defaults) private var eveningOn = false
    @AppStorage(Evening.minutesKey, store: Evening.defaults) private var eveningMinutes = Evening.defaultMinutes
    /// 系统设置里不让发通知：开关打不开，下面那行改成去系统设置。
    @State private var notificationsDenied = false

    /// 画布每次重算都会给一套新的回调，样子没变就不用跟着重算。账本变了它自己会知道。
    nonisolated static func == (a: SettingsView, b: SettingsView) -> Bool { a.skin.id == b.skin.id }

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Button(action: close) {
                    Image(systemName: "chevron.left")
                        .font(.system(size: 18, weight: .semibold))
                        .frame(width: 48, height: 48)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.steady)
                .accessibilityLabel("settings.close")
                .accessibilityIdentifier("settings-close")
                Spacer()
                Button(action: guide) {
                    Image(systemName: "questionmark.circle")
                        .font(.system(size: 19, weight: .semibold))
                        .frame(width: 48, height: 48)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.steady)
                .accessibilityLabel("settings.guide")
                .accessibilityIdentifier("settings-guide")
            }
            .padding(.horizontal, 8)
            Text("settings.title")
                .font(.title2.weight(.semibold))
                .accessibilityAddTraits(.isHeader)
                .padding(.bottom, 16)

            ScrollView {
                rows.padding(.horizontal, 20).padding(.vertical, 12)
            }
            .scrollBounceBehavior(.basedOnSize)
            .modifier(SoftTop())
        }
        .foregroundStyle(skin.palette.ink(scheme))
        .fontDesign(.rounded)
        .dynamicTypeSize(...DynamicTypeSize.xxLarge)
        .task { await checkNotifications() }
        .onReceive(NotificationCenter.default.publisher(for: UIApplication.didBecomeActiveNotification)) { _ in Task { await checkNotifications() } }
        .onChange(of: eveningOn) { budget.planEvening() }
        .onChange(of: eveningMinutes) { budget.planEvening() }
    }

    private var rows: some View {
        let ledger = budget.ledger, start = ledger.nextPlanStart(today: budget.today)
        return VStack(spacing: 12) {
            if let plan = ledger.plan(on: start) {
                row(title: "settings.money", id: "settings-money", action: editMoney) {
                    Text("settings.money.value \(plan.spendable.money(plan.currency)) \(plan.dailyAmount(on: start).about(plan.currency))")
                }
                row(title: "settings.count", id: "settings-count", action: editCount) {
                    Text("settings.count.value \(plan.portions(on: start)) \(plan.portion(on: start).money(plan.currency))")
                }
            }
            if let currency = ledger.currency {
                row(title: "settings.currency", id: "settings-currency", action: pickCurrency) {
                    Text(verbatim: "\(CurrencyPicker.name(currency)) · \(CurrencyPicker.symbol(currency))")
                }
            }
            row(title: "settings.skin", id: "settings-skin", action: pickSkin) {
                Text(ledger.skin.name)
            }
            // 图标和样子叫一样的名字，右边摆上它的小图，才不会看成一回事。
            if AppIcon.changeable {
                row(title: "settings.icon", id: "settings-icon", icon: AppIcon.shared.current, action: pickIcon) {
                    Text(SkinChoice.fixed(AppIcon.shared.current).name)
                }
            }
            // 各个标签挨着写，放不下的省略，字不缩小。
            row(title: "settings.tags", id: "settings-tags", shrinks: false, action: editTags) {
                Text(verbatim: ledger.tagChoices.isEmpty ? "–" : ledger.tagChoices.map(\.title).formatted(.list(type: .and, width: .narrow)))
            }
            evening
        }
    }

    /// 晚上提醒：今天还剩钱时，到点推一条问要不要存下。只有开关和几点。
    private var evening: some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 3) {
                // 开着时旁边还有几点，窄屏、大字号时一行放不下就换行，不写成「Evening…」。
                Text("settings.evening").font(.headline).fixedSize(horizontal: false, vertical: true)
                Group {
                    if notificationsDenied {
                        Button("settings.evening.denied") {
                            if let url = URL(string: UIApplication.openNotificationSettingsURLString) { openURL(url) }
                        }
                        .buttonStyle(.steady)
                        .underline()
                        .accessibilityIdentifier("settings-evening-denied")
                    } else {
                        Text("settings.evening.value")
                    }
                }
                .font(.subheadline.weight(.medium)).opacity(0.6)
                .lineLimit(2)
                .minimumScaleFactor(0.75)
            }
            Spacer(minLength: 4)
            if eveningOn {
                DatePicker("settings.evening.time", selection: eveningTime, displayedComponents: .hourAndMinute)
                    .labelsHidden()
                    .accessibilityIdentifier("settings-evening-time")
            }
            Toggle("settings.evening", isOn: Binding { eveningOn } set: { turnEvening($0) })
                .labelsHidden()
                .accessibilityIdentifier("settings-evening")
        }
        .padding(.leading, 18)
        .padding(.trailing, 14)
        .padding(.vertical, 10)
        .frame(minHeight: 64)
        .background { RoundedRectangle(cornerRadius: 18, style: .continuous).fill(skin.palette.plate(scheme, 0.06)) }
    }

    /// 几点提醒，换成今天的那个时刻给时间选择器用。只看时和分。
    private var eveningTime: Binding<Date> {
        Binding {
            Calendar.current.date(bySettingHour: eveningMinutes / 60, minute: eveningMinutes % 60, second: 0, of: .now) ?? .now
        } set: { date in
            let parts = Calendar.current.dateComponents([.hour, .minute], from: date)
            eveningMinutes = (parts.hour ?? 21) * 60 + (parts.minute ?? 0)
        }
    }

    /// 打开时先问能不能发通知，不让发就不打开，下面那行写去系统设置。关上不用问。
    private func turnEvening(_ on: Bool) {
        guard on else {
            notificationsDenied = false
            return eveningOn = false
        }
        Task {
            let allowed = await Evening.ask()
            notificationsDenied = !allowed
            eveningOn = allowed
        }
    }

    /// 每次打开 App 时看一眼：开着提醒，但后来在系统设置里把通知关了，就提示去打开。
    /// 刚才想开、没让发，照那行字去系统设置里打开了再回来：开关自己打开，不用再点一次（12-25：原来一直写着「通知没打开」）。
    private func checkNotifications() async {
        guard eveningOn || notificationsDenied else { return }
        let denied = await Evening.permission() == .denied
        if notificationsDenied, !denied { eveningOn = true }
        notificationsDenied = denied
    }

    private func row(title: LocalizedStringKey, id: String, icon: SkinID? = nil, shrinks: Bool = true, action: @escaping () -> Void, @ViewBuilder value: () -> Text) -> some View {
        Button(action: action) {
            HStack(spacing: 12) {
                VStack(alignment: .leading, spacing: 3) {
                    Text(title).font(.headline)
                    value().font(.subheadline.weight(.medium)).opacity(0.6)
                        .lineLimit(1)
                        .minimumScaleFactor(shrinks ? 0.75 : 1)
                }
                Spacer()
                if let icon { IconPicture(id: icon, size: 38, ink: skin.palette.ink(scheme)) }
                Image(systemName: "chevron.right").font(.system(size: 14, weight: .semibold)).opacity(0.35)
            }
            .padding(.horizontal, 18)
            .frame(minHeight: 64)
            .background { RoundedRectangle(cornerRadius: 18, style: .continuous).fill(skin.palette.plate(scheme, 0.06)) }
            .contentShape(Rectangle())
        }
        .buttonStyle(.steady)
        .accessibilityIdentifier(id)
    }
}
