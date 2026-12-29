import Analytics
import Foundation
import Vault
import WhoopProtocol

extension BedTimes {
    /// How long before and after the night the walks are looked for.
    static let before = 2 * 3_600, after = 3 * 3_600

    /// - Parameters:
    ///   - blocks: the stretches of the night in order. Being up in between makes several of them.
    ///   - given: the night as the person entered it. Then those are the times of falling asleep and waking.
    public static func find(_ blocks: [Range<Int>], given: Range<Int>? = nil, _ s: Streams, family: DeviceFamily) -> BedTimes? {
        // Dozing off once more after getting up isn't the end of the night.
        let long = blocks.filter { $0.count >= 5_400 }, blocks = long.isEmpty ? blocks : long
        guard let first = blocks.first, let last = blocks.last, let end = s.hr.map(\.ts).max() else { return nil }
        func read(_ from: Int, _ to: Int) -> (from: Int, to: Int, night: NightEvents.Night)? {
            let to = min(to, end + 1)
            guard to - from >= 3_600 else { return nil }
            func part<T>(_ v: [T], _ ts: (T) -> Int) -> [T] { v.filter { from - 120 <= ts($0) && ts($0) < to + 120 } }
            let minutes = NightEvents.minutes(from: from, to: to, hr: part(s.hr) { $0.ts }, gravity: part(s.gravity) { $0.ts }, band: part(s.sleepState) { $0.ts }.map { ($0.ts, $0.state) },
                                              steps: part(s.steps) { $0.ts }, skinTemp: part(s.skinTemp) { $0.ts }, rr: part(s.rr) { $0.ts }, family: family)
            return (from, from + minutes.count * 60, NightEvents.decode(minutes))
        }
        let from = first.lowerBound - before, until = last.upperBound + after
        guard let head = read(from, blocks.count == 1 ? until : first.upperBound), let tail = blocks.count == 1 ? head : read(last.lowerBound, until) else { return nil }
        let h = head.night, t = tail.night
        var asleep: Int? = head.from + h.onset * 60, woke: Int? = tail.from + t.wake * 60
        // Another sleep than the one that was found says nothing about this night.
        if let a = asleep, h.wake - h.onset < 60 || !(first.lowerBound - 3_600...first.lowerBound + 3 * 3_600).contains(a) { asleep = nil }
        if let w = woke, t.wake - t.onset < 60 || !(last.upperBound - 3 * 3_600...last.upperBound + 3_600).contains(w) { woke = nil }
        // Without a walk in the time that was looked at, nobody knows when it was. The same goes for one that is still to come.
        var lay = asleep != nil && h.layDown > 0 ? head.from + h.layDown * 60 : nil, up = woke != nil && tail.from + t.up * 60 < tail.to ? tail.from + t.up * 60 : nil
        if let given {
            if asleep != nil || woke != nil { asleep = given.lowerBound; woke = given.upperBound }
            lay = lay.flatMap { $0 <= given.lowerBound ? $0 : nil }; up = up.flatMap { $0 >= given.upperBound ? $0 : nil }
        }
        let found = BedTimes(lay: lay, asleep: asleep, woke: woke, up: up)
        return found == BedTimes() ? nil : found
    }
}
