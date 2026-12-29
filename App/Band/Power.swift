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
                uses("Moving sky", "Only on Today")
            }
        }
        .haptic(.selection, trigger: rhythm)
    }

    private func uses(_ name: LocalizedStringKey, _ when: LocalizedStringKey) -> some View {
        LabeledContent { Text(when) } label: { Text(name) }.lineLimit(1).minimumScaleFactor(0.7)
    }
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
