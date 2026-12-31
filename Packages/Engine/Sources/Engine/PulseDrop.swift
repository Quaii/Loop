import Foundation
import Vault
import WhoopProtocol

/// How far the pulse falls after a hard workout, one, two and five minutes after it.
public struct PulseDrop: Equatable, Sendable {
    /// The pulse it fell from, and when that was.
    public let from: Double, at: Int
    /// Beats per minute less than that. Nil where there is no recording.
    public let one: Double, two: Double?, five: Double?

    /// It counts from the highest pulse of the last minutes, because workouts often end with some easy ones.
    static let tail = 300, after = 60

    /// - Parameter hard: from which pulse on the end of a workout was hard. Below it the fall says nothing.
    public init?(_ hr: [HRSample], end: Int, hard: Double) {
        let hr = hr.filter { $0.bpm > 0 }
        func mean(_ t: Int, _ reach: Int = 8) -> Double? {
            let v = hr.filter { abs($0.ts - t) <= reach }
            return v.count < 3 ? nil : v.reduce(0) { $0 + Double($1.bpm) } / Double(v.count)
        }
        let tops = stride(from: end - Self.tail, through: end + Self.after, by: 5).compactMap { t in mean(t).map { (t, $0) } }
        // Of equal ones the last: only then did it really begin to fall.
        guard let top = tops.max(by: { ($0.1.rounded(), $0.0) < ($1.1.rounded(), $1.0) }), top.1 >= hard, let first = mean(top.0 + 60), top.1 - first >= 1 else { return nil }
        at = top.0; from = top.1; one = top.1 - first
        two = mean(top.0 + 120).map { top.1 - $0 }; five = mean(top.0 + 300).map { top.1 - $0 }
    }
}

extension Health {
    public func pulseDrop(end: Int, hard: Double) async -> PulseDrop? {
        for band in await vault.bands() where !Claim.isAside(band) {
            if let d = PulseDrop(await vault.read(band, from: end - 330, to: end + 400, [.heart]).hr, end: end, hard: hard) { return d }
        }
        return nil
    }

    /// Since when the person has hardly moved. Nil while the band is off, they sleep, or its last word is too old.
    public func sitting(now: Int = Int(Date().timeIntervalSince1970)) async -> Int? {
        var newest: (band: String, day: Int)?
        for b in await vault.bands() where !Claim.isAside(b) { if let l = await vault.last(b), l > newest?.day ?? 0 { newest = (b, l) } }
        guard let band = newest?.band else { return nil }
        let s = await vault.read(band, from: now - 4 * 3_600, to: now, [.heart, .motion]), day = Vault.key(Vault.day(now + Self.offset(now)))
        if let r = await results.day(day), r.stillAsleep == true || r.sleeps.contains(where: { $0.endTs > now - 1_800 }) { return nil }
        return Sitting.since(s, now: now)
    }
}

enum Sitting {
    /// The band's last word may be this old.
    static let fresh = 1_500
    static func since(_ s: Streams, now: Int) -> Int? {
        guard let last = s.gravity.map(\.ts).max(), now - last <= fresh else { return nil }
        // A band on the table has no pulse, and that isn't sitting.
        let worn = Set(s.hr.filter { $0.bpm > 0 }.map { $0.ts / 60 })
        var minutes: [Int: (Double, Int)] = [:]
        for p in WorkoutMotion.series(s.gravity) { let m = p.0 / 60, x = minutes[m] ?? (0, 0); minutes[m] = (x.0 + p.1, x.1 + 1) }
        func moves(_ m: Int) -> Bool { minutes[m].map { $0.0 / Double($0.1) > WorkoutMotion.threshold } ?? false }
        var m = last / 60, away = 0
        while m >= last / 60 - 235 {
            // Two moving minutes of five are a walk. One is only reaching for something.
            if moves(m), (m - 4..<m).contains(where: moves) { return (m + 1) * 60 }
            away = worn.contains(m) ? 0 : away + 1
            if away > 10 { return (m + away) * 60 }
            m -= 1
        }
        return (m + 1) * 60
    }
}
