import Analytics
import WhoopProtocol

/// How much the wrist moves, by the measure that also finds workouts.
enum WorkoutMotion {
    static let threshold = WorkoutDetector.motionThreshold
    static func series(_ g: [GravitySample]) -> [(Int, Double)] { WorkoutDetector.activitySeries(g).map { ($0.ts, $0.intensity) } }
}
