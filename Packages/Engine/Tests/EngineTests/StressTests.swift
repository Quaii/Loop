import Analytics
import Vault
import WhoopProtocol
import XCTest
@testable import Engine

final class StressTests: XCTestCase {
    /// Awake from 7:00, with the pulse given for each hour.
    private func day(_ bpm: (Int) -> Int, before: [DayRecord] = [], gravity: [GravitySample] = []) -> StressDay? {
        let hr = stride(from: 0, to: 86_400, by: 5).map { HRSample(ts: $0, bpm: $0 < 25_200 ? 50 : bpm($0 / 3_600)) }
        return StressScorer.score(start: 0, pulse: hr, gravity: gravity, sleeps: [0..<25_200], workouts: [], before: before)
    }
    private func earlier(_ calm: Double) -> [DayRecord] {
        (0..<5).map { var r = DayRecord(day: Vault.key($0), origin: .band, recipe: 3, daily: DailyMetric(day: Vault.key($0), totalSleepMin: nil, efficiency: nil, deepMin: nil, remMin: nil, lightMin: nil, disturbances: nil, restingHr: nil, avgHrv: nil, recovery: nil, strain: nil, exerciseCount: nil)); r.stress = StressDay(levels: [], calm: calm, average: 1, low: 0, medium: 0, high: 0); return r }
    }

    func testTheEdgesOfTheLevels() {
        XCTAssertEqual(StressScorer.level(5), 1, accuracy: 0.001); XCTAssertEqual(StressScorer.level(15), 2, accuracy: 0.001)
        XCTAssertLessThan(StressScorer.level(0), 0.7); XCTAssertGreaterThan(StressScorer.level(30), 2.7)
    }

    func testATenseAfternoonShowsAndAnEvenDayStaysCalm() throws {
        let tense = try XCTUnwrap(day { 14..<17 ~= $0 ? 84 : 62 })
        XCTAssertEqual(tense.high, 180); XCTAssertEqual(tense.low, 14 * 60); XCTAssertEqual(tense.calm ?? 0, 62, accuracy: 0.01)
        XCTAssertEqual(try XCTUnwrap(day { _ in 62 }).high, 0)
    }

    func testADayThatIsTenseAsAWholeIsNoticedWithTheDaysBefore() throws {
        XCTAssertEqual(try XCTUnwrap(day { _ in 80 }).high, 0)
        let known = try XCTUnwrap(day({ _ in 80 }, before: earlier(62)))
        XCTAssertEqual(known.low, 0); XCTAssertEqual(known.high, 17 * 60)
        XCTAssertEqual(known.calm ?? 0, 80, accuracy: 0.01, "what the next days learn from stays what was measured")
    }

    func testWalkingIsNotStress() throws {
        // An hour on foot from 12:00, and a pulse that needs twenty minutes more to come down.
        let g = (0..<17_280).map { i -> GravitySample in let t = i * 5; return GravitySample(ts: t, x: 43_200..<46_800 ~= t && i % 2 == 0 ? 0.5 : 0, y: 0, z: 1) }
        let hr = stride(from: 0, to: 86_400, by: 5).map { HRSample(ts: $0, bpm: $0 < 25_200 ? 50 : 43_200..<48_000 ~= $0 ? 100 : 62) }
        let s = try XCTUnwrap(StressScorer.score(start: 0, pulse: hr, gravity: g, sleeps: [0..<25_200], workouts: [], before: []))
        XCTAssertEqual(s.high, 0); XCTAssertEqual(Array(s.levels[72..<80]), Array(repeating: StressDay.moving, count: 8)); XCTAssertGreaterThan(s.levels[80], -1)
    }

    func testRangesAndTonight() throws {
        var days = earlier(60)
        XCTAssertNil(Vital.variability.usual(days))
        days = (0..<10).map { i in DayRecord(day: Vault.key(i), origin: .band, recipe: 3, daily: DailyMetric(day: Vault.key(i), totalSleepMin: 420, efficiency: 0.9, deepMin: nil, remMin: nil, lightMin: nil, disturbances: nil, restingHr: 50, avgHrv: i % 2 == 0 ? 50 : 60, recovery: nil, strain: 50, exerciseCount: nil), needHours: 8) }
        let r = try XCTUnwrap(Vital.variability.usual(days))
        XCTAssertEqual((r.lowerBound + r.upperBound) / 2, 55, accuracy: 0.01); XCTAssertEqual(r.upperBound, 65.5, accuracy: 0.2)
        XCTAssertEqual(Vital.resting.usual(days), 47...53)
        let wake = Date(timeIntervalSince1970: 1_000_000), f = Formulas(), t = Tonight(today: days[9], before: Array(days.prefix(9)), formulas: f, wake: wake)
        XCTAssertEqual(t.needHours * 60, f.need(strain: 10.5, debt: f.debt(needed: 480, slept: 420), naps: 0), accuracy: 0.01)
        XCTAssertEqual(wake.timeIntervalSince(t.bed), t.needHours * 3_600 / 0.9, accuracy: 1)
        XCTAssertEqual(Tonight.usualWake([25_000, 26_000, 40_000]), 26_000); XCTAssertNil(Tonight.usualWake([1]))
    }

    func testWhereAValueGoes() throws {
        func nights(_ n: Int, _ v: (Int) -> Int?) -> [DayRecord] { (0..<n).map { i in DayRecord(day: Vault.key(i), origin: .band, recipe: 3, daily: DailyMetric(day: Vault.key(i), totalSleepMin: 420, efficiency: nil, deepMin: nil, remMin: nil, lightMin: nil, disturbances: nil, restingHr: v(i), avgHrv: nil, recovery: nil, strain: nil, exerciseCount: nil)) } }
        XCTAssertNil(Vital.resting.trend(nights(7) { _ in 50 })); XCTAssertNil(Vital.variability.trend(nights(28) { _ in 50 }))
        let falls = try XCTUnwrap(Vital.resting.trend(nights(28) { $0 < 14 ? 56 : 51 }))
        XCTAssertEqual(falls.from, 56); XCTAssertEqual(falls.to, 51); XCTAssertEqual(falls.way, -1); XCTAssertEqual(falls.line.count, 28); XCTAssertEqual(falls.line.last, 51)
        XCTAssertEqual(Vital.resting.trend(nights(28) { 50 + $0 / 4 })?.way, 1)
        // One bad night, and nights that only go up and down, are no direction. Nights without a value don't count.
        XCTAssertEqual(Vital.resting.trend(nights(28) { $0 == 27 ? 58 : 50 })?.way, 0)
        XCTAssertEqual(Vital.resting.trend(nights(28) { 50 + $0 % 3 })?.way, 0)
        XCTAssertNil(Vital.resting.trend(nights(28) { $0 % 4 == 0 ? 50 : nil }))
    }
}
