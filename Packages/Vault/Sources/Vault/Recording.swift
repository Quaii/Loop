import Foundation
import WhoopProtocol

/// The file format of a recording, the same for a day still being added to and for a finished one:
/// a row of blocks, each holding one part with its own checksum. A reader that meets a broken block looks for
/// the start of the next one and goes on, so a scratch costs that block and nothing else.
enum Recording {
    static let marker: [UInt8] = [0x50, 0x4C, 0x53, 0x31]   // "PLS1"
    static let headerSize = 4 + 1 + 1 + 4 + 4 + 4
    /// A finished day starts with a list of what follows, so a file that was cut short is noticed.
    static let contents: UInt8 = 0

    enum How: UInt8 { case quick = 1, tight = 2 }

    struct Read {
        var streams = Streams()
        /// In plain words, what could not be read. Empty for a sound file.
        var damage: [String] = []
        var sealed = false
    }

    static func block(_ kind: UInt8, _ raw: Data, _ how: How) throws -> Data {
        let packed = how == .quick ? try Packing.quick(raw) : try Packing.tight(raw)
        var body = ByteWriter()
        body.byte(kind); body.byte(how.rawValue)
        body.fixed32(UInt32(raw.count)); body.fixed32(UInt32(packed.count))
        var out = ByteWriter()
        out.bytes(Data(marker)); out.bytes(body.data)
        out.fixed32(check(body.data + packed)); out.bytes(packed)
        return out.data
    }

    /// The blocks for one stretch from the band.
    static func blocks(_ s: Streams, _ how: How, _ parts: Set<Part> = Part.all) throws -> Data {
        var out = Data()
        for p in Part.allCases where parts.contains(p) && p.count(in: s) > 0 {
            out.append(try block(p.rawValue, try p.write(s), how))
        }
        return out
    }

    static func sealed(_ s: Streams) throws -> Data {
        var list = ByteWriter()
        let parts = Part.allCases.filter { $0.count(in: s) > 0 }
        list.varint(UInt64(parts.count))
        for p in parts { list.byte(p.rawValue); list.varint(UInt64(p.count(in: s))) }
        return try block(contents, list.data, .quick) + blocks(s, .tight)
    }

    static func read(_ file: Data, _ wanted: Set<Part> = Part.all) -> Read {
        let d = [UInt8](file)
        var out = Read(), at = 0, listed: [Part: Int]?, found: [Part: Int] = [:], lost = 0
        func isMarker(_ i: Int) -> Bool {
            i + 4 <= d.count && d[i] == marker[0] && d[i + 1] == marker[1] && d[i + 2] == marker[2] && d[i + 3] == marker[3]
        }
        func fixed(_ i: Int) -> Int { Int(d[i]) | Int(d[i + 1]) << 8 | Int(d[i + 2]) << 16 | Int(d[i + 3]) << 24 }
        while at < d.count {
            let size = at + headerSize <= d.count && isMarker(at) ? fixed(at + 10) : -1
            let end = at + headerSize + size
            guard size >= 0, end <= d.count,
                  check(Data(d[at + 4..<at + 14]) + Data(d[at + headerSize..<end])) == UInt32(fixed(at + 14)) else {
                lost += 1
                at += 1
                while at < d.count, !isMarker(at) { at += 1 }
                continue
            }
            let kind = d[at + 4], raw = fixed(at + 6), packed = Data(d[at + headerSize..<end])
            defer { at = end }
            if kind != contents, let p = Part(rawValue: kind), !wanted.contains(p) { found[p, default: 0] = -1; continue }
            do {
                guard let how = How(rawValue: d[at + 5]) else { throw Damaged("unknown packing") }
                let plain = how == .quick ? try Packing.unquick(packed, size: raw) : try Packing.untight(packed, size: raw)
                if kind == contents {
                    out.sealed = true
                    var r = ByteReader(plain), l: [Part: Int] = [:]
                    for _ in 0..<(try r.varint()) { let k = try r.byte(); let n = Int(try r.varint()); if let p = Part(rawValue: k) { l[p] = n } }
                    listed = l
                } else if let p = Part(rawValue: kind) {
                    let s = try p.read(plain)
                    found[p, default: 0] += p.count(in: s)
                    Merging.add(s, to: &out.streams)
                }   // A part written by a newer version is passed over, and stays in the file.
            } catch { out.damage.append("\(Part(rawValue: kind).map { "\($0)" } ?? "contents"): \(error)") }
        }
        if lost > 0 { out.damage.append("\(lost) unreadable stretch\(lost == 1 ? "" : "es")") }
        for (p, n) in listed ?? [:] where found[p] == nil || (found[p]! >= 0 && found[p]! < n) {
            out.damage.append("\(p): \(max(0, found[p] ?? 0)) of \(n)")
        }
        return out
    }

    /// An old day in small: motion as one value per half minute, the band's extra fields left out.
    static func thinned(_ s: Streams) -> Streams {
        var o = s
        o.resp = []; o.ppgHr = s.hr.isEmpty ? s.ppgHr : []; o.v18Aux = []; o.whoop4Aux = []
        o.gravity = everyHalfMinute(s.gravity)
        return o
    }

    /// A finished day without the band's raw optical fields. Nothing reads them, and they would be half of the file.
    /// The one that carries a blood oxygen candidate stays.
    static func finished(_ s: Streams) -> Streams {
        var o = s
        o.v18Aux = s.v18Aux.compactMap { a in a.auxByte82.flatMap { $0 == 0 ? nil : V18AuxSample(ts: a.ts, auxByte82: $0) } }
        return o
    }

    private static func everyHalfMinute(_ g: [GravitySample]) -> [GravitySample] {
        var out: [GravitySample] = [], i = 0
        while i < g.count {
            let slot = g[i].ts / 30
            var j = i, x = 0.0, y = 0.0, z = 0.0, a = 0.0
            while j < g.count, g[j].ts / 30 == slot {
                x += g[j].x; y += g[j].y; z += g[j].z
                if j > i { a += abs(g[j].x - g[j - 1].x) + abs(g[j].y - g[j - 1].y) + abs(g[j].z - g[j - 1].z) }
                j += 1
            }
            let n = Double(j - i)
            out.append(GravitySample(ts: slot * 30, x: x / n, y: y / n, z: z / n, dynAccel: a / n))
            i = j
        }
        return out
    }
}
