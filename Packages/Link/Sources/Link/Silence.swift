import Foundation

/// When it is worth saying that nothing arrives from the band any more.
public enum Silence {
    static let after = 12 * 3_600.0

    /// - Parameter told: what it was last said about, so that each gap is named once.
    public static func isWorthTelling(since last: Date, told: Date?, now: Date, calendar: Calendar = .current) -> Bool {
        // Not at night, when it can wait and would only wake somebody.
        now.timeIntervalSince(last) >= after && told != last && 8..<22 ~= calendar.component(.hour, from: now)
    }
}
