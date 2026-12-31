import Analytics
import Foundation
import Vault
import WhoopProtocol

/// Why there is nothing from a stretch of time. Only said when the band's own signs tell it.
public enum Missing: String, Equatable, Sendable {
    /// Not lost: the band hasn't been read up to then.
    case onItsWay
    case notWorn
    case flat

    /// A few minutes without a pulse are nothing.
    static let least = 0.5, low = 8.0

    /// - Parameters:
    ///   - s: what is known from the stretch, and from two days before it for the events and the battery.
    ///   - newest: the last moment anything was recorded at, by any band.
    ///   - synced: when a band was last read to its end.
    static func of(_ s: Streams, from: Int, to: Int, newest: Int?, synced: Int?, hasBand: Bool) -> Missing? {
        guard to - from >= 1_800 else { return nil }
        let all = (to - from) / 60
        let pulse = Set(s.hr.lazy.filter { $0.bpm > 0 && $0.ts >= from && $0.ts < to }.map { ($0.ts - from) / 60 })
        let gone = all - pulse.count
        guard Double(gone) >= Double(all) * least else { return nil }
        // Whether most of what is missing comes after the last thing that arrived.
        let late = max(0, to - max(from, newest ?? from)) / 60
        if hasBand, late * 2 >= gone, synced ?? 0 < to { return .onItsWay }
        let off = AnalyticsEngine.offWristIntervals(events: s.events, windowEnd: to, hr: s.hr).reduce(0) { $0 + max(0, min($1.end, to) - max($1.start, from)) } / 60
        if off * 2 >= gone { return .notWorn }
        // Records without a pulse: it lay somewhere and went on.
        let idle = Set(s.gravity.lazy.map(\.ts).filter { $0 >= from && $0 < to }.map { ($0 - from) / 60 }).subtracting(pulse).count
        if idle * 2 >= gone { return .notWorn }
        // The last level before the silence, not one from after it was charged again.
        let end = s.hr.last { $0.ts < to && $0.bpm > 0 }?.ts ?? from, level = s.battery.last { $0.soc != nil && $0.ts <= max(end + 3_600, from) }
        if let l = level?.soc, l <= low { return .flat }
        return nil
    }
}

extension Health {
    /// Why a day, or the night that ends on it, has no results. Nil when nobody can say, or when enough was recorded.
    public func missing(on day: String, night: Bool, synced: Date?, now: Int = Int(Date().timeIntervalSince1970)) async -> Missing? {
        guard let d = Vault.day(key: day) else { return nil }
        let begin = Self.begins(d), from = night ? begin - 3_600 : begin, to = min(night ? begin + 7 * 3_600 : Self.begins(d + 1), now)
        guard to > from else { return nil }
        let newest = (await lastRecord(now: now)).map { Int($0.timeIntervalSince1970) }
        var best: (n: Int, s: Streams)?
        for b in await vault.bands() where !Claim.isAside(b) {
            let s = await vault.read(b, from: from - 172_800, to: to - 1, [.heart, .motion, .events, .battery]), n = s.hr.count + s.events.count
            if n > best?.n ?? -1 { best = (n, s) }
        }
        return Missing.of(best?.s ?? Streams(), from: from, to: to, newest: newest, synced: synced.map { Int($0.timeIntervalSince1970) }, hasBand: !families.isEmpty)
    }
}
