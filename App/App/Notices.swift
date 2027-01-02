import Engine
import Foundation
import Link
import UserNotifications
import Vault

extension DayRecord {
    /// Whether the night is still going on. A band that was taken off after waking sends nothing more, so this ends by itself after two hours.
    func isRunning(_ now: Date = .now) -> Bool { stillAsleep == true && now.timeIntervalSince1970 - Double(night?.upperBound ?? 0) < 7_200 }
}

/// The buttons under the message of the alarm.
final class WakeMessages: NSObject, UNUserNotificationCenterDelegate {
    static let shared = WakeMessages(), kind = "wake"
    func begin() { UNUserNotificationCenter.current().delegate = self; offers(WakeAlarm.saved?.snooze) }
    func offers(_ minutes: Int?) {
        let later = minutes.map { [UNNotificationAction(identifier: "snooze", title: tr("Snooze for \($0) min"))] } ?? []
        UNUserNotificationCenter.current().setNotificationCategories([UNNotificationCategory(identifier: Self.kind, actions: later + [UNNotificationAction(identifier: "stop", title: tr("Stop"))], intentIdentifiers: [])])
    }
    func userNotificationCenter(_ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse) async {
        if response.actionIdentifier == "snooze" { _ = await MainActor.run { Model.shared.snooze() } }
        if response.actionIdentifier == "stop" { await MainActor.run { Model.shared.stopAlarm() } }
    }
}

/// The messages of the app. They are made on this iPhone.
enum Notices {
    static let key = "morningNotice"
    static var isOn: Bool { UserDefaults.standard.bool(forKey: key) }

    static func ask() async -> Bool { (try? await UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound])) ?? false }

    /// A night is over when the person has been up for a while. Otherwise a sync in the middle of the night would already bring the message.
    /// With night shifts a night may end at any time of the day. The model sets it.
    nonisolated(unsafe) static var atAnyHour = false
    static func isOver(_ r: DayRecord, now: Date, _ calendar: Calendar = .current) -> Bool {
        guard let night = r.night, r.daily.recovery != nil, !r.isRunning(now) else { return false }
        return now.timeIntervalSince1970 - Double(night.upperBound) > 1_800 && night.count > 10_800 && (atAnyHour || calendar.component(.hour, from: now) >= 5)
    }

    /// Repeats by itself, so it also comes when the app doesn't run.
    static func wake(_ a: WakeAlarm) {
        let center = UNUserNotificationCenter.current()
        center.removePendingNotificationRequests(withIdentifiers: (0...8).map { "wake\($0)" })
        WakeMessages.shared.offers(a.snooze)
        guard a.alsoPhone else { return }
        if let once = a.onceAhead() { tell("wake0", tr("Time to get up"), "", at: once, kind: WakeMessages.kind) }
        if let later = a.later, a.isSnoozed() { tell("wake8", tr("Time to get up"), "", at: later, kind: WakeMessages.kind, isExact: true) }
        guard a.isOn else { return }
        for day in a.days where !a.isSkipped(day) {
            let c = UNMutableNotificationContent()
            c.title = tr("Time to get up")
            c.sound = .default
            c.categoryIdentifier = WakeMessages.kind
            let at = DateComponents(hour: a.time(on: day) / 60, minute: a.time(on: day) % 60, weekday: day)
            center.add(UNNotificationRequest(identifier: "wake\(day)", content: c, trigger: UNCalendarNotificationTrigger(dateMatching: at, repeats: true)))
        }
    }

    static let unusualKey = "unusualNotice", batteryKey = "batteryNotice", fullKey = "fullNotice", bedKey = "bedNotice"

    private static func tell(_ id: String, _ title: String, _ body: String, at: Date? = nil, kind: String = "", isExact: Bool = false) {
        let c = UNMutableNotificationContent()
        c.title = title; c.body = body; c.sound = .default; c.categoryIdentifier = kind
        let when = at.map { UNCalendarNotificationTrigger(dateMatching: Calendar.current.dateComponents(isExact ? [.year, .month, .day, .hour, .minute, .second] : [.year, .month, .day, .hour, .minute], from: $0), repeats: false) }
        UNUserNotificationCenter.current().add(UNNotificationRequest(identifier: id, content: c, trigger: when))
    }

    /// Several values of the night point the way they do before an illness. Once a day at most.
    static func unusual(_ r: DayRecord, before: [DayRecord], cycle: Cycle?, now: Date = .now) {
        guard UserDefaults.standard.bool(forKey: unusualKey), isOver(r, now: now), UserDefaults.standard.string(forKey: "unusualNoticeDay") != r.day else { return }
        let values = Warning.unusual(r, before: before, cycle: cycle)
        guard !values.isEmpty else { return }
        UserDefaults.standard.set(r.day, forKey: "unusualNoticeDay")
        tell("unusual", tr("Several values are unusual"), values.map(\.shortName).formatted(.list(type: .and).locale(AppLanguage.current.locale)) + ". " + tr("Take it easy today."))
    }

    /// Several values have moved the wrong way for a week. Said once in two weeks at most, because it doesn't change from one day to the next.
    static func slow(_ c: SlowChange, now: Date = .now) {
        let told = "slowNoticeDay"
        guard UserDefaults.standard.bool(forKey: unusualKey), (UserDefaults.standard.object(forKey: told) as? Date).map({ now.timeIntervalSince($0) > 14 * 86_400 }) ?? true else { return }
        UserDefaults.standard.set(now, forKey: told)
        tell("slow", tr("A slow change this week"), c.names + ". " + tr("Easier days and more sleep may help."))
    }

    /// Once each time the band runs low.
    static func battery(_ level: Double?, charging: Bool) {
        let told = "batteryNoticeTold"
        // What is no longer true doesn't stay on the Lock Screen.
        if charging { UNUserNotificationCenter.current().removeDeliveredNotifications(withIdentifiers: ["battery", "evening"]) }
        else if let level, level > 30 { UNUserNotificationCenter.current().removeDeliveredNotifications(withIdentifiers: ["battery"]) }
        guard let level else { return }
        // Once for each time on the charger.
        let full = "fullNoticeTold"
        if !charging || level < 95 { UserDefaults.standard.set(false, forKey: full); if !charging { UNUserNotificationCenter.current().removeDeliveredNotifications(withIdentifiers: ["full"]) } }
        else if level >= 99.5, UserDefaults.standard.bool(forKey: fullKey), !UserDefaults.standard.bool(forKey: full) { UserDefaults.standard.set(true, forKey: full); tell("full", tr("Your band is full"), tr("It can come off the charger.")) }
        if level > 30 || charging { UserDefaults.standard.set(false, forKey: told); return }
        guard level <= 20, UserDefaults.standard.bool(forKey: batteryKey), !UserDefaults.standard.bool(forKey: told) else { return }
        UserDefaults.standard.set(true, forKey: told)
        tell("battery", tr("Charge your band"), tr("Its battery is at \(Int(level.rounded())) %."))
    }

    /// The band turns this iPhone down. The app sets it.
    nonisolated(unsafe) static var needsPairing = false

    /// Once for each time nothing arrives for half a day. Gone again as soon as something does. It is planned ahead and moved on with every
    /// sync, so it also comes when the app was swiped away and can't look by itself any more.
    static func quiet(since last: Date?, isNear: Bool, now: Date = .now) {
        let told = "quietNoticeSince", before = UserDefaults.standard.object(forKey: told) as? Date
        if let last, let before, last > before { arrived() }
        guard UserDefaults.standard.bool(forKey: batteryKey), let last else { return UNUserNotificationCenter.current().removePendingNotificationRequests(withIdentifiers: ["quiet"]) }
        let due = Silence.due(after: isNear ? now : last)
        guard due > now || Silence.isWorthTelling(since: last, told: before, now: now) else { return }
        UserDefaults.standard.set(last, forKey: told)
        if needsPairing { return tell("quiet", tr("Your band needs to be paired again"), tr("Open Loop and go to the band's page. It shows how."), at: due > now ? due : nil) }
        tell("quiet", tr("Nothing new from your band"), tr("The last data is from \(last.formatted(.inApp.weekday(.wide).hour().minute())). Keep the band near and open Loop."), at: due > now ? due : nil)
    }

    /// Something came from the band, so the message that nothing does goes away.
    static func arrived() { UNUserNotificationCenter.current().removeDeliveredNotifications(withIdentifiers: ["quiet"]) }

    /// In the evening, when the battery won't last until the person gets up. At eight, or right away when it is later.
    static func evening(_ empty: Date?, until wake: Date?, charging: Bool, now: Date = .now) {
        UNUserNotificationCenter.current().removePendingNotificationRequests(withIdentifiers: ["evening"])
        let start = Calendar.current.startOfDay(for: now), told = "eveningNoticeDay"
        guard UserDefaults.standard.bool(forKey: batteryKey), !charging, let empty, let at = Calendar.current.date(bySettingHour: 20, minute: 0, second: 0, of: now), let morning = wake ?? Calendar.current.date(byAdding: .hour, value: 32, to: start) else { return }
        guard empty > now, empty < morning, morning > at, UserDefaults.standard.object(forKey: told) as? Date != start else { return }
        if at > now { tell("evening", tr("Charge your band this evening"), tr("Its battery won't last through the night."), at: at) }
        else if Calendar.current.component(.hour, from: now) < 23 { UserDefaults.standard.set(start, forKey: told); tell("evening", tr("Charge your band this evening"), tr("Its battery won't last through the night.")) }
    }

    /// Ahead of the time to go to bed. Without one from the calculation, the message is taken back.
    static func bed(_ at: Date?, now: Date = .now) {
        UNUserNotificationCenter.current().removePendingNotificationRequests(withIdentifiers: ["bed"])
        guard UserDefaults.standard.bool(forKey: bedKey) else { return }
        let wish = Bedtime.saved, lead = Double(wish.lead) * 60
        if !wish.isAutomatic {
            // A time of one's own repeats by itself, so it also comes when the app doesn't run.
            let c = UNMutableNotificationContent(), t = (wish.minutes - wish.lead + 1_440) % 1_440
            c.title = wish.lead == 0 ? tr("Time for bed") : tr("Time for bed soon"); c.sound = .default
            UNUserNotificationCenter.current().add(UNNotificationRequest(identifier: "bed", content: c, trigger: UNCalendarNotificationTrigger(dateMatching: DateComponents(hour: t / 60, minute: t % 60), repeats: true)))
            return
        }
        guard let at, at.addingTimeInterval(-lead) > now else { return }
        tell("bed", wish.lead == 0 ? tr("Time for bed") : tr("Time for bed soon"), tr("Fall asleep by \(at.formatted(.inApp.hour().minute())) to get the sleep you need."), at: at.addingTimeInterval(-lead))
    }

    static func morning(_ r: DayRecord, now: Date = .now) async {
        let told = "morningNoticeDay"
        guard isOn, isOver(r, now: now), UserDefaults.standard.string(forKey: told) != r.day, let recovery = r.daily.recovery else { return }
        UserDefaults.standard.set(r.day, forKey: told)
        let c = UNMutableNotificationContent()
        c.title = tr("Recovery \(Int(recovery.rounded())) %")
        if let asleep = r.daily.totalSleepMin { c.body = tr("You slept \(asleep.hoursAndMinutes).") }
        c.sound = .default
        try? await UNUserNotificationCenter.current().add(UNNotificationRequest(identifier: "morning", content: c, trigger: nil))
    }
}

extension SlowChange {
    var names: String { parts.map { switch $0.kind { case .variability: tr("HRV"); case .resting: tr("Resting heart rate"); case .breathing: tr("Breathing"); case .sleep: tr("Sleep") } }.formatted(.list(type: .and).locale(AppLanguage.current.locale)) }
    var shortNames: String { parts.map { switch $0.kind { case .variability: tr("HRV"); case .resting: tr("Resting"); case .breathing: tr("Breathing"); case .sleep: tr("Sleep") } }.formatted(.list(type: .and).locale(AppLanguage.current.locale)) }
}
