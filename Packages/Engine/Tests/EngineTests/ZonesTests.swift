import Vault
import WhoopProtocol
import XCTest
@testable import Engine

final class ZonesTests: XCTestCase {
    private let dir = FileManager.default.temporaryDirectory.appendingPathComponent("zones-\(UUID().uuidString)")
    override func tearDown() { Health.use(Zones()); try? FileManager.default.removeItem(at: dir) }

    /// 2026-12-10 00:00 UTC, away from every clock change.
    private let day = 20_797

    func testADayKeepsItsZone() {
        let trip = day * 86_400
        Health.use(Zones([.init(from: trip - 9_000_000, zone: "Europe/Berlin"), .init(from: trip, zone: "Asia/Tokyo")]))
        XCTAssertEqual(Health.offset(trip - 100), 3_600); XCTAssertEqual(Health.offset(trip + 100), 9 * 3_600); XCTAssertEqual(Health.offset(trip - 9_900_000), 7_200)
        // What is shown says the wall's time whatever zone this Mac is in, and leads back to the same moment.
        var c = Calendar(identifier: .gregorian); c.timeZone = .current
        let night = trip - 86_400 + 23 * 3_600 - 3_600, there = trip + 86_400 + 7 * 3_600 - 9 * 3_600
        XCTAssertEqual(c.component(.hour, from: Health.shown(night)), 23); XCTAssertEqual(c.component(.hour, from: Health.shown(there)), 7)
        for t in stride(from: trip - 400_000, to: trip + 400_000, by: 7_001) where abs(t - trip) > 40_000 { XCTAssertEqual(Health.moment(Health.shown(t)), t) }
        for d in day - 3...day + 3 { XCTAssertGreaterThan(Health.begins(d + 1), Health.begins(d)) }
    }

    func testWithoutATripNothingIsMoved() {
        for z in [Zones(), Zones([.init(from: 5, zone: TimeZone.current.identifier)])] {
            Health.use(z)
            for t in stride(from: 1_700_000_000, to: 1_800_000_000, by: 1_000_003) { XCTAssertEqual(Int(Health.shown(t).timeIntervalSince1970), t); XCTAssertEqual(Health.moment(Health.shown(t)), t) }
        }
    }

    func testStaysAreNotedOnceAndJoined() {
        var z = Zones()
        XCTAssertTrue(z.note("Europe/Berlin", at: 100)); XCTAssertFalse(z.note("Europe/Berlin", at: 200)); XCTAssertTrue(z.note("Asia/Tokyo", at: 300))
        XCTAssertEqual(z.stays.map(\.from), [100, 300])
        let old = Zones([.init(from: 10, zone: "America/New_York"), .init(from: 50, zone: "Europe/Berlin"), .init(from: 150, zone: "Asia/Dubai")])
        XCTAssertEqual(z.after(old).stays, [.init(from: 10, zone: "America/New_York"), .init(from: 50, zone: "Europe/Berlin"), .init(from: 300, zone: "Asia/Tokyo")])
        XCTAssertEqual(z.after(Zones()), z)
    }

    func testANightStaysOnItsDayAfterATrip() async throws {
        let home = "Europe/Berlin", start = day * 86_400
        let health = try Health(folder: dir)
        try await health.note(zone: home, now: start - 10 * 86_400)
        for d in [day - 5, day - 4] { try await health.take(Simulated.day(d, extras: false, ahead: 3_600), from: "A", .whoop5) }
        try await health.update(now: start)
        let r = await health.results.day(Vault.key(day - 4)), first = try XCTUnwrap(r)
        XCTAssertNotNil(first.night)
        try await health.note(zone: "Asia/Tokyo", now: start)
        try await health.mark([day - 5, day - 4])
        try await health.update(now: start + 100)
        let again = await health.results.day(Vault.key(day - 4))
        XCTAssertEqual(again?.night, first.night); XCTAssertEqual(again?.daily.strain, first.daily.strain); XCTAssertEqual(again?.stress, first.stress)
        // It is still known after the app was closed.
        Health.use(Zones())
        let later = try Health(folder: dir)
        try await later.note(zone: "Asia/Tokyo", now: start + 200)
        XCTAssertEqual(Health.offset(start - 86_400), 3_600)
    }

    func testWhyNothingIsThere() {
        let from = day * 86_400, to = from + 86_400
        func why(_ s: Streams, newest: Int?, synced: Int?) -> Missing? { Missing.of(s, from: from, to: to, newest: newest, synced: synced, hasBand: true) }
        func pulse(_ r: Range<Int>) -> [HRSample] { stride(from: r.lowerBound, to: r.upperBound, by: 30).map { HRSample(ts: $0, bpm: 60) } }
        XCTAssertEqual(why(Streams(), newest: from - 100, synced: from), .onItsWay)
        XCTAssertNil(why(Streams(), newest: from - 100, synced: to + 5))
        var s = Streams(); s.hr = pulse(from..<to); XCTAssertNil(why(s, newest: to, synced: to + 5))
        s = Streams(); s.hr = pulse(from - 9_000..<from - 5_000)
        s.events = [WhoopEvent(ts: from - 5_000, kind: "WRIST_OFF(10)", payload: [:])]
        XCTAssertEqual(why(s, newest: from - 5_000, synced: to + 5), .notWorn)
        s.events = []; s.battery = [BatterySample(ts: from - 6_000, soc: 4, mv: nil, charging: nil)]
        XCTAssertEqual(why(s, newest: from - 5_000, synced: to + 5), .flat)
        // Charged again long after says nothing about before.
        s.battery = [BatterySample(ts: from - 6_000, soc: 60, mv: nil, charging: nil), BatterySample(ts: from + 40_000, soc: 3, mv: nil, charging: nil)]
        XCTAssertNil(why(s, newest: from - 5_000, synced: to + 5))
    }
}
