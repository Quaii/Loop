import WhoopProtocol

/// Steps of a 5.0 or MG on the wrist that belong to a walk. The band also counts gestures and housework, in many short groups.
/// A walk is 20 steps without a pause of more than 2 seconds, or a slow or broken one: 100 steps over at least 3 minutes without a pause of more than 20 seconds.
///
/// The rule and its numbers are from Aura's `WalkCounter` (https://github.com/gdorgian/aura), written anew here so that it says when each step was.
/// Required Notice: Copyright 2026 NoopApp
/// Required Notice: Copyright 2026 DX23876 (NOOP Forge) – https://github.com/DX23876/noop
/// Required Notice: Copyright 2026 gdorgian (Aura) – https://github.com/gdorgian/aura – https://x.com/Busy__K
public enum WalkSteps {
    static let runGap = 2, runSteps = 20, stretchGap = 20, stretchSteps = 100, stretchSeconds = 180, mostAtOnce = 9

    /// Nil when the band doesn't say how it moved, as on older recordings. Then the plain count has to do.
    public static func find(_ samples: [StepSample]) -> [(ts: Int, steps: Int)]? {
        guard StepsCounter.hasActivityClasses(samples) else { return nil }
        let s = samples.sorted { $0.ts < $1.ts }
        var kept: [(ts: Int, steps: Int)] = [], stretch: [[(ts: Int, steps: Int)]] = []
        func close() {
            guard let from = stretch.first?.first?.ts, let to = stretch.last?.last?.ts else { return }
            func sum(_ v: [(ts: Int, steps: Int)]) -> Int { v.reduce(0) { $0 + $1.steps } }
            let isWalk = to - from >= stretchSeconds && stretch.reduce(0) { $0 + sum($1) } >= stretchSteps
            for run in stretch where isWalk || sum(run) >= runSteps { kept += run }
            stretch = []
        }
        for (a, b) in zip(s, s.dropFirst()) {
            let n = (b.counter - a.counter) & 0xFFFF, passed = b.ts - a.ts
            guard passed > 0, n >= 1, n < StepsCounter.maxStepDelta, n <= max(mostAtOnce, passed * StepsCounter.maxTicksPerSecond) else { continue }
            if let last = stretch.last?.last?.ts {
                if b.ts - last > stretchGap { close(); stretch = [[]] } else if b.ts - last > runGap { stretch.append([]) }
            } else { stretch = [[]] }
            stretch[stretch.count - 1].append((b.ts, n))
        }
        close()
        return kept
    }
}
