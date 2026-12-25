import Compression
import CryptoKit
import Foundation

/// Something in a file is not what was written. The caller treats the part it belongs to as missing and carries on.
public struct Damaged: Error, Equatable, CustomStringConvertible {
    public let what: String
    public init(_ what: String) { self.what = what }
    public var description: String { what }
}

/// Appends small integers in as few bytes as they need.
struct ByteWriter {
    private(set) var data = Data()

    mutating func byte(_ v: UInt8) { data.append(v) }
    mutating func bytes(_ v: Data) { data.append(v) }

    mutating func fixed32(_ v: UInt32) {
        withUnsafeBytes(of: v.littleEndian) { data.append(contentsOf: $0) }
    }

    mutating func varint(_ v: UInt64) {
        var v = v
        while v >= 0x80 { data.append(UInt8(truncatingIfNeeded: v) | 0x80); v >>= 7 }
        data.append(UInt8(v))
    }

    mutating func signed(_ v: Int) { varint(zigzag(v)) }

    mutating func text(_ s: String) {
        let d = Data(s.utf8)
        varint(UInt64(d.count)); data.append(d)
    }
}

/// Reads what `ByteWriter` wrote. Every read is bounds-checked: a damaged file throws, it never crashes.
struct ByteReader {
    private let data: [UInt8]
    private(set) var position = 0

    init(_ data: Data) { self.data = [UInt8](data) }

    var atEnd: Bool { position >= data.count }
    var remaining: Int { data.count - position }

    mutating func byte() throws -> UInt8 {
        guard position < data.count else { throw Damaged("ends too early") }
        defer { position += 1 }
        return data[position]
    }

    mutating func bytes(_ n: Int) throws -> Data {
        guard n >= 0, n <= remaining else { throw Damaged("ends too early") }
        defer { position += n }
        return Data(data[position..<position + n])
    }

    mutating func fixed32() throws -> UInt32 {
        let b = try bytes(4)
        return b.reversed().reduce(0) { $0 << 8 | UInt32($1) }
    }

    mutating func varint() throws -> UInt64 {
        var out: UInt64 = 0, shift: UInt64 = 0
        while true {
            let b = try byte()
            guard shift < 64 else { throw Damaged("number too long") }
            out |= UInt64(b & 0x7F) << shift
            if b < 0x80 { return out }
            shift += 7
        }
    }

    mutating func signed() throws -> Int { unzigzag(try varint()) }

    /// A count of things that each take at least one byte, so a damaged count can't ask for gigabytes.
    mutating func count() throws -> Int {
        let n = try varint()
        guard n <= UInt64(remaining) else { throw Damaged("count larger than the file") }
        return Int(n)
    }

    mutating func text() throws -> String {
        let d = try bytes(try count())
        guard let s = String(data: d, encoding: .utf8) else { throw Damaged("text not readable") }
        return s
    }
}

func zigzag(_ v: Int) -> UInt64 { UInt64(bitPattern: Int64(v &<< 1) ^ Int64(v >> 63)) }
func unzigzag(_ v: UInt64) -> Int { Int(Int64(bitPattern: v >> 1) ^ -Int64(bitPattern: v & 1)) }

enum Packing {
    /// Fast, for data still being added to.
    static func quick(_ d: Data) throws -> Data { try pack(d, COMPRESSION_LZFSE) }
    static func unquick(_ d: Data, size: Int) throws -> Data { try unpack(d, size, COMPRESSION_LZFSE) }
    /// Smallest, for finished days.
    static func tight(_ d: Data) throws -> Data { try pack(d, COMPRESSION_LZMA) }
    static func untight(_ d: Data, size: Int) throws -> Data { try unpack(d, size, COMPRESSION_LZMA) }

    /// No stream of one day comes near this. A damaged size can't make the app ask for more.
    static let largest = 64 * 1024 * 1024

    private static func pack(_ d: Data, _ a: compression_algorithm) throws -> Data {
        guard !d.isEmpty else { return Data() }
        let room = d.count + d.count / 8 + 1024
        var out = Data(count: room)
        let n = out.withUnsafeMutableBytes { o in
            d.withUnsafeBytes { i in
                compression_encode_buffer(o.bindMemory(to: UInt8.self).baseAddress!, room,
                                          i.bindMemory(to: UInt8.self).baseAddress!, d.count, nil, a)
            }
        }
        guard n > 0 else { throw Damaged("could not pack") }
        return out.prefix(n)
    }

    private static func unpack(_ d: Data, _ size: Int, _ a: compression_algorithm) throws -> Data {
        guard size > 0 else { return Data() }
        guard size <= largest, !d.isEmpty else { throw Damaged("size not believable") }
        var out = Data(count: size)
        let n = out.withUnsafeMutableBytes { o in
            d.withUnsafeBytes { i in
                compression_decode_buffer(o.bindMemory(to: UInt8.self).baseAddress!, size,
                                          i.bindMemory(to: UInt8.self).baseAddress!, d.count, nil, a)
            }
        }
        guard n == size else { throw Damaged("could not unpack") }
        return out
    }
}

public func fingerprint(_ d: Data) -> Data { Data(SHA256.hash(data: d)) }
/// The first four bytes of the SHA-256, enough to notice damage in one part.
func check(_ d: Data) -> UInt32 { SHA256.hash(data: d).prefix(4).reduce(0) { $0 << 8 | UInt32($1) } }

public func hex(_ d: Data) -> String { d.map { String(format: "%02x", $0) }.joined() }

enum Disk {
    /// Writes a whole file so that after a crash or a flat battery there is either the old one or the new one:
    /// a temporary file beside it, pushed all the way to the flash, read back, then swapped in.
    static func replace(_ url: URL, with data: Data) throws {
        let fm = FileManager.default
        try fm.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        let temp = url.appendingPathExtension("writing")
        try? fm.removeItem(at: temp)
        guard fm.createFile(atPath: temp.path, contents: nil) else { throw CocoaError(.fileWriteUnknown) }
        let h = try FileHandle(forWritingTo: temp)
        do { try h.write(contentsOf: data); try flush(h); try h.close() } catch {
            try? h.close(); try? fm.removeItem(at: temp); throw error
        }
        guard try Data(contentsOf: temp) == data else {
            try? fm.removeItem(at: temp); throw Damaged("\(url.lastPathComponent) read back differently")
        }
        guard rename(temp.path, url.path) == 0 else {
            let code = errno; try? fm.removeItem(at: temp)
            throw POSIXError(POSIXErrorCode(rawValue: code) ?? .EIO)
        }
        flushFolder(url.deletingLastPathComponent())
    }

    /// `fsync` on Apple systems only hands the data to the drive; this waits until it is really kept.
    static func flush(_ h: FileHandle) throws {
        if fcntl(h.fileDescriptor, F_FULLFSYNC) != 0 { try h.synchronize() }
    }

    static func flushFolder(_ url: URL) {
        let fd = open(url.path, O_RDONLY)
        guard fd >= 0 else { return }
        _ = fsync(fd); close(fd)
    }

    static func size(_ url: URL) -> Int64 {
        Int64((try? url.resourceValues(forKeys: [.fileSizeKey]))?.fileSize ?? 0)
    }
}
