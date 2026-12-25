import Foundation

/// The scores WHOOP keeps to itself, rebuilt so that they come out as close to WHOOP's as is known today.
///
/// The shapes of recovery, sleep performance, sleep need and the day's strain, and the constants they start with, come from
/// majcheradam/whoop-formulas (MIT). There they were compared with 195 to 404 real WHOOP scores of ONE person and missed by 4.3 points
/// (recovery), 1.6 points (sleep), 3 minutes (need) and 1.1 of 21 (day strain). NOOP's own missed by 13.2, 9.1, 131 and 4.7.
/// Constants are personal, so `fitted(to:)` adjusts them to a person's own WHOOP export.
public struct Formulas: Codable, Equatable, Sendable {
    public var recovery = [0.630701, 2.959245, 5.13287, 3.871758, 0.512569, -1.217057, -0.62106, 0.196624, 0.197666, -0.119744]
    public var performance = [70.963977, 8.351301, 0.448588, 0.191134, 0.373415, -33.75389]
    /// Minutes needed before anything is added (WHOOP names 7.6 hours as the average), then how strain adds to it,
    /// and which share of the missing sleep is carried into the next night.
    public var need = [456, 9.570884, -0.281572, 0.156237, 0.57]
    public var day = [8.531223, 0.010644, 3.756623, 5.991151, 0.31265]

    public init() {}

    static let fewestNights = 4, mostDebt = 120.0, unknownConsistency = 80.0

    // MARK: Recovery

    /// - Parameter before: HRV of the nights before, oldest first. Four are needed, thirty are used.
    public func recovery(hrv: Double, before: [Double], performance: Double, consistency: Double?) -> Double? {
        guard let x = Self.recoveryInputs(hrv: hrv, before: before, performance: performance, consistency: consistency) else { return nil }
        return Self.recovery(recovery, x)
    }

    static func recoveryInputs(hrv: Double, before: [Double], performance: Double, consistency: Double?) -> [Double]? {
        let past = before.suffix(30).filter { $0 > 0 }.map(log)
        guard hrv > 0, past.count >= fewestNights else { return nil }
        let week = log(hrv) - median(past.suffix(7)), month = log(hrv) - median(past), mean = past.reduce(0, +) / Double(past.count)
        // The spread of a few nights says little, so until two weeks are full it leans on the usual 0.15.
        let lean = Double(max(0, 14 - past.count)), squares = past.reduce(0) { $0 + ($1 - mean) * ($1 - mean) }
        let spread = max(0.001, ((squares + lean * 0.15 * 0.15) / (Double(past.count - 1) + lean)).squareRoot())
        let sleep = (performance - 75) / 10
        return [1, week, week * week, month * month, month / spread, max(month - week, 0), log(spread / 0.15),
                sleep, min(sleep + 1, 0), ((consistency ?? unknownConsistency) - 60) / 20]
    }

    static func recovery(_ k: [Double], _ x: [Double]) -> Double {
        100 / (1 + exp(-zip(k, x).reduce(0) { $0 + $1.0 * $1.1 }))
    }

    // MARK: Sleep

    /// Sleep performance from 0 to 100. `efficiency` and `consistency` are percentages.
    public func performance(asleep: Double, need: Double, consistency: Double?, efficiency: Double) -> Double {
        Self.performance(performance, [min(asleep / max(need, 1), 1), consistency ?? Self.unknownConsistency, efficiency])
    }

    static func performance(_ k: [Double], _ x: [Double]) -> Double {
        min(100, max(0, k[0] / (1 + exp(-k[1] * (x[0] - k[2]))) + k[3] * x[1] + k[4] * x[2] + k[5]))
    }

    /// Minutes of sleep needed tonight. `strain` is that of the day before, from 0 to 21.
    public func need(strain: Double?, debt: Double, naps: Double) -> Double {
        max(180, Self.need(need, [strain ?? 9]) + debt - naps)
    }

    static func need(_ k: [Double], _ x: [Double]) -> Double {
        let s = max(x[0], 1)
        return k[0] + k[1] * pow(s, k[2]) * exp(k[3] * s)
    }

    public func debt(needed: Double, slept: Double) -> Double { min(Self.mostDebt, max(0, need[4] * (needed - slept))) }

    /// How alike the last nights were, from 0 to 100: how much of the time in bed fell on the same hours as the nights before.
    /// WHOOP doesn't say how it calculates its own. This one is only a stand-in with the same meaning.
    public static func consistency(tonight: Range<Int>, before: [Range<Int>]) -> Double? {
        guard !before.isEmpty else { return nil }
        let shares = before.map { b -> Double in
            // The same hours, so many days earlier.
            let days = Int((Double(tonight.lowerBound - b.lowerBound) / 86_400).rounded()), a = b.lowerBound + days * 86_400, e = b.upperBound + days * 86_400
            let apart = Double(abs(a - tonight.lowerBound) + abs(e - tonight.upperBound))
            return 1 - apart / Double(max(tonight.count, 3_600))
        }
        return min(100, max(0, shares.reduce(0, +) / Double(shares.count) * 100))
    }

    // MARK: Strain

    /// The day's strain from 0 to 21.
    /// - Parameters:
    ///   - minutes: average pulse of each minute that was measured.
    ///   - awake: how many of them were awake. WHOOP's days hardly ever end below 4, which comes from a whole day of being up,
    ///     so that part grows with the hours and a morning doesn't start with it.
    public func strain(minutes: [Double], awake: Int, resting: Double, highest: Double) -> Double {
        guard highest > resting else { return 0 }
        let load = minutes.reduce(0) { $0 + Self.load(($1 - resting) / (highest - resting), steepness: day[3], from: day[4]) }
        return min(21, max(0, day[2] * min(1, Double(awake) / 960) + day[0] * log1p(day[1] * load)))
    }

    static func load(_ intensity: Double, steepness: Double, from: Double) -> Double {
        let x = min(1.1, max(-0.29, intensity)), z = min(50, max(-50, (x - from) / 0.015))
        return exp(steepness * (x - 0.5)) / (1 + exp(-z))
    }

    /// WHOOP's zones start at these shares of the heart rate reserve, the range between resting and highest.
    public static let zones = [0.4, 0.6, 0.7, 0.8, 0.9]

    static func median(_ v: some Collection<Double>) -> Double {
        let s = v.sorted(), n = s.count
        return n == 0 ? 0 : n % 2 == 1 ? s[n / 2] : (s[n / 2 - 1] + s[n / 2]) / 2
    }
}
