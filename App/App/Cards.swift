import ActivityKit
import Engine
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
    private static func change(_ c: Card, _ s: CardAttributes.ContentState, stale: Date?) { if c.content.state != s { Task { await c.update(.init(state: s, staleDate: stale, relevanceScore: weight(c.attributes.kind))) } } }
    /// iOS shows what matters more. A workout has 100, and what is always there steps back for everything.
    private static func weight(_ k: CardAttributes.Kind) -> Double { k == .always ? 10 : 50 }

    /// Nil when iOS doesn't allow it right now. It is tried again when the app is opened.
    private static func begin(_ k: CardAttributes.Kind, at start: Date, _ s: CardAttributes.ContentState, stale: Date?, title: String) -> Card? {
        guard ActivityAuthorizationInfo().areActivitiesEnabled else { return nil }
        let about = CardAttributes(kind: k, begins: start, language: AppLanguage.current.locale.identifier), content = ActivityContent(state: s, staleDate: stale, relevanceScore: weight(k))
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

    /// The person is awake, so the card of the alarm that rang goes. One that waits for the next stays.
    static func stopAlarm() { end(all(.alarm).filter { !isWaiting($0) }) }

    // MARK: What is always there

    private static var toldPulse = Date.distantPast

    /// iOS lets one stay for eight hours, and only the open app may start a new one.
    static func always(_ model: Model) {
        guard model.source != .opening else { return }
        let old = all(.always), wish = AlwaysShown.saved, strap = model.strap
        guard wish != .nothing, let s = wish.state(model, beat: strap.beat) else { end(old); strap.keepsPulse = false; return }
        let isOpen = UIApplication.shared.applicationState == .active
        if let c = old.first, !isOpen || Date.now.timeIntervalSince(c.attributes.begins) < 3 * 3_600 { change(c, s, stale: stale(wish)); end(Array(old.dropFirst())) }
        else if isOpen, begin(.always, at: .now, s, stale: stale(wish), title: "") != nil { end(old) }
        strap.carried = { [weak model, weak strap] beat in
            guard Date.now.timeIntervalSince(toldPulse) >= 10, let model else { return }
            toldPulse = .now
            // Once it is gone, the band needn't send its pulse any longer.
            guard let c = all(.always).first, AlwaysShown.saved == .pulse, let s = AlwaysShown.pulse.state(model, beat: beat) else { strap?.keepsPulse = false; return }
            Task { await c.update(.init(state: s, staleDate: .now + 120, relevanceScore: weight(.always))) }
        }
        strap.keepsPulse = wish == .pulse && !all(.always).isEmpty
    }
    private static func stale(_ w: AlwaysShown) -> Date? { w == .pulse ? .now + 120 : nil }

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
    static func endAll() { end(Card.activities) }
    static func tidy() { end(all(.sync).filter { $0.id != syncing?.id }) }
}

/// The one value that stays in the Dynamic Island.
enum AlwaysShown: String, CaseIterable {
    case nothing, byTime, pulse, recovery, strain, steps, energy
    static let key = "alwaysShown"
    static var saved: Self { UserDefaults.standard.string(forKey: key).flatMap(Self.init) ?? .nothing }
    var name: LocalizedStringKey { switch self { case .nothing: "Off"; case .byTime: "By time of day"; case .pulse: "Heart rate"; case .recovery: "Recovery"; case .strain: "Strain"; case .steps: "Steps"; case .energy: "Energy left" } }

    /// In the morning the recovery, then the strain, and from three hours before bed on the bedtime.
    @MainActor private func now(_ bed: Date?) -> Self? {
        guard self == .byTime else { return self }
        if let bed, bed.timeIntervalSinceNow < 3 * 3_600 { return nil }
        return Calendar.current.component(.hour, from: .now) < 11 ? .recovery : .strain
    }

    @MainActor func state(_ model: Model, beat: Int?) -> CardAttributes.ContentState? {
        let day = Calendar.current.startOfDay(for: .now), r = model.days[day], bed = model.tonight(day)?.bed
        func value(_ k: Self) -> CardAttributes.Value {
            switch k {
            case .recovery:
                let v = r.flatMap(Score.recovery.value), tone = v.map { v in switch Scale.recovery(v) { case .high: "green"; case .medium: "yellow"; case .low: "pulse" } }
                return .init(icon: "arrow.clockwise.heart.fill", name: tr("Recovery"), text: v.map { "\($0.digits(0)) %" } ?? "–", tone: tone ?? "green")
            case .steps: return .init(icon: "figure.walk", name: tr("Steps"), text: r?.daily.steps.map { Double($0).digits(0) } ?? "–", tone: "steps")
            case .energy: return .init(icon: "battery.75percent", name: tr("Energy left"), text: r.flatMap { EnergyDay($0, dayStart: Int(day.timeIntervalSince1970), now: Int(Date.now.timeIntervalSince1970)) }.map { "\($0.now.digits(0)) %" } ?? "–", tone: "energy")
            case .pulse: return .init(icon: "heart.fill", name: tr("Heart rate"), text: beat.map(String.init) ?? "–", tone: "pulse")
            default: return .init(icon: "bolt.fill", name: tr("Strain"), text: r.flatMap(Score.strain.value)?.digits(1) ?? "–", tone: "strain")
            }
        }
        guard self != .nothing else { return nil }
        let k = now(bed)
        var s = CardAttributes.ContentState()
        s.main = k.map(value) ?? .init(icon: "moon.zzz.fill", name: tr("Bedtime"), text: bed?.formatted(.inApp.hour().minute()) ?? "–", tone: "bed")
        s.others = [Self.recovery, .strain, .steps, .energy].filter { $0 != k }.prefix(3).map(value)
        return s
    }
}

/// Which of them the person wants.
struct CardSettings: View {
    @Environment(Model.self) private var model
    @AppStorage(Cards.key(.sync)) private var sync = true
    @AppStorage(Cards.key(.bed)) private var bed = true
    @AppStorage(Cards.key(.alarm)) private var alarm = true
    @AppStorage(AlwaysShown.key) private var always = AlwaysShown.nothing

    var body: some View {
        SettingsSection {
            RowPicker("Always there", selection: $always) { ForEach(AlwaysShown.allCases, id: \.self) { Text($0.name).tag($0) } }.onChange(of: always) { Cards.always(model) }
        } header: { Text("Live Activities") } footer: {
            Text(always == .pulse ? "The band sends its pulse all the time for this, which uses more battery. iOS ends it after eight hours, and opening Loop starts it again." : "One value in the Dynamic Island and on the Lock Screen. Workouts, bedtime and the alarm take its place while they run. iOS ends it after eight hours, and opening Loop starts it again.")
        }
        SettingsSection {
            Toggle("Syncing", isOn: $sync).switchTint().onChange(of: sync) { if !sync { Cards.sync(.idle) } }
            Toggle("Time for bed", isOn: $bed).switchTint().onChange(of: bed) { model.planMessages() }
            Toggle("Alarm and snooze", isOn: $alarm).switchTint().onChange(of: alarm) { model.planMessages() }
        } header: { EmptyView() } footer: {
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
        end(all(.bed) + all(.alarm) + all(.sync) + all(.always))
        Task {
            try? await Task.sleep(for: .seconds(1))
            switch what {
            case "sync": for i in 0..<20 { sync(.running(upTo: .now - Double(20 - i) * 3_600)); try? await Task.sleep(for: .seconds(3.2)) }; sync(.done(.now))
            case "bed": bed(.now + 1_500)
            case "over": UserDefaults.standard.set(true, forKey: key(.bed)); _ = begin(.bed, at: .now, .init(from: .now - 3_600, until: .now - 60), stale: nil, title: "")
            case "always": always(.shared)
            default:
                var a = WakeAlarm(); a.once = .now + 15; a.snooze = 5
                if what == "snooze" { a.once = .now - 5; a.later = .now + 20 }
                a.save(); alarm(a)
            }
        }
    }
}
#endif
