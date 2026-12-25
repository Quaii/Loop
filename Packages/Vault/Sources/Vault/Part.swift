import Foundation
import WhoopProtocol

/// One kind of measurement. Each is packed and checked on its own, so damage to one leaves the others readable.
/// The numbers are written to disk: never change one, only add.
public enum Part: UInt8, CaseIterable, Sendable {
    case heart = 1, beats, motion, skin, oxygen, breath, steps, bandSleep, opticalHeart
    case events, battery, extra5, extra4, ecg


    public static let all = Set(Part.allCases)
}

/// Motion is kept in the sensor's own steps. Coarser ones save a fifth of the space, but shift sleep stages.
private let motionGrid = 16_384.0

/// Writes columns: all times, then all values of one field, then the next. Neighbouring values are alike, so
/// storing differences leaves mostly tiny numbers for the packer.
private struct Columns {
    var w = ByteWriter()

    init(times: [Int]) {
        w.varint(UInt64(times.count))
        ints(times)
    }

    mutating func ints(_ v: [Int]) {
        var last = 0
        for x in v { w.signed(x &- last); last = x }
    }

    mutating func maybe(_ v: [Int?]) {
        var last = 0
        for x in v {
            guard let x else { w.varint(0); continue }
            w.varint(zigzag(x &- last) &+ 1); last = x
        }
    }
}

private struct Rows {
    var r: ByteReader
    let times: [Int]

    init(_ d: Data) throws {
        r = ByteReader(d)
        let n = try r.count()
        times = try Rows.ints(&r, n)
    }

    private static func ints(_ r: inout ByteReader, _ n: Int) throws -> [Int] {
        var out: [Int] = []; out.reserveCapacity(n)
        var last = 0
        for _ in 0..<n { last = last &+ (try r.signed()); out.append(last) }
        return out
    }

    mutating func ints() throws -> [Int] { try Rows.ints(&r, times.count) }

    mutating func maybe() throws -> [Int?] {
        var out: [Int?] = []; out.reserveCapacity(times.count)
        var last = 0
        for _ in times {
            let v = try r.varint()
            if v == 0 { out.append(nil) } else { last = last &+ unzigzag(v - 1); out.append(last) }
        }
        return out
    }
}

private func grid(_ v: Double, _ g: Double) -> Int { v.isFinite && abs(v) < 1e9 ? Int((v * g).rounded()) : 0 }

extension Part {
    /// How many rows of this kind `s` holds.
    func count(in s: Streams) -> Int {
        switch self {
        case .heart: s.hr.count
        case .beats: s.rr.count
        case .motion: s.gravity.count
        case .skin: s.skinTemp.count
        case .oxygen: s.spo2.count
        case .breath: s.resp.count
        case .steps: s.steps.count
        case .bandSleep: s.sleepState.count
        case .opticalHeart: s.ppgHr.count
        case .events: s.events.count
        case .battery: s.battery.count
        case .extra5: s.v18Aux.count
        case .extra4: s.whoop4Aux.count
        case .ecg: s.ecgWaveform.count
        }
    }

    func write(_ s: Streams) throws -> Data {
        switch self {
        case .heart:
            var c = Columns(times: s.hr.map(\.ts)); c.ints(s.hr.map(\.bpm)); return c.w.data
        case .beats:
            var c = Columns(times: s.rr.map(\.ts))
            c.ints(s.rr.map(\.rrMs))
            c.maybe(s.rr.map { $0.srcChannel?.rawValue })
            c.maybe(s.rr.map { $0.transport?.rawValue })
            return c.w.data
        case .motion:
            var c = Columns(times: s.gravity.map(\.ts))
            c.ints(s.gravity.map { grid($0.x, motionGrid) })
            c.ints(s.gravity.map { grid($0.y, motionGrid) })
            c.ints(s.gravity.map { grid($0.z, motionGrid) })
            c.maybe(s.gravity.map { $0.dynAccel.map { grid($0, motionGrid) } })
            return c.w.data
        case .skin:
            var c = Columns(times: s.skinTemp.map(\.ts))
            c.ints(s.skinTemp.map(\.raw)); c.maybe(s.skinTemp.map(\.aux1Raw)); c.maybe(s.skinTemp.map(\.aux2Raw))
            return c.w.data
        case .oxygen:
            var c = Columns(times: s.spo2.map(\.ts)); c.ints(s.spo2.map(\.red)); c.ints(s.spo2.map(\.ir)); return c.w.data
        case .breath:
            var c = Columns(times: s.resp.map(\.ts)); c.ints(s.resp.map(\.raw)); return c.w.data
        case .steps:
            var c = Columns(times: s.steps.map(\.ts))
            c.ints(s.steps.map(\.counter)); c.maybe(s.steps.map(\.activityClass)); return c.w.data
        case .bandSleep:
            var c = Columns(times: s.sleepState.map(\.ts))
            c.ints(s.sleepState.map(\.state)); c.maybe(s.sleepState.map(\.rawByte)); return c.w.data
        case .opticalHeart:
            var c = Columns(times: s.ppgHr.map(\.ts))
            c.ints(s.ppgHr.map(\.bpm)); c.ints(s.ppgHr.map { grid($0.conf, 1000) }); return c.w.data
        case .battery:
            var c = Columns(times: s.battery.map(\.ts))
            c.maybe(s.battery.map { $0.soc.map { grid($0, 10) } }); c.maybe(s.battery.map(\.mv))
            c.maybe(s.battery.map { $0.charging.map { $0 ? 1 : 0 } }); return c.w.data
        case .extra5:
            var c = Columns(times: s.v18Aux.map(\.ts))
            let rows = s.v18Aux.map(\.slotValues)
            let width = rows.first?.count ?? 0
            c.w.varint(UInt64(width))
            for i in 0..<width { c.maybe(rows.map { $0[i] }) }
            return c.w.data
        case .extra4:
            var c = Columns(times: s.whoop4Aux.map(\.ts))
            c.maybe(s.whoop4Aux.map(\.beatConfidence))
            c.maybe(s.whoop4Aux.map { $0.motionIntensity.map { grid($0, 10_000) } })
            c.maybe(s.whoop4Aux.map(\.coarseTemp)); c.maybe(s.whoop4Aux.map(\.byte86))
            return c.w.data
        // Rare, and with fields of their own: kept as they are.
        case .events: return try JSONEncoder().encode(s.events)
        case .ecg: return try JSONEncoder().encode(s.ecgWaveform)
        }
    }

    /// Reads one part back. Throws `Damaged` when the bytes make no sense.
    func read(_ d: Data) throws -> Streams {
        var s = Streams()
        switch self {
        case .events: s.events = try json(d); return s
        case .ecg: s.ecgWaveform = try json(d); return s
        default: break
        }
        var r = try Rows(d)
        let t = r.times
        switch self {
        case .heart:
            let v = try r.ints(); s.hr = t.indices.map { HRSample(ts: t[$0], bpm: v[$0]) }
        case .beats:
            let v = try r.ints(), c = try r.maybe(), p = try r.maybe()
            s.rr = t.indices.map {
                RRInterval(ts: t[$0], rrMs: v[$0], srcChannel: c[$0].flatMap(RRSourceChannel.init(rawValue:)),
                           transport: p[$0].flatMap(RRTransport.init(rawValue:)))
            }
        case .motion:
            let x = try r.ints(), y = try r.ints(), z = try r.ints(), a = try r.maybe()
            s.gravity = t.indices.map {
                GravitySample(ts: t[$0], x: Double(x[$0]) / motionGrid, y: Double(y[$0]) / motionGrid,
                              z: Double(z[$0]) / motionGrid, dynAccel: a[$0].map { Double($0) / motionGrid })
            }
        case .skin:
            let v = try r.ints(), a = try r.maybe(), b = try r.maybe()
            s.skinTemp = t.indices.map { SkinTempSample(ts: t[$0], raw: v[$0], aux1Raw: a[$0], aux2Raw: b[$0]) }
        case .oxygen:
            let a = try r.ints(), b = try r.ints()
            s.spo2 = t.indices.map { SpO2Sample(ts: t[$0], red: a[$0], ir: b[$0]) }
        case .breath:
            let v = try r.ints(); s.resp = t.indices.map { RespSample(ts: t[$0], raw: v[$0]) }
        case .steps:
            let v = try r.ints(), a = try r.maybe()
            s.steps = t.indices.map { StepSample(ts: t[$0], counter: v[$0], activityClass: a[$0]) }
        case .bandSleep:
            let v = try r.ints(), b = try r.maybe()
            s.sleepState = t.indices.map { SleepStateSample(ts: t[$0], state: v[$0], rawByte: b[$0]) }
        case .opticalHeart:
            let v = try r.ints(), c = try r.ints()
            s.ppgHr = t.indices.map { PpgHrSample(ts: t[$0], bpm: v[$0], conf: Double(c[$0]) / 1000) }
        case .battery:
            let a = try r.maybe(), m = try r.maybe(), c = try r.maybe()
            s.battery = t.indices.map {
                BatterySample(ts: t[$0], soc: a[$0].map { Double($0) / 10 }, mv: m[$0], charging: c[$0].map { $0 == 1 })
            }
        case .extra5:
            let width = Int(try r.r.varint())
            guard width <= 64 else { throw Damaged("too many fields") }
            var cols: [[Int?]] = []
            for _ in 0..<width { cols.append(try r.maybe()) }
            s.v18Aux = t.indices.map { i in V18AuxSample(ts: t[i], slotValues: cols.map { $0[i] }) }
        case .extra4:
            let a = try r.maybe(), m = try r.maybe(), c = try r.maybe(), b = try r.maybe()
            s.whoop4Aux = t.indices.map {
                Whoop4AuxSample(ts: t[$0], beatConfidence: a[$0], motionIntensity: m[$0].map { Double($0) / 10_000 },
                                coarseTemp: c[$0], byte86: b[$0])
            }
        case .events, .ecg: break
        }
        guard r.r.atEnd else { throw Damaged("more bytes than rows") }
        return s
    }

    private func json<T: Decodable>(_ d: Data) throws -> T {
        do { return try JSONDecoder().decode(T.self, from: d) } catch { throw Damaged("not readable") }
    }
}
