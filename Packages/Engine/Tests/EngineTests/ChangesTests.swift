import Vault
import XCTest
@testable import Engine

final class ChangesTests: XCTestCase {
    func testNapMoves() {
        var c = Correction()
        c.moveNap(1_000..<2_000, to: 1_200..<2_600)
        XCTAssertEqual(c.naps, [1_200..<2_600]); XCTAssertEqual(c.removedNaps, [1_000..<2_000])
        // Again, now the one that was entered.
        c.moveNap(1_200..<2_600, to: 5_000..<6_000)
        XCTAssertEqual(c.naps, [5_000..<6_000]); XCTAssertTrue(c.removedNaps!.contains(1_000..<2_000))
    }

    func testWorkoutMoves() {
        var c = Correction(); c.names = [.init(time: 1_000..<4_000, name: "running")]
        c.moveWorkout(1_000..<4_000, to: 1_000..<2_500, name: "running")
        XCTAssertEqual(c.added.map(\.time), [1_000..<2_500]); XCTAssertEqual(c.names, [.init(time: 1_000..<2_500, name: "running")]); XCTAssertTrue(c.removed.isEmpty)
        c.moveWorkout(1_000..<2_500, to: 9_000..<9_900, name: "")
        XCTAssertEqual(c.added.map(\.time), [9_000..<9_900]); XCTAssertEqual(c.removed, [1_000..<2_500]); XCTAssertTrue(c.names.isEmpty)
        // And back to where it was: it may not be hidden any more.
        c.moveWorkout(9_000..<9_900, to: 1_000..<2_500, name: "")
        XCTAssertEqual(c.removed, [9_000..<9_900])
    }

    func testCutKeepsOnlyWhatIsInside() {
        var s = Session(sport: "running", start: 1_000, end: 5_000)
        s.laps = [300, 900, 3_000]; s.paused = 100
        s.route = Route(points: (0...40).map { .init(t: 1_000 + $0 * 100, lat: 50 + Double($0) * 0.001, lon: 8, alt: 100) }).packed; s.meters = 4_448
        let c = s.cut(to: 1_500..<3_000)
        XCTAssertEqual(c.start, 1_500); XCTAssertEqual(c.seconds, 1_400); XCTAssertEqual(c.laps, [400])
        XCTAssertEqual(c.route.flatMap(Route.init(packed:))?.points.count, 15); XCTAssertEqual(c.meters!, 14 * 111.19, accuracy: 3)
        XCTAssertNil(s.cut(to: 8_000..<9_000).route)
    }

    func testNumbersBecomeSides() {
        XCTAssertEqual(Influence.sides(["a": 0, "b": 0, "c": 0, "d": 0, "e": 1, "f": 5]).filter(\.value).keys.sorted(), ["e", "f"])
        XCTAssertEqual(Influence.sides(["a": 1, "b": 2, "c": 3, "d": 4]).filter(\.value).keys.sorted(), ["c", "d"])
        XCTAssertTrue(Influence.sides([:]).isEmpty)
    }

    func testQuietHoursPastMidnight() {
        let night = QuietHours(from: 1_320, to: 420), noon = QuietHours(from: 720, to: 780)
        XCTAssertTrue(night.contains(1_320)); XCTAssertTrue(night.contains(0)); XCTAssertFalse(night.contains(420)); XCTAssertFalse(night.contains(800))
        XCTAssertTrue(noon.contains(750)); XCTAssertFalse(noon.contains(780)); XCTAssertFalse(QuietHours(from: 60, to: 60).contains(60))
    }

    func testNumberIsInTheTable() throws {
        let e = Entry(.amount("Beers", 2.5), at: 1_760_000_000), t = Tables([], workouts: [:], entries: [e], offset: { _ in 0 })
        XCTAssertTrue(try XCTUnwrap(t.files.last).text.contains("Beers,true,2.5"))
        XCTAssertEqual(try JSONDecoder().decode(Entry.self, from: JSONEncoder().encode(e)), e)
    }

    func testWeekdays() { XCTAssertEqual(Weekdays.average([(2, 60), (2, 80), (3, 50)]), [2: 70, 3: 50]) }
}
