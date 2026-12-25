import Foundation

/// Whole days between two `yyyy-MM-dd` keys, counted in UTC so clock changes can't skew it.
enum DayMath {
    static func daysBetween(_ from: String, and to: String) -> Int {
        guard let a = number(from), let b = number(to) else { return 0 }
        return b - a
    }

    private static func number(_ key: String) -> Int? {
        let p = key.split(separator: "-").compactMap { Int($0) }
        guard p.count == 3 else { return nil }
        let y = p[1] <= 2 ? p[0] - 1 : p[0]
        let era = (y >= 0 ? y : y - 399) / 400
        let yoe = y - era * 400
        let doy = (153 * (p[1] + (p[1] > 2 ? -3 : 9)) + 2) / 5 + p[2] - 1
        return era * 146_097 + yoe * 365 + yoe / 4 - yoe / 100 + doy
    }
}
