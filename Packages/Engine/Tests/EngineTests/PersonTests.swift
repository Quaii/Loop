import Analytics
import Vault
import WhoopProtocol
import XCTest
@testable import Engine

final class PersonTests: XCTestCase {
    func testOldFileIsStillRead() throws {
        let old = #"{"weightKg":68,"heightCm":170,"birthYear":1990,"sex":"female"}"#
        let p = try JSONDecoder().decode(Person.self, from: Data(old.utf8))
        XCTAssertEqual(p.weightKg, 68); XCTAssertNil(p.zoneStarts); XCTAssertEqual(p.profile(on: "2026-01-01").age, 36)
    }

    func testAgeKnowsTheBirthday() {
        var p = Person(); p.birthYear = 1990; p.birthMonth = 6; p.birthDay = 15
        XCTAssertEqual(p.profile(on: "2026-06-14").age, 35); XCTAssertEqual(p.profile(on: "2026-06-15").age, 36)
        p.birthday = p.birthday; XCTAssertEqual([p.birthYear, p.birthMonth, p.birthDay], [1990, 6, 15])
    }

    func testOwnZones() {
        var p = Person()
        XCTAssertEqual(p.zone(120, resting: 50, highest: 190), 1)
        p.zoneStarts = [100, 118, 135, 150, 165]
        XCTAssertEqual([99, 100, 120, 149, 170].map { p.zone($0, resting: 50, highest: 190) }, [0, 1, 2, 3, 5])
        XCTAssertEqual(LiveWorkout(person: p, resting: 50, highest: 190).start(of: 3), 135)
    }

    func testTapeFat() {
        var p = Person(); p.heightCm = 180; p.waistCm = 85; p.neckCm = 38
        XCTAssertNil(p.tapeFat); p.sex = "male"; XCTAssertEqual(p.tapeFat ?? 0, 16, accuracy: 2)
        p.sex = "female"; XCTAssertNil(p.tapeFat); p.hipCm = 100; XCTAssertNotNil(p.tapeFat)
    }

    func testStepsFromMotion() {
        XCTAssertNil(StepsEstimate.factor([.init(motion: 100, steps: 5_000), .init(motion: 90, steps: 4_600)]))
        // One day with the phone left at home hardly counts.
        let f = StepsEstimate.factor([.init(motion: 100, steps: 5_000), .init(motion: 120, steps: 6_100), .init(motion: 90, steps: 4_600), .init(motion: 40, steps: 200)])!
        XCTAssertEqual(f, 50, accuracy: 1.5); XCTAssertEqual(StepsEstimate.steps(motion: 200, factor: 50), 10_000)
    }

    /// Two hours up after midnight belong to the evening before, unless the person counts from midnight.
    func testDayGoesFromSleepToSleep() async throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: folder) }
        let health = try Health(folder: folder), first = 20_800
        for d in first...first + 2 { try await health.take(Simulated.day(d, sleep: 90_000..<115_200, resting: 52, workout: nil, extras: false), from: "A", .whoop5) }
        try await health.update(now: (first + 3) * 86_400 + 50_000)
        let key = Vault.key(first + 1), bySleep = await health.results.day(key)
        let hours = Double(bySleep!.zones!.reduce(0, +)) / 60
        let next = await health.results.day(Vault.key(first + 2))
        print("up", hours, bySleep!.night!, next!.night!)
        XCTAssertEqual(hours, Double(next!.night!.lowerBound - bySleep!.night!.upperBound) / 3_600, accuracy: 0.6)
        var p = Person(); p.countsFromMidnight = true
        try await health.set(p); try await health.mark([first + 1]); try await health.update(now: (first + 3) * 86_400 + 50_000)
        let plain = await health.results.day(key)
        XCTAssertNotEqual(plain!.daily.strain, bySleep!.daily.strain)
    }
}
