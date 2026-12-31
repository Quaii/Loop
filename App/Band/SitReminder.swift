import Engine
import Foundation

/// The buzz for somebody who has hardly moved for a while. It goes by what the band recorded, so it can only come with a sync.
enum SitReminder {
    static let afterKey = "sitAfter", fromKey = "sitFrom", toKey = "sitTo", usualAfter = 60, usualFrom = 540, usualTo = 1_080
    private static let told = "sitTold"
    private static func number(_ key: String, _ usual: Int) -> Int { UserDefaults.standard.object(forKey: key) as? Int ?? usual }

    @MainActor static func isOn(_ now: Date = .now) -> Bool {
        guard Vibrations.shared.pattern(.sit) != nil else { return false }
        let c = Calendar.current.dateComponents([.hour, .minute], from: now)
        return QuietHours(from: number(fromKey, usualFrom), to: number(toKey, usualTo)).contains((c.hour ?? 0) * 60 + (c.minute ?? 0))
    }

    /// Whether to buzz now. After a buzz it takes as long again until the next one.
    @MainActor static func isDue(since: Int, now: Date = .now) -> Bool {
        let begin = max(Double(since), (UserDefaults.standard.object(forKey: told) as? Date)?.timeIntervalSince1970 ?? 0)
        guard isOn(now), now.timeIntervalSince1970 - begin >= Double(number(afterKey, usualAfter)) * 60 else { return false }
        UserDefaults.standard.set(now, forKey: told)
        return true
    }
}
