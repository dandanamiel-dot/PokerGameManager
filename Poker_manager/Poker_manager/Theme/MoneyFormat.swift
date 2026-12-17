import Foundation

/// One way to show money everywhere: "₪150", "-₪50", "+₪50", "₪150,000".
/// Whole amounts show no decimals; amounts with cents show two.
enum Money {
    private static func number(_ value: Double) -> String {
        let formatter = NumberFormatter()
        formatter.numberStyle = .decimal
        formatter.usesGroupingSeparator = true
        let hasCents = abs(value.rounded() - value) >= 0.005
        formatter.minimumFractionDigits = hasCents ? 2 : 0
        formatter.maximumFractionDigits = hasCents ? 2 : 0
        return formatter.string(from: NSNumber(value: abs(value))) ?? String(format: "%.0f", abs(value))
    }

    /// "₪150" or "-₪150".
    static func format(_ value: Double, symbol: String) -> String {
        (value < 0 ? "-" : "") + symbol + number(value)
    }

    /// "+₪50", "-₪50" or "₪0" for profit and loss.
    static func signed(_ value: Double, symbol: String) -> String {
        if abs(value) < 0.005 { return symbol + "0" }
        return (value > 0 ? "+" : "-") + symbol + number(value)
    }
}

/// "1 game", "3 games".
func pluralize(_ count: Int, _ singular: String, _ plural: String? = nil) -> String {
    "\(count) \(count == 1 ? singular : (plural ?? singular + "s"))"
}
