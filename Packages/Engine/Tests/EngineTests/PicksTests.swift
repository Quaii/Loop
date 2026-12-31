import Analytics
import Vault
import XCTest
@testable import Engine

final class PicksTests: XCTestCase {
    private let today = 20_800
    private func day(_ d: Int, asleep: Double = 450, need: Double = 8, hrv: Double = 55, resting: Int = 50, recovery: Double = 60, strain: Double = 50, warmth: Double = 34.5, steps: [Int]? = nil) -> DayRecord {
        let key = Vault.key(d)
        var r = DayRecord(day: key, origin: .band, recipe: 7, daily: DailyMetric(day: key, totalSleepMin: asleep, efficiency: 0.9, deepMin: 90, remMin: 90, lightMin: 270, disturbances: 2, restingHr: resting, avgHrv: hrv, recovery: recovery, strain: strain, exerciseCount: 0, steps: 9_000, skinTempC: warmth), needHours: need)
        r.stepHours = steps; r.rest = 80; r.consistency = 85
        return r
    }

    func testTheNeedIsLearnedFromTheMorningsAndNotFromRecovery() throws {
        // Good mornings from eight and a half hours on. Recovery says the opposite and must not matter.
        let days = (0..<120).map { i -> DayRecord in let m = 390 + Double(i % 6) * 30; return day(today - i, asleep: m, hrv: m >= 510 ? 62 : 48, resting: m >= 510 ? 48 : 54, recovery: m >= 510 ? 20 : 90) }
        let n = try XCTUnwrap(LearnedNeed(days))
        XCTAssertEqual(n.minutes, 456 * 0.3 + 525 * 0.7, accuracy: 1); XCTAssertEqual(n.nights, 120)
        XCTAssertNil(LearnedNeed(Array(days.prefix(29))))
        // With few nights it hardly leaves the general value.
        XCTAssertLessThan(abs(try XCTUnwrap(LearnedNeed(Array(days.prefix(36)))).minutes - 456), 20)
    }

    func testMissingSleepAndHowItGoesAway() throws {
        let d = try XCTUnwrap(SleepDebt([day(today - 2), day(today - 1, asleep: 500), day(today, asleep: 360)], until: Vault.key(today), formulas: Formulas()))
        XCTAssertEqual(d.nights.map { Int($0.missing) }, [30, -20, 120]); XCTAssertEqual(d.carried, 120 * 0.57, accuracy: 0.01); XCTAssertEqual(d.nightsToGo, 3)
        XCTAssertEqual(try XCTUnwrap(SleepDebt([day(today, asleep: 500)], until: Vault.key(today), formulas: Formulas())).nightsToGo, 0)
    }

    func testTheHeartSettles() throws {
        let start = 1_000_000, pulse = (0..<90).map { i in PulsePoint(start: start + i * 300, bpm: i < 20 ? 66 - Double(i) * 0.5 : i == 5 ? 50 : 50 + Double(i % 3), stretch: 0) }
        let s = try XCTUnwrap(Settled(pulse, asleep: start, up: start + 27_000))
        XCTAssertTrue(85...105 ~= s.minutes, "\(s.minutes)"); XCTAssertEqual(s.calm, 50, accuracy: 1.1)
        XCTAssertNil(Settled(Array(pulse.prefix(5)), asleep: start, up: start + 27_000))
    }

    func testTheBodyClockAndAFlight() throws {
        let c = try XCTUnwrap(BodyClock((0..<14).map { d in (d, d % 7 > 4 ? 60 : -60, d % 7 > 4 ? 540 : 420) }) { $0 % 7 > 4 })
        XCTAssertEqual(c.asleep, -60); XCTAssertEqual(c.up, 420); XCTAssertEqual(c.middle, 180); XCTAssertEqual(c.shift, 120)
        let east = c.plan(hours: 6)
        XCTAssertEqual(east.count, 6); XCTAssertEqual(east.map(\.day), [-3, -2, -1, 1, 2, 3])
        XCTAssertEqual(east[0].asleep, -120)
        // After the last step it is the old time on the new clock.
        XCTAssertEqual(east.last?.asleep, -60); XCTAssertEqual(east.last?.up, 420); XCTAssertEqual(c.plan(hours: -6).last?.asleep, -60); XCTAssertEqual(c.plan(hours: -6).count, 4)
        XCTAssertTrue(c.plan(hours: 0).isEmpty); XCTAssertEqual(c.plan(hours: 16).count, 6)
    }

    func testAHabitOnTrial() throws {
        let t = Trial(habit: "magnesium", first: Vault.key(today), days: 16)
        XCTAssertEqual((0..<6).map { t.isWith(Vault.key(today + $0)) }, [true, true, false, false, true, true]); XCTAssertNil(t.isWith(Vault.key(today + 16)))
        var said: [String: [String: Bool]] = [Vault.key(today - 1): ["magnesium": true]], after: [String: Double] = [:]
        for i in 0..<16 { let k = Vault.key(today + i); said[k] = ["magnesium": t.isWith(k)!]; after[Vault.key(today + i + 1)] = (t.isWith(k)! ? 70 : 60) + Double(i % 3) }
        let r = try XCTUnwrap(t.result(said, values: after))
        XCTAssertEqual(r.points, 10, accuracy: 1); XCTAssertEqual(r.withIt, 8); XCTAssertTrue(r.isClear)
    }

    func testTheTurnOfTheCycleShowsInTheSkin() throws {
        var w: [Int: Double] = [:]
        for d in 0..<56 { w[today + d] = 34.4 + (d % 28 >= 14 ? 0.35 : 0) + Double(d % 3) * 0.04 }
        XCTAssertEqual(CycleWarmth.rises(w).map { $0 - today }, [14, 42])
        let next = try XCTUnwrap(CycleWarmth.next(w, cycle: nil, today: today + 50)); XCTAssertEqual(next.day, today + 56); XCTAssertTrue(next.fromWarmth)
        XCTAssertTrue(CycleWarmth.rises(Dictionary(uniqueKeysWithValues: (0..<40).map { (today + $0, 34.4 + Double($0 % 3) * 0.05) })).isEmpty)
    }

    func testIllDaysAreNoPartOfWhatIsUsual() {
        var w = Wishes(); w.setPause(.ill, on: Vault.key(today - 3)); w.setPause(nil, on: Vault.key(today))
        XCTAssertEqual(w.illDays((0..<6).map { Vault.key(today - $0) }), Set([1, 2, 3].map { Vault.key(today - $0) })); XCTAssertNil(w.pause(on: Vault.key(today)))
        w.setPause(.nights, on: Vault.key(today)); XCTAssertEqual(w.pause(on: Vault.key(today + 5)), .nights)
        w.setPause(nil, on: Vault.key(today)); XCTAssertNil(w.pause(on: Vault.key(today)))
    }

    func testOldWishesCanStillBeRead() throws {
        let old = #"{"goals":[{"kind":"protein","target":110},{"kind":"steps","target":9000},{"kind":"sleep","target":8},{"kind":"energy","target":2300}],"habits":["alcohol"],"tracksCycle":true,"week":[{"kind":"sleep","target":7.5}]}"#
        var w = try JSONDecoder().decode(Wishes.self, from: Data(old.utf8)); XCTAssertNil(w.pauses); XCTAssertTrue(w.tracksCycle)
        // The goals of the day went into the week, and the one of the week for the same thing stays.
        XCTAssertEqual(w.week, [WeekGoal(.sleep, 7.5), WeekGoal(.steps, 9_000)])
        w.week = nil; w.counted = ["coffee"]; w.sleepShare = 0.85
        let written = try JSONEncoder().encode(w); XCTAssertEqual(try JSONDecoder().decode(Wishes.self, from: written), w)
        XCTAssertTrue(String(decoding: written, as: UTF8.self).contains("\"goals\":[]"), "an older version still needs it")
    }

    func testThePlanFollowsRecoveryAndLoad() throws {
        let good = try XCTUnwrap(DayPlan(recovery: 90, load: nil)), bad = try XCTUnwrap(DayPlan(recovery: 20, load: nil))
        XCTAssertEqual(good.kind, .hard); XCTAssertEqual(bad.kind, .easy); XCTAssertGreaterThan(good.target.lowerBound, bad.target.upperBound)
        XCTAssertEqual(DayPlan(recovery: 90, load: nil, isIll: true)?.kind, .rest); XCTAssertNil(DayPlan(recovery: nil, load: nil)); XCTAssertEqual(good.left(20), 0)
    }

    func testEnergyFallsOverTheDay() throws {
        var r = day(today); let start = today * 86_400; r.night = start - 3_600..<start + 7 * 3_600
        r.stress = StressDay(levels: (0..<144).map { $0 < 42 ? -1 : $0 < 72 ? 5 : $0 < 78 ? -2 : 15 }, calm: 60, average: 1, low: 0, medium: 0, high: 0)
        let e = try XCTUnwrap(EnergyDay(r, dayStart: start, now: start + 20 * 3_600))
        XCTAssertEqual(e.points.first?.level, 74); XCTAssertLessThan(e.now, 45); XCTAssertGreaterThan(e.now, 10)
        XCTAssertTrue(zip(e.points, e.points.dropFirst()).allSatisfy { $0.level > $1.level && $0.at < $1.at })
    }

    func testStepsAgainstTheUsualDay() throws {
        let usual = [Int](repeating: 0, count: 8) + [Int](repeating: 500, count: 16), half = usual.map { $0 / 2 }
        let p = try XCTUnwrap(StepsPace(day(today, steps: half), before: (1...5).map { day(today - $0, steps: usual) }, hour: 12))
        XCTAssertEqual(p.today.count, 13); XCTAssertEqual(p.today.last, 1_250); XCTAssertEqual(p.usual(at: 13 * 60), 2_500); XCTAssertEqual(p.usual(at: 12 * 60 + 30), 2_250)
        XCTAssertNil(StepsPace(day(today, steps: half), before: [], hour: 12))
    }

    func testStreaksForgiveTodayAndOneDayWithoutData() {
        XCTAssertEqual(Streak.days(until: 10) { [9, 8, 7].contains($0) }, 3); XCTAssertEqual(Streak.days(until: 10) { (7...10).contains($0) }, 4)
        XCTAssertEqual(Streak.days(until: 10) { $0 == 8 ? nil : $0 > 5 }, 4); XCTAssertEqual(Streak.days(until: 10) { _ in nil }, 0); XCTAssertEqual(Streak.days(until: 10) { $0 == 9 ? false : true }, 1)
    }

    func testHowLongTheBatteryLasts() throws {
        var b = BatteryOutlook()
        for h in 0...24 { b.add(90 - Double(h), charging: false, at: h * 3_600) }
        XCTAssertEqual(Double(try XCTUnwrap(b.empty)), 24 * 3_600 + 61 / 24 * 86_400, accuracy: 600)
        b.add(80, charging: true, at: 90_000); XCTAssertNil(b.empty)
        // Right after charging it goes by how it was before.
        b.add(100, charging: false, at: 100_000); XCTAssertEqual(Double(try XCTUnwrap(b.empty)), 100_000 + 95 / 24 * 86_400, accuracy: 600)
    }

    func testTheSharesAddUpToTheScore() throws {
        let f = Formulas(), before = (0..<20).map { 50 + Double($0 % 5) }
        let s = try XCTUnwrap(f.recoveryShares(hrv: 63, before: before, performance: 70, consistency: 90))
        XCTAssertEqual(s.reduce(0) { $0 + $1.points }, try XCTUnwrap(f.recovery(hrv: 63, before: before, performance: 70, consistency: 90)), accuracy: 1e-6)
        XCTAssertGreaterThan(s[1].points, 0); XCTAssertLessThan(s[2].points, 0)
        let p = f.sleepShares(asleep: 400, need: 480, consistency: 80, efficiency: 90)
        XCTAssertEqual(p.reduce(0) { $0 + $1.points }, f.performance(asleep: 400, need: 480, consistency: 80, efficiency: 90), accuracy: 1e-6)
        XCTAssertTrue(p.dropFirst().allSatisfy { $0.points <= 0 })
    }

    /// The coach looks things up with these, so they have to be right over whole months, and say what is missing.
    func testTheCoachFindsWhatIsInMadeUpMonths() {
        var days = (0..<180).map { i in day(today - i, asleep: 420 + Double(i % 7) * 10, hrv: i < 30 ? 60 : 50, recovery: Double(40 + i % 30)) }
        days.removeAll { $0.day == Vault.key(today - 5) }
        let l = Lookup(days, workouts: [Vault.key(today - 1): ["running 40 min"]], today: Vault.key(today))
        let hrv = l.trend(.hrv, days: 30)
        XCTAssertTrue(hrv.contains("average 60 from 29 days"), hrv); XCTAssertTrue(hrv.contains("30 days before: average 50"), hrv); XCTAssertTrue(hrv.contains("1 days have no value"), hrv)
        let some = l.days(from: Vault.key(today - 6), to: Vault.key(today))
        XCTAssertTrue(some.contains("running 40 min")); XCTAssertTrue(some.contains("No recording on: \(Vault.key(today - 5))")); XCTAssertTrue(some.contains("missing"))
        XCTAssertTrue(l.day(Vault.key(today - 1)).contains("in ms 60")); XCTAssertTrue(l.day(Vault.key(today - 1)).contains("breaths per minute missing")); XCTAssertTrue(l.months().contains("HRV in ms: 60 now, 50 before")); XCTAssertTrue(l.months().contains("no values at all of: ")); XCTAssertTrue(l.day(Vault.key(today - 5)).hasPrefix("No recording")); XCTAssertTrue(l.day("x").hasPrefix("Error"))
        XCTAssertTrue(l.days(from: "x", to: "y").hasPrefix("Error")); XCTAssertTrue(l.days(from: Vault.key(today - 100), to: Vault.key(today)).hasPrefix("Error"))
        XCTAssertTrue(l.trend(.breathing, days: 30).hasPrefix("No values")); XCTAssertTrue(l.together(.stress, .hrv, nextDay: false).hasPrefix("Too few"))
        XCTAssertTrue(l.together(.sleepHours, .hrv, nextDay: true).contains("r = "))
    }

    func testTheSampleHasStepsByHourAndAWarmHalfOfTheCycle() async throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("sample-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: dir) }
        let h = try await Sample.make(in: dir, now: 20_811 * 86_400 + 13 * 3_600, offset: 3_600), days = await h.days()
        XCTAssertEqual(days.last?.stepHours?.count, 24)
        XCTAssertNotNil(StepsPace(days.last!, before: Array(days.dropLast()), hour: 14))
        let warm = Dictionary(uniqueKeysWithValues: days.compactMap { r in r.daily.skinTempC.map { (Vault.day(key: r.day)!, $0) } })
        XCTAssertFalse(CycleWarmth.rises(warm).isEmpty)
    }
}
