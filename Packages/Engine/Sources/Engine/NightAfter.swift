import Foundation
import Vault

/// The night after a workout beside the nights before it. One night proves nothing, so what is said about hard days in general needs many of both kinds.
/// The idea and the limits follow NOOP Forge's session echo.
public struct NightAfter: Equatable, Sendable {
    public enum Place: Sendable { case usual, higher, lower }
    public enum Value: CaseIterable, Identifiable, Sendable {
        case variability, resting, asleep
        public var id: Self { self }
        public func of(_ r: DayRecord) -> Double? { switch self { case .variability: r.daily.avgHrv; case .resting: r.daily.restingHr.map(Double.init); case .asleep: r.daily.totalSleepMin } }
        /// Differences below this are of no use to anybody.
        var least: Double { switch self { case .variability, .resting: 1; case .asleep: 10 } }
    }
    public struct Row: Equatable, Identifiable, Sendable { public let value: Value, now: Double, usual: Double, place: Place; public var id: Value { value } }
    /// How much the nights after hard days differ from those after easy ones.
    public struct Pattern: Equatable, Sendable { public let value: Value, difference: Double, nights: Int }

    public let rows: [Row], patterns: [Pattern]

    /// - Parameters:
    ///   - hour: when the workout began. Up to four in the morning it belongs to the evening before.
    ///   - all: the days, in any order. Days of an illness are to be left out.
    public init?(workoutOn day: String, hour: Int, in all: [DayRecord]) {
        guard let on = Vault.day(key: day).map({ hour < 4 ? $0 - 1 : $0 }) else { return nil }
        let known = Dictionary(all.compactMap { r in Vault.day(key: r.day).map { ($0, r) } }, uniquingKeysWith: { a, _ in a })
        guard let after = known[on + 1], after.stillAsleep != true, after.daily.totalSleepMin != nil else { return nil }
        let before = (on - 29...on).compactMap { known[$0] }
        rows = Value.allCases.compactMap { v in
            let nights = before.compactMap(v.of)
            guard let now = v.of(after), nights.count >= 10 else { return nil }
            let (mean, spread) = Self.spread(nights)
            return Row(value: v, now: now, usual: mean, place: abs(now - mean) <= max(spread, v.least) ? .usual : now > mean ? .higher : .lower)
        }
        guard !rows.isEmpty else { return nil }
        let pairs = (on - 179...on).compactMap { d in known[d].flatMap { a in a.daily.strain.flatMap { s in known[d + 1].map { (s, $0) } } } }.sorted { $0.0 < $1.0 }
        let third = pairs.count / 3, easy = pairs.prefix(third).map(\.1), hard = pairs.suffix(third).map(\.1)
        patterns = Value.allCases.compactMap { v in
            let a = easy.compactMap(v.of), b = hard.compactMap(v.of)
            guard a.count >= 8, b.count >= 8 else { return nil }
            let (ma, sa) = Self.spread(a), (mb, sb) = Self.spread(b), error = (sa * sa / Double(a.count) + sb * sb / Double(b.count)).squareRoot()
            return abs(mb - ma) >= v.least && abs(mb - ma) > 2 * error ? Pattern(value: v, difference: mb - ma, nights: b.count) : nil
        }
    }

    private static func spread(_ v: [Double]) -> (Double, Double) {
        let mean = v.reduce(0, +) / Double(v.count)
        return (mean, (v.reduce(0) { $0 + ($1 - mean) * ($1 - mean) } / Double(max(v.count - 1, 1))).squareRoot())
    }
}

/// How well the band has recorded a night.
public struct Wear: Equatable, Sendable {
    /// The parts of the time with a pulse, and with single heartbeats that are good enough for the heart rate variability.
    public let recorded: Double, beats: Double
    public init(recorded: Double, beats: Double) { self.recorded = recorded; self.beats = beats }
}

/// What is to be said first about the band. The order matters: whatever explains the rest comes before it.
public enum BandState: Equatable, Sendable {
    case trouble, flat, low, away, behind, notWorn, gaps, fewBeats, good

    public static func of(hasTrouble: Bool, isNear: Bool, battery: Double?, isCharging: Bool, lastSync: Date?, lastRecord: Date?, isWorn: Bool?, night: Wear?, now: Date = .now) -> BandState {
        if hasTrouble { return .trouble }
        let isLow = (battery ?? 100) < 15 && !isCharging
        if !isNear { return (battery ?? 100) <= 10 ? .flat : .away }
        if isLow { return .low }
        // A band that sends no single heartbeats at all isn't worn too loosely, so none says nothing.
        // Near, synced, and still nothing from the last hours: the band is giving back what it has kept.
        if isWorn != false, let lastRecord, now.timeIntervalSince(lastRecord) > 3 * 3_600 { return .behind }
        if let night, night.recorded < 0.5 { return .notWorn }
        if let night, night.recorded < 0.9 { return .gaps }
        if let night, night.beats > 0, night.beats < 0.5 { return .fewBeats }
        return .good
    }
}

extension Health {
    /// How much of a stretch was recorded. Nil when there is nothing at all from it, as with imported days.
    public func wear(from: Int, to: Int) async -> Wear? {
        guard to - from >= 1_800 else { return nil }
        var best: Wear?
        for b in await vault.bands() where !Claim.isAside(b) {
            let s = await vault.read(b, from: from, to: to - 1, [.heart, .beats]), all = Double((to - from) / 60)
            let pulse = Set(s.hr.lazy.filter { $0.bpm > 0 }.map { ($0.ts - from) / 60 }), beats = Set(s.rr.lazy.map { ($0.ts - from) / 60 })
            guard !pulse.isEmpty else { continue }
            let w = Wear(recorded: min(Double(pulse.count) / all, 1), beats: min(Double(beats.count) / all, 1))
            if w.recorded > best?.recorded ?? 0 { best = w }
        }
        return best
    }

    /// The last moment a band has recorded a pulse at, looking back two weeks.
    public func lastRecord(now: Int = Int(Date().timeIntervalSince1970)) async -> Date? {
        var last = 0
        for b in await vault.bands() where !Claim.isAside(b) {
            guard let d = await vault.last(b), d > Vault.day(now) - 14 else { continue }
            last = max(last, await vault.read(b, from: d * 86_400, to: d * 86_400 + 86_399, [.heart]).hr.last?.ts ?? 0)
        }
        return last > 0 ? Date(timeIntervalSince1970: Double(last)) : nil
    }
}
