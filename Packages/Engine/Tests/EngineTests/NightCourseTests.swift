import Analytics
import Vault
import WhoopProtocol
import XCTest
@testable import Engine

final class NightCourseTests: XCTestCase {
    private func sleep(_ from: Int, _ stages: [(String, Int)]) -> CachedSleepSession {
        var t = from, parts: [String] = []
        for (s, m) in stages { parts.append("{\"start\":\(t),\"end\":\(t + m * 60),\"stage\":\"\(s)\"}"); t += m * 60 }
        return CachedSleepSession(startTs: from, endTs: t, efficiency: 0.9, restingHr: 50, avgHrv: 60, stagesJSON: "[" + parts.joined(separator: ",") + "]")
    }

    func testAnInterruptedNightIsOneNightAndANapIsNot() throws {
        let a = sleep(0, [("light", 60), ("deep", 60)]), b = sleep(9_600, [("light", 90), ("rem", 60)]), nap = sleep(50_000, [("light", 40)])
        var r = DayRecord(day: "2026-12-20", origin: .band, recipe: 4, daily: DailyMetric(day: "2026-12-20", totalSleepMin: 270, efficiency: 0.9, deepMin: 60, remMin: 60, lightMin: 150, disturbances: 1, restingHr: 50, avgHrv: 60, recovery: nil, strain: nil, exerciseCount: 0), sleeps: [nap, b, a])
        r.night = 0..<b.endTs
        let n = try XCTUnwrap(NightCourse(r))
        XCTAssertEqual(n.start, 0); XCTAssertEqual(n.end, b.endTs)
        XCTAssertEqual(NightCourse.Stage.allCases.filter { $0 != .wake }.map(n.minutes).reduce(0, +), n.asleep)
        XCTAssertEqual(n.minutes(.wake), 40, "out of bed")
        XCTAssertEqual(n.piece(at: 8_000)?.stage, .wake)
    }

    func testSmallPiecesDisappearFromTheDrawingButNotFromTheNumbers() {
        var t = 0
        let n = NightCourse(pieces: [(.light, 40), (.wake, 1), (.light, 20), (.deep, 45), (.light, 2), (.rem, 25), (.wake, 6), (.light, 30)].map { s, m in defer { t += m * 60 }; return .init(start: t, end: t + m * 60, stage: s) })
        let calm = n.calm(under: 5)
        XCTAssertEqual(calm.map(\.stage), [.light, .deep, .rem, .wake, .light])
        XCTAssertEqual(calm.first?.start, n.start); XCTAssertEqual(calm.last?.end, n.end)
        for (a, b) in zip(calm, calm.dropFirst()) { XCTAssertEqual(a.end, b.start) }
        XCTAssertEqual(n.minutes(.wake), 7)
    }

    /// When the clocks go back a day has 25 hours, and its last hour belongs to it.
    func testALongDayKeepsItsLastHour() async throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("engine-\(UUID().uuidString)"), d = 20_801
        defer { try? FileManager.default.removeItem(at: dir) }
        let vault = try Vault(folder: dir)
        for x in d - 1...d { try await vault.add(Simulated.day(x, workout: nil), from: "A") }
        // Exertion in the first hour after the usual 24.
        try await vault.add(Simulated.day(d + 1, sleep: 10_000..<30_000, workout: 600..<3_300), from: "A")
        func exertion(_ seconds: Int) async -> Int { await Scorer.score(Vault.key(d), offset: 0, seconds: seconds, band: "A", family: .whoop5, person: Person(), vault: vault, history: [])?.zones?[1...].reduce(0, +) ?? -1 }
        let usual = await exertion(86_400), long = await exertion(90_000)
        XCTAssertGreaterThanOrEqual(usual, 0)
        XCTAssertGreaterThan(long, usual + 20)
    }
}
