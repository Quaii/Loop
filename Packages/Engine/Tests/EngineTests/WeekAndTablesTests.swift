import Analytics
import Vault
import XCTest
@testable import Engine

final class WeekAndTablesTests: XCTestCase {
    func testAWeekAveragesOrAddsUp() {
        let week = 100..<107
        let sleep = WeekGoal(.sleep, 7.5), hours = [99: 4.0, 100: 8, 101: 7, 102: 7.5]
        XCTAssertEqual(sleep.reached(hours, week: week, today: 102)!, 7.5, accuracy: 1e-9); XCTAssertTrue(sleep.isMet(hours, week: week, today: 102))
        XCTAssertNil(sleep.reached([99: 8], week: week, today: 100)); XCTAssertFalse(sleep.isMet([:], week: week, today: 100))
        let strength = WeekGoal(.strength, 90)
        XCTAssertEqual(strength.reached([99: 60, 100: 45, 103: 45, 105: 30], week: week, today: 103), 90); XCTAssertEqual(strength.reached([:], week: week, today: 103), 0)
        // A morning with little strain doesn't spoil the days before, a hard day helps.
        let strain = WeekGoal(.strain, 10)
        XCTAssertEqual(strain.reached([100: 10, 101: 12, 102: 1], week: week, today: 102), 11); XCTAssertEqual(strain.reached([100: 10, 101: 12, 102: 17], week: week, today: 102), 13)
        XCTAssertEqual(strain.reached([100: 3], week: week, today: 100), 3)
        XCTAssertEqual(WeekGoal(.habit, 3, habit: "reading").reached([100: 1, 101: 0, 102: 1], week: week, today: 102), 2)
    }

    func testTargetsComeFromTheLastThirtyDays() {
        func days(_ v: Double, _ n: Int = 30) -> WeekGoal.Course { Dictionary(uniqueKeysWithValues: (1...n).map { (200 - $0, v) }) }
        XCTAssertEqual(WeekGoal.suggested(.sleep, days(7.1), today: 200), 7.25); XCTAssertEqual(WeekGoal.suggested(.sleep, days(8.9), today: 200), 9)
        XCTAssertEqual(WeekGoal.suggested(.strain, days(11.3), today: 200), 11.5)
        XCTAssertEqual(WeekGoal.suggested(.strength, [195: 60, 188: 60, 181: 60, 174: 60], today: 200), 60)
        XCTAssertEqual(WeekGoal.suggested(.habit, days(1), today: 200), 7); XCTAssertEqual(WeekGoal.suggested(.habit, days(0), today: 200), 1)
        // Too few days, and none that are long ago or still go on.
        for k in WeekGoal.Kind.allCases where k != .weight { XCTAssertEqual(WeekGoal.suggested(k, [200: 99, 150: 99], today: 200), k.usual); XCTAssertTrue(k.range.contains(k.usual)) }
        XCTAssertNil(WeekGoal.lately(.sleep, days(8, 4), today: 200))
        XCTAssertEqual(WeekGoal.suggested(.steps, days(7_900), today: 200), 8_500); XCTAssertEqual(WeekGoal.suggested(.weight, [150: 81.2], today: 200), 81)
        // Today's steps only count once they help, workouts add up, and the last weight counts even when it is older than the week.
        XCTAssertEqual(WeekGoal(.steps, 9_000).reached([100: 9_000, 101: 11_000, 102: 500], week: 100..<107, today: 102), 10_000)
        XCTAssertEqual(WeekGoal(.workouts, 3).reached([99: 1, 100: 2, 102: 1], week: 100..<107, today: 102), 3)
        let weight = WeekGoal(.weight, 80); XCTAssertEqual(weight.reached([60: 82, 90: 81], week: 100..<107, today: 102), 81); XCTAssertFalse(weight.isMet([90: 81], week: 100..<107, today: 102))
    }

    func testOlderSettingsStillOpen() throws {
        var w = Wishes()
        let old = try JSONEncoder().encode(w)
        XCTAssertNil(try JSONDecoder().decode(Wishes.self, from: old).week)
        w.week = [.init(.habit, 4, habit: "reading"), .init(.sleep, 8)]
        XCTAssertEqual(try JSONDecoder().decode(Wishes.self, from: JSONEncoder().encode(w)), w)
    }

    func testStrengthIsFromLiftingToYoga() {
        for s in ["strength", "yoga", "core", "crossTraining", "Weightlifting", "Functional Fitness", "Hot Yoga", "Traditional Strength Training"] { XCTAssertTrue(StrengthTime.counts(s), s) }
        for s in ["running", "Cycling", "Soccer", "other", "indoorCycling", "hiit"] { XCTAssertFalse(StrengthTime.counts(s), s) }
    }

    func testQuestionsAreFoundAgain() {
        XCTAssertEqual(Set(HabitBook.questions.map(\.id)).count, HabitBook.questions.count); XCTAssertEqual(Set(HabitBook.questions.map(\.question)).count, HabitBook.questions.count)
        for q in HabitBook.questions { XCTAssertEqual(NoopBackup.habit(q.question), q.id) }
        XCTAssertTrue(HabitBook.betterWithout.isDisjoint(with: HabitBook.happens))
        let ids = Set(HabitBook.questions.map(\.id)); XCTAssertTrue(HabitBook.betterWithout.isSubset(of: ids)); XCTAssertTrue(HabitBook.happens.isSubset(of: ids))
    }

    func testWhatIsWrittenCanBeReadAgain() throws {
        let zone = 3_600, base = Vault.day(key: "2024-03-10")!, night = (base - 1) * 86_400 + 82_800 - zone..<base * 86_400 + 25_200 - zone
        func daily(_ day: String, sleep: Double?) -> DailyMetric {
            DailyMetric(day: day, totalSleepMin: sleep, efficiency: sleep.map { _ in 0.9 }, deepMin: 90, remMin: 100, lightMin: 242, disturbances: nil, restingHr: 52, avgHrv: 61.4, recovery: 72, strain: 60, exerciseCount: nil, spo2Pct: nil, respRateBpm: 14.2, activeKcalEst: 2_300, skinTempC: 33.1)
        }
        var one = DayRecord(day: "2024-03-10", origin: .band, recipe: 1, daily: daily("2024-03-10", sleep: 432), rest: 85, needHours: 8)
        one.night = night; one.consistency = 88
        one.sleeps = [CachedSleepSession(startTs: night.lowerBound, endTs: night.upperBound, efficiency: 0.9, restingHr: 52, avgHrv: 61.4, stagesJSON: nil), CachedSleepSession(startTs: base * 86_400 + 46_800, endTs: base * 86_400 + 48_600, efficiency: 0.8, restingHr: nil, avgHrv: nil, stagesJSON: nil)]
        let two = DayRecord(day: "2024-03-11", origin: .band, recipe: 1, daily: daily("2024-03-11", sleep: nil))
        func workout(_ from: Int, _ sport: String) -> WorkoutRow { WorkoutRow(startTs: from, endTs: from + 2_700, sport: sport, source: "band", durationS: 2_700, energyKcal: 410, avgHr: 131, maxHr: 166, strain: 50, distanceM: 5_200, zonesJSON: #"{"0":10,"1":20,"2":30,"3":25,"4":10,"5":5}"#, notes: nil, steps: nil) }
        let a = workout(base * 86_400 + 60_000, "trailRunning"), b = workout((base + 1) * 86_400 + 60_000, "Lauf, \"locker\"")
        let entries = [Entry(.habit("alcohol", true), at: base * 86_400 + 70_000), Entry(.habit("alcohol", false), at: base * 86_400 + 71_000), Entry(.habit("=1+1", true), at: base * 86_400 + 71_000), Entry(.mood(3), at: base * 86_400 + 71_000)]
        let t = Tables([two, one], workouts: ["2024-03-10": [a], "2024-03-11": [b]], entries: entries, offset: { _ in zone })

        let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".zip")
        defer { try? FileManager.default.removeItem(at: url) }
        try t.write(to: url)
        let back = try WhoopExport(url).days
        XCTAssertEqual(back.map(\.day), ["2024-03-10", "2024-03-11"])
        let d = back[0]
        XCTAssertEqual(d.night, night); XCTAssertEqual(d.sleeps.count, 2); XCTAssertEqual(d.sleeps[1].startTs, base * 86_400 + 46_800)
        XCTAssertEqual(d.daily.recovery, 72); XCTAssertEqual(d.daily.strain!, 60, accuracy: 0.01); XCTAssertEqual(d.daily.avgHrv, 61.4); XCTAssertEqual(d.daily.totalSleepMin, 432); XCTAssertEqual(d.daily.deepMin, 90)
        XCTAssertEqual(d.needHours, 8); XCTAssertEqual(d.rest, 85); XCTAssertEqual(d.consistency, 88)
        XCTAssertEqual(d.workouts.map(\.sport), ["Trail Running"]); XCTAssertEqual(d.workouts[0].startTs, a.startTs); XCTAssertEqual(d.workouts[0].distanceM, 5_200)
        XCTAssertEqual(back[1].workouts.map(\.sport), ["Lauf, \"locker\""]); XCTAssertNil(back[1].night)

        let journal = Table.read(Data(t.files[3].text.utf8)).1
        XCTAssertEqual(journal.count, 2)
        XCTAssertEqual(journal.first { $0["question_text"] == "Did you drink any alcohol?" }?.values.contains("false"), true)
        XCTAssertTrue(journal.contains { $0["question_text"] == "'=1+1" })
        XCTAssertEqual(t.files.map(\.name), ["physiological_cycles.csv", "sleeps.csv", "workouts.csv", "journal_entries.csv"])
    }

    func testZonesOfTheBandAreShares() async throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: folder) }
        let days = await (try Sample.make(in: folder)).days(), rows = Tables(days, workouts: [:], entries: []).files
        XCTAssertFalse(Table.read(Data(rows[2].text.utf8)).1.isEmpty)
        for r in Table.read(Data(rows[2].text.utf8)).1 { let z = (1...5).compactMap { r.number("hr_zone_\($0)_pct") }; XCTAssertLessThanOrEqual(z.reduce(0, +), 100.5) }
        XCTAssertGreaterThan(Table.read(Data(rows[0].text.utf8)).1.count, 30)
    }
}
