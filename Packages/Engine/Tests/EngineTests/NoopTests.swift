import SQLite3
import Vault
import WhoopProtocol
import XCTest
@testable import Engine

final class NoopTests: XCTestCase {
    private let dir = FileManager.default.temporaryDirectory.appendingPathComponent("noop-test-\(UUID().uuidString)")
    override func setUpWithError() throws { try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true) }
    override func tearDown() { try? FileManager.default.removeItem(at: dir) }

    /// Tables as NOOP makes them (Database.swift there), as far as they are read.
    private func database(_ s: Streams, day: Int, _ more: String = "") throws -> URL {
        let url = dir.appendingPathComponent("noop-backup.sqlite")
        var db: OpaquePointer?
        XCTAssertEqual(sqlite3_open(url.path, &db), SQLITE_OK)
        defer { sqlite3_close(db) }
        func run(_ sql: String) { var e: UnsafeMutablePointer<CChar>?; XCTAssertEqual(sqlite3_exec(db, sql, nil, nil, &e), SQLITE_OK, e.map { String(cString: $0) } ?? "") }
        run("""
            PRAGMA journal_mode = WAL; BEGIN;
            CREATE TABLE hrSample (deviceId TEXT NOT NULL, ts INTEGER NOT NULL, bpm INTEGER NOT NULL, synced INTEGER NOT NULL DEFAULT 0, PRIMARY KEY (deviceId, ts));
            CREATE TABLE rrInterval (deviceId TEXT NOT NULL, ts INTEGER NOT NULL, rrMs INTEGER NOT NULL, seq INTEGER NOT NULL DEFAULT 0, synced INTEGER NOT NULL DEFAULT 0, ord INTEGER, srcChannel INTEGER, tsSuspect INTEGER, PRIMARY KEY (deviceId, ts, rrMs, seq));
            CREATE TABLE gravitySample (deviceId TEXT NOT NULL, ts INTEGER NOT NULL, x DOUBLE NOT NULL, y DOUBLE NOT NULL, z DOUBLE NOT NULL, PRIMARY KEY (deviceId, ts));
            CREATE TABLE stepSample (deviceId TEXT NOT NULL, ts INTEGER NOT NULL, counter INTEGER NOT NULL, PRIMARY KEY (deviceId, ts));
            CREATE TABLE pairedDevice (id TEXT PRIMARY KEY NOT NULL, brand TEXT NOT NULL, model TEXT NOT NULL);
            CREATE TABLE dailyMetric (deviceId TEXT NOT NULL, day TEXT NOT NULL, totalSleepMin DOUBLE, efficiency DOUBLE, restingHr INTEGER, avgHrv DOUBLE, recovery DOUBLE, strain DOUBLE, PRIMARY KEY (deviceId, day));
            CREATE TABLE metricSeries (deviceId TEXT NOT NULL, day TEXT NOT NULL, key TEXT NOT NULL, value DOUBLE NOT NULL, PRIMARY KEY (deviceId, day, key));
            CREATE TABLE sleepSession (deviceId TEXT NOT NULL, startTs INTEGER NOT NULL, endTs INTEGER NOT NULL, efficiency DOUBLE, restingHr INTEGER, avgHrv DOUBLE, stagesJSON TEXT, userEdited BOOLEAN NOT NULL DEFAULT 0, startTsAdjusted INTEGER, PRIMARY KEY (deviceId, startTs));
            CREATE TABLE workout (deviceId TEXT NOT NULL, startTs INTEGER NOT NULL, endTs INTEGER NOT NULL, sport TEXT NOT NULL, source TEXT NOT NULL, durationS DOUBLE, energyKcal DOUBLE, avgHr INTEGER, maxHr INTEGER, strain DOUBLE, distanceM DOUBLE, zonesJSON TEXT, notes TEXT, PRIMARY KEY (deviceId, startTs, sport));
            INSERT INTO pairedDevice VALUES ('my-whoop', 'WHOOP', 'WHOOP'), ('oura-1', 'Oura', 'Ring 4');
            INSERT INTO hrSample (deviceId, ts, bpm) VALUES ('oura-1', \(day * 86_400), 60);
            """)
        for h in s.hr { run("INSERT INTO hrSample (deviceId, ts, bpm) VALUES ('my-whoop', \(h.ts), \(h.bpm))") }
        for (i, r) in s.rr.enumerated() { run("INSERT INTO rrInterval (deviceId, ts, rrMs, seq, ord, srcChannel) VALUES ('my-whoop', \(r.ts), \(r.rrMs), \(i), \(i), 5)") }
        for g in s.gravity { run("INSERT INTO gravitySample VALUES ('my-whoop', \(g.ts), \(g.x), \(g.y), \(g.z))") }
        run("INSERT INTO stepSample VALUES ('my-whoop', \(s.hr[0].ts), 5);" + more + "COMMIT; PRAGMA wal_checkpoint(TRUNCATE);")
        return url
    }

    func testStandInsOfAWhoop4AreLeftOut() {
        var s = Streams()
        for t in 0..<400 {
            s.hr.append(HRSample(ts: t, bpm: t < 300 ? 62 : 121)); s.resp.append(RespSample(ts: t, raw: 1))
            // At 62 bpm half a second is no beat, at 121 it is. A few real beats lie around it.
            s.rr.append(RRInterval(ts: t, rrMs: t >= 300 ? 500 : t % 10 == 0 ? 500 : t == 55 ? 505 : 960 + t % 17))
        }
        var all = s, live = s
        NoopBackup.leaveOutStandIns(&all, stored: IndexSet(s.rr.indices))
        XCTAssertEqual(all.rr.count, 370); XCTAssertFalse(all.rr.contains { $0.ts < 300 && $0.rrMs == 500 }); XCTAssertTrue(all.rr.contains { $0.rrMs == 505 })
        XCTAssertEqual(all.rr.filter { $0.ts >= 300 }.count, 100)
        NoopBackup.leaveOutStandIns(&live, stored: IndexSet())
        XCTAssertEqual(live.rr, s.rr)
        // Without a pile on one value they stay.
        var few = Streams(); few.hr = s.hr; few.resp = s.resp; few.rr = (0..<200).map { RRInterval(ts: $0, rrMs: $0 % 20 == 0 ? 500 : 950) }
        NoopBackup.leaveOutStandIns(&few, stored: IndexSet(few.rr.indices))
        XCTAssertEqual(few.rr.count, 200)
    }

    func testABackupBringsRecordingsResultsAndChanges() async throws {
        let day = Vault.day(Int(Date().timeIntervalSince1970)) - 3, ahead = Health.offset(day * 86_400), old = Vault.key(day - 100), night = (day - 100) * 86_400 - ahead - 3_600
        // Among them a beat that NOOP marked as wrong, and one from before it named its sources.
        let s = Simulated.day(day, extras: false, ahead: ahead), t = s.hr[0].ts, file = try database(s, day: day, """
            INSERT INTO rrInterval (deviceId, ts, rrMs, srcChannel, tsSuspect) VALUES ('my-whoop', \(t), 500, 5, 1), ('my-whoop', \(t), 777, NULL, NULL);
            INSERT INTO dailyMetric VALUES ('my-whoop-noop', '\(old)', 420, 0.91, 52, 61.5, 40, 55), ('my-whoop', '\(old)', NULL, NULL, NULL, 70, 66, NULL), ('oura-1', '\(Vault.key(day - 101))', 400, 0.9, 50, 60, 70, 10);
            INSERT INTO metricSeries VALUES ('my-whoop-noop', '\(old)', 'sleep_performance', 83);
            INSERT INTO sleepSession VALUES ('my-whoop-noop', \(night), \(night + 28_800), 0.91, 52, 61.5, '[]', 1, \(night + 600));
            INSERT INTO workout VALUES ('my-whoop', \(night + 50_000), \(night + 53_000), 'Yoga', 'manual', 3000, 120, 95, 120, 20, NULL, NULL, NULL), ('my-whoop-noop', \(night + 50_100), \(night + 52_000), 'detected', 'my-whoop-noop', 1900, 80, 95, 120, 15, NULL, NULL, NULL);
            CREATE TABLE journal (deviceId TEXT NOT NULL, day TEXT NOT NULL, question TEXT NOT NULL, answeredYes INTEGER NOT NULL, notes TEXT, numericValue REAL, PRIMARY KEY (deviceId, day, question));
            INSERT INTO journal VALUES ('my-whoop', '\(old)', 'Did you drink any alcohol?', 1, 'Two beers', NULL), ('my-whoop-noop', '\(old)', 'Did you drink any alcohol?', 0, NULL, NULL), ('my-whoop', '\(old)', 'Did you share your bed?', 0, NULL, NULL);
            CREATE TABLE liftSession (id TEXT PRIMARY KEY, deviceId TEXT, startTs INTEGER, endTs INTEGER, sport TEXT);
            CREATE TABLE liftSet (id TEXT PRIMARY KEY, deviceId TEXT, sessionId TEXT, ord INTEGER, exercise TEXT, setIndex INTEGER, weightKg DOUBLE, reps INTEGER, isWarmup INTEGER NOT NULL DEFAULT 0);
            INSERT INTO liftSession VALUES ('l', 'my-whoop', \(night + 60_000), \(night + 63_000), 'Strength'), ('open', 'my-whoop', \(night + 70_000), NULL, 'Strength');
            INSERT INTO liftSet VALUES ('1', 'my-whoop', 'l', 0, 'Squat', 1, 40, 10, 1), ('2', 'my-whoop', 'l', 1, 'Squat', 2, 80, 5, 0), ('3', 'my-whoop', 'l', 2, 'Cable fly', 1, NULL, 12, 0);
            CREATE TABLE labMarker (id TEXT PRIMARY KEY, deviceId TEXT, markerKey TEXT, category TEXT, day TEXT, takenAt INTEGER, value DOUBLE, valueText TEXT, unit TEXT, source TEXT, note TEXT, referenceText TEXT);
            INSERT INTO labMarker VALUES ('f', 'my-whoop', 'ferritin', 'bloodPanel', '\(old)', \(night), 55, NULL, 'µg/L', 'manual', NULL, '30 - 400'), ('b', 'my-whoop', 'bp_systolic', 'bloodPressure', '\(old)', \(night), 120, NULL, 'mmHg', 'manual', NULL, NULL);
            """)
        try Data(#"{"profile.age": 40, "profile.weightKg": 68.5, "profile.sex": "female", "units.system": "metric"}"#.utf8).write(to: dir.appendingPathComponent("settings.json"))
        let zip = Process()
        zip.executableURL = URL(fileURLWithPath: "/usr/bin/zip"); zip.currentDirectoryURL = dir; zip.arguments = ["-q", "b.noopbak", "noop-backup.sqlite", "settings.json"]
        try zip.run(); zip.waitUntilExit()

        let health = try Health(folder: dir.appendingPathComponent("health"))
        for backup in [dir.appendingPathComponent("b.noopbak"), file] {   // As a zip, and once more as the bare database.
            let taken = try await health.importNoop(backup)
            XCTAssertEqual(taken.results, 1); XCTAssertGreaterThanOrEqual(taken.recorded, 1)
            XCTAssertEqual([taken.answers, taken.lifts, taken.values], backup == file ? [0, 0, 0] : [2, 1, 1])
        }
        // The answers are about the day before the morning NOOP keeps them under.
        let entries = await health.notebook.all(), about = entries.filter { Vault.key(Vault.day($0.at + Health.offset($0.at))) == Vault.key(day - 101) }.compactMap(\.content)
        XCTAssertEqual(entries.count, 5); XCTAssertTrue(about.contains(.habit("alcohol", true))); XCTAssertTrue(about.contains(.habit("Share your bed", false))); XCTAssertTrue(about.contains(.note("Two beers")))
        XCTAssertTrue(entries.contains { $0.content == .blood(BloodValue(marker: "ferritin", value: 55, unit: "µg/L", low: 30, high: 400)) })
        XCTAssertEqual(entries.compactMap { e in if case .workout(let s) = e.content { s.sets } else { nil } }, [[LiftSet(exercise: "squat", reps: 5, kg: 80), LiftSet(exercise: "Cable fly", reps: 12, kg: 0)]])
        let bands = await health.vault.bands(), families = await health.families
        XCTAssertEqual(bands, ["noop-my-whoop"]); XCTAssertEqual(families, ["noop-my-whoop": "whoop5"])
        let back = await health.vault.read("noop-my-whoop", from: s.hr.first!.ts, to: s.hr.last!.ts)
        XCTAssertEqual(back.hr, s.hr); XCTAssertEqual(back.gravity.count, s.gravity.count)
        XCTAssertEqual(back.rr.map(\.rrMs), s.rr.filter { $0.ts <= s.hr.last!.ts }.map(\.rrMs))

        let past = await health.results.day(old), r = try XCTUnwrap(past)
        XCTAssertEqual(r.origin, .noop); XCTAssertEqual(r.daily.recovery, 66); XCTAssertEqual(r.daily.avgHrv, 70); XCTAssertEqual(r.daily.strain, 55); XCTAssertEqual(r.rest, 83)
        XCTAssertEqual(r.night, night + 600..<night + 28_800); XCTAssertEqual(r.workouts.map(\.sport), ["Yoga"])
        let c = await health.corrections[old], p = await health.person
        XCTAssertEqual(c?.night, night + 600..<night + 28_800); XCTAssertEqual(c?.names.map(\.name), ["Yoga", "strength"])
        XCTAssertEqual(p.weightKg, 68.5); XCTAssertEqual(p.sex, "female"); XCTAssertEqual(p.heightCm, Person().heightCm)

        let changed = try await health.update()
        let mine = changed.first { $0.day == Vault.key(day) }
        XCTAssertEqual(mine?.origin, .band); XCTAssertNotNil(mine?.daily.totalSleepMin); XCTAssertNotNil(mine?.daily.avgHrv)
        let still = await health.results.day(old)
        XCTAssertEqual(still, r)
    }

    func testOtherAndBrokenFilesAreRefused() async throws {
        let health = try Health(folder: dir.appendingPathComponent("health")), other = dir.appendingPathComponent("other.sqlite"), text = dir.appendingPathComponent("a.noopbak")
        var db: OpaquePointer?
        sqlite3_open(other.path, &db); sqlite3_exec(db, "CREATE TABLE a (b)", nil, nil, nil); sqlite3_close(db)
        try Data("hello, this is no database".utf8).write(to: text)
        for f in [other, text] {
            do { _ = try await health.importNoop(f); XCTFail() } catch { XCTAssertEqual(error as? NoopTrouble, .notABackup) }
        }
        let days = await health.days()
        XCTAssertEqual(days, [])
    }
}
