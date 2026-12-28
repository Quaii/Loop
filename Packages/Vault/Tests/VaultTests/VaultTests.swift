import Analytics
import WhoopProtocol
import XCTest
@testable import Vault

final class VaultTests: XCTestCase {
    private var dir: URL!
    private let day = 20_811
    private var start: Int { day * 86_400 }
    private var whole: ClosedRange<Int> { start...start + 86_399 }

    override func setUpWithError() throws {
        dir = FileManager.default.temporaryDirectory.appendingPathComponent("vault-\(UUID().uuidString)")
    }
    override func tearDownWithError() throws { try? FileManager.default.removeItem(at: dir) }

    private static let sample = Simulated.day(20_811)
    private func piece(_ from: Int, _ to: Int) -> Streams { Merging.slice(Self.sample, from: start + from, to: start + to) }
    private func all(_ v: Vault) async -> Streams { await v.read("A", from: whole.lowerBound, to: whole.upperBound) }
    private func url(_ kind: String, _ d: Int? = nil) -> URL {
        dir.appendingPathComponent("recordings/A/2026/\(Vault.key(d ?? day)).\(kind)")
    }

    func testEveryPartComesBackAsItWas() throws {
        var s = piece(0, 3_000)
        s.spo2 = [SpO2Sample(ts: start, red: 70_000, ir: -3)]
        s.resp = [RespSample(ts: start, raw: 12)]
        s.ppgHr = [PpgHrSample(ts: start, bpm: 61, conf: 0.875)]
        s.whoop4Aux = [Whoop4AuxSample(ts: start, beatConfidence: nil, motionIntensity: 0.25, coarseTemp: 33, byte86: 1)]
        s.events = [WhoopEvent(ts: start + 5, kind: "WRIST_OFF", payload: ["a": .int(3)])]
        s.ecgWaveform = [EcgWaveformSample(ts: start, sequence: 1, record: [1, 2, 3])]
        for p in Part.allCases {
            let back = try p.read(try p.write(s))
            XCTAssertEqual(p.count(in: back), p.count(in: s), "\(p)")
            XCTAssertGreaterThan(p.count(in: back), 0, "\(p)")
        }
        XCTAssertEqual(try Part.heart.read(Part.heart.write(s)).hr, s.hr)
        XCTAssertEqual(try Part.beats.read(Part.beats.write(s)).rr, s.rr)
        XCTAssertEqual(try Part.skin.read(Part.skin.write(s)).skinTemp, s.skinTemp)
        XCTAssertEqual(try Part.extra5.read(Part.extra5.write(s)).v18Aux, s.v18Aux)
        XCTAssertEqual(try Part.extra4.read(Part.extra4.write(s)).whoop4Aux, s.whoop4Aux)
        XCTAssertEqual(try Part.battery.read(Part.battery.write(s)).battery.map(\.mv), s.battery.map(\.mv))
        for (a, b) in zip(s.gravity, try Part.motion.read(Part.motion.write(s)).gravity) {
            XCTAssertEqual(a.x, b.x, accuracy: 0.0000306); XCTAssertEqual(a.dynAccel!, b.dynAccel!, accuracy: 0.0000306)
        }
    }

    func testAStretchSentTwiceCountsOnce() async throws {
        let v = try Vault(folder: dir)
        try await v.add(piece(0, 999), from: "A")
        try await v.add(piece(0, 999), from: "A")
        try await v.add(piece(500, 1_999), from: "A")
        let s = await all(v)
        XCTAssertEqual(s.hr, piece(0, 1_999).hr)
        XCTAssertEqual(s.rr, piece(0, 1_999).rr)
    }

    func testEqualBeatsInOneSecondBothStayAndKeepTheirOrder() async throws {
        let v = try Vault(folder: dir)
        let beats = [820, 410, 410].map { RRInterval(ts: start, rrMs: $0, srcChannel: .whoop5Historical) }
        try await v.add(Streams(rr: beats), from: "A")
        try await v.add(Streams(rr: beats), from: "A")
        let s = await all(v)
        XCTAssertEqual(s.rr.map(\.rrMs), [820, 410, 410])
    }

    func testStretchesOutOfOrderEndUpInOrder() async throws {
        let v = try Vault(folder: dir)
        try await v.add(piece(2_000, 2_999), from: "A"); try await v.add(piece(0, 1_999), from: "A")
        let s = await all(v)
        XCTAssertEqual(s.hr, piece(0, 2_999).hr); XCTAssertEqual(s.rr, piece(0, 2_999).rr)
    }

    func testAStretchOverMidnightGoesToBothDays() async throws {
        let v = try Vault(folder: dir)
        let hr = (-5..<5).map { HRSample(ts: start + $0, bpm: 60 + $0) }
        try await v.add(Streams(hr: hr), from: "A")
        let days = await v.days(of: "A")
        XCTAssertEqual(days, [Vault.key(day - 1), Vault.key(day)])
        let s = await v.read("A", from: start - 100, to: start + 100)
        XCTAssertEqual(s.hr, hr)
    }

    func testPackingAFinishedDayLosesNothingThatIsUsed() async throws {
        let v = try Vault(folder: dir)
        for i in stride(from: 0, to: 20_000, by: 1_000) { try await v.add(piece(i, i + 999), from: "A") }
        let before = await all(v)
        let early = try await v.tidy(now: start + 86_400)
        XCTAssertEqual(early.sealed, 0)
        let t = try await v.tidy(now: start + 3 * 86_400)
        XCTAssertEqual(t.sealed, 1)
        let after = await all(v)
        XCTAssertEqual(after.hr, before.hr); XCTAssertEqual(after.rr, before.rr); XCTAssertEqual(after.gravity, before.gravity)
        XCTAssertFalse(FileManager.default.fileExists(atPath: url("log").path))
        // The band can still send something late.
        try await v.add(piece(20_000, 20_999), from: "A")
        _ = try await v.tidy(now: start + 4 * 86_400)
        let late = await all(v)
        XCTAssertEqual(late.hr, piece(0, 20_999).hr)
    }

    func testAnOldDayGetsSmallOnceAndKeepsHeartAndBeats() async throws {
        let v = try Vault(folder: dir)
        try await v.add(Self.sample, from: "A")
        _ = try await v.tidy(now: start + 3 * 86_400)
        let big = Disk.size(url("day"))
        let later = start + 200 * 86_400
        let first = try await v.tidy(now: later), second = try await v.tidy(now: later)
        XCTAssertEqual(first.thinned, 1); XCTAssertEqual(second.thinned, 0)
        XCTAssertLessThan(Disk.size(url("day")), big / 2)
        let s = await all(v)
        XCTAssertEqual(s.hr, Self.sample.hr); XCTAssertEqual(s.rr, Self.sample.rr); XCTAssertEqual(s.gravity.count, 2_880)
    }

    func testOldDaysAreLookedAtOnlyOnce() async throws {
        let v = try Vault(folder: dir), later = start + 200 * 86_400
        try await v.add(Self.sample, from: "A")
        _ = try await v.tidy(now: start + 3 * 86_400)
        let big = try Data(contentsOf: url("day"))
        _ = try await v.tidy(now: later)
        let small = try Data(contentsOf: url("day"))
        // Rubbish of the same size isn't noticed, because nobody opens the file: neither the next day nor after a new start.
        try Data(count: small.count).write(to: url("day"))
        _ = try await v.tidy(now: later + 86_400)
        let anew = try Vault(folder: dir)
        _ = try await anew.tidy(now: later + 86_400)
        let a = await v.problems, b = await anew.problems
        XCTAssertTrue(a.isEmpty); XCTAssertTrue(b.isEmpty)
        // A whole day from a backup in its place is thinned again.
        try big.write(to: url("day"))
        let back = try await Vault(folder: dir).tidy(now: later + 86_400)
        XCTAssertEqual(back.thinned, 1)
    }

    func testNoMoreFilesAreOpenedThanAllowed() async throws {
        let v = try Vault(folder: dir), later = start + 400 * 86_400
        for d in 0..<5 { try await v.add(Simulated.day(Vault.day(start) + d), from: "A") }
        var sealed = 0, passes = 0
        while passes < 20 { let t = try await v.tidy(now: later, looks: 2); XCTAssertLessThanOrEqual(t.sealed + t.thinned, 2); if t.sealed + t.thinned == 0 { break }; sealed += t.sealed; passes += 1 }
        XCTAssertEqual(sealed, 5); XCTAssertEqual(passes, 3)
        // What the band sends late still gets packed on the same day.
        try await v.add(piece(20_000, 20_999), from: "A")
        let late = try await v.tidy(now: later)
        XCTAssertEqual(late.sealed, 1)
    }

    func testResultsAreWrittenTogether() async throws {
        let r = try Results(folder: dir)
        func day(_ n: Int, _ score: Double) -> DayRecord { let k = String(format: "2026-03-%02d", n); return DayRecord(day: k, origin: .band, recipe: 1, daily: DailyMetric(day: k, totalSleepMin: 400, efficiency: nil, deepMin: nil, remMin: nil, lightMin: nil, disturbances: nil, restingHr: nil, avgHrv: nil, recovery: score, strain: nil, exerciseCount: nil)) }
        try await r.save([day(1, 50)])
        try await r.save([day(2, 60)], later: true); try await r.save([day(3, 70)], later: true)
        let waiting = try await Results(folder: dir).all().count, known = await r.all().count
        XCTAssertEqual(waiting, 1); XCTAssertEqual(known, 3)
        try await r.flush()
        let after = try await Results(folder: dir).all().map(\.daily.recovery)
        XCTAssertEqual(after, [50, 60, 70])
        // The version before lies beside it and takes over when the file breaks.
        try Data("broken".utf8).write(to: dir.appendingPathComponent("results/2026-03.json"))
        let before = try await Results(folder: dir).all().count
        XCTAssertEqual(before, 1)
    }

    // MARK: Damage

    func testAWriteCutShortLosesOnlyItself() async throws {
        let v = try Vault(folder: dir)
        try await v.add(piece(0, 999), from: "A"); try await v.add(piece(1_000, 1_999), from: "A")
        let d = try Data(contentsOf: url("log"))
        try d.prefix(d.count - 40).write(to: url("log"))
        let s = await all(v)
        XCTAssertEqual(Array(s.hr.prefix(1_000)), piece(0, 999).hr)
        try await v.add(piece(1_000, 1_999), from: "A")   // the band sends it again
        let again = await all(v)
        XCTAssertEqual(again.hr, piece(0, 1_999).hr); XCTAssertEqual(again.sleepState.count, 2_000)
    }

    /// Flips bytes all over a finished day: it must never crash, never invent a value, and lose at most the parts hit.
    func testRandomDamageNeverCrashesAndNeverLies() throws {
        let s = Recording.finished(piece(0, 4_000)), good = try Recording.sealed(s)
        var g = Simulated.Random(5)
        for round in 0..<300 {
            var bad = good
            for _ in 0...(round % 4) { bad[Int(g.next() % UInt64(bad.count))] ^= UInt8(1 + g.next() % 255) }
            if round % 7 == 0 { bad = bad.prefix(Int(g.next() % UInt64(bad.count))) }
            guard bad != good else { continue }
            let r = Recording.read(bad)
            XCTAssertFalse(r.damage.isEmpty, "round \(round)")
            for (a, b) in [(r.streams.hr.map(\.bpm), s.hr.map(\.bpm)), (r.streams.rr.map(\.rrMs), s.rr.map(\.rrMs)),
                           (r.streams.skinTemp.map(\.raw), s.skinTemp.map(\.raw))] { XCTAssertTrue(a.isEmpty || a == b) }
        }
    }

    func testOneBrokenDayLeavesTheOthersAloneAndABackupMendsIt() async throws {
        let v = try Vault(folder: dir), r = try Results(folder: dir)
        for d in 0..<3 { try await v.add(Simulated.day(day + d, extras: false), from: "A") }
        _ = try await v.tidy(now: start + 10 * 86_400)
        let copy = dir.appendingPathComponent("copy")
        let first = try Backup.write(from: dir, to: copy)
        XCTAssertEqual(first.copied, 3)
        let second = try Backup.write(from: dir, to: copy)
        XCTAssertEqual(second.copied, 0)

        let hit = url("day", day + 1)
        var bad = try Data(contentsOf: hit); let mid = bad.count / 2
        for i in 0..<64 { bad[mid + i] = 0 }
        try bad.write(to: hit)
        let found = await v.inspect()
        XCTAssertFalse(found.isEmpty); XCTAssertTrue(found.allSatisfy { $0.file.contains(Vault.key(day + 1)) })
        let next = await v.read("A", from: start + 2 * 86_400, to: start + 3 * 86_400 - 1)
        XCTAssertEqual(next.hr.count, 86_400)

        let back = try await Backup.restore(from: copy, into: v, r)
        XCTAssertEqual(back.failed, [])
        let clean = await v.inspect()
        XCTAssertEqual(clean, [])
        let mended = await v.read("A", from: start + 86_400, to: start + 2 * 86_400 - 1)
        XCTAssertEqual(mended.gravity.count, 86_400); XCTAssertEqual(mended.hr.count, 86_400)
        XCTAssertTrue(FileManager.default.fileExists(atPath: dir.appendingPathComponent("damaged").path))
    }

    func testABrokenBackupFileIsReportedAndSkipped() async throws {
        let v = try Vault(folder: dir)
        try await v.add(piece(0, 999), from: "A")
        let copy = dir.appendingPathComponent("copy")
        _ = try Backup.write(from: dir, to: copy)
        let f = copy.appendingPathComponent("recordings/A/2026/\(Vault.key(day)).log")
        var d = try Data(contentsOf: f); d[30] ^= 0xFF; try d.write(to: f)
        let r = try Results(folder: dir)
        let rep = try await Backup.restore(from: copy, into: v, r)
        XCTAssertEqual(rep.failed.count, 1)
        let s = await all(v)
        XCTAssertEqual(s.hr.count, 1_000)
    }

    func testABandsNameCannotLeaveTheFolder() { XCTAssertEqual(Vault.safe("../../etc"), "------etc") }

    // MARK: Results

    private func record(_ d: String, recovery: Double?, _ o: DayRecord.Origin = .band) -> DayRecord {
        DayRecord(day: d, origin: o, recipe: 1, daily: DailyMetric(
            day: d, totalSleepMin: nil, efficiency: nil, deepMin: nil, remMin: nil, lightMin: nil, disturbances: nil,
            restingHr: nil, avgHrv: nil, recovery: recovery, strain: nil, exerciseCount: nil))
    }

    func testScoresAreNeverReplacedByNothing() async throws {
        let r = try Results(folder: dir)
        try await r.save([record("2026-12-01", recovery: 64)])
        try await r.save([record("2026-12-01", recovery: nil)])
        try await r.save([record("2026-12-01", recovery: 20, .whoopExport)])
        let kept = await r.day("2026-12-01")?.daily.recovery
        XCTAssertEqual(kept, 64)
    }

    func testABrokenMonthFallsBackToTheVersionBefore() async throws {
        let r = try Results(folder: dir)
        try await r.save([record("2026-12-01", recovery: 64)]); try await r.save([record("2026-12-02", recovery: 70)])
        try await r.save([record("2026-11-02", recovery: 50)])
        let f = dir.appendingPathComponent("results/2026-12.json")
        var d = try Data(contentsOf: f); d[d.count / 2] ^= 1; try d.write(to: f)
        let again = try Results(folder: dir)
        let days = await again.all().map(\.day), bad = await again.problems
        XCTAssertEqual(days, ["2026-11-02", "2026-12-01"]); XCTAssertEqual(bad.count, 1)
    }
}
