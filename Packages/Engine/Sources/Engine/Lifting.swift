import Analytics
import Foundation
import Vault

/// What lifting asks of the muscles. The pulse hardly notices it, so WHOOP adds it to the strain, and so does this.
///
/// WHOOP keeps its own way to itself. What is known: it adds a load of the muscles to that of the heart, by how much and how close to one's best
/// was lifted and how large the muscles are, and by time alone when no sets were entered. How much an hour adds comes from NOOP Forge: the median of
/// 419 strength workouts of nine people with a WHOOP. How single sets share that out is an estimate of this app.
public enum Lifting {
    public static let sport = "strength"
    /// Load of a minute, on the curve of `StrainScorer`.
    static let minute = StrainScorer.strengthLoad(rpe: 7, minutes: 1)
    /// A usual set with its break.
    static let set = minute * 3
    /// A set at this share of the person's best counts as a usual one.
    static let usual = 0.9
    /// Longer is hardly spent lifting.
    static let longest = 120.0

    static func size(_ exercise: String) -> Double {
        switch exercise {
        case "squat", "frontSquat", "deadlift", "romanianDeadlift", "legPress", "hipThrust", "lunge": 1.3
        case "legCurl", "legExtension": 0.8
        case "curl", "hammerCurl", "tricepsExtension", "lateralRaise", "facePull", "calfRaise", "plank": 0.6
        default: 1
        }
    }

    /// The most the person could lift once in each exercise, over the year up to a time.
    public static func bests(_ sessions: [Session], until t: Int) -> [String: Double] {
        sessions.filter { $0.start <= t && $0.start > t - 365 * 86_400 }.flatMap(\.sets).filter { $0.kg > 0 && $0.reps > 0 }.reduce(into: [:]) { $0[$1.exercise] = max($0[$1.exercise] ?? 0, $1.best) }
    }

    /// - Parameter bests: with the sets of this workout or without them.
    public static func load(seconds: Int, sets: [LiftSet], bests: [String: Double]) -> Double {
        let byTime = minute * min(Double(max(seconds, 0)) / 60, longest)
        guard !sets.isEmpty else { return byTime }
        let own = sets.reduce(into: bests) { if $1.kg > 0 { $0[$1.exercise] = max($0[$1.exercise] ?? 0, $1.best) } }
        let bySets = sets.reduce(0.0) { sum, s in
            guard s.reps > 0 else { return sum }
            // Without a weight only the repetitions say how hard it was.
            let effort = s.kg > 0 ? min(max(pow(s.best / (own[s.exercise] ?? s.best) / usual, 3), 0.15), 1.5) : 0.4 + 0.6 * min(Double(s.reps) / 12, 1)
            return sum + set * size(s.exercise) * effort
        }
        // Hardly anybody enters every set.
        return max(bySets, byTime / 2)
    }

    /// The strain of the pulse together with the muscles, both from 0 to 100.
    public static func strain(_ pulse: Double?, adding load: Double) -> Double { StrainScorer.effortValue(pulse ?? 0, addingStrengthLoad: load) }
}
