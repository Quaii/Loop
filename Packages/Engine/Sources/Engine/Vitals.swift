import Foundation
import Vault

/// The five values of a night that say how the body is doing, each against what is usual for this person.
public enum Vital: CaseIterable, Identifiable, Sendable {
    case variability, resting, breathing, oxygen, warmth
    public var id: Self { self }

    public func value(_ r: DayRecord) -> Double? {
        switch self {
        case .variability: r.daily.avgHrv
        case .resting: r.daily.restingHr.map(Double.init)
        case .breathing: r.daily.respRateBpm
        case .oxygen: r.daily.spo2Pct ?? r.ownOxygen
        case .warmth: r.daily.skinTempC
        }
    }

    /// The band's own blood oxygen isn't confirmed. It is shown, but it never says that a night was unusual.
    public func isTrial(_ r: DayRecord) -> Bool { self == .oxygen && r.daily.spo2Pct == nil && r.ownOxygen != nil }

    /// Half the width a range has at least. Very even weeks would otherwise make every small change look unusual.
    var least: Double { switch self { case .variability: 6; case .resting: 3; case .breathing: 0.8; case .oxygen: 1.5; case .warmth: 0.5 } }

    /// Where about 19 of 20 nights lie, from the four weeks before. Nil until there are five nights.
    public func usual(_ before: [DayRecord]) -> ClosedRange<Double>? {
        let v = before.suffix(28).compactMap(value)
        guard v.count >= 5 else { return nil }
        let mean = v.reduce(0, +) / Double(v.count), spread = (v.reduce(0) { $0 + ($1 - mean) * ($1 - mean) } / Double(v.count - 1)).squareRoot()
        let half = max(2 * spread, least)
        return mean - half...mean + half
    }

    /// Where a value has gone over some weeks: the first nights against the last ones, up to a week of each.
    public struct Trend: Equatable, Sendable {
        public let from: Double, to: Double
        /// 1 up, -1 down, 0 when the change is no more than what nights differ by anyway.
        public let way: Int
        /// The mean of each night and the six before it, so that the line shows the way and not every single night.
        public let line: [Double]
    }

    /// Nil until there are eight nights.
    public func trend(_ nights: [DayRecord]) -> Trend? {
        let v = nights.compactMap(value), n = min(7, v.count / 2)
        guard n >= 4 else { return nil }
        func mean(_ s: ArraySlice<Double>) -> Double { s.reduce(0, +) / Double(s.count) }
        let from = mean(v.prefix(n)), to = mean(v.suffix(n)), change = to - from
        return Trend(from: from, to: to, way: abs(change) < least / 2 ? 0 : change > 0 ? 1 : -1, line: v.indices.map { mean(v[max(0, $0 - 6)...$0]) })
    }
}

/// How much sleep the coming night should bring, and when it has to begin for that.
public struct Tonight: Equatable, Sendable {
    public let needHours: Double, bed: Date
    /// How much of the need the person wants to sleep.
    public let aimHours: Double

    /// - Parameters:
    ///   - today: with the strain so far and last night's sleep.
    ///   - wake: when the person gets up.
    ///   - part: how much of the need is enough for them.
    public init(today: DayRecord, before: [DayRecord], formulas: Formulas, wake: Date, share part: Double = 1) {
        let debt = today.needHours.flatMap { n in today.daily.totalSleepMin.map { formulas.debt(needed: n * 60, slept: $0) } } ?? 0
        let naps = today.sleeps.filter { $0.effectiveStartTs > (today.night?.upperBound ?? .max) }.map(Scorer.asleepMinutes).reduce(0, +)
        let need = formulas.need(strain: today.daily.strain.map(Scale.strain), debt: debt, naps: naps)
        // Nobody sleeps the whole time in bed.
        let shares = (before.suffix(14) + [today]).compactMap(\.daily.efficiency).map { $0 > 1 ? $0 / 100 : $0 }
        let share = shares.isEmpty ? 0.93 : min(max(shares.reduce(0, +) / Double(shares.count), 0.8), 0.99)
        needHours = need / 60; aimHours = need * part / 60
        bed = wake.addingTimeInterval(-need * part * 60 / share)
    }

    /// The usual time of getting up, in seconds after midnight: the middle one of the last two weeks.
    public static func usualWake(_ ends: [Int]) -> Int? {
        guard ends.count >= 3 else { return nil }
        return ends.suffix(14).sorted()[min(ends.count, 14) / 2]
    }
}
