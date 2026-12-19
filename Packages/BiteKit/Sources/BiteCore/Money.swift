import Foundation

public extension Decimal {
    /// 界面上的金额：有零头就写两位小数，没有就只写整数。App 和小组件都这么写。
    func money(_ currency: String) -> String {
        var source = self, cents = Decimal(), whole = Decimal()
        NSDecimalRound(&cents, &source, 2, .bankers)
        NSDecimalRound(&whole, &source, 0, .bankers)
        return formatted(.currency(code: currency).presentation(.narrow).precision(.fractionLength(cents == whole ? 0 : 2)))
    }

    /// 大约多少钱：十块以上只写到整数。
    func about(_ currency: String) -> String {
        self < 10 ? money(currency) : formatted(.currency(code: currency).presentation(.narrow).precision(.fractionLength(0)))
    }
}
