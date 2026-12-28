import SQLite3
import Vault
import XCTest
@testable import Engine

/// Made-up files, with tables and names as the apps' published sources make them.
final class OtherAppsTests: XCTestCase {
    private let dir = FileManager.default.temporaryDirectory.appendingPathComponent("others-\(UUID().uuidString)")
    override func setUpWithError() throws { try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true) }
    override func tearDown() { try? FileManager.default.removeItem(at: dir) }

    private func database(_ name: String, _ sql: String) -> URL {
        let url = dir.appendingPathComponent(name)
        var db: OpaquePointer?, e: UnsafeMutablePointer<CChar>?
        sqlite3_open(url.path, &db); defer { sqlite3_close(db) }
        XCTAssertEqual(sqlite3_exec(db, sql, nil, nil, &e), SQLITE_OK, e.map { String(cString: $0) } ?? "")
        return url
    }
    private func run(_ tool: String, _ words: String...) throws {
        let p = Process(); p.executableURL = URL(fileURLWithPath: tool); p.currentDirectoryURL = dir; p.arguments = words
        try p.run(); p.waitUntilExit(); XCTAssertEqual(p.terminationStatus, 0)
    }
    private let day = Vault.day(Int(Date().timeIntervalSince1970)) - 40
    private var key: String { Vault.key(day) }
    private var midnight: Int { day * 86_400 - Health.offset(day * 86_400) }

    func testEdge() async throws {
        let m = midnight, file = database("openstrap_export_1.db", """
            CREATE TABLE metric_series (date TEXT NOT NULL, key TEXT NOT NULL, value REAL, PRIMARY KEY (date, key));
            INSERT INTO metric_series VALUES ('\(key)', 'rhr', 51.6), ('\(key)', 'rmssd', 64), ('\(key)', 'readiness', 71), ('\(key)', 'strain', 10.5), ('\(key)', 'tst_min', 430), ('\(key)', 'efficiency', 92), ('\(key)', 'steps', 8000), ('1999-01-01', 'rhr', 50), ('nonsense', 'rhr', 50);
            CREATE TABLE day_result (day_id TEXT NOT NULL, algo_version INTEGER NOT NULL, payload_json TEXT NOT NULL, PRIMARY KEY (day_id, algo_version));
            INSERT INTO day_result VALUES ('\(key)', 2, '{"series":{"hypnogram":[{"start":\(m),"end":\(m + 9_000),"stage":"light"},{"start":\(m + 9_000),"end":\(m + 10_000),"stage":"unobserved"},{"start":\(m + 10_000),"end":\(m + 25_000),"stage":"deep"}]}}'),
                ('\(key)', 1, '{"series":{"hypnogram":[{"start":5,"end":9,"stage":"light"}]}}'), ('2026-01-01', 1, 'broken');
            CREATE TABLE sessions (id TEXT PRIMARY KEY, start_ts INTEGER, end_ts INTEGER, type TEXT, status TEXT, calories REAL, strain REAL, max_hr INTEGER);
            INSERT INTO sessions VALUES ('a', \(m + 40_000), \(m + 43_000), 'strength', 'done', 200, 7, 150), ('b', \(m + 50_000), NULL, 'running', 'live', NULL, NULL, NULL);
            CREATE TABLE strength_set (session_id TEXT, seq INTEGER, exercise_key TEXT, reps INTEGER, load_kg REAL);
            INSERT INTO strength_set VALUES ('a', 0, 'bench_press', 8, 60);
            CREATE TABLE journal (date TEXT PRIMARY KEY, tags_json TEXT, note TEXT);
            INSERT INTO journal VALUES ('\(key)', '["alcohol","late meal"]', 'Long day');
            CREATE TABLE lab_result (marker TEXT, taken_on TEXT, value REAL, unit TEXT);
            INSERT INTO lab_result VALUES ('ferritin', '\(key)', 60, 'ng/mL');
            """)
        try run("/usr/bin/gzip", "-k", file.lastPathComponent)
        let packed = dir.appendingPathComponent("openstrap_export_1.db.gz")
        for f in [file, packed] { XCTAssertEqual(FileOrigin.of(f), .edge) }
        let health = try Health(folder: dir.appendingPathComponent("health"))
        let taken = try await health.importFile(packed), again = try await health.importFile(file)
        XCTAssertEqual([taken.results, taken.answers, taken.lifts, taken.values], [1, 2, 1, 1]); XCTAssertEqual(taken.origin, .edge)
        XCTAssertEqual([again.answers, again.lifts, again.values], [0, 0, 0])
        let days = await health.days(), r = try XCTUnwrap(days.first)
        XCTAssertEqual(days.count, 1); XCTAssertEqual(r.day, key); XCTAssertEqual(r.daily.recovery, 71); XCTAssertEqual(r.daily.restingHr, 52); XCTAssertEqual(r.daily.strain, 50); XCTAssertEqual(r.daily.efficiency, 0.92)
        XCTAssertEqual(r.night, m..<m + 25_000); XCTAssertEqual(r.workouts.map(\.sport), ["strength"]); XCTAssertEqual(r.sleeps.first?.stagesJSON?.contains("unobserved"), false)
        let sets = await health.notebook.all().compactMap { e in if case .workout(let s) = e.content { s.sets } else { nil } }
        XCTAssertEqual(sets, [[LiftSet(exercise: "benchPress", reps: 8, kg: 60)]])
        var cut = try Data(contentsOf: packed); cut.removeLast(40)
        let broken = dir.appendingPathComponent("cut.db.gz"), locked = dir.appendingPathComponent("a.osbk")
        try cut.write(to: broken); try Data("OSBK and more".utf8).write(to: locked)
        for (f, why) in [(broken, NoopTrouble.damaged), (locked, .locked)] { do { _ = try await health.importFile(f); XCTFail() } catch { XCTAssertEqual(error as? NoopTrouble, why) } }
    }

    func testAtria() async throws {
        let m = midnight, iso = ISO8601DateFormatter()
        func t(_ s: Int) -> String { iso.string(from: Date(timeIntervalSince1970: Double(m + s))) }
        try Data("""
            [{"day":"\(t(0))","tzOffsetMinutes":\(Health.offset(m) / 60),"recovery":64,"rhr":50,"lnRMSSD":4.0,"sleepSeconds":25200,"sleepPerformance":88,"strain":10.5,"respiratoryRate":14.5}, {"day":"broken"}]
            """.utf8).write(to: dir.appendingPathComponent("rollups.json"))
        try Data(#"[{"start":"\#(t(-3_600))","end":"\#(t(25_200))","restingHR":50,"hrv":55,"stageSegments":[{"id":"1","start":"\#(t(-3_600))","end":"\#(t(10_000))","stage":"light"},{"id":"2","start":"\#(t(10_000))","end":"\#(t(25_200))","stage":"sws"}]}]"#.utf8).write(to: dir.appendingPathComponent("sleeps.json"))
        try Data(#"[{"confirmed":{"start":"\#(t(40_000))","end":"\#(t(43_000))","activityType":"Running","avgHR":140,"peakHR":170},"strengthSets":[{"exercise":"Squat","weightKg":80,"reps":5}]}]"#.utf8).write(to: dir.appendingPathComponent("workouts.json"))
        try run("/usr/bin/zip", "-q", "atria.zip", "rollups.json", "sleeps.json", "workouts.json")
        let file = dir.appendingPathComponent("atria.zip"), health = try Health(folder: dir.appendingPathComponent("health"))
        XCTAssertEqual(FileOrigin.of(file), .atria)
        let taken = try await health.importFile(file), days = await health.days(), r = try XCTUnwrap(days.first)
        XCTAssertEqual([taken.results, taken.lifts], [1, 1]); XCTAssertEqual(r.day, key); XCTAssertEqual(r.daily.recovery, 64); XCTAssertEqual(r.daily.strain, 50); XCTAssertEqual(r.rest, 88)
        XCTAssertEqual(try XCTUnwrap(r.daily.avgHrv), 54.6, accuracy: 0.1); XCTAssertEqual(r.daily.efficiency, 1); XCTAssertEqual(r.night, m - 3_600..<m + 25_200); XCTAssertEqual(r.workouts.map(\.sport), ["running"])
    }

    func testForksOfNoopAndOthersAreToldApart() throws {
        let base = "CREATE TABLE hrSample (deviceId TEXT, ts INTEGER, bpm INTEGER); CREATE TABLE dailyMetric (deviceId TEXT, day TEXT);"
        XCTAssertEqual(FileOrigin.of(database("noop.sqlite", base)), .noop)
        XCTAssertEqual(FileOrigin.of(database("forge.sqlite", base + "CREATE TABLE coreSetting (a);")), .forge)
        XCTAssertEqual(FileOrigin.of(database("aura.sqlite", base + "CREATE TABLE progressPhoto (a);")), .aura)
        XCTAssertNil(FileOrigin.of(database("other.sqlite", "CREATE TABLE a (b);")))
        try run("/usr/bin/zip", "-q", "Zhoop-backup-1.noopbak", "noop.sqlite"); try run("/usr/bin/zip", "-q", "renamed.noopbak", "forge.sqlite")
        XCTAssertEqual(try NoopBackup(dir.appendingPathComponent("Zhoop-backup-1.noopbak")).origin, .zhoop)
        XCTAssertEqual(try NoopBackup(dir.appendingPathComponent("renamed.noopbak")).origin, .forge)
        let text = dir.appendingPathComponent("a.zip"); try Data("no zip".utf8).write(to: text)
        XCTAssertNil(FileOrigin.of(text))
        let folder = dir.appendingPathComponent("mine"); try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true); try Data("{}".utf8).write(to: folder.appendingPathComponent("a.json"))
        let own = dir.appendingPathComponent("b.loop"); try BackupFile.write(from: folder, to: own)
        XCTAssertEqual(FileOrigin.of(own), .loop)
    }
}
