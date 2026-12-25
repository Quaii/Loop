import XCTest
@testable import Engine

final class ExportTests: XCTestCase {
    private let cycles = """
    \u{FEFF}Cycle start time,Cycle end time,Cycle timezone,Recovery score %,Resting heart rate (bpm),Heart rate variability (ms),Skin temp (celsius),Blood oxygen %,Day Strain,Energy burned (cal),Max HR (bpm),Average HR (bpm),Sleep onset,Wake onset,Sleep performance %,Respiratory rate (rpm),Asleep duration (min),In bed duration (min),Light sleep duration (min),Deep (SWS) duration (min),REM duration (min),Awake duration (min),Sleep efficiency %,Sleep consistency %,Sleep need (min),Sleep debt (min)
    2024-01-01 23:15:00,2024-01-03 00:05:00,UTC+01:00,72,52,68.4,33.1,96.0,12.6,2450,165,68,2024-01-01 23:15:00,2024-01-02 06:30:00,85,14.2,420,455,210,95,115,35,92.3,88.0,480,60
    2024-01-03 00:05:00,,UTC+01:00,55,58,41.2,33.4,95.0,16.1,2980,178,74,2024-01-03 00:05:00,2024-01-03 07:10:00,70,15.0,390,430,220,70,100,40,90.0,80.0,500,110
    """
    private let sleeps = """
    Cycle start time,Sleep onset,Wake onset,Cycle timezone,Nap,Sleep performance %,Asleep duration (min)
    2024-01-01 23:15:00,2024-01-01 23:15:00,2024-01-02 06:30:00,UTC+01:00,false,85,420
    2024-01-01 23:15:00,2024-01-02 14:00:00,2024-01-02 14:25:00,UTC+01:00,true,,25
    """
    private let workouts = """
    Cycle start time,Workout start time,Workout end time,Cycle timezone,Activity name,Activity Strain,Energy burned (cal),Max HR (bpm),Average HR (bpm),HR Zone 1 %,HR Zone 2 %,HR Zone 3 %,HR Zone 4 %,HR Zone 5 %
    2024-01-01 23:15:00,2024-01-02 17:00:00,2024-01-02 17:45:00,UTC+01:00,"Running, easy",11.2,540,182,158,5.0,20.0,40.0,30.0,3.0
    """

    func testDaysNapsAndWorkoutsLandWhereTheyBelong() throws {
        let e = try WhoopExport(tables: [workouts, cycles, sleeps].map { Data($0.utf8) })
        // The night from the 1st to the 2nd is the 2nd.
        XCTAssertEqual(e.days.map(\.day), ["2024-01-02", "2024-01-03"])
        let d = e.days[0]
        XCTAssertEqual(d.daily.recovery, 72); XCTAssertEqual(Scale.strain(d.daily.strain!), 12.6, accuracy: 0.001); XCTAssertEqual(d.needHours, 8); XCTAssertEqual(d.daily.efficiency!, 0.923, accuracy: 1e-9)
        // 23:15 in UTC+1.
        XCTAssertEqual(d.night?.lowerBound, 1_704_147_300)
        XCTAssertEqual(d.sleeps.count, 2); XCTAssertEqual(d.workouts.count, 1)
        XCTAssertEqual(d.workouts[0].sport, "Running, easy"); XCTAssertEqual(d.peak, 182)
        XCTAssertEqual(d.workouts[0].zonesJSON, #"{"0":2,"1":5,"2":20,"3":40,"4":30,"5":3}"#)
        // The nap of the 2nd lowers the need of the night after it.
        XCTAssertNil(e.whoop[0].naps); XCTAssertEqual(e.whoop[1].naps, 25)
    }

    func testOtherLanguagesAndSeparators() throws {
        let german = "Startzeit des Zyklus;Endzeit des Zyklus;Zeitzone des Zyklus;Erholungswert %;Tagesbelastung;Beginn des Aufwachens\n2024-06-01 23:00:00;;UTC+02:00;64;12,5;2024-06-02 07:00:00"
        let d = try WhoopExport(tables: [Data(german.utf8)]).days
        XCTAssertEqual(d.map(\.day), ["2024-06-02"]); XCTAssertEqual(d[0].daily.recovery, 64); XCTAssertEqual(Scale.strain(d[0].daily.strain!), 12.5, accuracy: 0.001)
        // A language nobody has reported yet has the same order of columns.
        var lines = cycles.dropFirst().split(separator: "\n").map(String.init)
        lines[0] = (0..<26).map { $0 == 3 ? "Восстановление %" : "Колонка \($0)" }.joined(separator: ",")
        XCTAssertEqual(try WhoopExport(tables: [Data(lines.joined(separator: "\n").utf8)]).days.map(\.daily.recovery), [72, 55])
    }

    func testImportingKeepsOwnDaysAndTheFitSurvivesARestart() async throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("health-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: dir) }
        let table = dir.appendingPathComponent("cycles.csv")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        try Data(cycles.utf8).write(to: table)
        let health = try Health(folder: dir.appendingPathComponent("own"))
        var mine = try WhoopExport(table).days[1]
        mine.origin = .band; mine.daily = mine.daily.with(avgHrv: 50, recovery: 61, strain: 40)
        try await health.results.save([mine])
        let n = try await health.importWhoop(table)
        XCTAssertEqual(n, 2)
        let days = await health.days()
        XCTAssertEqual(days.map(\.daily.recovery), [72, 61])
        let again = try Health(folder: dir.appendingPathComponent("own")), tuning = await again.tuning
        XCTAssertEqual(tuning.whoop.count, 2)
        XCTAssertEqual(tuning.formulas, Formulas())
    }

    func testAZipAsTheAppSendsIt() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("export-\(UUID().uuidString)"), inner = dir.appendingPathComponent("my_whoop_data")
        try FileManager.default.createDirectory(at: inner, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }
        for (n, t) in [("physiological_cycles.csv", cycles), ("sleeps.csv", sleeps), ("workouts.csv", workouts)] { try Data(t.utf8).write(to: inner.appendingPathComponent(n)) }
        let zip = dir.appendingPathComponent("data.zip"), p = Process()
        p.executableURL = URL(fileURLWithPath: "/usr/bin/zip"); p.currentDirectoryURL = dir; p.arguments = ["-qr", zip.path, "my_whoop_data"]
        try p.run(); p.waitUntilExit()
        XCTAssertEqual(try WhoopExport(zip).days, try WhoopExport(inner).days)
        XCTAssertEqual(try WhoopExport(zip).days.count, 2)

        // One flipped byte in the middle is noticed, not imported.
        var bad = try Data(contentsOf: zip)
        let table = try XCTUnwrap(bad.range(of: Data("physiological_cycles.csv".utf8)))
        bad[table.upperBound + 200] ^= 0xFF
        let broken = dir.appendingPathComponent("broken.zip")
        try bad.write(to: broken)
        XCTAssertThrowsError(try WhoopExport(broken)) { XCTAssertEqual($0 as? WhoopExport.Trouble, .damaged) }
        let other = dir.appendingPathComponent("other.zip")
        try Data("hello".utf8).write(to: other)
        XCTAssertThrowsError(try WhoopExport(other)) { XCTAssertEqual($0 as? WhoopExport.Trouble, .notAnExport) }
    }
}
