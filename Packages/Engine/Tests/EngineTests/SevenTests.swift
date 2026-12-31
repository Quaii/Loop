import Analytics
import Vault
import WhoopProtocol
import XCTest
@testable import Engine

/// What came with 0.42.
final class SevenTests: XCTestCase {
    /// A wrist that is still, apart from the times given.
    private func wrist(_ time: Range<Int>, moving: [Range<Int>], by: Double = 0.05) -> [GravitySample] { time.map { t in GravitySample(ts: t, x: moving.contains { $0.contains(t) } && t % 2 == 0 ? by : 0, y: 0, z: 1) } }

    func testAwakeAfterTheAlarm() {
        let a = 100_000
        XCTAssertNil(AfterAlarm.awake(from: a, until: a + 3_600, wrist(a - 60..<a + 3_600, moving: [])), "slept through it")
        XCTAssertNil(AfterAlarm.awake(from: a, until: a + 3_600, wrist(a - 60..<a + 3_600, moving: [a + 900..<a + 1_000])), "moved much later")
        XCTAssertEqual(AfterAlarm.awake(from: a, until: a + 3_600, wrist(a - 60..<a + 3_600, moving: [a + 20..<a + 600])), a + 600, "fell asleep again")
        // With the phone in bed: something every few minutes.
        let phone = stride(from: a + 30, to: a + 3_600, by: 480).map { $0..<$0 + 30 }
        XCTAssertEqual(AfterAlarm.awake(from: a, until: a + 3_600, wrist(a - 60..<a + 3_600, moving: phone)), a + 3_600)
        XCTAssertEqual(AfterAlarm.times([WhoopEvent(ts: 5, kind: "STRAP_DRIVEN_ALARM_EXECUTED(57)", payload: [:]), WhoopEvent(ts: 3, kind: "STRAP_DRIVEN_ALARM_SET(56)", payload: [:])]), [5])
    }

    func testTheNightIsCutOrGetsATimeAwake() throws {
        let a = 100_000, s = SleepSession(start: a - 25_000, end: a + 3_600, efficiency: 1, stages: [StageSegment(start: a - 25_000, end: a - 1_000, stage: "light"), StageSegment(start: a - 1_000, end: a + 3_600, stage: "rem")], restingHR: 50, avgHRV: 60)
        let cut = try XCTUnwrap(AfterAlarm.corrected([s], alarms: [a], wrist(a - 60..<a + 3_600, moving: stride(from: a, to: a + 3_600, by: 300).map { $0..<$0 + 60 })))
        XCTAssertTrue(cut.isCut); XCTAssertEqual(cut.session.end, a); XCTAssertEqual(cut.awake, 60); XCTAssertEqual(cut.session.stages.last?.end, a)
        let back = try XCTUnwrap(AfterAlarm.corrected([s], alarms: [a], wrist(a - 60..<a + 3_600, moving: [a..<a + 600])))
        XCTAssertFalse(back.isCut); XCTAssertEqual(back.awake, 10); XCTAssertEqual(back.session.stages.map(\.stage), ["light", "rem", "wake", "rem"]); XCTAssertEqual(back.session.avgHRV, 60)
        XCTAssertNil(AfterAlarm.corrected([s], alarms: [a + 9_000], []), "after the night")
    }

    func testAnAlarmShortensAWholeNight() async throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("seven-\(UUID().uuidString)"), d = 20_800
        defer { try? FileManager.default.removeItem(at: dir) }
        @Sendable func score(_ alarm: Bool) async throws -> DayRecord {
            let vault = try Vault(folder: dir.appendingPathComponent("\(alarm)")), at = d * 86_400 + 5 * 3_600
            for x in d - 1...d {
                var s = Simulated.day(x)
                // The last hour in bed with the phone, once with an alarm before it and once without.
                s.gravity = s.gravity.map { g in g.ts >= at && g.ts < at + 3_600 && (g.ts - at) % 300 < 40 ? GravitySample(ts: g.ts, x: g.x + (g.ts % 2 == 0 ? 0.04 : 0), y: g.y, z: g.z) : g }
                if alarm, x == d { s.events.append(WhoopEvent(ts: at, kind: "STRAP_DRIVEN_ALARM_EXECUTED(57)", payload: [:])) }
                try await vault.add(s, from: "A")
            }
            let r = await Scorer.score(Vault.key(d), offset: 0, band: "A", family: .whoop5, person: Person(), vault: vault, history: [])
            return try XCTUnwrap(r)
        }
        async let one = score(false), two = score(true)
        let (without, with) = try await (one, two)
        print("without", without.daily.totalSleepMin ?? 0, "with", with.daily.totalSleepMin ?? 0, with.afterAlarm ?? -1)
        XCTAssertNil(without.afterAlarm)
        XCTAssertEqual(with.night?.upperBound, d * 86_400 + 5 * 3_600); XCTAssertEqual(with.night?.lowerBound, without.night?.lowerBound)
        XCTAssertEqual(with.bed?.woke ?? with.night?.upperBound, with.night?.upperBound)
        XCTAssertGreaterThan((without.daily.totalSleepMin ?? 0) - (with.daily.totalSleepMin ?? 0), 30)
    }

    private func night(_ d: Int, asleep: Double = 450, hrv: Double = 60, resting: Int = 50, breaths: Double = 14.5, recovery: Double = 60) -> DayRecord {
        let m = DailyMetric(day: Vault.key(d), totalSleepMin: asleep, efficiency: 0.93, deepMin: asleep * 0.2, remMin: asleep * 0.22, lightMin: asleep * 0.58, disturbances: 5, restingHr: resting, avgHrv: hrv, recovery: recovery, strain: 50, exerciseCount: 0, respRateBpm: breaths)
        var r = DayRecord(day: Vault.key(d), origin: .band, recipe: 1, daily: m); r.night = d * 86_400 - 3_600..<d * 86_400 + 25_000; return r
    }

    func testNightsAlikeAreFoundWithTheDayAfter() throws {
        // Good nights, and short ones with a bad next morning every tenth day.
        var all: [DayRecord] = []
        for d in 0..<60 {
            let after = d % 10 == 1 ? 35.0 : 65.0
            if d % 10 == 0 { all.append(night(1_000 + d, asleep: 300 + Double(d % 3), hrv: 42, resting: 57)) }
            else { all.append(night(1_000 + d, asleep: 450 + Double(d % 7) * 6, hrv: 60 + Double(d % 5), resting: 49 + d % 3, recovery: after)) }
        }
        let now = night(1_060, asleep: 302, hrv: 43, resting: 57); all.append(now)
        let found = try XCTUnwrap(AlikeNights(now, in: all))
        XCTAssertEqual(found.nights.count, 3); XCTAssertTrue(found.nights.allSatisfy { Vault.day(key: $0.day)! % 10 == 0 }); XCTAssertEqual(found.average { $0.next } ?? 0, 35, accuracy: 0.1)
        XCTAssertNil(AlikeNights(night(1_060, asleep: 120, hrv: 20, resting: 80), in: all), "nothing was like it"); XCTAssertNil(AlikeNights(now, in: Array(all.suffix(15))), "too few nights")
    }

    func testOddNightsAndTheirCause() {
        let all = (0..<30).map { night(1_000 + $0, asleep: $0 == 20 ? 280 : 450 + Double($0 % 5) * 8) }
        XCTAssertEqual(OddNights.find(all, least: 60) { $0.daily.totalSleepMin }, [Vault.key(1_020)])
        let said = [Vault.key(1_019): ["alcohol": true, "lateMeal": true, "stress": false, "magnesium": true]]
        XCTAssertEqual(OddNights.cause(Vault.key(1_020), answers: said, influences: []), "alcohol")
        XCTAssertEqual(OddNights.cause(Vault.key(1_020), answers: said, influences: [Influence(habit: "lateMeal", withIt: 5, without: 5, points: -12, range: 4)]), "lateMeal", "what is known about the person counts more")
        XCTAssertNil(OddNights.cause(Vault.key(1_021), answers: said, influences: []))
    }

    func testSlowChangeNeedsTwoValues() throws {
        func weeks(_ last: (Int) -> DayRecord) -> [DayRecord] {
            let before: [DayRecord] = (0..<28).map { d in night(1_000 + d, asleep: 450 + Double(d % 5) * 6, hrv: 58 + Double(d % 5), resting: 49 + d % 3) }
            return before + (28..<35).map { last(1_000 + $0) }
        }
        let day = Vault.key(1_034)
        XCTAssertNil(SlowChange(until: day, weeks { night($0, asleep: 460, hrv: 60) }))
        XCTAssertNil(SlowChange(until: day, weeks { night($0, asleep: 460, hrv: 52) }), "one alone is often chance")
        XCTAssertNil(SlowChange(until: day, weeks { night($0, asleep: 520, hrv: 70, resting: 45) }), "the good way")
        XCTAssertEqual(try XCTUnwrap(SlowChange(until: day, weeks { night($0, asleep: 460, hrv: 52, resting: 53) })).parts.map(\.kind), [.variability, .resting])
    }

    func testPulseDrop() throws {
        func beats(_ f: (Int) -> Double) -> [HRSample] { (-330...400).map { HRSample(ts: 10_000 + $0, bpm: Int(f($0).rounded())) } }
        let d = try XCTUnwrap(PulseDrop(beats { $0 <= 0 ? 165 : 165 - 60 * (1 - exp(-Double($0) / 90)) }, end: 10_000, hard: 130))
        XCTAssertEqual(d.at, 10_000, accuracy: 12); XCTAssertEqual(d.one, 29, accuracy: 4); XCTAssertEqual(d.two ?? 0, 44, accuracy: 4); XCTAssertEqual(d.five ?? 0, 58, accuracy: 3)
        XCTAssertNil(PulseDrop(beats { _ in 110 }, end: 10_000, hard: 130), "an easy end"); XCTAssertNil(PulseDrop(beats { _ in 160 }, end: 10_000, hard: 130), "it goes on")
        XCTAssertNil(PulseDrop([], end: 10_000, hard: 130))
    }

    func testSitting() {
        let now = 1_000_000, all = now - 4 * 3_600..<now
        func day(_ moving: [Range<Int>], worn: Range<Int>? = nil) -> Streams { var s = Streams(); s.gravity = wrist(all, moving: moving, by: 0.6); s.hr = (worn ?? all).filter { $0 % 5 == 0 }.map { HRSample(ts: $0, bpm: 65) }; return s }
        XCTAssertEqual(Double(Sitting.since(day([now - 6_000..<now - 5_400]), now: now) ?? 0), Double(now - 5_400), accuracy: 61)
        XCTAssertEqual(Double(Sitting.since(day([now - 6_000..<now - 5_400, now - 1_000..<now - 960]), now: now) ?? 0), Double(now - 5_400), accuracy: 61, "reaching for something")
        XCTAssertEqual(Double(Sitting.since(day([], worn: now - 1_800..<now), now: now) ?? 0), Double(now - 1_800), accuracy: 130, "put on again")
        XCTAssertNil(Sitting.since(day([]), now: now + 3_000), "too old")
    }

    func testEraseLeavesNothing() async throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("erase-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: dir) }
        let h = try Health(folder: dir)
        try await h.take(Simulated.day(20_800), from: "A", .whoop5); try await h.notebook.put([Entry(.mood(3), at: 20_800 * 86_400)]); try await h.update(); try await h.keepCopy()
        var p = Person(); p.weightKg = 60; try await h.set(p)
        await h.erase()
        let days = await h.days(), notes = await h.notebook.all(), bands = await h.vault.bands(), who = await h.person
        XCTAssertTrue(days.isEmpty && notes.isEmpty && bands.isEmpty); XCTAssertEqual(who, Person()); XCTAssertNil(h.goesBack)
        XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: dir.path), [])
    }
}
