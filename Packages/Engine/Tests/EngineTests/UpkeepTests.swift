import Analytics
import Vault
import WhoopProtocol
import XCTest
@testable import Engine

final class UpkeepTests: XCTestCase {
    private let dir = FileManager.default.temporaryDirectory.appendingPathComponent("upkeep-\(UUID().uuidString)")
    override func tearDown() { try? FileManager.default.removeItem(at: dir) }

    func testASyncBecomesResultsAndChangesByHandStay() async throws {
        let day = Vault.day(Int(Date().timeIntervalSince1970)) - 2, key = Vault.key(day)
        var health = try Health(folder: dir)
        for d in [day - 1, day] { try await health.take(Simulated.day(d, extras: false, ahead: Health.offset(d * 86_400)), unread: [[1, 2, 3]], from: "A", .whoop5) }
        // The app is closed before anything is calculated.
        health = try Health(folder: dir)
        let changed = try await health.update()
        // A night that begins before midnight has the day before calculated once more, so a day may come twice.
        XCTAssertEqual(Set(changed.map(\.day)), [Vault.key(day - 1), key])
        let first = try await XCTUnwrapAsync(await health.results.day(key))
        XCTAssertEqual(first.workouts.count, 1); XCTAssertNotNil(first.daily.totalSleepMin)
        let again = try await health.update()
        XCTAssertEqual(again, [])

        let night = try XCTUnwrap(first.night), run = first.workouts[0], later = night.lowerBound + 5_400..<night.upperBound
        let extra = run.startTs - 9_000..<run.startTs - 7_200
        try await health.correct(key) { $0.night = later; $0.names = [.init(time: run.startTs..<run.endTs, name: "Running")]; $0.added = [.init(time: extra)] }
        var now = try await XCTUnwrapAsync(await health.results.day(key))
        XCTAssertEqual(now.night, later)
        // What was cut off counts no more, apart from the minutes that were spent awake there anyway.
        let cut = first.sleeps.compactMap(\.stagesJSON).flatMap { (try? JSONSerialization.jsonObject(with: Data($0.utf8)) as? [[String: Any]]) ?? [] }.reduce(0.0) { n, s in
            guard let a = s["start"] as? Int, let b = s["end"] as? Int, let stage = s["stage"] as? String, stage != "wake" else { return n }
            return n + Double(max(0, min(b, later.lowerBound) - a)) / 60
        }
        print("asleep in the 90 minutes cut off", cut, "missing now", first.daily.totalSleepMin! - now.daily.totalSleepMin!)
        XCTAssertGreaterThan(cut, 45); XCTAssertEqual(first.daily.totalSleepMin! - now.daily.totalSleepMin!, cut, accuracy: 15)
        XCTAssertEqual(now.workouts.map(\.sport), ["", "Running"]); XCTAssertNotNil(now.workouts[0].strain); XCTAssertEqual(now.workouts[1].strain!, run.strain!, accuracy: 0.5)

        try await health.correct(key) { $0.removed = [run.startTs..<run.endTs]; $0.added = []; $0.night = nil }
        now = try await XCTUnwrapAsync(await health.results.day(key))
        XCTAssertEqual(now.workouts, []); XCTAssertLessThanOrEqual(now.daily.strain!, first.daily.strain! + 0.001); XCTAssertEqual(now.night, first.night)

        // A backup takes the changes along.
        let copy = dir.appendingPathComponent("copy"), other = try Health(folder: dir.appendingPathComponent("other"))
        _ = try Backup.write(from: dir, to: copy)
        let r = try await Backup.restore(from: copy, into: other.vault, other.results)
        XCTAssertEqual(r.failed, [])
        let there = try Health(folder: other.folder), kept = await there.corrections
        XCTAssertEqual(kept[key]?.removed.count, 1)
    }

    func testANightThatIsStillGoingOnIsMarked() async throws {
        let today = Vault.day(Int(Date().timeIntervalSince1970)) * 86_400
        for (hour, asleep) in [(3, true), (11, nil)] as [(Int, Bool?)] {
            let health = try await Sample.make(in: dir, now: today + hour * 3_600, offset: 0)
            let r = try await XCTUnwrapAsync(await health.results.day(Vault.key(Vault.day(today))))
            XCTAssertNotNil(r.night); XCTAssertEqual(r.stillAsleep, asleep)
        }
    }

    private func XCTUnwrapAsync<T>(_ v: T?) async throws -> T { try XCTUnwrap(v) }
}
