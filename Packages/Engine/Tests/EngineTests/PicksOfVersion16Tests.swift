import Analytics
import Vault
import WhoopProtocol
import XCTest
@testable import Engine

/// What came with version 0.16.
final class PicksOfVersion16Tests: XCTestCase {
    private let dir = FileManager.default.temporaryDirectory.appendingPathComponent("picks16-\(UUID().uuidString)")
    override func setUpWithError() throws { try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true) }
    override func tearDown() { try? FileManager.default.removeItem(at: dir) }

    func testOlderRecordingsOfAUsedBandLieAside() async throws {
        for keep in [true, false] {
            let health = try Health(folder: dir.appendingPathComponent("h\(keep)")), day = 20_800, now = (day + 2) * 86_400 + 50_000
            let old = Simulated.day(day, extras: false), new = Simulated.day(day + 1, extras: false), connected = new.hr[0].ts + 3_600
            try await health.take(old, from: "A", .whoop5, connected: connected); try await health.take(new, from: "A", .whoop5, connected: connected)
            try await health.update(now: now)
            let first = await health.days().map(\.day), o = await health.older(), older = try XCTUnwrap(o)
            XCTAssertFalse(first.contains(Vault.key(day))); XCTAssertEqual(older.first, Vault.key(Vault.day(old.hr[0].ts)))
            try await health.settle(older, keep: keep)
            let none = await health.older(); XCTAssertNil(none)
            try await health.take(old, from: "A", .whoop5, connected: connected)
            try await health.update(now: now)
            let back = await health.days().contains { $0.day == Vault.key(day) }, bands = await health.vault.bands()
            XCTAssertEqual(back, keep); XCTAssertEqual(bands, ["A"])
        }
    }

    func testABandThatIsKnownIsNotAskedAbout() async throws {
        let health = try Health(folder: dir.appendingPathComponent("h")), s = Simulated.day(20_800, extras: false)
        try await health.take(s, from: "A", .whoop5)
        try await health.take(Simulated.day(20_801, extras: false), from: "A", .whoop5, connected: 20_900 * 86_400)
        let o = await health.older(); XCTAssertNil(o)
    }

    func testARestoredBackupCanBeUndone() async throws {
        let mine = try Health(folder: dir.appendingPathComponent("mine")), other = try Health(folder: dir.appendingPathComponent("other")), day = 20_800, now = (day + 6) * 86_400
        try await mine.take(Simulated.day(day, extras: false), from: "A", .whoop5); try await mine.update(now: now)
        try await mine.notebook.put([Entry(.note("mine"), at: day * 86_400)])
        try await other.take(Simulated.day(day + 2, extras: false), from: "B", .whoop5); try await other.update(now: now)
        try await other.notebook.put([Entry(.note("other"), at: day * 86_400, changed: day * 86_400)])
        var p = Person(); p.weightKg = 99; try await other.set(p)
        let before = await mine.days(), file = dir.appendingPathComponent("b.zip")
        try BackupFile.write(from: other.folder, to: file)
        _ = try await mine.restore(file: file)
        let joined = await mine.days(), heavy = await mine.person.weightKg
        XCTAssertGreaterThan(joined.count, before.count); XCTAssertEqual(heavy, 99); XCTAssertNotNil(mine.goesBack)

        // The band and the person go on meanwhile. Both have to survive.
        try await mine.take(Simulated.day(day + 4, extras: false), from: "A", .whoop5)
        try await mine.notebook.put([Entry(.note("later"), at: day * 86_400)])
        try await mine.goBack(); try await mine.update(now: now)
        let after = await mine.days().map(\.day), notes = await mine.notebook.all().compactMap { e in if case .note(let n) = e.content { n } else { nil } }, bands = await mine.vault.bands(), weight = await mine.person.weightKg
        XCTAssertEqual(bands, ["A"]); XCTAssertEqual(Set(notes), ["mine", "later"]); XCTAssertEqual(weight, 75); XCTAssertNil(mine.goesBack)
        XCTAssertTrue(after.contains(Vault.key(day + 4))); XCTAssertFalse(after.contains(Vault.key(day + 2))); XCTAssertTrue(after.contains(before[0].day))
        // What is on the disk is the same as what is shown.
        let again = try Health(folder: mine.folder), read = await again.days().map(\.day)
        XCTAssertEqual(read, after)
    }

    func testStepsAwayFromTheWristAreLearned() async throws {
        let health = try Health(folder: dir.appendingPathComponent("s")), day = 20_800
        var phone: [String: Int] = [:], own: [String: Int] = [:]
        for d in day..<day + 4 { try await health.take(Simulated.day(d, extras: false), from: "A", .whoop5) }
        try await health.update(now: (day + 4) * 86_400)
        for r in await health.days() { if let n = r.daily.steps { own[r.day] = n; phone[r.day] = 2 * n } }
        let wrist = try await health.learnSteps(phone); XCTAssertEqual(wrist, 0)
        try await health.set(place: .arm)
        let n = try await health.learnSteps(phone), f = await health.person.stepsLearned
        print("steps", own, n, f ?? 0)
        XCTAssertGreaterThanOrEqual(n, 3); XCTAssertEqual(try XCTUnwrap(f), 2, accuracy: 0.35)
        try await health.set(place: .wrist)
        let none = await health.person.stepsLearned; XCTAssertNil(none)
    }

    func testTheWarmHalfOfACycleIsComparedWithItself() {
        let first = 20_800, cycle = Cycle(bleeding: [0, 1, 2, 28, 29, 30, 56, 57, 58].map { Vault.key(first + $0) })
        func night(_ d: Int, _ late: Bool, worse: Double = 0) -> DayRecord {
            DayRecord(day: Vault.key(first + d), origin: .band, recipe: 0, daily: DailyMetric(day: Vault.key(first + d), totalSleepMin: 450, efficiency: 0.9, deepMin: 90, remMin: 90, lightMin: 270, disturbances: 1, restingHr: Int((late ? 57 : 52) + worse), avgHrv: (late ? 52 : 64) - worse, recovery: 60, strain: 40, exerciseCount: 0, skinTempC: late ? 34.6 : 34))
        }
        let all = (0..<75).map { d in night(d, cycle?.phase(first + d) == .after) }, d = first + 56 + 16
        XCTAssertEqual(cycle?.phase(d), .after)
        let before = all.filter { $0.day < Vault.key(d) }
        XCTAssertTrue(Cycle.alike(before, on: Vault.key(d), cycle).allSatisfy { $0.daily.restingHr == 57 })
        XCTAssertTrue(Warning.unusual(night(72, true), before: before, cycle: cycle).isEmpty)
        XCTAssertFalse(Warning.unusual(night(72, true, worse: 25), before: before, cycle: cycle).isEmpty)
    }

    func testWordsOfNoop() {
        XCTAssertEqual(NoopBackup.habit("Did you drink any alcohol?\n"), "alcohol"); XCTAssertEqual(NoopBackup.habit("Did you share your bed?"), "Share your bed"); XCTAssertEqual(NoopBackup.habit("Creatine"), "Creatine")
        XCTAssertEqual(NoopBackup.exercise("Pull-ups"), "pullUp"); XCTAssertEqual(NoopBackup.exercise("Bench Press (Barbell)"), "benchPress"); XCTAssertEqual(NoopBackup.exercise("Chest-Supported Row"), "Chest-Supported Row")
        XCTAssertEqual(NoopBackup.range("30 - 400 µg/L").1, 400); XCTAssertEqual(NoopBackup.range("< 5,0").1, 5); XCTAssertNil(NoopBackup.range("negative").0)
    }
}
