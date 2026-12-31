import Link
import WhoopProtocol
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
    /// An alarm for a single day, at most a week ahead. On that day it takes the place of the usual one.
    var once: Date?
    /// Vibrates again when the person sleeps on or falls back asleep.
    var again: Bool?

    /// Minutes until it comes again when the person taps the band twice or picks Snooze in the message. Nil without snoozing.
    var snooze: Int?
    /// When it comes again after that.
    var later: Date?
    /// How it feels on a 5.0 or MG and for how many seconds. Nil is the way it always was.
    var feel: WakeFeel?, seconds: Int?
    var wake: Wake { Wake(feel: feel ?? .normal, seconds: seconds ?? 30) }
    /// The alarm whose vibration may still be going on.
    func buzzing(_ now: Date = .now) -> Date? { isSnoozed(now) ? nil : rang(now).flatMap { now.timeIntervalSince($0) < Double(seconds ?? 30) + 5 ? $0 : nil } }

    private static let key = "alarm"
    /// Nil if the person never set one. Then the band keeps whatever another app gave it.
    static var saved: WakeAlarm? { UserDefaults.standard.data(forKey: key).flatMap { try? JSONDecoder().decode(WakeAlarm.self, from: $0) } }
    func save() { UserDefaults.standard.set(try? JSONEncoder().encode(self), forKey: Self.key) }

    /// In minutes after midnight.
    func time(on day: Int) -> Int { own?[day] ?? hour * 60 + minute }
    mutating func set(_ minutes: Int, on day: Int) { var all = own ?? [:]; all[day] = minutes; own = all }

    /// Whether anything is going to ring at all.
    func isActive(_ now: Date = .now) -> Bool { isOn || onceAhead(now) != nil || isSnoozed(now) }
    /// The alarm for one day, unless it is over or left out.
    func onceAhead(_ now: Date = .now) -> Date? { once.flatMap { $0 > max(now, skipped ?? now) ? $0 : nil } }

    /// The usual alarm of this day of the week is left out this time.
    func isSkipped(_ day: Int, _ now: Date = .now, _ calendar: Calendar = .current) -> Bool {
        func hits(_ d: Date) -> Bool { calendar.component(.weekday, from: d) == day }
        return skipped.map { $0 > now && hits($0) } ?? false || once.map { hits($0) && calendar.startOfDay(for: $0) >= calendar.startOfDay(for: now) } ?? false
    }

    /// The alarm that rang within the last three quarters of an hour.
    func rang(_ now: Date = .now) -> Date? { next(after: now.addingTimeInterval(-2_700)).flatMap { $0 <= now ? $0 : nil } }

    /// Whether it is still ringing, or rang just now.
    func isRinging(_ now: Date = .now) -> Bool { next(after: now.addingTimeInterval(-900)).map { $0 <= now } ?? false }
    /// It comes again soon and is quiet until then.
    func isSnoozed(_ now: Date = .now) -> Bool { later.map { $0 > now } ?? false }

    /// Forgets the alarm for one day once that day is over.
    func tidied(_ now: Date = .now, _ calendar: Calendar = .current) -> WakeAlarm { var a = self; if let once, calendar.startOfDay(for: once) < calendar.startOfDay(for: now) { a.once = nil }; if let l = a.later, l < now.addingTimeInterval(-3_600) { a.later = nil }; return a }

    /// Shortly before the alarm, while it matters how long the person has slept. Also after it, while somebody might fall back asleep.
    func isWindow(_ now: Date = .now) -> Bool { if again == true, rang(now) != nil { return true }; guard let early, let at = next(after: now) else { return false }; return at.timeIntervalSince(now) <= Double(early) * 60 + 900 }

    func next(after now: Date = .now, _ calendar: Calendar = .current) -> Date? {
        // The one that is left out lies ahead at most a few hours.
        let now = max(now, skipped ?? now)
        let usual = !isOn ? nil : days.compactMap { day -> Date? in
            let t = time(on: day), at = DateComponents(hour: t / 60, minute: t % 60, weekday: day)
            guard let d = calendar.nextDate(after: now, matching: at, matchingPolicy: .nextTime) else { return nil }
            return once.map { calendar.isDate($0, inSameDayAs: d) } == true ? calendar.nextDate(after: d, matching: at, matchingPolicy: .nextTime) : d
        }.min()
        return [usual, once.flatMap { $0 > now ? $0 : nil }, later.flatMap { $0 > now ? $0 : nil }].compactMap { $0 }.min()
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
