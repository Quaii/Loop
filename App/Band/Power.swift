import CoreMotion
import Link
import SwiftUI

/// How often the band is asked for what it has recorded. Every transfer costs the band and the iPhone power, and nothing is lost by waiting.
enum Rhythm: String, CaseIterable, Identifiable {
    case automatic, often, hourly, rarely
    static let key = "syncRhythm"
    static var current: Rhythm { UserDefaults.standard.string(forKey: key).flatMap(Rhythm.init) ?? .automatic }
    var id: Self { self }
    var name: LocalizedStringKey { switch self { case .automatic: "Automatic"; case .often: "Every 15 minutes"; case .hourly: "Every hour"; case .rarely: "Every 3 hours" } }

    func seconds(battery: Double?) -> Double {
        switch self {
        case .automatic: (battery ?? 100) <= 30 || ProcessInfo.processInfo.isLowPowerModeEnabled ? 3_600 : 1_800
        case .often: 900
        case .hourly: 3_600
        case .rarely: 10_800
        }
    }
}

struct PowerPage: View {
    @Environment(Model.self) private var model
    @AppStorage(Rhythm.key) private var rhythm = Rhythm.automatic

    var body: some View {
        SettingsForm(Text("Power saving")) {
            SettingsSection {
                ForEach(Rhythm.allCases) { r in ChoiceRow(isPicked: rhythm == r) { rhythm = r; model.strap.setRhythm() } label: { Text(r.name) } }
            } header: { Text("Sync") } footer: { Text("Automatic is every half hour, and every hour once the band is at 30 % or your iPhone saves power. The band keeps everything until then, so nothing gets lost. Opening the app always syncs.") }
            SettingsSection("What uses power") {
                uses("Live heart rate", "Only while you see it")
                uses("Workout in the app", "Until you end it")
                uses("Route", "Only when switched on")
                uses("Moving sky", "Only on Home")
            }
        }
        .haptic(.selection, trigger: rhythm)
    }

    private func uses(_ name: LocalizedStringKey, _ when: LocalizedStringKey) -> some View {
        LabeledContent { Text(when) } label: { Text(name) }.lineLimit(1).minimumScaleFactor(0.7)
    }
}

/// What each band can measure, and how sure the app can be of it.
struct AbilitiesPage: View {
    @Environment(Model.self) private var model
    private enum Can: CaseIterable {
        case yes, estimate, trial, no
        var icon: String { switch self { case .yes: "checkmark.circle.fill"; case .estimate: "circle.lefthalf.filled"; case .trial: "circle.dotted"; case .no: "minus" } }
        var name: LocalizedStringKey { switch self { case .yes: "Measured by the band"; case .estimate: "Estimated from it"; case .trial: "Experimental"; case .no: "Not possible" } }
    }
    private static let rows: [(name: LocalizedStringKey, four: Can, five: Can, mg: Can)] = [
        ("Heart rate", .yes, .yes, .yes), ("HRV", .yes, .yes, .yes), ("Sleep stages", .estimate, .estimate, .estimate), ("Recovery and strain", .estimate, .estimate, .estimate),
        ("Breathing rate", .estimate, .estimate, .estimate), ("Skin temperature", .estimate, .yes, .yes), ("Steps", .estimate, .yes, .yes), ("Energy", .estimate, .estimate, .estimate),
        ("Stress", .estimate, .estimate, .estimate), ("Workouts", .estimate, .estimate, .estimate), ("Alarm", .yes, .trial, .trial), ("Double tap", .yes, .yes, .yes),
        ("ECG", .no, .no, .trial), ("Blood oxygen", .no, .no, .no), ("Blood pressure", .no, .no, .no),
    ]

    var body: some View {
        let own = model.strap.paired.map { $0.family == "whoop4" ? 0 : $0.model == "MG" ? 2 : 1 }
        SettingsForm(Text("What the band can do")) {
            SettingsSection {
                HStack(spacing: 0) {
                    Spacer(minLength: 0)
                    ForEach(Array(["4.0", "5.0", "MG"].enumerated()), id: \.offset) { i, n in Text(verbatim: n).font(.subheadline.weight(.semibold)).foregroundStyle(own == i ? .primary : .secondary).frame(width: 46) }
                }
                .accessibilityHidden(true)
                ForEach(Array(Self.rows.enumerated()), id: \.offset) { _, r in
                    HStack(spacing: 0) {
                        Text(r.name).lineLimit(1).minimumScaleFactor(0.7)
                        Spacer(minLength: 6)
                        ForEach(Array([r.four, r.five, r.mg].enumerated()), id: \.offset) { i, c in mark(c).foregroundStyle(own == i ? .primary : .secondary).frame(width: 46) }
                    }
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel(Text(r.name) + Text(verbatim: ": WHOOP 4.0, ") + Text(r.four.name) + Text(verbatim: "; 5.0, ") + Text(r.five.name) + Text(verbatim: "; MG, ") + Text(r.mg.name))
                }
            }
            SettingsSection("Signs") { ForEach(Can.allCases, id: \.self) { c in HStack(spacing: 12) { mark(c).frame(width: 26); Text(c.name) } } }
            SettingsSection("Good to know") {
                Text("The band sends blood oxygen only as raw light values that nobody outside WHOOP can turn into percent. Days imported from WHOOP have it.")
                Text("From firmware 50.43 on, a band keeps its recordings from other apps. Don't update the band in the WHOOP app if you want to use it here.")
                Text("One band talks to one app at a time. While WHOOP, NOOP or a similar app is connected, nothing arrives here.")
                Text("All values are estimates for everyday life and not a medical check.")
            }
        }
    }

    private func mark(_ c: Can) -> some View { Image(systemName: c.icon).font(.body.weight(.semibold)).opacity(c == .no ? 0.5 : 1) }
}

/// The steps the iPhone has counted itself.
@MainActor enum PhoneSteps {
    static let key = "phoneSteps"
    static var isOn: Bool { UserDefaults.standard.bool(forKey: key) && CMPedometer.isStepCountingAvailable() }
    private static let counter = CMPedometer()

    /// The finished days of the last week, which is as far back as iOS keeps them. Asks for permission the first time.
    static func lastDays() async -> [String: Int] {
        guard CMPedometer.isStepCountingAvailable() else { return [:] }
        let today = Calendar.current.startOfDay(for: .now)
        var out: [String: Int] = [:]
        for back in 1...6 {
            guard let from = Calendar.current.date(byAdding: .day, value: -back, to: today), let to = Calendar.current.date(byAdding: .day, value: 1, to: from) else { continue }
            let n: Int? = await withCheckedContinuation { done in counter.queryPedometerData(from: from, to: to) { @Sendable d, _ in done.resume(returning: d?.numberOfSteps.intValue) } }
            if let n { out[Model.key(from)] = n }
        }
        return out
    }
}
