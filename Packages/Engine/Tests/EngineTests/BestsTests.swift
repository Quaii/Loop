import Analytics
@testable import Engine
import Foundation
import Testing
import Vault

struct BestsTests {
    /// A straight way to the north: seconds and meters.
    private func way(_ p: [(Int, Double)]) -> Route { Route(points: p.map { .init(t: $0.0, lat: $0.1 / 111_194.93, lon: 0, alt: 0) }) }

    @Test func fastestStretch() {
        // 1 km in 400 s, 1 km in 300 s, 1 km in 500 s.
        let r = way([(0, 0), (400, 1_000), (700, 2_000), (1_200, 3_000)])
        #expect(abs((r.fastest(1_000) ?? 0) - 300) <= 1)
        #expect(abs((r.fastest(2_000) ?? 0) - 700) <= 1)
        // Half a kilometer lies inside the fast part.
        #expect(abs((r.fastest(500) ?? 0) - 150) <= 1)
        #expect(r.fastest(3_100) == nil)
        #expect(Route(points: []).fastest(1_000) == nil)
    }

    @Test func liftsByExercise() {
        var a = Session(sport: "strength", start: 1_000, end: 2_000), b = Session(sport: "strength", start: 9_000, end: 9_900)
        a.sets = [LiftSet(exercise: "squat", reps: 5, kg: 80), LiftSet(exercise: "pullup", reps: 8, kg: 0)]
        b.sets = [LiftSet(exercise: "squat", reps: 1, kg: 100), LiftSet(exercise: "squat", reps: 5, kg: 60)]
        let all = LiftCourse.all([b, a])
        #expect(all.count == 1 && all[0].points.map(\.at) == [1_000, 9_000])
        #expect(all[0].best?.best == 100 && all[0].points[1].volume == 400)
    }

    @Test func planIsWorkedOff() {
        let p = LiftPlan(name: "A", sets: [LiftSet(exercise: "squat", reps: 5, kg: 80), LiftSet(exercise: "squat", reps: 5, kg: 85), LiftSet(exercise: "bench", reps: 8, kg: 50)])
        #expect(p.left(after: [LiftSet(exercise: "squat", reps: 4, kg: 82)]) == Array(p.sets.dropFirst()))
        #expect(p.left(after: [LiftSet(exercise: "row", reps: 4, kg: 82)]) == p.sets)
    }

    @Test func costOfASport() {
        func run(_ sport: String) -> WorkoutRow { WorkoutRow(startTs: 0, endTs: 3_600, sport: sport, source: "band", durationS: 3_600, energyKcal: nil, avgHr: nil, maxHr: nil, strain: 50, distanceM: nil, zonesJSON: nil, notes: nil, steps: nil) }
        var workouts: [String: [WorkoutRow]] = [:], recovery: [String: Double] = [:]
        // Every other day a run, and the morning after it is 20 points lower.
        for i in 0..<12 { let d = 20_000 + i; if i % 2 == 0 { workouts[Vault.key(d)] = [run("running")] }; recovery[Vault.key(d)] = i % 2 == 1 ? 50 : 70 }
        let all = SportCost.all(workouts, recovery: recovery)
        #expect(all.count == 1 && all[0].times == 6 && all[0].morning == -20)
        #expect(SportCost.all(["2026-01-01": [run("yoga")]], recovery: recovery).isEmpty)
    }
}
