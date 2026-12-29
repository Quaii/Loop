import Foundation
import Vault

/// Writes a ZIP, with the files in it as they are.
final class ZipMaker {
    private let h: FileHandle, clock: Int, date: Int
    private var at = 0, list = Data(), count = 0

    init(_ url: URL, now: Date) throws {
        guard FileManager.default.createFile(atPath: url.path, contents: nil) else { throw CocoaError(.fileWriteUnknown) }
        h = try FileHandle(forWritingTo: url)
        let c = Calendar.current.dateComponents([.year, .month, .day, .hour, .minute], from: now)
        clock = (c.hour ?? 0) << 11 | (c.minute ?? 0) << 5; date = (max(c.year ?? 1980, 1980) - 1980) << 9 | (c.month ?? 1) << 5 | (c.day ?? 1)
    }
    deinit { try? h.close() }

    private func le(_ v: Int, _ n: Int) -> Data { Data((0..<n).map { UInt8(truncatingIfNeeded: v >> (8 * $0)) }) }

    func add(_ path: String, _ d: Data) throws {
        let name = Data(path.utf8), about = le(20, 2) + le(0, 2) + le(0, 2) + le(clock, 2) + le(date, 2) + le(Int(Zip.sum(d)), 4) + le(d.count, 4) + le(d.count, 4) + le(name.count, 2) + le(0, 2)
        guard at + d.count + 1_000 < 0xFFFF_FFFF, count < 0xFFFF else { throw CocoaError(.fileWriteOutOfSpace) }
        try h.write(contentsOf: le(0x0403_4b50, 4) + about + name + d)
        list += le(0x0201_4b50, 4) + le(20, 2) + about + le(0, 2) + le(0, 2) + le(0, 2) + le(0, 4) + le(at, 4) + name
        at += 30 + name.count + d.count; count += 1
    }

    func close() throws {
        try h.write(contentsOf: list + le(0x0605_4b50, 4) + le(0, 4) + le(count, 2) + le(count, 2) + le(list.count, 4) + le(at, 4) + le(0, 2))
        try h.synchronize()
    }
}

/// A whole backup in one file, to keep wherever the person likes. Inside it is a normal ZIP, so with that ending it can also be opened without the app.
public enum BackupFile {
    public enum Trouble: Error { case notABackup }

    public static func name(_ now: Date = Date()) -> String {
        let c = Calendar(identifier: .gregorian).dateComponents([.year, .month, .day, .hour, .minute], from: now)
        return String(format: "Loop %04d-%02d-%02d %02d.%02d.loop", c.year ?? 0, c.month ?? 0, c.day ?? 0, c.hour ?? 0, c.minute ?? 0)
    }

    /// Files are stored as they are: the recordings are packed already.
    public static func write(from folder: URL, to url: URL, now: Date = Date()) throws {
        let listing = try Listing.of(folder)
        let zip = try ZipMaker(url, now: now)
        var kept: [Listing.Item] = []
        for i in listing.items {
            try autoreleasepool {
                let d = try Data(contentsOf: folder.appendingPathComponent(i.path))
                // Written to since the listing. The next backup has it.
                guard Int64(d.count) == i.size, Backup.isPlain(i.path) else { return }
                try zip.add(i.path, d); kept.append(i)
            }
        }
        let e = JSONEncoder(); e.dateEncodingStrategy = .iso8601; e.outputFormatting = [.sortedKeys, .prettyPrinted]
        try zip.add(listName, e.encode(Listing(made: now, items: kept)))
        try zip.close()
    }

    private static let listName = "backup.json"

    /// Unpacks a backup into `target`, where `Backup.restore` can read it.
    static func unpack(_ url: URL, into target: URL) throws {
        let zip: Zip
        do { zip = try Zip(url) } catch { throw Trouble.notABackup }
        guard let list = zip.entries.first(where: { $0.path == listName }) else { throw Trouble.notABackup }
        for e in [list] + zip.entries.filter({ Backup.isPlain($0.path) }) {
            let to = target.appendingPathComponent(e.path)
            try FileManager.default.createDirectory(at: to.deletingLastPathComponent(), withIntermediateDirectories: true)
            try zip.write(e, to: to)
        }
    }
}

extension Health {
    /// Joins a backup file into what is here. Nothing that is here is lost by it.
    public func restore(file url: URL) async throws -> Backup.Report {
        let copy = FileManager.default.temporaryDirectory.appendingPathComponent("restore-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: copy) }
        try BackupFile.unpack(url, into: copy)
        try keepCopy()
        let r = try await Backup.restore(from: copy, into: vault, results)
        await readAgain()
        return r
    }
}
