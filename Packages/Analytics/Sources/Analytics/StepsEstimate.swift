import Foundation
import WhoopProtocol

/// Steps of a WHOOP 4.0, which sends none: how much the arm moved in a day, times what a phone has shown that to be worth for this person.
/// Taken over from NOOP's `StepsEstimateEngine` (PolyForm Noncommercial, Copyright 2026 NoopApp), shortened to what Pulse uses.
public enum StepsEstimate {
    /// Fewest days counted by both before there is an estimate.
    public static let fewestDays = 3
    static let leastMotion = 1.0, mostSteps = 60_000

    public struct Day: Codable, Equatable, Sendable {
        public let motion: Double, steps: Double
        public init(motion: Double, steps: Double) { self.motion = motion; self.steps = steps }
    }

    /// The change from each reading of gravity to the next, added up.
    public static func motion(_ g: [GravitySample]) -> Double {
        zip(g, g.dropFirst()).reduce(0) { sum, p in
            let x = p.0.x - p.1.x, y = p.0.y - p.1.y, z = p.0.z - p.1.z
            return sum + (x * x + y * y + z * z).squareRoot()
        }
    }

    /// Steps for each unit of motion. The middle of all days, in which a day counts as much as was moved on it, so one odd day changes little.
    public static func factor(_ days: [Day]) -> Double? {
        let all = days.filter { $0.motion >= leastMotion && $0.steps > 0 }.map { (ratio: $0.steps / $0.motion, weight: $0.motion) }.sorted { $0.ratio < $1.ratio }
        guard all.count >= fewestDays else { return nil }
        let half = all.reduce(0) { $0 + $1.weight } / 2
        var sum = 0.0
        for (i, d) in all.enumerated() {
            sum += d.weight
            if sum > half { return d.ratio }
            if sum == half { return (d.ratio + all[min(i + 1, all.count - 1)].ratio) / 2 }
        }
        return all.last?.ratio
    }

    public static func steps(motion: Double, factor: Double) -> Int? {
        motion >= leastMotion && factor > 0 ? min(Int((motion * factor).rounded()), mostSteps) : nil
    }
}
