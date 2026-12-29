import Vault
import XCTest
@testable import Engine

final class LiftingTests: XCTestCase {
    private func sets(_ n: Int, _ kg: Double, _ e: String = "benchPress") -> [LiftSet] { Array(repeating: LiftSet(exercise: e, reps: 5, kg: kg), count: n) }

    func testMoreAndHeavierAndLargerIsHarder() {
        let best = ["benchPress": 120.0, "squat": 120, "curl": 120]
        func load(_ s: [LiftSet]) -> Double { Lifting.load(seconds: 1_800, sets: s, bests: best) }
        XCTAssertGreaterThan(load(sets(16, 90)), load(sets(10, 90)))
        XCTAssertGreaterThan(load(sets(12, 100)), load(sets(12, 80)))
        XCTAssertGreaterThan(load(sets(12, 90, "squat")), load(sets(12, 90))); XCTAssertGreaterThan(load(sets(12, 90)), load(sets(12, 90, "curl")))
        // Without sets only the time counts, and a few entered ones never take away more than half of it.
        let hour = Lifting.load(seconds: 3_600, sets: [], bests: [:])
        XCTAssertEqual(hour, 46.2, accuracy: 0.1)
        XCTAssertEqual(Lifting.load(seconds: 3_600, sets: sets(1, 60), bests: [:]), hour / 2, accuracy: 0.01)
        XCTAssertEqual(Lifting.load(seconds: 9 * 3_600, sets: [], bests: [:]), hour * 2, accuracy: 0.1)
        // Twenty usual sets are about a usual hour.
        XCTAssertEqual(Lifting.load(seconds: 3_600, sets: sets(20, 90), bests: ["benchPress": 116.7]), hour, accuracy: 3)
    }

    func testBestsOnlyKnowWhatCameBefore() {
        func session(_ at: Int, _ kg: Double) -> Session { var s = Session(sport: "strength", start: at, end: at + 60); s.sets = [LiftSet(exercise: "squat", reps: 1, kg: kg)]; return s }
        let t = 1_800_000_000
        XCTAssertEqual(Lifting.bests([session(t - 100, 80), session(t, 90), session(t + 100, 200), session(t - 400 * 86_400, 300)], until: t), ["squat": 90])
    }

    func testAStrengthWorkoutRaisesTheDay() async throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("lift-\(UUID().uuidString)"); defer { try? FileManager.default.removeItem(at: dir) }
        let vault = try Vault(folder: dir), d = 20_801, noon = d * 86_400 + 43_200, time = noon..<noon + 3_600
        for x in d - 1...d { try await vault.add(Simulated.day(x, workout: nil), from: "A") }
        func score(_ name: String?, _ lifts: [Session] = [], removed: Bool = false) async throws -> DayRecord {
            var c = Correction()
            if let name { c.added = [.init(time: time)]; c.names = [.init(time: time, name: name)] }
            if removed { c.removed = [time] }
            let r = await Scorer.score(Vault.key(d), offset: 0, band: "A", family: .whoop5, person: Person(), correction: c, lifts: lifts, vault: vault, history: [])
            return try XCTUnwrap(r)
        }
        var s = Session(sport: "strength", start: noon, end: noon + 3_600); s.sets = sets(20, 90, "squat")
        let calm = try await score(nil), yoga = try await score("yoga"), plain = try await score("strength"), full = try await score("strength", [s]), alone = try await score(nil, [s]), gone = try await score(nil, [s], removed: true)
        func day(_ r: DayRecord) -> Double { Scale.strain(r.daily.strain ?? 0) }
        print("strain: calm", day(calm), "yoga", day(yoga), "strength", day(plain), "with sets", day(full), "workout", Scale.strain(full.workouts.last?.strain ?? 0), full.pulseStrain ?? [:])
        XCTAssertNil(yoga.pulseStrain); XCTAssertEqual(day(gone), day(calm), accuracy: 0.01)
        XCTAssertGreaterThan(day(plain), day(yoga) + 2); XCTAssertGreaterThan(day(full), day(plain)); XCTAssertLessThan(day(full), 16)
        XCTAssertNotNil(full.pulseStrain?[noon])
        // One the band didn't find and that came from elsewhere counts too, once.
        XCTAssertEqual(alone.workouts.filter { $0.sport == "strength" }.count, 1); XCTAssertEqual(day(alone), day(full), accuracy: 0.01)
    }

    func testLessSleepMovesTheBedtimeButNotTheNeed() {
        var today = DayRecord(day: "2026-12-29", origin: .band, recipe: 11, daily: .init(day: "2026-12-29", totalSleepMin: 460, efficiency: 0.9, deepMin: 90, remMin: 100, lightMin: 270, disturbances: 3, restingHr: 50, avgHrv: 60, recovery: 60, strain: 50, exerciseCount: 0), needHours: 8)
        today.night = 0..<27_600
        let wake = Date(timeIntervalSince1970: 1_800_000_000)
        let all = Tonight(today: today, before: [], formulas: Formulas(), wake: wake), most = Tonight(today: today, before: [], formulas: Formulas(), wake: wake, share: 0.7)
        XCTAssertEqual(all.needHours, most.needHours); XCTAssertEqual(all.aimHours, all.needHours); XCTAssertEqual(most.aimHours, all.needHours * 0.7, accuracy: 0.001)
        XCTAssertEqual(wake.timeIntervalSince(most.bed), wake.timeIntervalSince(all.bed) * 0.7, accuracy: 1)
    }
}
