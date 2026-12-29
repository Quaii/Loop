import Analytics
import Foundation

/// The scores WHOOP keeps to itself, rebuilt so that they come out as close to WHOOP's as is known today.
///
/// The shapes of recovery, sleep performance and sleep need, and the constants they start with, come from
/// majcheradam/whoop-formulas (MIT). There they were compared with 195 to 404 real WHOOP scores of ONE person and missed by 4.3 points
/// (recovery), 1.6 points (sleep) and 3 minutes (need). NOOP's own missed by 13.2, 9.1 and 131. BioLog (kbank918, a fork of NOOP) fitted
/// need and debt to its owner's export with another shape and comes out within a few minutes of these for the strain of ordinary days.
/// The day's strain and the regularity of sleep come from BioLog, where they were fitted to several people.
/// Constants are personal, so `fitted(to:)` adjusts them to a person's own WHOOP export.
public struct Formulas: Codable, Equatable, Sendable {
    public var recovery = [0.630701, 2.959245, 5.13287, 3.871758, 0.512569, -1.217057, -0.62106, 0.196624, 0.197666, -0.119744]
    public var performance = [70.963977, 8.351301, 0.448588, 0.191134, 0.373415, -33.75389]
    /// Minutes needed before anything is added (WHOOP names 7.6 hours as the average), then how strain adds to it,
    /// and which share of the missing sleep is carried into the next night.
    public var need = [456, 9.570884, -0.281572, 0.156237, 0.57]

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

    /// How alike the last nights were, from 0 to 100: how much of the clock tonight shares with the four nights before it, asleep or awake.
    /// The newer a night, the more it counts. From BioLog, fitted there to about 1,900 nights of six WHOOP exports and about 5 points off.
    /// - Parameter before: nights by how many days ago they were, 1 to 4. Two are needed.
    public static func consistency(tonight: Range<Int>, before: [Int: Range<Int>]) -> Double? {
        let weights = [(1, 0.373), (2, 0.282), (3, 0.195), (4, 0.150)]
        var sum = 0.0, all = 0.0, seen = 0
        for (back, w) in weights {
            guard let b = before[back] else { continue }
            let shared = max(0, min(tonight.upperBound, b.upperBound + back * 86_400) - max(tonight.lowerBound, b.lowerBound + back * 86_400))
            sum += w * (1 - Double(tonight.count + b.count - 2 * shared) / 86_400); all += w; seen += 1
        }
        return seen < 2 ? nil : min(100, max(0, (-1.113 + 2.011 * sum / all) * 100))
    }

    // MARK: Strain

    /// The day's strain from 0 to 21. The curve is BioLog's: fitted there to the full days of four WHOOP exports and tested on the person left out,
    /// 1.1 to 1.6 of 21 off. Workouts keep the curve of NOOP Forge, which was fitted to 3,760 workouts of 15 people.
    /// - Parameters:
    ///   - minutes: average pulse of each minute that was measured.
    ///   - lifting: what the muscles did, from `Lifting`.
    public static func strain(minutes: [Double], resting: Double, highest: Double, lifting: Double = 0) -> Double {
        guard highest > resting else { return 0 }
        // The load of a workout is counted in minutes at 55 % of the range, so it is worth as much here as such minutes are.
        let load = minutes.reduce(0) { $0 + Self.load(($1 - resting) / (highest - resting)) } + lifting * Self.load(StrainScorer.effortWeightReference / 100)
        return 21 * (1 - exp(-pow(load / 2_187, 0.432)))
    }

    /// What a minute adds at this share of the range between resting and highest pulse. Sitting still adds nothing.
    static func load(_ intensity: Double) -> Double {
        let x = min(1, max(0, intensity)), least = 0.189
        return max(0, x * exp(6 * x) - least * exp(6 * least))
    }

    /// WHOOP's zones start at these shares of the heart rate reserve, the range between resting and highest.
    public static let zones = [0.4, 0.6, 0.7, 0.8, 0.9]

    static func median(_ v: some Collection<Double>) -> Double {
        let s = v.sorted(), n = s.count
        return n == 0 ? 0 : n % 2 == 1 ? s[n / 2] : (s[n / 2 - 1] + s[n / 2]) / 2
    }
}
