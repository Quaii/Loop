import Foundation
import Vault

/// Looks things up in the person's own days, for the coach. It answers in plain words and numbers, and says what is missing.
public struct Lookup: Sendable {
    public enum Value: String, CaseIterable, Sendable {
        case recovery, sleepHours = "sleep_hours", sleepScore = "sleep_score", strain, stress, hrv, restingPulse = "resting_pulse", breathing, skinTemperature = "skin_temperature", steps, energy = "energy_kcal", deep = "deep_minutes", rem = "rem_minutes", regularity
        public func of(_ r: DayRecord) -> Double? {
            // Values of a night that still goes on would be wrong.
            if r.stillAsleep == true, ![.strain, .stress, .steps, .energy].contains(self) { return nil }
            return switch self {
            case .recovery: r.daily.recovery; case .sleepHours: r.daily.totalSleepMin.map { $0 / 60 }; case .sleepScore: r.rest; case .strain: r.daily.strain.map(Scale.strain); case .stress: r.stress?.average
            case .hrv: r.daily.avgHrv; case .restingPulse: r.daily.restingHr.map(Double.init); case .breathing: r.daily.respRateBpm; case .skinTemperature: r.daily.skinTempC; case .steps: r.daily.steps.map(Double.init)
            case .energy: r.daily.activeKcalEst; case .deep: r.daily.deepMin; case .rem: r.daily.remMin; case .regularity: r.consistency
            }
        }
        /// With its unit, for a model that would take one value for another.
        var words: String {
            switch self {
            case .recovery: "recovery in %"; case .sleepHours: "hours asleep"; case .sleepScore: "sleep score in %"; case .strain: "strain (0 to 21)"; case .stress: "stress (0 to 3)"; case .hrv: "HRV in ms"; case .restingPulse: "resting pulse in heartbeats per minute"
            case .breathing: "breaths per minute"; case .skinTemperature: "skin temperature in °C"; case .steps: "steps a day"; case .energy: "active energy in kcal"; case .deep: "minutes of deep sleep"; case .rem: "minutes of REM sleep"; case .regularity: "regularity in %"
            }
        }
        var digits: Int { switch self { case .sleepHours, .strain, .stress, .breathing, .skinTemperature: 1; default: 0 } }
        public func text(_ v: Double) -> String { String(format: "%.\(digits)f", v) }
    }

    private let days: [String: DayRecord], workouts: [String: [String]], today: Int
    /// - Parameter workouts: by day, already in words.
    public init(_ days: [DayRecord], workouts: [String: [String]], today: String) { self.days = Dictionary(days.map { ($0.day, $0) }, uniquingKeysWith: { $1 }); self.workouts = workouts; self.today = Vault.day(key: today) ?? 0 }

    /// Every value of each day between two dates, at most 62 days.
    public func days(from: String, to: String) -> String {
        guard let a = Vault.day(key: from), let b = Vault.day(key: to), a <= b else { return "Error: give two dates as yyyy-MM-dd, the earlier one first." }
        guard b - a < 62 else { return "Error: at most 62 days at once. Use the trend tool for longer times." }
        var out = ["day; " + Value.allCases.map(\.rawValue).joined(separator: "; ") + "; workouts"], none: [String] = []
        for d in a...b {
            let k = Vault.key(d)
            guard let r = days[k] else { none.append(k); continue }
            out.append(([k] + Value.allCases.map { v in v.of(r).map(v.text) ?? "missing" } + [workouts[k]?.joined(separator: ", ") ?? "none"]).joined(separator: "; "))
        }
        if !none.isEmpty { out.append("No recording on: " + none.joined(separator: ", ")) }
        return out.joined(separator: "\n")
    }

    /// Every value in the last 30 days against the 30 before, and which ones there aren't.
    public func months() -> String {
        func mean(_ v: Value, _ from: Int) -> String? { let x = (0..<30).compactMap { days[Vault.key(today - from - $0)].flatMap(v.of) }; return x.isEmpty ? nil : v.text(x.reduce(0, +) / Double(x.count)) }
        var out: [String] = [], none: [String] = []
        for v in Value.allCases { if let now = mean(v, 0) { out.append("\(v.words): \(now) now, \(mean(v, 30) ?? "unknown") before") } else { none.append(v.words) } }
        return "Averages of the last 30 days, and of the 30 days before:\n" + out.joined(separator: "\n") + (none.isEmpty ? "" : "\nLoop has no values at all of: " + none.joined(separator: ", ") + ".")
    }

    /// One day with a name before every value, for a model that can't hold a wide table.
    public func day(_ key: String) -> String {
        guard Vault.day(key: key) != nil else { return "Error: give the day as yyyy-MM-dd." }
        guard let r = days[key] else { return "No recording on \(key). Loop has no values of that day." }
        return "\(key): " + Value.allCases.map { v in "\(v.words) \(v.of(r).map(v.text) ?? "missing")" }.joined(separator: ", ") + ", workouts \(workouts[key]?.joined(separator: ", ") ?? "none")."
    }

    /// One value over a time that ends today, against the same time before.
    public func trend(_ v: Value, days n: Int) -> String {
        let n = min(max(n, 3), 730)
        func part(_ end: Int) -> [(String, Double)] { (0..<n).compactMap { i in let k = Vault.key(end - i); return days[k].flatMap(v.of).map { (k, $0) } } }
        let now = part(today), before = part(today - n)
        guard let low = now.min(by: { $0.1 < $1.1 }), let high = now.max(by: { $0.1 < $1.1 }) else { return "No values of \(v.rawValue) in the last \(n) days." }
        func mean(_ x: [(String, Double)]) -> Double { x.reduce(0) { $0 + $1.1 } / Double(x.count) }
        var out = "\(v.rawValue), last \(n) days: average \(v.text(mean(now))) from \(now.count) days with a value, lowest \(v.text(low.1)) on \(low.0), highest \(v.text(high.1)) on \(high.0)."
        out += before.count >= max(3, n / 4) ? " The \(n) days before: average \(v.text(mean(before))) from \(before.count) days." : " Too few values before that to compare."
        if now.count < n { out += " \(n - now.count) days have no value." }
        return out
    }

    /// Whether two values go together.
    public func together(_ a: Value, _ b: Value, nextDay: Bool) -> String {
        let pairs = days.compactMap { k, r -> (Double, Double)? in
            guard let x = a.of(r), let d = Vault.day(key: k), let other = days[Vault.key(d + (nextDay ? 1 : 0))], let y = b.of(other) else { return nil }
            return (x, y)
        }
        guard let k = Kinship(pairs) else { return "Too few days with both values. Ten are needed, there are \(pairs.count)." }
        let word = switch k.strength { case .none: "no connection beyond chance"; case .slight: "a slight connection"; case .clear: "a clear connection" }
        return "\(a.rawValue) and \(b.rawValue)\(nextDay ? " of the next day" : ""): r = \(String(format: "%.2f", k.r)) over \(k.days) days, \(word). It doesn't say what causes what."
    }
}
