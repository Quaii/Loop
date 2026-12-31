import Vault
import WhoopProtocol
import XCTest
@testable import Engine

/// The whole way once: a simulated band is stored in stretches, packed, read back and scored.
final class ScorerTests: XCTestCase {
    private var dir: URL!
    override func setUpWithError() throws { dir = FileManager.default.temporaryDirectory.appendingPathComponent("engine-\(UUID().uuidString)") }
    override func tearDownWithError() throws { try? FileManager.default.removeItem(at: dir) }

    func testASimulatedWeekIsScoredAndPackingChangesNothing() async throws {
        let vault = try Vault(folder: dir), first = 20_800, person = Person()
        for d in first..<first + 7 { try await vault.add(Simulated.day(d, resting: 54 + Double(d % 3)), from: "A") }
        func all() async -> [DayRecord] {
            var out: [DayRecord] = []
            for d in first + 1..<first + 7 {
                if let r = await Scorer.score(Vault.key(d), offset: 0, band: "A", family: .whoop5, person: person, vault: vault, history: out) { out.append(r) }
            }
            return out
        }
        let t = Date(), loose = await all()
        print("scored \(loose.count) days in \(Int(-t.timeIntervalSinceNow * 1000)) ms")
        XCTAssertEqual(loose.count, 6)
        for r in loose {
            print(r.day, "sleep \(Int(r.daily.totalSleepMin ?? -1)) min, rest \(r.rest ?? -1), hrv \(Int(r.daily.avgHrv ?? -1)), rhr \(r.daily.restingHr ?? -1), recovery \(r.daily.recovery ?? -1), strain \(Scale.strain(r.daily.strain ?? -1)), steps \(r.daily.steps ?? -1), workouts \(r.workouts.count)")
            // Asleep from 22:00 to 06:00.
            XCTAssertEqual(r.daily.totalSleepMin ?? 0, 480, accuracy: 60)
            // Made with 54 to 56, and a little more at the start of the night, where most of the deep sleep is.
            XCTAssertEqual(Double(r.daily.restingHr ?? 0), 56, accuracy: 4)
            XCTAssertNotNil(r.daily.avgHrv); XCTAssertNotNil(r.daily.strain)
            XCTAssertEqual(r.workouts.count, 1)
            // The simulated band says 96 while it sleeps.
            XCTAssertEqual(r.ownOxygen ?? 0, 96, accuracy: 0.01); XCTAssertNil(r.daily.spo2Pct); XCTAssertTrue(Vital.oxygen.isTrial(r))
            // The workout is exertion, not stress. The rest of the day is a gentle wave above calm.
            let s = try XCTUnwrap(r.stress)
            print("  stress", s.average, "low", s.low, "medium", s.medium, "high", s.high, "calm", s.calm ?? -1, "zones", r.zones ?? [])
            XCTAssertEqual(s.levels.count, 144); XCTAssertEqual(s.levels[61_800 / 600], StressDay.moving)
            XCTAssertEqual(s.low + s.medium + s.high, 960, accuracy: 220); XCTAssertEqual(s.average, 1, accuracy: 0.7)
            XCTAssertTrue(s.levels[12..<30].allSatisfy { 0...8 ~= $0 }, "asleep is calm")
            XCTAssertEqual(r.zones?.reduce(0, +) ?? 0, 960, accuracy: 60); XCTAssertEqual(r.zones?[1...].reduce(0, +) ?? 0, 50, accuracy: 4)
        }
        // Recovery needs four nights to compare with.
        XCTAssertNil(loose[0].daily.recovery)
        XCTAssertNotNil(loose[5].daily.recovery)

        let tidied = try await vault.tidy(now: (first + 20) * 86_400)
        XCTAssertEqual(tidied.sealed, 7)
        let packed = await all()
        XCTAssertEqual(packed, loose)
    }

    func testOwnOxygenNeedsEnoughOfTheNight() {
        func some(_ n: Int, _ v: Int, from: Int = 1_000) -> [V18AuxSample] { (0..<n).map { V18AuxSample(ts: from + $0, auxByte82: v) } }
        let night = 0..<30_000
        // Codes and the zeros in between are no percentages, and neither is what comes after the night.
        XCTAssertEqual(Scorer.ownOxygen(some(60, 95) + some(60, 97, from: 2_200) + some(90, 160, from: 3_400) + some(500, 0, from: 5_000) + some(90, 71, from: 40_000), night), 96)
        XCTAssertNil(Scorer.ownOxygen(some(59, 95), night)); XCTAssertNil(Scorer.ownOxygen(some(900, 0), night)); XCTAssertNil(Scorer.ownOxygen([], night))
    }

    func testMotionInSmallStepsGivesTheSameNight() async throws {
        // The band's own values against the ones that were stored: rounding must not move a stage by more than a minute or two.
        let s = TwoDays.night(20_801), vault = try Vault(folder: dir)
        try await vault.add(s, from: "A")
        let back = await vault.read("A", from: 0, to: 20_802 * 86_400)
        for (a, b) in zip(s.gravity, back.gravity) { XCTAssertEqual(a.x, b.x, accuracy: 0.00004) }
        let before = TwoDays.stages(s), after = TwoDays.stages(back)
        XCTAssertEqual(before.count, after.count)
        for (stage, minutes) in before { XCTAssertEqual(Double(after[stage] ?? 0), Double(minutes), accuracy: 2, stage) }
    }
}
