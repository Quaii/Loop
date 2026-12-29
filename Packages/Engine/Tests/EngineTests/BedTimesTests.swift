import Vault
import WhoopProtocol
import XCTest
@testable import Engine

final class BedTimesTests: XCTestCase {
    private let start = 1_790_000_000 / 60 * 60

    /// Walking, then lying awake, sleeping, lying awake again, and walking. Each in minutes.
    private func night(walk: Int = 60, awake: Int, asleep: Int, after: Int, walks: Int = 40) -> Streams {
        var s = Streams(), count = 0, t = start
        func add(_ minutes: Int, _ bpm: Int, _ state: Int, move: Double, steps: Int) {
            for i in 0..<minutes * 60 {
                let turn = move * sin(Double(i) * 0.7)
                s.hr.append(HRSample(ts: t, bpm: bpm + i % 3)); s.gravity.append(GravitySample(ts: t, x: turn, y: 0, z: (1 - turn * turn).squareRoot(), dynAccel: move / 2))
                s.sleepState.append(SleepStateSample(ts: t, state: state)); count += steps * (i % 2); s.steps.append(StepSample(ts: t, counter: count, activityClass: steps > 0 ? 1 : 0)); t += 1
            }
        }
        add(walk, 95, 0, move: 0.6, steps: 2); add(awake, 72, 0, move: 0.05, steps: 0); add(asleep, 52, 2, move: 0, steps: 0); add(after, 72, 3, move: 0.05, steps: 0); add(walks, 98, 3, move: 0.6, steps: 2)
        return s
    }

    func testTheFourTimesOfANight() throws {
        let s = night(awake: 25, asleep: 420, after: 18), sleep = start + 85 * 60, wake = sleep + 420 * 60
        // The found night begins with lying still, as it does with real recordings.
        let b = try XCTUnwrap(BedTimes.find([start + 65 * 60..<wake + 300], s, family: .whoop5))
        XCTAssertEqual(try XCTUnwrap(b.fallingAsleep), 25, accuracy: 5); XCTAssertEqual(try XCTUnwrap(b.gettingUp), 18, accuracy: 5)
        XCTAssertEqual(Double(try XCTUnwrap(b.asleep)), Double(sleep), accuracy: 300); XCTAssertEqual(Double(try XCTUnwrap(b.woke)), Double(wake), accuracy: 300)
    }

    func testWithoutStepsNobodyKnowsWhen() throws {
        // Still in bed when the recordings end, and lying down longer ago than is looked at.
        let s = night(walk: 0, awake: 130, asleep: 420, after: 20, walks: 0), sleep = start + 130 * 60
        let b = try XCTUnwrap(BedTimes.find([sleep..<sleep + 420 * 60], s, family: .whoop5))
        XCTAssertNil(b.gettingUp); XCTAssertNil(b.fallingAsleep); XCTAssertNotNil(b.asleep)
    }

    func testANightGivenByHandKeepsItsTimes() throws {
        let s = night(awake: 25, asleep: 420, after: 18), given = start + 80 * 60..<start + 500 * 60
        let b = try XCTUnwrap(BedTimes.find([given], given: given, s, family: .whoop5))
        XCTAssertEqual(b.asleep, given.lowerBound); XCTAssertEqual(b.woke, given.upperBound); XCTAssertEqual(try XCTUnwrap(b.fallingAsleep), 20, accuracy: 4)
    }
}
