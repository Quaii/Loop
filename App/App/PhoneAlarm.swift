import Foundation
import UserNotifications
#if canImport(AlarmKit)
import ActivityKit
import AlarmKit
import SwiftUI

@available(iOS 26, *) private struct WakeData: AlarmMetadata {}

/// The iPhone's own alarm, which also rings when it is silent.
@available(iOS 26, *) enum PhoneAlarm {
    /// The same for each day of the week, so that the old one is always replaced.
    private static func id(_ day: Int) -> UUID { UUID(uuidString: "5B1C0B5E-0000-4000-8000-00000000000\(day)")! }
    private static let week: [Int: Locale.Weekday] = [1: .sunday, 2: .monday, 3: .tuesday, 4: .wednesday, 5: .thursday, 6: .friday, 7: .saturday]

    static func ask() async -> Bool { (try? await AlarmManager.shared.requestAuthorization()) == .authorized }

    static func set(_ times: [Int: Int], once: Date?) async -> Bool {
        let m = AlarmManager.shared
        for d in 0...7 { try? m.cancel(id: id(d)) }
        guard !times.isEmpty || once != nil else { return true }
        guard m.authorizationState == .authorized else { return false }
        let title = LocalizedStringResource(stringLiteral: tr("Time to get up")), alert: AlarmPresentation.Alert
        if #available(iOS 26.1, *) { alert = .init(title: title) } else { alert = .init(title: title, stopButton: AlarmButton(text: LocalizedStringResource(stringLiteral: tr("Stop")), textColor: .white, systemImageName: "stop.fill")) }
        var all = true
        var plan: [(Int, Alarm.Schedule)] = times.compactMap { d, t in week[d].map { (d, .relative(.init(time: .init(hour: t / 60, minute: t % 60), repeats: .weekly([$0])))) } }
        // Number 0 is the alarm for a single day.
        if let once { plan.append((0, .fixed(once))) }
        for (d, when) in plan {
            let about = AlarmAttributes<WakeData>(presentation: AlarmPresentation(alert: alert), metadata: WakeData(), tintColor: .orange)
            do { _ = try await m.schedule(id: id(d), configuration: .alarm(schedule: when, attributes: about)) } catch { all = false }
        }
        return all
    }
}
#endif

/// The second try: the iPhone rings when the band didn't get the person out of bed.
enum SecondTry {
    static var ringsAloud: Bool { if #available(iOS 26, *) { true } else { false } }
    @MainActor private static var last: Task<Void, Never>?

    @MainActor static func set(_ a: WakeAlarm) {
        let center = UNUserNotificationCenter.current(), names = (0...7).map { "again\($0)" }
        var times: [Int: Int] = [:]
        if a.isOn, let later = a.secondTry {
            for d in a.days where !a.isSkipped(d) { let t = a.time(on: d) + later; times[t >= 1_440 ? d % 7 + 1 : d] = t % 1_440 }
        }
        // Somebody who snoozes isn't rung out of it before the band has come again.
        if a.isSnoozed() { times[Calendar.current.component(.weekday, from: .now)] = nil }
        let once = a.secondTry.flatMap { later in (a.isSnoozed() ? a.later : a.onceAhead()).map { $0.addingTimeInterval(Double(later) * 60) } }.flatMap { $0 > .now ? $0 : nil }
        // One after the other, or two changes in a row would mix.
        let before = last
        last = Task {
            await before?.value
            center.removePendingNotificationRequests(withIdentifiers: names)
            var rings = false
            #if canImport(AlarmKit)
            if #available(iOS 26, *) { rings = await PhoneAlarm.set(times, once: once) }
            #endif
            guard !rings else { return }
            if let once {
                let c = UNMutableNotificationContent(); c.title = tr("Time to get up"); c.sound = .default
                try? await center.add(UNNotificationRequest(identifier: "again0", content: c, trigger: UNCalendarNotificationTrigger(dateMatching: Calendar.current.dateComponents([.year, .month, .day, .hour, .minute], from: once), repeats: false)))
            }
            for (d, t) in times {
                let c = UNMutableNotificationContent(); c.title = tr("Time to get up"); c.sound = .default
                try? await center.add(UNNotificationRequest(identifier: "again\(d)", content: c, trigger: UNCalendarNotificationTrigger(dateMatching: DateComponents(hour: t / 60, minute: t % 60, weekday: d), repeats: true)))
            }
        }
    }
    static func ask() async {
        #if canImport(AlarmKit)
        if #available(iOS 26, *), await PhoneAlarm.ask() { return }
        #endif
        _ = await Notices.ask()
    }
}
