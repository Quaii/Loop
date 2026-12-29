import Analytics
import Vault
import WhoopProtocol
import XCTest
@testable import Engine

/// What came with version 0.21.
final class GapsTests: XCTestCase {
    private func day(_ d: Int, resting: Int, sleep: Double = 460) -> DayRecord {
        let k = Vault.key(d)
        return DayRecord(day: k, origin: .band, recipe: 1, daily: DailyMetric(day: k, totalSleepMin: sleep, efficiency: 0.9, deepMin: 80, remMin: 90, lightMin: 290, disturbances: 4, restingHr: resting, avgHrv: 60, recovery: 60, strain: 40, exerciseCount: 0, steps: 8_000))
    }

    func testThePaceFollowsTheLastWeeks() {
        let end = 20_000, on = Vault.key(end), p = Person()
        let same = (0..<182).map { day(end - $0, resting: 56) }
        XCTAssertEqual(Fitness.pace(same, on: on, person: p) ?? 0, 1, accuracy: 0.01)
        let better = (0..<182).map { day(end - $0, resting: $0 < 28 ? 52 : 56) }, worse = (0..<182).map { day(end - $0, resting: $0 < 28 ? 60 : 56) }
        XCTAssertLessThan(Fitness.pace(better, on: on, person: p) ?? 9, 1); XCTAssertGreaterThan(Fitness.pace(worse, on: on, person: p) ?? 0, 1)
        XCTAssertNil(Fitness.pace((0..<40).map { day(end - $0, resting: 56) }, on: on, person: p))
    }

    func testDrainAgainstEarlierCharges() {
        var b = BatteryOutlook()
        for h in 0..<72 { b.add(100 - Double(h) * 10 / 24, charging: false, at: h * 3_600) }
        XCTAssertEqual(b.rate ?? 0, 10, accuracy: 0.1); XCTAssertFalse(b.isHigh)
        b.add(100, charging: true, at: 73 * 3_600)
        XCTAssertNil(b.rate); XCTAssertEqual(b.usual ?? 0, 10, accuracy: 0.1)
        for h in 0..<48 { b.add(100 - Double(h) * 20 / 24, charging: false, at: (74 + h) * 3_600) }
        XCTAssertTrue(b.isHigh)
    }

    func testAMonthAgainstTheOneBefore() {
        let all = Dictionary(uniqueKeysWithValues: (0..<61).map { (Vault.key(20_000 - $0), day(20_000 - $0, resting: 50, sleep: $0 < 30 ? 480 : 450)) })
        let m = WeekReport(all, workouts: { _ in 1 }, ending: Vault.key(20_000), length: 30, before: 31)
        XCTAssertEqual(m.sleep.change, 30); XCTAssertEqual(m.workouts, .init(now: 30, before: 31)); XCTAssertEqual(m.first, Vault.key(19_971))
        XCTAssertNil(WeekReport(all, workouts: { _ in 1 }, ending: Vault.key(20_000), length: 12, before: 31).workouts.before)
    }
}
