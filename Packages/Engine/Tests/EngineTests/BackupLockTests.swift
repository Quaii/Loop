import XCTest
@testable import Engine

final class BackupLockTests: XCTestCase {
    func testLockingAndUnlocking() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("lock-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }
        let plain = dir.appendingPathComponent("a.zip"), locked = dir.appendingPathComponent("b"), back = dir.appendingPathComponent("c")
        // More than two pieces, an exact number of pieces, and nothing at all.
        for size in [9_000_001, 8 << 20, 0] {
            let data = Data((0..<size).map { UInt8(truncatingIfNeeded: $0 &* 31 &+ $0 >> 9) })
            try data.write(to: plain)
            try BackupLock.lock(plain, to: locked, password: "käse 7")
            XCTAssertTrue(BackupLock.isLocked(locked)); XCTAssertFalse(BackupLock.isLocked(plain))
            try BackupLock.unlock(locked, to: back, password: "ka\u{308}se 7")
            XCTAssertEqual(try Data(contentsOf: back), data)
        }
        try Data((0..<9_000_001).map { UInt8(truncatingIfNeeded: $0) }).write(to: plain)
        try BackupLock.lock(plain, to: locked, password: "one")
        XCTAssertThrowsError(try BackupLock.unlock(locked, to: back, password: "two")) { XCTAssertEqual($0 as? BackupLock.Trouble, .wrongPassword) }
        // Cut off after a whole piece: the one that is now the last wasn't meant to be.
        var cut = try Data(contentsOf: locked); cut = cut.prefix(26 + 2 * (4 + (4 << 20) + 28)); try cut.write(to: locked)
        XCTAssertThrowsError(try BackupLock.unlock(locked, to: back, password: "one")) { XCTAssertEqual($0 as? BackupLock.Trouble, .damaged) }
    }
}
