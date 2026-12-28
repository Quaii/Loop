import Compression
import Foundation

/// Reads files out of a zip. Only what an export or a backup needs: no encryption, nothing over 4 GB.
struct Zip {
    enum Trouble: Error { case notAZip, damaged(String) }

    /// No table of a person's life with a band comes near this. It keeps a crafted file from filling the memory.
    static let most = 128 << 20
    /// The recordings of years. They are unpacked onto the disk, piece by piece.
    static let mostOnDisk = 3 << 30

    struct Entry {
        let path: String, how, crc, size: Int, body: Range<Int>
        var name: String { (path.split(separator: "/").last.map(String.init) ?? path).lowercased() }
    }

    private let data: Data
    let entries: [Entry]

    init(_ url: URL) throws {
        let d = try Data(contentsOf: url, options: .alwaysMapped)
        func n(_ at: Int, _ bytes: Int) -> Int { at >= 0 && at + bytes <= d.count ? (0..<bytes).reduce(0) { $0 | Int(d[at + $1]) << (8 * $1) } : -1 }
        // The list of files is at the end, behind it at most a comment of 64 KB.
        guard d.count > 22, let end = (max(0, d.count - 65_557)...d.count - 22).reversed().first(where: { n($0, 4) == 0x0605_4b50 }) else { throw Trouble.notAZip }
        var at = n(end + 16, 4), out: [Entry] = []
        for _ in 0..<n(end + 10, 2) {
            guard n(at, 4) == 0x0201_4b50 else { throw Trouble.damaged("the list of files") }
            let how = n(at + 10, 2), crc = n(at + 16, 4), packed = n(at + 20, 4), size = n(at + 24, 4), name = n(at + 28, 2), local = n(at + 42, 4)
            guard at + 46 + name <= d.count else { throw Trouble.damaged("the list of files") }
            let path = String(decoding: d[(at + 46)..<(at + 46 + name)], as: UTF8.self)
            at += 46 + name + n(at + 30, 2) + n(at + 32, 2)
            // macOS adds hidden copies of its own when somebody zips the folder again.
            guard !path.hasPrefix("__MACOSX"), path.split(separator: "/").last?.hasPrefix("._") == false else { continue }
            let from = local + 30 + n(local + 26, 2) + n(local + 28, 2)
            guard n(local, 4) == 0x0403_4b50, packed >= 0, size >= 0, from + packed <= d.count else { throw Trouble.damaged(path) }
            out.append(Entry(path: path, how: how, crc: crc, size: size, body: from..<from + packed))
        }
        data = d; entries = out
    }

    /// A single packed file. Its checksum and size stand at the end.
    static func gunzip(_ url: URL, to: URL) throws {
        let d = try Data(contentsOf: url, options: .alwaysMapped)
        guard d.count > 18, d[0] == 0x1F, d[1] == 0x8B, d[2] == 8 else { throw Trouble.notAZip }
        let marks = d[3]
        var at = 10
        if marks & 4 != 0 { at += 2 + Int(d[10]) + Int(d[11]) << 8 }
        // A name and a comment, each up to a zero.
        for bit in [UInt8(8), 16] where marks & bit != 0 { while at < d.count, d[at] != 0 { at += 1 }; at += 1 }
        if marks & 2 != 0 { at += 2 }
        guard at < d.count - 8 else { throw Trouble.damaged(url.lastPathComponent) }
        func n(_ from: Int) -> Int { (0..<4).reduce(0) { $0 | Int(d[from + $1]) << (8 * $1) } }
        let e = Entry(path: url.lastPathComponent, how: 8, crc: n(d.count - 8), size: n(d.count - 4), body: at..<d.count - 8)
        try Zip(data: d, entries: [e]).write(e, to: to)
    }
    private init(data: Data, entries: [Entry]) { self.data = data; self.entries = entries }

    static func tables(in url: URL) throws -> [String: Data] {
        let zip = try Zip(url)
        return try Dictionary(zip.entries.filter { $0.name.hasSuffix(".csv") }.map { ($0.name, try zip.read($0)) }, uniquingKeysWith: { $1 })
    }

    func read(_ e: Entry) throws -> Data {
        guard e.size <= Self.most else { throw Trouble.damaged(e.path) }
        var out = Data(capacity: e.size)
        try unpack(e) { out.append($0) }
        return out
    }

    func write(_ e: Entry, to url: URL) throws {
        guard e.size <= Self.mostOnDisk else { throw Trouble.damaged(e.path) }
        guard FileManager.default.createFile(atPath: url.path, contents: nil) else { throw CocoaError(.fileWriteUnknown) }
        let h = try FileHandle(forWritingTo: url)
        defer { try? h.close() }
        try unpack(e) { try h.write(contentsOf: $0) }
    }

    private func unpack(_ e: Entry, _ take: (Data) throws -> Void) throws {
        guard e.how == 0 || e.how == 8 else { throw Trouble.damaged(e.path) }
        var sum = ~UInt32(0), wrote = 0, at = e.body.lowerBound
        func pass(_ part: Data) throws {
            wrote += part.count
            guard wrote <= e.size else { throw Trouble.damaged(e.path) }
            part.withUnsafeBytes { sum = Self.add($0, to: sum) }
            try take(part)
        }
        func piece(_ most: Int) -> Data {
            let to = min(at + most, e.body.upperBound)
            defer { at = to }
            return data.subdata(in: at..<to)
        }
        if e.how == 0 {
            while at < e.body.upperBound { try autoreleasepool { try pass(piece(1 << 20)) } }
        } else {
            do {
                let filter = try InputFilter(.decompress, using: .zlib) { (n: Int) -> Data? in let p = piece(n); return p.isEmpty ? nil : p }
                while let part = try autoreleasepool(invoking: { try filter.readData(ofLength: 1 << 20) }), !part.isEmpty { try pass(part) }
            } catch is FilterError { throw Trouble.damaged(e.path) }
        }
        guard wrote == e.size, Int(~sum) == e.crc else { throw Trouble.damaged(e.path) }
    }

    private static let steps: [UInt32] = (0..<256).map { (0..<8).reduce(UInt32($0)) { c, _ in c & 1 == 1 ? 0xEDB8_8320 ^ c >> 1 : c >> 1 } }
    /// The checksum every zip has of each file.
    static func sum(_ d: Data) -> UInt32 { d.withUnsafeBytes { ~add($0, to: ~UInt32(0)) } }
    private static func add(_ b: UnsafeRawBufferPointer, to sum: UInt32) -> UInt32 {
        steps.withUnsafeBufferPointer { s in b.reduce(sum) { s[Int(($0 ^ UInt32($1)) & 0xFF)] ^ $0 >> 8 } }
    }
}
