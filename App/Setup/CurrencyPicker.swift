import BiteCore
import BiteSkins
import SwiftUI

/// 挑货币的一页，和设置里点进去的其他页一样：左上角返回，自己没有底色，跟着皮肤的颜色。
/// 设置里和第一次设置共用。手机地区的货币排最前，然后是常用的几种，其余的按名字排，可以搜。
struct CurrencyPicker: View {
    var skin: any Skin
    var selected: String
    /// 列表上面的一句说明。设置里用来讲清楚换了以后会怎样。
    var note: LocalizedStringKey?
    var choose: (String) -> Void
    var close: () -> Void

    @Environment(\.colorScheme) private var scheme
    @State private var query = ""
    @FocusState private var searching: Bool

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

    private var ink: Color { skin.palette.ink(scheme) }
    private var text: String { query.trimmingCharacters(in: .whitespaces) }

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
        (top + rest).filter { $0.localizedCaseInsensitiveContains(text) || Self.name($0).localizedCaseInsensitiveContains(text) }
    }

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
                .accessibilityLabel("setup.back")
                .accessibilityIdentifier("currency-close")
                Spacer()
            }
            .padding(.horizontal, 8)
            Text("currency.title")
                .font(.title2.weight(.semibold))
                .accessibilityAddTraits(.isHeader)
                .padding(.bottom, 20)

            search.padding(.horizontal, 20)

            ScrollView {
                LazyVStack(alignment: .leading, spacing: 8) {
                    if text.isEmpty {
                        if let note {
                            Text(note)
                                .font(.footnote.weight(.medium))
                                .opacity(0.45)
                                .frame(maxWidth: .infinity)
                                .multilineTextAlignment(.center)
                                .padding(.horizontal, 16)
                                .padding(.bottom, 8)
                        }
                        header("currency.common")
                        ForEach(top, id: \.self, content: row)
                        header("currency.all").padding(.top, 12)
                        ForEach(rest, id: \.self, content: row)
                    } else if matches.isEmpty {
                        Text("currency.none \(text)")
                            .font(.subheadline.weight(.medium))
                            .opacity(0.6)
                            .frame(maxWidth: .infinity)
                            .multilineTextAlignment(.center)
                            .padding(.top, 32)
                            .accessibilityIdentifier("currency-none")
                    } else {
                        ForEach(matches, id: \.self, content: row)
                    }
                }
                .padding(.horizontal, 20)
                .padding(.top, 16)
                .padding(.bottom, 32)
            }
            .modifier(SoftTop())
            .scrollDismissesKeyboard(.immediately)
        }
        .foregroundStyle(ink)
        .fontDesign(.rounded)
        .dynamicTypeSize(...DynamicTypeSize.xxLarge)
    }

    private var search: some View {
        HStack(spacing: 8) {
            Image(systemName: "magnifyingglass").font(.system(size: 15, weight: .semibold)).opacity(0.4).accessibilityHidden(true)
            TextField("", text: $query, prompt: Text("currency.search").foregroundStyle(ink.opacity(0.35)))
                .focused($searching)
                .autocorrectionDisabled()
                .textInputAutocapitalization(.never)
                .submitLabel(.search)
                .tint(skin.palette.accent)
                .accessibilityLabel("currency.search")
                .accessibilityIdentifier("currency-search")
            if !query.isEmpty {
                Button { query = "" } label: {
                    Image(systemName: "xmark.circle.fill").opacity(0.35)
                }
                .buttonStyle(.steady)
                .accessibilityLabel("currency.clear")
            }
        }
        .font(.body.weight(.medium))
        .padding(.horizontal, 14)
        .frame(height: 44)
        .background { RoundedRectangle(cornerRadius: 14, style: .continuous).fill(skin.palette.plate(scheme, 0.06)) }
        .contentShape(Rectangle())
        .onTapGesture { searching = true }
    }

    private func header(_ key: LocalizedStringKey) -> some View {
        Text(key)
            .font(.footnote.weight(.semibold))
            .opacity(0.5)
            .padding(.leading, 6)
            .accessibilityAddTraits(.isHeader)
    }

    private func row(_ code: String) -> some View {
        Button {
            searching = false
            choose(code)
        } label: {
            HStack(spacing: 12) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(verbatim: Self.name(code)).font(.headline)
                    Text(verbatim: code).font(.footnote.weight(.medium)).opacity(0.5)
                }
                Spacer()
                // 没有自己的符号、写的就是代码的（MOP、AED……），左边已经有了。
                if Self.symbol(code) != code {
                    Text(verbatim: Self.symbol(code)).font(.subheadline.weight(.semibold)).opacity(0.6)
                }
                Image(systemName: "checkmark")
                    .font(.system(size: 14, weight: .bold))
                    .opacity(code == selected ? 1 : 0)
                    .accessibilityHidden(true)
            }
            .padding(.horizontal, 18)
            .frame(minHeight: 58)
            .background { RoundedRectangle(cornerRadius: 18, style: .continuous).fill(skin.palette.plate(scheme, code == selected ? 0.12 : 0.06)) }
            .contentShape(Rectangle())
        }
        .buttonStyle(.steady)
        .accessibilityAddTraits(code == selected ? .isSelected : [])
        .accessibilityIdentifier("currency-\(code)")
    }
}
