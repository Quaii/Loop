import Analytics
import Foundation
import Vault
import WhoopProtocol

/// How much higher the pulse was than it is for this person at rest and awake, without the times they moved.
///
/// The curve and its two edges (5 bpm above calm ends "low", 15 bpm begins "high") are Forge's, which compared them with another
/// maker's stress values. WHOOP shows the same scale from 0 to 3 but doesn't say how it gets there. Heart rate variability by day
/// is left out: on a moving wrist it is mostly noise.
enum StressScorer {
    static let window = 600, daysToLearn = 14
    /// Out of 600 seconds, this many need a pulse.
    static let leastSamples = 50, movingShare = 0.3
    /// After exertion the pulse takes a while to come down. That long it isn't called stress.
    static let longestShadow = 6, shadowMargin = 8.0

    static func level(_ excess: Double) -> Double { 3 / (1 + exp(-(excess - 10) * 2 * log(2) / 10)) }

    static func score(start: Int, pulse: [HRSample], gravity: [GravitySample], sleeps: [Range<Int>], workouts: [Range<Int>], before: [DayRecord]) -> StressDay? {
        let count = 86_400 / window
        var sums = [Double](repeating: 0, count: count), beats = [Int](repeating: 0, count: count)
        for h in pulse where h.bpm > 0 { let i = (h.ts - start) / window; if sums.indices.contains(i) { sums[i] += Double(h.bpm); beats[i] += 1 } }

        // Motion is judged minute by minute, so that reaching for a cup doesn't count as walking.
        var minutes: [Int: (Double, Int)] = [:]
        for p in WorkoutDetector.activitySeries(gravity) { let m = (p.ts - start) / 60, s = minutes[m] ?? (0, 0); minutes[m] = (s.0 + p.intensity, s.1 + 1) }
        func span(_ i: Int) -> Range<Int> { start + i * window..<start + (i + 1) * window }
        func isMoving(_ i: Int) -> Bool {
            if workouts.contains(where: { $0.overlaps(span(i)) }) { return true }
            let known = (i * window / 60..<(i + 1) * window / 60).compactMap { minutes[$0] }
            return !known.isEmpty && Double(known.filter { $0.0 / Double($0.1) > WorkoutDetector.motionThreshold }.count) >= movingShare * Double(known.count)
        }
        func isAsleep(_ i: Int) -> Bool { let middle = start + i * window + window / 2; return sleeps.contains { $0.contains(middle) } }

        let mean = (0..<count).map { beats[$0] >= leastSamples ? sums[$0] / Double(beats[$0]) : nil }
        let asleep = (0..<count).map(isAsleep)
        var moving = (0..<count).map { !asleep[$0] && isMoving($0) }

        // Calm is the lowest tenth of the still hours of a day, averaged over two weeks, so that a tense day can't hide itself.
        let hours: [Double] = (0..<24).compactMap { h in
            let v = (h * 6..<h * 6 + 6).filter { !asleep[$0] && !moving[$0] }.compactMap { mean[$0] }
            return v.count >= 3 ? v.reduce(0, +) / Double(v.count) : nil
        }.sorted()
        let own = hours.count >= 4 ? hours[0] + (hours[1] - hours[0]) * min(1, Double(hours.count - 1) * 0.1) : nil
        let earlier = before.suffix(daysToLearn).compactMap { $0.stress?.calm }
        guard let calm = earlier.count >= 3 ? earlier.reduce(0, +) / Double(earlier.count) : own else { return nil }

        var run = 0, shadow = 0
        for i in 0..<count {
            if moving[i] { run += 1; shadow = min(run, longestShadow); continue }
            run = 0
            if shadow > 0, !asleep[i], let m = mean[i], m > calm + shadowMargin { moving[i] = true; shadow -= 1 } else { shadow = 0 }
        }

        let levels = (0..<count).map { i -> Int in
            guard let m = mean[i] else { return StressDay.unknown }
            return moving[i] ? StressDay.moving : Int((level(m - calm) * 10).rounded())
        }
        let awake = (0..<count).filter { !asleep[$0] && levels[$0] >= 0 }.map { Double(levels[$0]) / 10 }
        guard !awake.isEmpty else { return nil }
        func time(_ r: Range<Double>) -> Int { awake.filter(r.contains).count * window / 60 }
        return StressDay(levels: levels, calm: own, average: awake.reduce(0, +) / Double(awake.count), low: time(0..<1), medium: time(1..<2), high: time(2..<4))
    }
}
