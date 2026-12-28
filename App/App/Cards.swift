import ActivityKit
import Link
import SwiftUI

/// Syncing, the time until bed and the alarm on the Lock Screen and in the Dynamic Island.
/// iOS only starts these while the app is on screen. From iOS 26 on it takes a time as well and then starts them by itself.
@MainActor enum Cards {
    typealias Card = Activity<CardAttributes>

    nonisolated static func key(_ k: CardAttributes.Kind) -> String { "card.\(k.rawValue)" }
    private static func isOn(_ k: CardAttributes.Kind) -> Bool { UserDefaults.standard.object(forKey: key(k)) as? Bool ?? true }
    private static func all(_ k: CardAttributes.Kind) -> [Card] { Card.activities.filter { $0.attributes.kind == k && $0.activityState != .dismissed && $0.activityState != .ended } }
    private static func isWaiting(_ c: Card) -> Bool { if #available(iOS 26, *) { c.activityState == .pending } else { false } }
    private static func end(_ cards: [Card]) { for c in cards { Task { await c.end(nil, dismissalPolicy: .immediate) } } }
    private static func change(_ c: Card, _ s: CardAttributes.ContentState, stale: Date?) { if c.content.state != s { Task { await c.update(.init(state: s, staleDate: stale, relevanceScore: 50)) } } }

    /// Nil when iOS doesn't allow it right now. It is tried again when the app is opened.
    private static func begin(_ k: CardAttributes.Kind, at start: Date, _ s: CardAttributes.ContentState, stale: Date?, title: String) -> Card? {
        guard ActivityAuthorizationInfo().areActivitiesEnabled else { return nil }
        let about = CardAttributes(kind: k, begins: start, language: AppLanguage.current.locale.identifier), content = ActivityContent(state: s, staleDate: stale, relevanceScore: 50)
        if start.timeIntervalSinceNow < 2 { return try? Card.request(attributes: about, content: content) }
        guard #available(iOS 26, *) else { return nil }
        // Without a sound of its own. The messages make one if they are switched on.
        let words = LocalizedStringResource(stringLiteral: title)
        return try? Card.request(attributes: about, content: content, pushType: nil, style: .standard, alertConfiguration: .init(title: words, body: words, sound: .named("silence.caf")), start: start)
    }

    /// One that was shown and swiped away doesn't come back.
    private static func wasShown(_ k: CardAttributes.Kind, _ start: Date, within: TimeInterval) -> Bool {
        (UserDefaults.standard.object(forKey: "cardShown.\(k.rawValue)") as? Date).map { $0 <= .now && abs($0.timeIntervalSince(start)) < within } ?? false
    }
    private static func note(_ k: CardAttributes.Kind, _ start: Date) { UserDefaults.standard.set(start, forKey: "cardShown.\(k.rawValue)") }

    // MARK: Bed

    /// - Parameter at: when to be in bed. Nil while it isn't known, which leaves what is planned.
    static func bed(_ at: Date?) {
        let old = all(.bed), over = old.filter { !isWaiting($0) && ($0.content.state.until ?? .distantPast) < .now - 1_800 }
        end(isOn(.bed) ? over : old)
        let wish = Bedtime.saved
        let own = wish.isAutomatic ? nil : Calendar.current.nextDate(after: .now, matching: DateComponents(hour: wish.minutes / 60, minute: wish.minutes % 60), matchingPolicy: .nextTime)
        guard isOn(.bed), let at = own ?? (wish.isAutomatic ? at : nil), at > .now else { return }
        let start = at - 3_600, s = CardAttributes.ContentState(from: start, until: at)
        let live = old.filter { c in !over.contains { $0.id == c.id } }
        if let c = live.first {
            // One's own bedtime of tomorrow must not change the card of tonight.
            if !isWaiting(c), let u = c.content.state.until, abs(u.timeIntervalSince(at)) > 6 * 3_600 { return }
            if !isWaiting(c) || abs(c.attributes.begins.timeIntervalSince(start)) < 300 { change(c, s, stale: at); return }
        } else if wasShown(.bed, start, within: 6 * 3_600) { return }
        guard begin(.bed, at: start, s, stale: at, title: tr("Time for bed soon")) != nil else { live.first.map { change($0, s, stale: at) }; return }
        note(.bed, max(start, .now)); end(live)
    }

    // MARK: Alarm

    static func alarm(_ a: WakeAlarm) {
        let old = all(.alarm), waiting = old.filter(isWaiting), shown = old.filter { !isWaiting($0) }
        guard isOn(.alarm), a.isActive() || a.isRinging() else { end(old); return }
        if a.isSnoozed(), let later = a.later {
            let s = CardAttributes.ContentState(from: shown.first?.content.state.isSnoozed == true ? shown.first?.content.state.from : .now, until: later, isSnoozed: true, snooze: a.snooze)
            if let c = shown.first { change(c, s, stale: later) } else { _ = begin(.alarm, at: .now, s, stale: later, title: "") }
            return
        }
        if !a.isRinging() { end(shown) }
        guard let next = a.next() else { end(waiting); return }
        let s = CardAttributes.ContentState(until: next, snooze: a.snooze)
        if let c = waiting.first, abs(c.attributes.begins.timeIntervalSince(next)) < 30 { change(c, s, stale: nil); end(Array(waiting.dropFirst())); return }
        // An old one that can't be replaced right now would ring at the wrong time, so it goes in any case.
        _ = begin(.alarm, at: next, s, stale: nil, title: tr("Time to get up"))
        end(waiting)
    }

    // MARK: Syncing

    private static var syncing: Card?, told = Date.distantPast

    /// Only when there is a lot to fetch. A few minutes are over before anybody looks.
    static func sync(_ s: Sync) {
        switch s {
        case .running(let at?):
            guard isOn(.sync), Date.now.timeIntervalSince(told) > 3 else { return }
            if let c = syncing {
                told = .now
                Task { await c.update(.init(state: .init(from: c.content.state.from, until: at), staleDate: .now + 300)) }
            } else if Date.now.timeIntervalSince(at) > 900 { told = .now; syncing = begin(.sync, at: .now, .init(from: at, until: at), stale: .now + 300, title: "") }
        case .running: break
        case .done:
            guard let c = syncing else { return }
            syncing = nil
            Task { await c.end(.init(state: .init(isDone: true), staleDate: nil), dismissalPolicy: .after(.now + 5)) }
        default: end(all(.sync)); syncing = nil
        }
    }

    /// What a stopped app left behind.
    static func tidy() { end(all(.sync).filter { $0.id != syncing?.id }) }
}

/// Which of them the person wants.
struct CardSettings: View {
    @Environment(Model.self) private var model
    @AppStorage(Cards.key(.sync)) private var sync = true
    @AppStorage(Cards.key(.bed)) private var bed = true
    @AppStorage(Cards.key(.alarm)) private var alarm = true

    var body: some View {
        SettingsSection {
            Toggle("Syncing", isOn: $sync).switchTint().onChange(of: sync) { if !sync { Cards.sync(.idle) } }
            Toggle("Time for bed", isOn: $bed).switchTint().onChange(of: bed) { model.planMessages() }
            Toggle("Alarm and snooze", isOn: $alarm).switchTint().onChange(of: alarm) { model.planMessages() }
        } header: { Text("Live Activities") } footer: {
            VStack(alignment: .leading, spacing: 6) {
                if #available(iOS 26, *) { Text("On the Lock Screen and in the Dynamic Island. Syncing shows when it began while Loop was open and takes longer.") }
                else { Text("On the Lock Screen and in the Dynamic Island. Before iOS 26 they only start while Loop is open.") }
                if let t = Training.trouble { Text(verbatim: t) }
            }
        }
    }
}

#if DEBUG
extension Cards {
    /// Made-up cards to look at: `-card sync`, `bed`, `ring` or `snooze`.
    static func trial(_ what: String) {
        for k in ["bed", "alarm"] { UserDefaults.standard.removeObject(forKey: "cardShown.\(k)") }
        end(all(.bed) + all(.alarm) + all(.sync))
        Task {
            try? await Task.sleep(for: .seconds(1))
            switch what {
            case "sync": for i in 0..<20 { sync(.running(upTo: .now - Double(20 - i) * 3_600)); try? await Task.sleep(for: .seconds(3.2)) }; sync(.done(.now))
            case "bed": bed(.now + 1_500)
            default:
                var a = WakeAlarm(); a.once = .now + 15; a.snooze = 5
                if what == "snooze" { a.once = .now - 5; a.later = .now + 20 }
                a.save(); alarm(a)
            }
        }
    }
}
#endif
