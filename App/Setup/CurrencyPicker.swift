import SwiftUI

/// 挑一种货币：第一次设置和设置里共用。手机地区的货币排最前，然后是常用的几种，其余的按名字排，可以搜。
struct CurrencyPicker: View {
    var selected: String
    /// 列表下面的一句说明。设置里用来讲清楚换了以后会怎样。
    var note: LocalizedStringKey?
    var choose: (String) -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var query = ""

    /// 手机地区的货币，取不到时用人民币。第一次设置默认就是它。
    static var regional: String { Locale.current.currency?.identifier ?? "CNY" }

    private static let common = ["CNY", "HKD", "MOP", "TWD", "USD", "EUR", "GBP", "JPY", "KRW", "SGD", "AUD", "CAD"]

    /// 货币在当前语言里的名字，比如「人民币」「美元」。
    static func name(_ code: String) -> String {
        Locale.current.localizedString(forCurrencyCode: code) ?? code
    }

    /// 界面上写在金额前面的短符号，比如「¥」「$」。
    static func symbol(_ code: String) -> String {
        Decimal(0).money(code).filter { !$0.isNumber && !$0.isWhitespace }
    }

    private var top: [String] {
        var codes = [Self.regional]
        if !codes.contains(selected), !selected.isEmpty { codes.append(selected) }
        return codes + Self.common.filter { !codes.contains($0) }
    }

    private var rest: [String] {
        let shown = Set(top)
        return Locale.commonISOCurrencyCodes
            .filter { !shown.contains($0) }
            .sorted { Self.name($0).localizedStandardCompare(Self.name($1)) == .orderedAscending }
    }

    private var matches: [String] {
        let text = query.trimmingCharacters(in: .whitespaces)
        return (top + rest).filter {
            $0.localizedCaseInsensitiveContains(text) || Self.name($0).localizedCaseInsensitiveContains(text)
        }
    }

    var body: some View {
        NavigationStack {
            List {
                if query.trimmingCharacters(in: .whitespaces).isEmpty {
                    Section {
                        ForEach(top, id: \.self, content: row)
                    } header: {
                        Text("currency.common")
                    } footer: {
                        if let note { Text(note) }
                    }
                    Section("currency.all") {
                        ForEach(rest, id: \.self, content: row)
                    }
                } else {
                    ForEach(matches, id: \.self, content: row)
                }
            }
            .searchable(text: $query, prompt: Text("currency.search"))
            .navigationTitle("currency.title")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("currency.cancel") { dismiss() }
                        .accessibilityIdentifier("currency-cancel")
                }
            }
        }
        // 设置页和第一次设置给文字染了皮肤的颜色，弹出来的列表用系统的颜色。
        .foregroundStyle(Color.primary)
        .fontDesign(.rounded)
    }

    private func row(_ code: String) -> some View {
        Button {
            choose(code)
            dismiss()
        } label: {
            HStack(spacing: 12) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(verbatim: Self.name(code))
                    Text(verbatim: code).font(.footnote).foregroundStyle(Color.secondary)
                }
                Spacer()
                Text(verbatim: Self.symbol(code)).foregroundStyle(Color.secondary)
                Image(systemName: "checkmark")
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(.tint)
                    .opacity(code == selected ? 1 : 0)
                    .accessibilityHidden(true)
            }
            .foregroundStyle(Color.primary)
            .contentShape(Rectangle())
        }
        .accessibilityAddTraits(code == selected ? .isSelected : [])
        .accessibilityIdentifier("currency-\(code)")
    }
}
