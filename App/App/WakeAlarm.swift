import Foundation

/// When the band wakes the person. It only holds a single time, so the next one is always sent again.
struct WakeAlarm: Codable, Equatable {
    var isOn = false, hour = 7, minute = 0
    /// Days of the week as in `Calendar`, 1 is Sunday.
    var days = Set(1...7)
    /// A message on the iPhone at the same time, in case the band doesn't vibrate.
    var alsoPhone = true
    /// Minutes after midnight for days with a time of their own. Alarms saved before 0.9 don't have it.
    var own: [Int: Int]?
    // From here on optional as well, for the same reason.
    /// How many minutes before the time the band may already vibrate, once enough was slept.
    var early: Int?
    /// No alarm for somebody who is up already.
    var offWhenUp: Bool?
    /// Minutes until the iPhone rings as a second try.
    var secondTry: Int?
    /// The one alarm that is left out because the person is up.
    var skipped: Date?

    private static let key = "alarm"
    /// Nil if the person never set one. Then the band keeps whatever another app gave it.
    static var saved: WakeAlarm? { UserDefaults.standard.data(forKey: key).flatMap { try? JSONDecoder().decode(WakeAlarm.self, from: $0) } }
    func save() { UserDefaults.standard.set(try? JSONEncoder().encode(self), forKey: Self.key) }

    /// In minutes after midnight.
    func time(on day: Int) -> Int { own?[day] ?? hour * 60 + minute }
    mutating func set(_ minutes: Int, on day: Int) { var all = own ?? [:]; all[day] = minutes; own = all }

    func isSkipped(_ day: Int, _ now: Date = .now, _ calendar: Calendar = .current) -> Bool { skipped.map { $0 > now && calendar.component(.weekday, from: $0) == day } ?? false }

    /// Shortly before the alarm, while it matters how long the person has slept.
    func isWindow(_ now: Date = .now) -> Bool { guard let early, let at = next(after: now) else { return false }; return at.timeIntervalSince(now) <= Double(early) * 60 + 900 }

    func next(after now: Date = .now, _ calendar: Calendar = .current) -> Date? {
        guard isOn else { return nil }
        // The one that is left out lies ahead at most a few hours.
        let now = max(now, skipped ?? now)
        return days.compactMap { day in
            let t = time(on: day)
            return calendar.nextDate(after: now, matching: DateComponents(hour: t / 60, minute: t % 60, weekday: day), matchingPolicy: .nextTime)
        }.min()
    }
}

/// When the evening message comes.
struct Bedtime: Codable, Equatable {
    /// Worked out each day from the sleep the person needs. Otherwise it is the same time every day.
    var isAutomatic = true
    /// Minutes after midnight, and how many minutes ahead the message comes.
    var minutes = 1_350, lead = 30

    private static let key = "bedtime"
    static var saved: Bedtime { UserDefaults.standard.data(forKey: key).flatMap { try? JSONDecoder().decode(Bedtime.self, from: $0) } ?? Bedtime() }
    func save() { UserDefaults.standard.set(try? JSONEncoder().encode(self), forKey: Self.key) }
}
