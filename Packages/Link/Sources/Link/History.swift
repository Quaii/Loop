import Foundation
import WhoopProtocol

/// The clock of a band whose battery ran out begins at zero again. What the band recorded until it was next set has dates from 1970, and the
/// distance measured right before setting it gives those records their real time back.
///
/// The idea of measuring it first and placing the records by their order is OpenHoop's (`clockRestart.ts`, Apache License 2.0).
public struct ClockRestart: Equatable, Codable, Sendable {
    /// How far the band was ahead of the phone, in seconds. Always far below zero.
    public var ahead: Int
    /// What the band's clock said at that moment, and what the phone's did. No record from before it was set has a later date.
    public var band: Int, at: Int

    /// The known restarts with one more, if the time the band tells is from after one.
    static func adding(_ own: Int, now: Int, to old: [ClockRestart]) -> [ClockRestart] {
        guard own > 0, own < MIN_PLAUSIBLE_UNIX, now >= MIN_PLAUSIBLE_UNIX else { return old }
        // It could not be set and still runs: the same restart, only later.
        if let l = old.last, own >= l.band, abs(own - now - l.ahead) <= 120 { return old.dropLast() + [ClockRestart(ahead: l.ahead, band: own, at: now)] }
        return (old + [ClockRestart(ahead: own - now, band: own, at: now)]).suffix(4)
    }

    /// When something the band dated itself really was. Records come in the order they were made, so one that follows a right date is from a later restart.
    static func time(_ own: Int, in all: [ClockRestart], after dated: Int?, now: Int) -> Int? {
        guard own > 0, let r = all.first(where: { own <= $0.band && $0.at > dated ?? 0 }) else { return nil }
        let t = own - r.ahead
        return t <= now && t > dated ?? 0 ? t : nil
    }
}

/// What the records of a transfer say about each other.
enum History {
    static func isRecord(_ f: [UInt8], _ family: DeviceFamily) -> Bool { let at = family == .whoop5 ? 8 : 4; return f.count > at && f[at] == 47 }
    static func whole(_ f: [[UInt8]], _ family: DeviceFamily) -> [[UInt8]] { f.filter { verifyFrame($0, family: family).ok } }

    /// A 5.0 numbers its records, whatever they hold. Where a 4.0 does that isn't known.
    static func number(_ f: [UInt8], _ family: DeviceFamily) -> Int? {
        guard family == .whoop5, isRecord(f, family), f.count >= 19 else { return nil }
        return (0..<4).reduce(0) { $0 | Int(f[11 + $1]) << (8 * $1) }
    }
    static func numbers(_ f: [[UInt8]], _ family: DeviceFamily) -> [Int] { f.compactMap { number($0, family) } }

    /// Two tries of the same part as one, each message once and in the band's order.
    static func joined(_ old: [[UInt8]], _ new: [[UInt8]], _ family: DeviceFamily) -> [[UInt8]] {
        guard !old.isEmpty else { return new }
        let there = Set(new), extra = old.filter { !there.contains($0) }
        guard !extra.isEmpty else { return new }
        let all = extra + new, records = all.filter { number($0, family) != nil }
        return all.filter { number($0, family) == nil } + records.enumerated().sorted { (number($0.element, family)!, $0.offset) < (number($1.element, family)!, $1.offset) }.map(\.element)
    }

    /// How many numbers were left out. A larger step means that the band counts from somewhere else now.
    static func missing(_ f: [[UInt8]], after: Int?, _ family: DeviceFamily) -> Int {
        var last = after, n = 0
        for i in numbers(f, family) {
            if let l = last, i > l + 1, i - l <= 3_600 { n += i - l - 1 }
            last = i
        }
        return n
    }

    static func date(_ p: ParsedFrame) -> (String, Int)? {
        switch p.typeName {
        case "HISTORICAL_DATA": p.parsed["unix"]?.intValue.map { ("unix", $0) }
        case "EVENT": p.parsed["event_timestamp"]?.intValue.map { ("event_timestamp", $0) }
        default: nil
        }
    }
}

extension ParsedFrame {
    func dated(_ key: String, _ t: Int) -> ParsedFrame {
        var all = parsed; all[key] = .int(t)
        return ParsedFrame(ok: ok, typeName: typeName, seq: seq, cmdName: cmdName, crcOK: crcOK, lenBytes: lenBytes, rawHex: rawHex, fields: fields, parsed: all, rejectReason: rejectReason)
    }
}
