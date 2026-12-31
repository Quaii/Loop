import Vault
import XCTest
@testable import Engine

final class SampleTests: XCTestCase {
    func testTheSampleHasATodayWithEverythingOnIt() async throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("sample-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: dir) }
        // 14:00 in a place an hour ahead of UTC.
        let t = Date(), now = 20_811 * 86_400 + 13 * 3_600, h = try await Sample.make(in: dir, now: now, offset: 3_600), days = await h.days()
        print("sample made in \(Int(-t.timeIntervalSinceNow * 1000)) ms")
        XCTAssertEqual(days.count, 46)
        let last = try XCTUnwrap(days.last)
        XCTAssertEqual(last.day, Vault.key(20_811))
        print("sample recovery", days.suffix(2).map { $0.daily.recovery ?? -1 }, "sleep", days.suffix(2).map { $0.daily.totalSleepMin ?? -1 }, last.sleeps.first?.stagesJSON?.prefix(90) ?? "")
        XCTAssertNotNil(last.daily.recovery); XCTAssertNotNil(last.daily.strain); XCTAssertFalse(last.sleeps.isEmpty)
        // The older days are made up and the newest are calculated. Both have to be the same person, or Body calls an ordinary night unusual.
        let rest = days.compactMap(\.daily.restingHr).map(Double.init), new = rest.suffix(2), old = rest.dropLast(2)
        print("sample resting", new, "before", old.reduce(0, +) / Double(old.count))
        XCTAssertTrue(new.allSatisfy { (old.min()! - 1...old.max()! + 1).contains($0) })
        XCTAssertEqual(new.reduce(0, +) / Double(new.count), old.reduce(0, +) / Double(old.count), accuracy: 2)
        let start = 20_811 * 86_400 - 3_600, pulse = await h.pulse(from: start, to: start + 86_399)
        XCTAssertEqual(pulse.count, 14 * 12, accuracy: 1)
        XCTAssertEqual(Set(pulse.map(\.stretch)), [0])
    }
}
