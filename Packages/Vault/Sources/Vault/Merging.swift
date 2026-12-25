import Foundation
import WhoopProtocol

/// Joins recordings that may overlap. The band sends a stretch again whenever the phone did not confirm it, so
/// the same second can arrive twice: the first copy stays, a repeat adds nothing.
enum Merging {
    static func join(_ a: Streams, _ b: Streams) -> Streams {
        var s = a
        add(b, to: &s)
        return s
    }

    static func sorted(_ s: Streams) -> Streams { join(Streams(), s) }

    static func add(_ b: Streams, to s: inout Streams) {
        unique(&s.hr, b.hr) { $0.ts }
        beats(&s.rr, b.rr)
        unique(&s.gravity, b.gravity) { $0.ts }
        unique(&s.skinTemp, b.skinTemp) { $0.ts }
        unique(&s.spo2, b.spo2) { $0.ts }
        unique(&s.resp, b.resp) { $0.ts }
        unique(&s.steps, b.steps) { $0.ts }
        unique(&s.sleepState, b.sleepState) { $0.ts }
        unique(&s.ppgHr, b.ppgHr) { $0.ts }
        unique(&s.battery, b.battery) { $0.ts }
        unique(&s.v18Aux, b.v18Aux) { $0.ts }
        unique(&s.whoop4Aux, b.whoop4Aux) { $0.ts }
        unique(&s.ecgWaveform, b.ecgWaveform) { $0.ts }
        guard !b.events.isEmpty else { return }
        var seen = Set(s.events.map { "\($0.ts) \($0.kind)" })
        s.events = stable(s.events + b.events.filter { seen.insert("\($0.ts) \($0.kind)").inserted }) { $0.ts }
    }

    private static func unique<T>(_ a: inout [T], _ b: [T], _ ts: (T) -> Int) {
        guard let first = b.lazy.map(ts).min() else { return }
        // The usual case: the new stretch simply follows, already in order.
        if a.last.map(ts) ?? Int.min < first, zip(b, b.dropFirst()).allSatisfy({ ts($0) < ts($1) }) { a += b; return }
        let i = lower(a, first, ts), tail = a[i...]
        var seen = Set(tail.map(ts))
        a.replaceSubrange(i..., with: stable(tail + b.filter { seen.insert(ts($0)).inserted }, ts))
    }

    private static func lower<T>(_ v: [T], _ x: Int, _ ts: (T) -> Int) -> Int {
        var lo = 0, hi = v.count
        while lo < hi { let m = (lo + hi) / 2; if ts(v[m]) < x { lo = m + 1 } else { hi = m } }
        return lo
    }

    /// Swift's own sort does not promise to keep equal elements in order, and the order of beats within a second
    /// is what heart rate variability is made of.
    private static func stable<T>(_ v: [T], _ ts: (T) -> Int) -> [T] {
        if zip(v, v.dropFirst()).allSatisfy({ ts($0) <= ts($1) }) { return v }
        return v.enumerated().sorted { (ts($0.element), $0.offset) < (ts($1.element), $1.offset) }.map(\.element)
    }

    private struct Beat: Hashable {
        let ts, ms, channel, transport: Int
        var nth = 0
        init(_ r: RRInterval) {
            ts = r.ts; ms = r.rrMs; channel = r.srcChannel?.rawValue ?? 0; transport = r.transport?.rawValue ?? 0
        }
    }

    /// A second holds several beats, and two of them can be equally long. A beat is therefore the same as a stored
    /// one only if its place among equals is too.
    static func beats(_ a: inout [RRInterval], _ b: [RRInterval]) {
        guard let first = b.lazy.map(\.ts).min() else { return }
        if a.last?.ts ?? Int.min < first { a += stable(b) { $0.ts }; return }
        func keys(_ v: [RRInterval]) -> [Beat] {
            var nth: [Beat: Int] = [:]
            return v.map { r in
                var k = Beat(r)
                let n = nth[k, default: 0]; nth[k] = n + 1
                k.nth = n
                return k
            }
        }
        let i = lower(a, first) { $0.ts }, tail = Array(a[i...])
        let known = Set(keys(tail))
        a.replaceSubrange(i..., with: stable(tail + zip(b, keys(b)).filter { !known.contains($0.1) }.map(\.0)) { $0.ts })
    }

    static func slice(_ s: Streams, from: Int, to: Int) -> Streams {
        func cut<T>(_ v: [T], _ ts: (T) -> Int) -> [T] {
            guard let f = v.first, let l = v.last else { return v }
            if ts(f) >= from && ts(l) <= to { return v }
            func lower(_ x: Int) -> Int {
                var lo = 0, hi = v.count
                while lo < hi { let m = (lo + hi) / 2; if ts(v[m]) < x { lo = m + 1 } else { hi = m } }
                return lo
            }
            let i = lower(from), j = lower(to + 1)
            return i < j ? Array(v[i..<j]) : []
        }
        var o = Streams()
        o.hr = cut(s.hr) { $0.ts }; o.rr = cut(s.rr) { $0.ts }; o.gravity = cut(s.gravity) { $0.ts }
        o.skinTemp = cut(s.skinTemp) { $0.ts }; o.spo2 = cut(s.spo2) { $0.ts }; o.resp = cut(s.resp) { $0.ts }
        o.steps = cut(s.steps) { $0.ts }; o.sleepState = cut(s.sleepState) { $0.ts }; o.ppgHr = cut(s.ppgHr) { $0.ts }
        o.battery = cut(s.battery) { $0.ts }; o.v18Aux = cut(s.v18Aux) { $0.ts }; o.whoop4Aux = cut(s.whoop4Aux) { $0.ts }
        o.ecgWaveform = cut(s.ecgWaveform) { $0.ts }; o.events = cut(s.events) { $0.ts }
        return o
    }
}
