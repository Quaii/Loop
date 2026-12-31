import Foundation

/// When it is worth saying that nothing arrives from the band any more.
public enum Silence {
    static let after = 12 * 3_600.0

    /// When it will be worth telling if nothing comes any more, so that it can be planned ahead. In the evening that is the next morning.
    public static func due(after last: Date, calendar: Calendar = .current) -> Date {
        let at = last.addingTimeInterval(after), hour = calendar.component(.hour, from: at)
        guard !(8..<22 ~= hour), let morning = calendar.date(bySettingHour: 8, minute: 0, second: 0, of: at) else { return at }
        return hour < 8 ? morning : calendar.date(byAdding: .day, value: 1, to: morning) ?? at
    }

    /// - Parameter told: what it was last said about, so that each gap is named once.
    public static func isWorthTelling(since last: Date, told: Date?, now: Date, calendar: Calendar = .current) -> Bool {
        // Not at night, when it can wait and would only wake somebody.
        now.timeIntervalSince(last) >= after && told != last && 8..<22 ~= calendar.component(.hour, from: now)
    }
}
