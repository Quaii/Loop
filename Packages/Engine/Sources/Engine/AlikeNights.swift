import Foundation
import Vault

/// The past nights that were most like one night, and how the days after them went.
public struct AlikeNights: Equatable, Sendable {
    public struct Night: Equatable, Sendable, Identifiable {
        public let day: String, asleep: Double?
        /// Strain from 0 to 21, and the recovery of the next morning.
        public let strain: Double?, stress: Double?, next: Double?
        public var id: String { day }
    }
    /// The most alike first.
    public let nights: [Night]

    static let count = 3, fewest = 21, farthest = 1.0

    /// What makes a night: how long, how deep, how calm the heart was, and when it began.
    private static let sides: [(DayRecord) -> Double?] = [
        { $0.daily.totalSleepMin }, { $0.daily.deepMin }, { $0.daily.remMin }, { $0.daily.avgHrv }, { $0.daily.restingHr.map(Double.init) }, { $0.daily.disturbances.map(Double.init) },
        { r in r.night.flatMap { n in Vault.day(key: r.day).map { Double(n.lowerBound - $0 * 86_400) / 60 } } }
    ]

    /// - Parameter all: other nights too. Only those before this one count, without days of illness.
    public init?(_ r: DayRecord, in all: [DayRecord], ill: Set<String> = []) {
        guard r.daily.totalSleepMin != nil, r.stillAsleep != true, let today = Vault.day(key: r.day) else { return nil }
        let past = all.filter { $0.day < r.day && !ill.contains($0.day) && $0.daily.totalSleepMin != nil }.sorted { $0.day < $1.day }.suffix(365)
        guard past.count >= Self.fewest else { return nil }
        let scales: [(Double, Double)?] = Self.sides.map { side in
            let v = past.compactMap(side)
            guard let now = side(r), v.count >= Self.fewest else { return nil }
            let mean = v.reduce(0, +) / Double(v.count), spread = (v.reduce(0) { $0 + ($1 - mean) * ($1 - mean) } / Double(v.count - 1)).squareRoot()
            return spread > 0.001 ? (now, spread) : nil
        }
        guard scales.compactMap({ $0 }).count >= 4 else { return nil }
        // The night right before is no memory yet: its day after is the day that led to this night.
        let near = past.filter { Vault.day(key: $0.day).map { today - $0 > 1 } ?? false }.compactMap { p -> (DayRecord, Double)? in
            let off = zip(Self.sides, scales).compactMap { side, s in s.flatMap { s in side(p).map { ($0 - s.0) / s.1 } } }
            return off.count < 4 ? nil : (p, (off.reduce(0) { $0 + $1 * $1 } / Double(off.count)).squareRoot())
        }.filter { $0.1 <= Self.farthest }.sorted { $0.1 < $1.1 }.prefix(Self.count)
        guard near.count == Self.count else { return nil }
        let days = Dictionary(all.map { ($0.day, $0) }, uniquingKeysWith: { $1 })
        nights = near.map { p, _ in
            Night(day: p.day, asleep: p.daily.totalSleepMin, strain: p.daily.strain.map(Scale.strain), stress: p.stress?.average, next: Vault.day(key: p.day).flatMap { days[Vault.key($0 + 1)]?.daily.recovery })
        }
    }

    public func average(_ of: (Night) -> Double?) -> Double? { let v = nights.compactMap(of); return v.count < 2 ? nil : v.reduce(0, +) / Double(v.count) }
}

/// Nights that were clearly worse than usual, and what the person said about the evening before.
public enum OddNights {
    /// Their own answers that can spoil a night, the most likely first.
    static let causes = ["ill", "alcohol", "noisyNight", "stress", "worries", "travel", "lateMeal", "heavyMeal", "lateCaffeine", "energyDrink", "lateWorkout", "workedLate", "warmRoom", "petInBed", "headache", "sore", "screen", "brightEvening", "smoking", "sugar"]

    /// The days whose value lies far below the four weeks before.
    /// - Parameter least: how far it has to be off in any case.
    public static func find(_ all: [DayRecord], least: Double, _ value: (DayRecord) -> Double?) -> Set<String> {
        let known = all.sorted { $0.day < $1.day }.compactMap { r in value(r).map { (r.day, $0) } }
        var out: Set<String> = []
        for (i, (day, now)) in known.enumerated() {
            let before = known[max(0, i - 28)..<i].map(\.1)
            guard before.count >= 7 else { continue }
            let mean = before.reduce(0, +) / Double(before.count), spread = (before.reduce(0) { $0 + ($1 - mean) * ($1 - mean) } / Double(before.count - 1)).squareRoot()
            if now < mean - max(1.6 * spread, least) { out.insert(day) }
        }
        return out
    }

    /// What the person said yes to on the evening before. What is known to cost them recovery comes first.
    public static func cause(_ day: String, answers: [String: [String: Bool]], influences: [Influence]) -> String? {
        guard let d = Vault.day(key: day), let said = answers[Vault.key(d - 1)] else { return nil }
        let yes = said.filter(\.value).map(\.key), costly = influences.filter { $0.isClear && $0.points < 0 }.sorted { $0.points < $1.points }.map(\.habit)
        return costly.first(where: yes.contains) ?? causes.first(where: yes.contains)
    }
}
