import Analytics
import Vault
import XCTest
@testable import Engine

final class BodyTests: XCTestCase {
    private func day(_ d: Int, resting: Int = 48, strain: Double = 50, sleep: Double = 460, zones: [Int]? = [900, 30, 12, 6, 2, 0]) -> DayRecord {
        let key = Vault.key(d)
        var r = DayRecord(day: key, origin: .band, recipe: 1, daily: DailyMetric(day: key, totalSleepMin: sleep, efficiency: 0.9, deepMin: 90, remMin: 90, lightMin: 280, disturbances: 2, restingHr: resting, avgHrv: 55, recovery: 60, strain: strain, exerciseCount: 0, steps: 9_000))
        r.zones = zones; r.consistency = 85
        return r
    }

    func testLoadIsUsualWhenEveryDayIsAlikeAndRisesWithAHardWeek() throws {
        let today = 20_000
        func load(_ v: (Int) -> Double?) -> TrainingLoad? { TrainingLoad(Dictionary(uniqueKeysWithValues: (0..<28).compactMap { b in v(b).map { (Vault.key(today - b), $0) } }), on: Vault.key(today)) }
        let even = try XCTUnwrap(load { _ in 50 })
        XCTAssertEqual(even.ratio, 1, accuracy: 0.001); XCTAssertEqual(even.standing, .usual); XCTAssertEqual(even.week, 10.5, accuracy: 0.1)
        XCTAssertEqual(try XCTUnwrap(load { $0 < 7 ? 75 : 45 }).standing, .muchMore); XCTAssertEqual(try XCTUnwrap(load { $0 < 7 ? 20 : 60 }).standing, .less)
        XCTAssertNil(load { $0 < 10 ? 50 : nil })
    }

    func testFitnessFollowsThePublishedModelAndGoodHabitsMakeYounger() throws {
        var p = Person(); p.birthYear = 1984; p.sex = "male"; p.waistCm = 88
        let today = Vault.day(1_766_600_000), days = (0..<28).map { day(today - $0) }, key = Vault.key(today)
        let f = try XCTUnwrap(Fitness(days, on: key, person: p)), age = p.age(on: Date(timeIntervalSince1970: 1_766_600_000))
        // Active every day for 50 minutes, a tenth to a half of it hard.
        XCTAssertEqual(Fitness.activity(days), 5 * 2 * 0.75)
        XCTAssertEqual(f.oxygen, 100.27 - 0.296 * age - 0.369 * 88 - 0.155 * 48 + 0.226 * 7.5, accuracy: 0.01); XCTAssertTrue(f.isMeasured)
        XCTAssertLessThan(try XCTUnwrap(f.age), age); XCTAssertGreaterThan(f.parts.count, 3)
        XCTAssertEqual(f.parts.reduce(0) { $0 + $1.years }, f.age! - age, accuracy: 0.6)
        let tired = try XCTUnwrap(Fitness((0..<28).map { day(today - $0, resting: 78, strain: 10, sleep: 320, zones: [1_000, 3, 0, 0, 0, 0]) }, on: key, person: p))
        XCTAssertGreaterThan(try XCTUnwrap(tired.age), age); XCTAssertLessThan(tired.oxygen, f.oxygen)
        XCTAssertNil(Fitness(Array(days.prefix(5)), on: key, person: p))
    }

    func testAWorkoutIsCountedWhileItGoesOn() throws {
        var w = LiveWorkout(person: Person(), resting: 50, highest: 190)
        for i in 0..<1_800 { w.add(i < 900 ? 120 : 160, at: 1_000 + i) }
        XCTAssertEqual(w.average, 140); XCTAssertEqual(w.peak, 160); XCTAssertEqual(w.zones.reduce(0, +), 1_800)
        XCTAssertEqual(w.zone(120), 1); XCTAssertEqual(w.zone(160), 3); XCTAssertEqual(w.zone(w.start(of: 3)), 3); XCTAssertEqual(w.zone(w.start(of: 3) - 1), 2)
        XCTAssertGreaterThan(try XCTUnwrap(w.strain), 6); XCTAssertEqual(try XCTUnwrap(w.kcal), 300, accuracy: 70)
    }

    func testVariabilityOfAMinute() throws {
        let m = try XCTUnwrap(Measurement.variability((0..<60).map { 1_000 + ($0 % 2 == 0 ? 25 : -25) }))
        XCTAssertEqual(m.ms, 50, accuracy: 1); XCTAssertEqual(m.bpm, 60, accuracy: 0.5)
        XCTAssertNil(Measurement.variability([1_000, 900]))
    }

    func testHabitsAreComparedWithTheNextMorning() throws {
        var said: [String: [String: Bool]] = [:], recovery: [String: Double] = [:]
        for d in 0..<20 { said[Vault.key(20_000 + d)] = ["alcohol": d % 2 == 0, "rare": d == 3]; recovery[Vault.key(20_001 + d)] = (d % 2 == 0 ? 45 : 70) + Double(d % 5) }
        let all = Influence.all(said, recovery: recovery)
        XCTAssertEqual(all.map(\.habit), ["alcohol"]); XCTAssertEqual(all[0].points, -25, accuracy: 1.5); XCTAssertTrue(all[0].isClear)
        XCTAssertEqual(try XCTUnwrap(Kinship((0..<20).map { (Double($0), -2 * Double($0)) })).r, -1, accuracy: 1e-9)
        XCTAssertNil(Kinship((0..<20).map { (Double($0), 3) }))
    }

    func testCaffeineRisesAndFades() {
        let cup = [(at: 0, mg: 100.0)]
        XCTAssertEqual(Caffeine.left(cup, at: 0), 0); XCTAssertGreaterThan(Caffeine.left(cup, at: 3_600), 85); XCTAssertEqual(Caffeine.left(cup, at: 6 * 3_600) / Caffeine.left(cup, at: 11 * 3_600), 2, accuracy: 0.05)
    }

    func testTheCycle() throws {
        let first = 20_000, days = [0, 1, 2, 3, 30, 31, 32, 33, 34, 58, 59, 60, 61].map { Vault.key(first + $0) } + [Vault.key(first + 44)]
        let c = try XCTUnwrap(Cycle(bleeding: days))
        // The spotting in the middle is no period.
        XCTAssertEqual(c.starts, [first, first + 30, first + 58]); XCTAssertEqual(c.length, 30); XCTAssertEqual(c.period, 4)
        XCTAssertEqual(c.next, first + 88); XCTAssertEqual(c.day(first + 60), 3)
        XCTAssertEqual(c.phase(first + 58), .period); XCTAssertEqual(c.phase(first + 64), .before); XCTAssertEqual(c.phase(first + 74), .fertile); XCTAssertEqual(c.phase(first + 80), .after); XCTAssertEqual(c.phase(first + 88), .period)
        XCTAssertNil(c.phase(first - 1)); XCTAssertNil(Cycle(bleeding: []))
    }

    func testTheWeekAndTheWarning() {
        let days = Dictionary(uniqueKeysWithValues: (0..<14).map { b in let r = day(20_000 - b, sleep: b < 7 ? 480 : 420); return (r.day, r) })
        let w = WeekReport(days, workouts: { $0 == Vault.key(20_000) ? 2 : 0 }, ending: Vault.key(20_000))
        XCTAssertEqual(w.sleep.change, 60); XCTAssertEqual(w.workouts, .init(now: 2, before: 0)); XCTAssertEqual(w.first, Vault.key(19_994))
        let before = (1..<29).map { day(20_000 - $0, resting: 48 + $0 % 3) }
        XCTAssertEqual(Warning.unusual(day(20_000), before: before), [])
        let k = Vault.key(20_000)
        let ill = DayRecord(day: k, origin: .band, recipe: 1, daily: DailyMetric(day: k, totalSleepMin: 400, efficiency: 0.9, deepMin: 1, remMin: 1, lightMin: 1, disturbances: 2, restingHr: 62, avgHrv: 28, recovery: 20, strain: 1, exerciseCount: 0))
        XCTAssertEqual(Warning.unusual(ill, before: before.enumerated().map { i, r in var r = r; r.daily = r.daily.with(avgHrv: 55 + Double(i % 4), recovery: 60, strain: 50); return r }), [.variability, .resting])
    }

    func testABackupFileBringsEverythingBack() async throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString), file = dir.appendingPathExtension("zip")
        defer { try? FileManager.default.removeItem(at: dir); try? FileManager.default.removeItem(at: file) }
        let one = try await Sample.make(in: dir.appendingPathComponent("a"), now: 1_766_620_000, offset: 0), two = try Health(folder: dir.appendingPathComponent("b"))
        try BackupFile.write(from: one.folder, to: file)
        let r = try await two.restore(file: file), days = await (one.days(), two.days()), notes = await (one.notebook.all(), two.notebook.all()), wishes = await (one.wishes, two.wishes)
        XCTAssertEqual(r.failed, []); XCTAssertEqual(days.0, days.1); XCTAssertGreaterThan(notes.0.count, 200); XCTAssertEqual(Set(notes.0.map(\.id)), Set(notes.1.map(\.id))); XCTAssertEqual(wishes.0, wishes.1)
        try Data("nothing".utf8).write(to: file)
        do { _ = try await two.restore(file: file); XCTFail() } catch BackupFile.Trouble.notABackup {}
        // Everybody else has to be able to open it too.
        #if os(macOS)
        try BackupFile.write(from: one.folder, to: file)
        let p = Process(); p.executableURL = URL(fileURLWithPath: "/usr/bin/unzip"); p.arguments = ["-tqq", file.path]; try p.run(); p.waitUntilExit()
        XCTAssertEqual(p.terminationStatus, 0)
        #endif
    }

    func testNapsAreShownAddedAndRemoved() async throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: dir) }
        let d = Vault.day(Int(Date().timeIntervalSince1970)) - 2, key = Vault.key(d), health = try Health(folder: dir)
        for x in [d - 1, d] { try await health.take(Simulated.day(x, extras: false, ahead: Health.offset(x * 86_400)), from: "A", .whoop5) }
        try await health.update()
        let first = await health.results.day(key), end = try XCTUnwrap(first?.night?.upperBound), old = first.map(NightCourse.naps)?.count ?? 0
        let time = end + 18_000..<end + 19_800
        try await health.correct(key) { $0.naps = [time] }
        var now = await health.results.day(key)
        XCTAssertEqual(now.map(NightCourse.naps)?.count, old + 1); XCTAssertEqual(now.map(NightCourse.naps)?.last { $0.time == time }.map { $0.asleep > 9 && $0.asleep <= 30 }, true)
        XCTAssertEqual(now?.daily.totalSleepMin, first?.daily.totalSleepMin)
        try await health.correct(key) { $0.naps = nil; $0.removedNaps = [time] }
        now = await health.results.day(key)
        XCTAssertEqual(now.map(NightCourse.naps)?.contains { $0.time.overlaps(time) }, false); XCTAssertEqual(now?.night, first?.night)
    }
}
