import Foundation
import Vault

/// Values that moved the wrong way over a week, although no single night looks bad. It only speaks up when several did.
public struct SlowChange: Equatable, Sendable {
    public enum Kind: CaseIterable, Sendable {
        case variability, resting, breathing, sleep
        func value(_ r: DayRecord) -> Double? {
            switch self { case .variability: r.daily.avgHrv; case .resting: r.daily.restingHr.map(Double.init); case .breathing: r.daily.respRateBpm; case .sleep: r.daily.totalSleepMin }
        }
        /// Less than this is nothing, however even the weeks before were.
        var least: Double { switch self { case .variability: 3; case .resting: 1.5; case .breathing: 0.4; case .sleep: 25 } }
        /// Whether higher is the wrong way.
        public var isUp: Bool { self == .resting || self == .breathing }
    }
    public struct Part: Equatable, Sendable { public let kind: Kind, from: Double, to: Double }
    public let parts: [Part]

    /// - Parameters:
    ///   - all: the nights up to the day. The last seven days are held against the four weeks before them.
    ///   - cycle: then only nights from the same half are compared, because the second one looks like this by nature.
    public init?(until day: String, _ all: [DayRecord], ill: Set<String> = [], cycle: Cycle? = nil) {
        guard let d = Vault.day(key: day) else { return nil }
        let nights = all.filter { !ill.contains($0.day) && $0.stillAsleep != true && $0.day <= day }.sorted { $0.day < $1.day }, edge = Vault.key(d - 6), first = Vault.key(d - (cycle == nil ? 34 : 62))
        let last = cycle == nil ? nights.filter { $0.day >= edge } : Cycle.alike(nights.filter { $0.day >= edge }, on: day, cycle)
        let before = Cycle.alike(nights.filter { $0.day >= first && $0.day < edge }, on: day, cycle)
        parts = Kind.allCases.compactMap { k in
            let a = before.compactMap(k.value), b = last.compactMap(k.value)
            guard a.count >= 12, b.count >= 5 else { return nil }
            let from = a.reduce(0, +) / Double(a.count), to = b.reduce(0, +) / Double(b.count), spread = (a.reduce(0) { $0 + ($1 - from) * ($1 - from) } / Double(a.count - 1)).squareRoot()
            return (k.isUp ? to - from : from - to) > max(k.least, 0.8 * spread) ? Part(kind: k, from: from, to: to) : nil
        }
        if parts.count < 2 { return nil }
    }
}
