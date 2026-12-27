import Foundation
import Vault

/// How much strain fits a day, and what is left of it.
public struct DayPlan: Equatable, Sendable {
    public enum Kind: Sendable { case rest, easy, steady, hard }
    public let kind: Kind, target: ClosedRange<Double>

    /// The better the recovery, the more. After weeks that rose quickly it stays lower.
    public init?(recovery: Double?, load: TrainingLoad?, isIll: Bool = false) {
        if isIll { kind = .rest; target = 0...8; return }
        guard let recovery else { return nil }
        let middle = 8 + 8 * min(max(recovery, 0), 100) / 100 - (load?.standing == .muchMore ? 2 : load?.standing == .more ? 1 : 0)
        target = max(4, middle - 1.5)...min(18, middle + 1.5)
        kind = recovery < 34 ? .easy : middle >= 13 ? .hard : .steady
    }
    /// Points still missing to the lower end.
    public func left(_ strain: Double?) -> Double { max(0, target.lowerBound - (strain ?? 0)) }
}

/// How much energy is left, from 0 to 100, over the day. Made from recovery, time awake, stress and movement. An estimate and nothing WHOOP has.
public struct EnergyDay: Equatable, Sendable {
    public struct Point: Equatable, Sendable, Identifiable { public let at: Int, level: Double; public var id: Int { at } }
    public let points: [Point]
    public var now: Double { points.last?.level ?? 0 }

    public init?(_ r: DayRecord, dayStart: Int, now: Int) {
        guard let recovery = r.daily.recovery, let up = r.night?.upperBound, let s = r.stress, !s.levels.isEmpty, up < now, r.stillAsleep != true else { return nil }
        let step = 86_400 / s.levels.count, naps = NightCourse.naps(r)
        var level = min(100, 38 + recovery * 0.6), out = [Point(at: up, level: level)], t = dayStart + ((up - dayStart) / step + 1) * step
        while t <= min(now, dayStart + 86_400) {
            let i = (t - dayStart) / step - 1, l = s.levels.indices.contains(i) ? s.levels[i] : StressDay.unknown, hours = Double(step) / 3_600
            let change: Double = naps.contains { $0.time.contains(t - step / 2) } ? 9 : l == StressDay.moving ? -7 : l < 0 ? -3.2 : l < 5 ? -1.2 : l < 10 ? -2.6 : l < 20 ? -4 : -6
            level = min(100, max(3, level + change * hours)); out.append(Point(at: t, level: level)); t += step
        }
        guard out.count > 1 else { return nil }
        points = out
    }
}

/// Steps so far against what is usual by this time of the day.
public struct StepsPace: Equatable, Sendable {
    /// Added up, by the end of each hour.
    public let today: [Int], usual: [Double]
    public let days: Int

    public init?(_ r: DayRecord, before: [DayRecord], hour: Int) {
        guard let now = r.stepHours, now.count == 24 else { return nil }
        let past = before.suffix(28).compactMap(\.stepHours).filter { $0.count == 24 && $0.reduce(0, +) > 300 }
        guard past.count >= 3 else { return nil }
        func sums(_ v: [Double]) -> [Double] { var n = 0.0; return v.map { n += $0; return n } }
        usual = sums((0..<24).map { h in past.reduce(0) { $0 + Double($1[h]) } / Double(past.count) })
        today = sums(now.map(Double.init)).prefix(min(max(hour + 1, 1), 24)).map { Int($0) }; days = past.count
    }
    /// Usual by now. The hour that is still going on counts in part.
    public func usual(at minute: Int) -> Double {
        let h = min(max(minute / 60, 0), 23), before = h > 0 ? usual[h - 1] : 0
        return before + (usual[h] - before) * Double(minute % 60) / 60
    }
}

/// Days or weeks in a row. Today doesn't break it as long as it isn't over.
public enum Streak {
    public static func days(until today: Int, _ isDone: (Int) -> Bool?) -> Int {
        var n = isDone(today) == true ? 1 : 0, d = today - 1
        // A day without any data neither counts nor breaks, but only one at a time.
        var gap = 0
        while true {
            switch isDone(d) { case true?: n += 1; gap = 0; case nil where gap == 0 && n > 0: gap += 1; default: return n }
            d -= 1
        }
    }
}

/// How long the band's battery will last, from how it went down since the last charge.
public struct BatteryOutlook: Codable, Equatable, Sendable {
    public struct Reading: Codable, Equatable, Sendable { public var at: Int, level: Double; public init(at: Int, level: Double) { self.at = at; self.level = level } }
    public private(set) var readings: [Reading] = []
    /// Percent a day in earlier charges, so that there is an answer right after charging too.
    public private(set) var usual: Double?
    public init() {}

    public mutating func add(_ level: Double, charging: Bool, at: Int) {
        guard 0...100 ~= level else { return }
        if charging || readings.last.map({ level > $0.level + 2 }) ?? false {
            if let rate { usual = usual.map { $0 * 0.6 + rate * 0.4 } ?? rate }
            readings = []
            if charging { return }
        }
        guard readings.last.map({ at - $0.at >= 1_800 || abs(level - $0.level) >= 1 }) ?? true else { return }
        readings.append(Reading(at: at, level: level))
        if readings.count > 400 { readings.removeFirst(readings.count - 400) }
    }

    /// Percent a day since the last charge. Needs half a day and two percent.
    public var rate: Double? {
        guard let a = readings.first, let b = readings.last, b.at - a.at >= 43_200, a.level - b.level >= 2 else { return nil }
        return (a.level - b.level) / Double(b.at - a.at) * 86_400
    }
    /// Clearly more than in earlier charges.
    public var isHigh: Bool { rate.flatMap { r in usual.map { r > $0 * 1.4 && r - $0 >= 4 } } ?? false }
    /// When it is down to 5 percent.
    public var empty: Int? {
        guard let l = readings.last, let r = rate ?? usual, r > 0.5 else { return nil }
        return l.at + Int(max(0, l.level - 5) / r * 86_400)
    }
}

extension Formulas {
    /// One line of how a score came about: how many points it brought or cost.
    public struct Share: Equatable, Sendable, Identifiable {
        public enum Kind: Sendable { case start, variability, sleep, regularity, duration, efficiency }
        public let kind: Kind, points: Double
        public var id: Kind { kind }
    }

    /// The recovery in steps, beginning with a night on which everything is as usual. They add up to the score.
    public func recoveryShares(hrv: Double, before: [Double], performance: Double, consistency: Double?) -> [Share]? {
        guard let x = Self.recoveryInputs(hrv: hrv, before: before, performance: performance, consistency: consistency) else { return nil }
        var now = x
        for i in 1...5 { now[i] = 0 }
        // Sleep of 85 % and a regularity of 80 % are what people reach on an ordinary night.
        now[7] = 1; now[8] = 0; now[9] = 1
        var last = Self.recovery(recovery, now), out = [Share(kind: .start, points: last)]
        func step(_ kind: Share.Kind, _ which: [Int]) { for i in which { now[i] = x[i] }; let v = Self.recovery(recovery, now); out.append(Share(kind: kind, points: v - last)); last = v }
        step(.variability, [1, 2, 3, 4, 5]); step(.sleep, [7, 8]); step(.regularity, [9])
        return out
    }

    /// What kept the sleep score from 100, or nearly.
    public func sleepShares(asleep: Double, need: Double, consistency: Double?, efficiency: Double) -> [Share] {
        let c = consistency ?? Self.unknownConsistency, best = Self.performance(performance, [1, 100, 100])
        let a = Self.performance(performance, [min(asleep / max(need, 1), 1), 100, 100]), b = Self.performance(performance, [min(asleep / max(need, 1), 1), c, 100]), d = Self.performance(performance, [min(asleep / max(need, 1), 1), c, efficiency])
        return [Share(kind: .start, points: best), Share(kind: .duration, points: a - best), Share(kind: .regularity, points: b - a), Share(kind: .efficiency, points: d - b)]
    }
}
