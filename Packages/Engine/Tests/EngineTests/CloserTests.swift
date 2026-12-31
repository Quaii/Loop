import Analytics
import WhoopProtocol
import XCTest
@testable import Engine

/// Steps, resting heart rate and stages as they are since 0.44.
final class CloserTests: XCTestCase {
    /// One sample a second; `on` says how many steps each second adds.
    private func band(_ seconds: Int, from: Int = 0, _ on: (Int) -> Int) -> [StepSample] {
        var c = 65_500
        return (0..<seconds).map { i in c = (c + on(i)) & 0xFFFF; return StepSample(ts: from + i, counter: c, activityClass: on(i) > 0 ? 1 : 0) }
    }

    func testOnlyWalksCount() {
        // Six steps every minute are a hand that moves, twenty in a row are a walk.
        XCTAssertEqual(WalkSteps.find(band(3_600) { $0 % 60 < 6 && $0 > 0 ? 1 : 0 })?.count, 0)
        XCTAssertEqual(WalkSteps.find(band(600) { 100..<130 ~= $0 ? 2 : 0 })?.reduce(0) { $0 + $1.steps }, 60)
        // Slow and broken, with ten seconds between the groups, but for minutes.
        XCTAssertEqual(WalkSteps.find(band(600) { $0 > 0 && $0 % 15 < 5 ? 1 : 0 })?.reduce(0) { $0 + $1.steps }, 199)
        // Older recordings don't say how the band moved.
        XCTAssertNil(WalkSteps.find([StepSample(ts: 0, counter: 0), StepSample(ts: 1, counter: 5)]))
    }

    func testHoursAddUpToTheDayAndElsewhereAllCounts() {
        let v = band(7_200) { 3_500..<3_800 ~= $0 ? 2 : $0 % 60 < 4 && $0 > 0 ? 1 : 0 }
        var p = Person()
        let day = Scorer.counted(v, p) ?? 0
        XCTAssertGreaterThanOrEqual(day, 600); XCTAssertLessThan(day, StepsCounter.stepsInWindow(v) ?? 0)
        XCTAssertEqual(Scorer.stepHours(v, [], start: 0, p)?.reduce(0, +), day)
        p.place = .arm
        XCTAssertEqual(Scorer.counted(v, p), StepsCounter.stepsInWindow(v))
    }

    func testTheRestingPulseIsThatOfDeepSleep() {
        func night(_ stages: [StageSegment]) -> [SleepSession] { [SleepSession(start: 0, end: 6_000, efficiency: 1, stages: stages, restingHR: nil, avgHRV: nil)] }
        let hr = (0..<6_000).map { HRSample(ts: $0, bpm: $0 < 3_000 ? 62 : $0 < 5_400 ? 55 : 48) }
        XCTAssertEqual(RestingPulse.of(night([.init(start: 0, end: 3_000, stage: "light"), .init(start: 3_000, end: 5_400, stage: "deep"), .init(start: 5_400, end: 6_000, stage: "rem")]), hr), 55)
        XCTAssertEqual(RestingPulse.of(night([.init(start: 0, end: 6_000, stage: "light")]), hr), 55)
        XCTAssertNil(RestingPulse.of(night([.init(start: 0, end: 6_000, stage: "deep")]), []))
    }

    func testTheBandCorrectsTheTimeAwake() {
        let stages = [StageSegment(start: 0, end: 600, stage: "wake"), .init(start: 600, end: 1_200, stage: "deep"), .init(start: 1_200, end: 1_500, stage: "wake"),
                      .init(start: 1_500, end: 2_400, stage: "rem"), .init(start: 2_400, end: 3_000, stage: "wake")]
        func gravity(_ moves: Range<Int>) -> [GravitySample] { (0..<3_000).map { GravitySample(ts: $0, x: moves.contains($0) && $0 % 2 == 0 ? 0.3 : 0, y: 0, z: 1) } }
        func with(_ g: [GravitySample], _ state: (Int) -> Int) -> [String] { SleepStager.withBand(stages, start: 0, end: 3_000, gravity: g, band: (0..<3_000).map { ($0, state($0)) }).map { "\($0.stage) \($0.start)" } }
        // Asleep and still: only the middle was no waking up.
        XCTAssertEqual(with(gravity(0..<0)) { _ in 2 }, ["wake 0", "deep 600", "light 1200", "rem 1500", "wake 2400"])
        // Asleep, says the band, but the wrist moved all the time.
        XCTAssertEqual(with(gravity(1_100..<1_600)) { _ in 2 }, stages.map { "\($0.stage) \($0.start)" })
        // Awake, says the band.
        XCTAssertEqual(with(gravity(0..<0)) { 1_800..<2_100 ~= $0 ? 0 : 1 }, ["wake 0", "deep 600", "wake 1200", "rem 1500", "wake 1800", "rem 2100", "wake 2400"])
        XCTAssertEqual(SleepStager.withBand(stages, start: 0, end: 3_000, gravity: [], band: []), stages)
    }

    func testLyingStillBeforeSleepIsAwake() {
        let stages = [StageSegment(start: 0, end: 2_400, stage: "light"), .init(start: 2_400, end: 4_800, stage: "deep")]
        func with(given: Bool = false, _ state: (Int) -> Int?) -> [String] {
            SleepStager.withBand(stages, start: 0, end: 4_800, gravity: [], band: (0..<4_800).compactMap { t in state(t).map { (t, $0) } }, isGiven: given).map { "\($0.stage) \($0.start)" }
        }
        XCTAssertEqual(with { $0 < 1_200 ? 1 : 2 }, ["wake 0", "light 1200", "deep 2400"])
        // Five minutes of sleep in between stay sleep, but only ten in a row are falling asleep.
        XCTAssertEqual(with { 300..<600 ~= $0 || $0 >= 1_200 ? 2 : 1 }, ["wake 0", "light 300", "wake 600", "light 1200", "deep 2400"])
        // Lying still later in the night is not touched, and neither is what the band says nothing about.
        XCTAssertEqual(with { 3_000..<3_600 ~= $0 ? 1 : 2 }, ["light 0", "deep 2400"])
        XCTAssertEqual(with { $0 < 1_200 ? nil : 2 }, ["light 0", "deep 2400"])
        XCTAssertEqual(with { _ in 1 }, ["light 0", "deep 2400"])
        // The person's own time counts more.
        XCTAssertEqual(with(given: true) { $0 < 1_200 ? 1 : 2 }, ["light 0", "deep 2400"])
    }
}
