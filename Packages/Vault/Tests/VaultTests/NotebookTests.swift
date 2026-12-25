import XCTest
@testable import Vault

final class NotebookTests: XCTestCase {
    private func folder() -> URL { FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString) }

    func testKeepsChangesAndRemoves() async throws {
        let f = folder(), book = Notebook(folder: f), t = 1_766_600_000
        var e = Entry(.water(ml: 250), at: t, changed: 1)
        try await book.put([e, Entry(.weight(kg: 74.5, fat: nil), at: t + 5, changed: 1)])
        // A month earlier it lies in another file, but only there.
        e.at = t - 40 * 86_400; e.changed = 2
        try await book.put([e])
        let again = Notebook(folder: f)
        var all = await again.all()
        XCTAssertEqual(all.count, 2); XCTAssertEqual(all.last, e)
        try await again.remove([e.id])
        all = await Notebook(folder: f).all()
        XCTAssertEqual(all.map(\.content), [.weight(kg: 74.5, fat: nil)])
    }

    func testBackupBringsBackButNotTheDeleted() async throws {
        let f = folder(), other = folder(), copy = folder(), t = 1_766_600_000
        let vault = try Vault(folder: f), book = Notebook(folder: f), a = Entry(.mood(4), at: t, changed: 1), b = Entry(.note("x"), at: t, changed: 1)
        try await book.put([a, b])
        XCTAssertEqual(try Backup.write(from: f, to: copy).failed, [])
        try await book.remove([b.id], now: 9)
        _ = try await Backup.restore(from: copy, into: vault, Results(folder: f))
        await book.readAgain()
        var all = await book.all()
        XCTAssertEqual(all, [a])
        _ = try await Backup.restore(from: copy, into: Vault(folder: other), Results(folder: other))
        all = await Notebook(folder: other).all()
        XCTAssertEqual(Set(all.map(\.id)), [a.id, b.id])
    }

    func testUnknownEntryLeavesTheOthers() async throws {
        let f = folder(), page = f.appendingPathComponent("settings/notes-2026-01.json")
        try FileManager.default.createDirectory(at: page.deletingLastPathComponent(), withIntermediateDirectories: true)
        let good = try JSONEncoder().encode(Entry(.mood(2), at: 1_767_300_000, changed: 1))
        try (Data("[{\"id\":\"1\",\"future\":{}},".utf8) + good + Data("]".utf8)).write(to: page)
        let all = await Notebook(folder: f).all()
        XCTAssertEqual(all.map(\.content), [.mood(2)])
    }

    func testRoute() {
        // Straight north, 10 m every 4 s, up 40 m and down again.
        let r = Route(points: (0...300).map { i in .init(t: 1_766_600_000 + i * 4, lat: -33.9 + Double(i) * 10 / 111_194.9, lon: 151.2, alt: Double(i < 150 ? i : 300 - i) * 40 / 150) })
        let back = Route(packed: r.packed)!
        XCTAssertEqual(back.points.count, 301); XCTAssertEqual(back.points[300].t, r.points[300].t)
        XCTAssertEqual(back.meters, 3_000, accuracy: 25); XCTAssertEqual(back.climb, 40, accuracy: 3.1)
        XCTAssertEqual(back.splits().prefix(2).map { Double($0) }.reduce(0, +), 800, accuracy: 8)
        XCTAssertLessThan(r.packed.utf8.count, 301 * 8); XCTAssertNil(Route(packed: "abc"))
    }

    func testBestLift() { XCTAssertEqual(LiftSet(exercise: "x", reps: 1, kg: 100).best, 100); XCTAssertEqual(LiftSet(exercise: "x", reps: 6, kg: 100).best, 120) }
}
