import Foundation

/// A backup is the same set of files plus a list of their checksums. Because finished days never change, each one
/// after the first copies only what is new, whether it goes to a folder or to the Mac.
public struct Listing: Codable, Equatable, Sendable {
    public struct Item: Codable, Equatable, Sendable {
        public let path: String
        public let size: Int64
        public let sha256: String
    }
    public var made: Date
    public var items: [Item]

    public init(made: Date, items: [Item]) { self.made = made; self.items = items }

    static let fileName = "backup.json"

    /// Lists what is in `folder`.
    public static func of(_ folder: URL) throws -> Listing {
        let root = folder.standardizedFileURL.resolvingSymlinksInPath().path + "/"
        var items: [Item] = []
        for part in ["recordings", "results", "settings"] {
            let e = FileManager.default.enumerator(at: folder.appendingPathComponent(part), includingPropertiesForKeys: nil)
            while let u = e?.nextObject() as? URL {
                guard ["day", "log", "json"].contains(u.pathExtension) else { continue }
                let d = try Data(contentsOf: u)
                let p = u.standardizedFileURL.resolvingSymlinksInPath().path
                guard p.hasPrefix(root) else { continue }
                items.append(Item(path: String(p.dropFirst(root.count)), size: Int64(d.count), sha256: hex(fingerprint(d))))
            }
        }
        return Listing(made: Date(), items: items.sorted { $0.path < $1.path })
    }

    /// What `other` lacks or has differently.
    public func missing(in other: Listing) -> [Item] {
        let have = Dictionary(other.items.map { ($0.path, $0.sha256) }, uniquingKeysWith: { $1 })
        return items.filter { have[$0.path] != $0.sha256 }
    }
}

public enum Backup {
    public struct Report: Equatable, Sendable {
        public var copied = 0, bytes: Int64 = 0, failed: [String] = []
        public init() {}
    }

    /// Brings `target` up to date. Files that vanished here stay there: a backup must not repeat a loss.
    public static func write(from folder: URL, to target: URL) throws -> Report {
        let here = try Listing.of(folder)
        var r = Report(), arrived: [Listing.Item] = []
        for i in try missing(here, in: target) {
            let d = try Data(contentsOf: folder.appendingPathComponent(i.path))
            // Written to since the listing: the next backup has it. Everything in the list stays true.
            do { try put(d, as: i, in: target) } catch is Damaged { r.failed.append(i.path); continue }
            arrived.append(i); r.copied += 1; r.bytes += Int64(d.count)
        }
        try finish(here, arrived: arrived, in: target)
        return r
    }

    // The same in three steps, for a backup that is on another device.

    /// What `target` still needs.
    public static func missing(_ here: Listing, in target: URL) throws -> [Listing.Item] {
        try FileManager.default.createDirectory(at: target, withIntermediateDirectories: true)
        return here.missing(in: (try? list(target)) ?? Listing(made: .distantPast, items: []))
    }

    public static func put(_ d: Data, as i: Listing.Item, in target: URL) throws {
        guard isPlain(i.path), hex(fingerprint(d)) == i.sha256 else { throw Damaged("checksum") }
        try Disk.replace(target.appendingPathComponent(i.path), with: d)
    }

    public static func finish(_ here: Listing, arrived: [Listing.Item], in target: URL) throws {
        var kept = Dictionary(((try? list(target)) ?? Listing(made: .distantPast, items: [])).items.map { ($0.path, $0) }, uniquingKeysWith: { $1 })
        for i in arrived { kept[i.path] = i }
        // A finished day replaces the log it came from.
        for p in kept.keys where p.hasSuffix(".log") && kept[p.dropLast(3) + "day"] != nil && !here.items.contains(where: { $0.path == p }) {
            kept[p] = nil; try? FileManager.default.removeItem(at: target.appendingPathComponent(p))
        }
        try save(Listing(made: here.made, items: kept.values.sorted { $0.path < $1.path }), in: target)
    }

    public static func save(_ l: Listing, in folder: URL) throws {
        let e = JSONEncoder(); e.dateEncodingStrategy = .iso8601; e.outputFormatting = [.sortedKeys, .prettyPrinted]
        try Disk.replace(folder.appendingPathComponent(Listing.fileName), with: e.encode(l))
    }

    /// Paths come from another device, so they may only lead into the three folders of a backup.
    public static func isPlain(_ path: String) -> Bool {
        let c = path.split(separator: "/", omittingEmptySubsequences: false)
        return (2...4).contains(c.count) && ["recordings", "results", "settings"].contains(c[0])
            && c.allSatisfy { p in !p.isEmpty && !p.hasPrefix(".") && p.count < 100 && p.allSatisfy { $0.isASCII && ($0.isLetter || $0.isNumber || "-_.".contains($0)) } }
    }

    public static func list(_ folder: URL) throws -> Listing {
        let d = JSONDecoder(); d.dateDecodingStrategy = .iso8601
        return try d.decode(Listing.self, from: Data(contentsOf: folder.appendingPathComponent(Listing.fileName)))
    }

    /// Joins a backup into what is here. Every file is checked first, one broken file does not stop the rest,
    /// and nothing that is here is ever lost by it.
    public static func restore(from source: URL, into vault: Vault, _ results: Results) async throws -> Report {
        var r = Report()
        for i in try list(source).items where isPlain(i.path) {
            do {
                let d = try Data(contentsOf: source.appendingPathComponent(i.path))
                guard hex(fingerprint(d)) == i.sha256 else { throw Damaged("checksum") }
                let c = i.path.split(separator: "/").map(String.init)
                if c.first == "recordings", c.count == 4, let day = Vault.day(key: String(c[3].prefix(10))) {
                    try await vault.take(d, band: c[1], day: day)
                } else if c.first == "results", c.count == 2, !c[1].contains("before") {
                    try await results.save(Array(Results.parse(d).values))
                } else if c.first == "settings", c.count == 2, c[1].hasSuffix(".json") {
                    // What was set here is newer than the backup.
                    let to = vault.folder.appendingPathComponent(i.path)
                    if Notebook.isPage(c[1]) { try Notebook.join(d, into: to); r.copied += 1; r.bytes += i.size; continue }
                    if FileManager.default.fileExists(atPath: to.path) { continue }
                    try Disk.replace(to, with: d)
                } else { continue }
                r.copied += 1; r.bytes += i.size
            } catch { r.failed.append(i.path) }
        }
        return r
    }
}
