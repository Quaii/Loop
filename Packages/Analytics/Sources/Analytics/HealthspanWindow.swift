import Foundation

/// Day-key arithmetic. NOOP Forge keeps this on its health-span window; only the date part is needed here.
public enum HealthspanWindow {
    private static let formatter: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.timeZone = TimeZone(identifier: "UTC")
        f.dateFormat = "yyyy-MM-dd"
        return f
    }()

    public static func date(_ key: String) -> Date? { formatter.date(from: key) }

    public static func dayKey(_ key: String, plus days: Int) -> String {
        guard let d = date(key) else { return key }
        return formatter.string(from: d.addingTimeInterval(Double(days) * 86_400))
    }
}
