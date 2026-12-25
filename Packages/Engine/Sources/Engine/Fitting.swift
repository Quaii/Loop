import Foundation
import Vault

/// One day as WHOOP scored it, from the export of its app. Only what the comparison needs.
public struct WhoopDay: Codable, Equatable, Sendable {
    public var day: String
    public var recovery, hrv, strain: Double?
    /// Percentages.
    public var performance, consistency, efficiency: Double?
    /// Minutes.
    public var asleep, need, debt, naps: Double?

    public init(day: String) { self.day = day }
}

/// How far the scores are from WHOOP's own, on nights that were not used for the fit.
public struct Closeness: Codable, Equatable, Sendable {
    public var nights: Int
    /// Average miss with the constants everybody starts with, and with the person's own.
    public var before, after: Double
    /// The person's own constants are only used where they were closer.
    public var usesOwn: Bool { after < before }
}

extension Formulas {
    public struct Report: Codable, Equatable, Sendable {
        public var recovery, performance, need: Closeness?
    }

    /// Adjusts the constants to one person's WHOOP history. They are fitted on the older three quarters and tested on the newest quarter.
    /// Only a score that got closer there is taken over, and is then fitted once more on everything.
    public static func fitted(to days: [WhoopDay]) -> (Formulas, Report) {
        let days = days.sorted { $0.day < $1.day }
        var f = Formulas(), report = Report()

        var x: [[Double]] = [], y: [Double] = [], hrv: [Double] = []
        for d in days {
            guard let h = d.hrv, h > 0 else { continue }
            if let r = d.recovery, let p = d.performance, let i = recoveryInputs(hrv: h, before: hrv, performance: p, consistency: d.consistency) { x.append(i); y.append(r) }
            hrv.append(h)
        }
        (f.recovery, report.recovery) = fit(f.recovery, x, y, miss: 5, give: 0.5, Formulas.recovery)

        x = []; y = []
        for d in days {
            guard let p = d.performance, let a = d.asleep, let n = d.need, n > 0, let e = d.efficiency else { continue }
            x.append([min(a / n, 1), d.consistency ?? unknownConsistency, e]); y.append(p)
        }
        (f.performance, report.performance) = fit(f.performance, x, y, miss: 2, give: 0.3, Formulas.performance)

        // What is left of the need once debt and naps are taken out: the person's own base, and what the strain of the day before added.
        x = []; y = []
        let pairs = zip(days, days.dropFirst()).filter { a, b in Vault.day(key: a.day).map { $0 + 1 } == Vault.day(key: b.day) }
        for (a, b) in pairs {
            guard let s = a.strain, let n = b.need, let debt = b.debt else { continue }
            x.append([s]); y.append(n - debt + (b.naps ?? 0))
        }
        let base = Array(f.need.prefix(4))
        let own = fit(base, x, y, miss: 8, give: 0.2, Formulas.need)
        f.need = own.0 + [f.need[4]]; report.need = own.1

        // The share of missing sleep that is carried on, straight from WHOOP's own numbers.
        let shares = pairs.compactMap { a, b -> Double? in
            guard let n = a.need, let s = a.asleep, let d = b.debt, n - s > 20, d > 0, d < mostDebt else { return nil }
            return d / (n - s)
        }
        if shares.count >= 20 { f.need[4] = min(1, max(0.2, median(shares))) }
        return (f, report)
    }

    static func fit(_ start: [Double], _ x: [[Double]], _ y: [Double], miss: Double, give: Double,
                    _ model: ([Double], [Double]) -> Double) -> ([Double], Closeness?) {
        guard y.count >= 40 else { return (start, nil) }
        let cut = y.count * 3 / 4
        func error(_ k: [Double]) -> Double { (cut..<y.count).reduce(0) { $0 + abs(model(k, x[$1]) - y[$1]) } / Double(y.count - cut) }
        let tried = solve(start, Array(x[..<cut]), Array(y[..<cut]), miss: miss, give: give, model)
        let c = Closeness(nights: y.count - cut, before: error(start), after: error(tried))
        return (c.usesOwn ? solve(start, x, y, miss: miss, give: give, model) : start, c)
    }

    /// Least squares (Levenberg-Marquardt) that forgives single odd nights. `give` is how far a constant may stray from where it
    /// started, as a share of itself, before that counts as much as a night missed by `miss`.
    static func solve(_ start: [Double], _ x: [[Double]], _ y: [Double], miss: Double, give: Double,
                      _ model: ([Double], [Double]) -> Double) -> [Double] {
        let n = start.count, sd = start.map { max(abs($0) * give, 0.05) }
        func cost(_ k: [Double]) -> Double {
            var c = 0.0
            for i in y.indices { let e = abs(model(k, x[i]) - y[i]) / miss; c += e <= 2 ? e * e : 4 * e - 4 }
            for j in 0..<n { let e = (k[j] - start[j]) / sd[j]; c += e * e }
            return c
        }
        var k = start, best = cost(k), damping = 0.01
        for _ in 0..<60 {
            var a = [[Double]](repeating: .init(repeating: 0, count: n), count: n), b = [Double](repeating: 0, count: n)
            for i in y.indices {
                let now = model(k, x[i]), e = (y[i] - now) / miss, weight = abs(e) <= 2 ? 1 : 2 / abs(e)
                let g = (0..<n).map { j -> Double in var up = k; let h = sd[j] * 1e-4; up[j] += h; return (model(up, x[i]) - now) / h / miss }
                for p in 0..<n { b[p] += weight * g[p] * e; for q in 0..<n { a[p][q] += weight * g[p] * g[q] } }
            }
            for j in 0..<n { a[j][j] += 1 / (sd[j] * sd[j]); b[j] += (start[j] - k[j]) / (sd[j] * sd[j]) }
            var better = false
            while damping < 1e8 {
                var m = a
                for j in 0..<n { m[j][j] *= 1 + damping }
                if let step = linear(m, b) {
                    let next = zip(k, step).map(+), c = cost(next)
                    if c.isFinite, c < best { better = best - c > best * 1e-9; k = next; best = c; damping = max(damping / 5, 1e-9); break }
                }
                damping *= 5
            }
            if !better { break }
        }
        return k
    }

    private static func linear(_ a: [[Double]], _ b: [Double]) -> [Double]? {
        var a = a, b = b
        let n = b.count
        for c in 0..<n {
            let p = (c..<n).max { abs(a[$0][c]) < abs(a[$1][c]) }!
            guard abs(a[p][c]) > 1e-12 else { return nil }
            a.swapAt(c, p); b.swapAt(c, p)
            for r in c + 1..<n {
                let f = a[r][c] / a[c][c]
                for k in c..<n { a[r][k] -= f * a[c][k] }
                b[r] -= f * b[c]
            }
        }
        for c in stride(from: n - 1, through: 0, by: -1) {
            for k in c + 1..<n { b[c] -= a[c][k] * b[k] }
            b[c] /= a[c][c]
        }
        return b
    }
}
