import Foundation
import WhoopProtocol

extension SleepStager {
    /// Corrects stages with what the band itself noticed. It says "asleep" a little too generously and in long stretches, so it only counts
    /// where the wrist hardly moves: a moment staged as awake is light sleep then. Where the band says "awake", it is.
    /// Waking up for good stays where it is. Falling asleep comes later when the band says so: lying still before it is being awake.
    /// - Parameter isGiven: the person entered when they fell asleep, and that counts more than the band.
    public static func withBand(_ stages: [StageSegment], start: Int, end: Int, gravity: [GravitySample], band: [(ts: Int, state: Int)], isGiven: Bool = false) -> [StageSegment] {
        let epoch = 30, count = (end - start + epoch - 1) / epoch
        guard count > 0, !stages.isEmpty else { return stages }
        var said = [[Int]](repeating: [0, 0, 0, 0], count: count), moved = [Int](repeating: 0, count: count), seen = moved
        for b in band where b.ts >= start && b.ts < end && 0...3 ~= b.state { said[(b.ts - start) / epoch][b.state] += 1 }
        let g = gravity.filter { $0.ts >= start - 1 && $0.ts < end }.sorted { $0.ts < $1.ts }
        for (a, b) in zip(g, g.dropFirst()) where b.ts >= start && b.ts - a.ts == 1 {
            let i = (b.ts - start) / epoch, d = (b.x - a.x, b.y - a.y, b.z - a.z)
            seen[i] += 1
            if (d.0 * d.0 + d.1 * d.1 + d.2 * d.2).squareRoot() > stillWrist { moved[i] += 1 }
        }
        var names = [String](repeating: "wake", count: count), k = 0
        for i in 0..<count {
            let t = start + i * epoch
            while k < stages.count - 1, stages[k].end <= t { k += 1 }
            names[i] = stages[k].stage
        }
        let before = names
        // The first ten minutes in a row the band calls sleep. Before them, only what it calls sleep is sleep.
        if !isGiven {
            var run = 0
            if let last = said.firstIndex(where: { s in run = s[2] * 2 > s.reduce(0, +) ? run + 1 : 0; return run == lastingSleep }) {
                for i in 0..<(last - lastingSleep + 1) where said[i].contains(where: { $0 > 0 }) && said[i][2] * 2 <= said[i].reduce(0, +) { names[i] = "wake" }
            }
        }
        guard let first = names.firstIndex(where: { $0 != "wake" }), let last = names.lastIndex(where: { $0 != "wake" }) else { return stages }
        for i in first...last {
            let all = said[i].reduce(0, +)
            guard all >= 10 else { continue }
            let around = max(first, i - 1)...min(last, i + 1)
            if said[i][2] * 2 > all, names[i] == "wake", seen[i] >= 10, around.reduce(0, { $0 + moved[$1] }) <= turningOver { names[i] = "light" }
            else if said[i][0] * 2 > all { names[i] = "wake" }
        }
        guard names != before else { return stages }
        var out: [StageSegment] = []
        for i in 0..<count {
            let to = min(end, start + (i + 1) * epoch)
            if out.last?.stage == names[i] { out[out.count - 1].end = to } else { out.append(StageSegment(start: start + i * epoch, end: to, stage: names[i])) }
        }
        return out
    }
    /// Half minutes in a row that make falling asleep, as in NOOP #3009.
    static let lastingSleep = 20
    /// Seconds with movement within a minute and a half that are still turning over and not being awake. Chosen on 25 nights of a 5.0 band:
    /// deep sleep and REM keep their share, and the time awake that the band calls sleep stays at 25 minutes a night.
    static let turningOver = 15
    /// How far the wrist may turn within a second and still count as lying still, in g.
    static let stillWrist = 0.02
}
