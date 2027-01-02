import CoreBluetooth
import WhoopProtocol
import XCTest
@testable import Link

/// A band made of code. It keeps records until they are acknowledged, like a real one.
final class FakeBand {
    let family: DeviceFamily, at: Int
    var stored: [Int], perRound = 3, perPart = 40, clock: Int?, out: [[UInt8]] = [], heard: [UInt8] = [], silentAfter = Int.max, takesShort = true, step = 1, onlyEndAgain = false, ignoresRepeat = false, endsAfterStop = false, chatter = false
    /// The last thing each command carried, and the commands it turns down.
    var bodies: [UInt8: [UInt8]] = [:], refuses: Set<UInt8> = []
    private var offered = 0, left = 0, parts = 0, pending = 0, deaf = false, closing = false

    init(_ family: DeviceFamily, stored: [Int], clock: Int? = nil) { self.family = family; self.stored = stored; self.clock = clock; at = family == .whoop5 ? 8 : 4 }

    func wrap(_ type: UInt8, _ seq: UInt8, _ cmd: UInt8, _ body: [UInt8]) -> [UInt8] {
        family == .whoop5 ? puffinCommandFrame(cmd: cmd, seq: seq, payload: body, type: type) : frameFromPayload(body, type: type, seq: seq, cmd: cmd)
    }
    private func le(_ v: Int) -> [UInt8] { (0..<4).map { UInt8(truncatingIfNeeded: v >> (8 * $0)) } }

    func record(_ t: Int) -> [UInt8] {
        let hex = Array(family == .whoop5 ? Records.five : Records.four)
        var f = stride(from: 0, to: hex.count, by: 2).map { UInt8(String(hex[$0...$0 + 1]), radix: 16)! }
        let u = family == .whoop5 ? 15 : 11
        for (i, b) in le(t).enumerated() { f[u + i] = b }
        // A 5.0 numbers its records.
        if family == .whoop5 { for (i, b) in le(t * step).enumerated() { f[11 + i] = b } }
        let c = crc32(f, at, f.count - 4)
        for i in 0..<4 { f[f.count - 4 + i] = UInt8(truncatingIfNeeded: c >> (8 * UInt32(i))) }
        return f
    }
    private func meta(_ kind: UInt8, _ body: [UInt8] = []) -> [UInt8] { wrap(49, 0, kind, body) }

    func offer() {
        guard left > 0, !stored.isEmpty, parts < silentAfter else { if parts < silentAfter { out.append(meta(3, [UInt8](repeating: 0, count: 14))) }; return }
        left -= 1; parts += 1; offered = min(perPart, stored.count)
        // Some bands may not repeat the records of a part that is still waiting for its answer.
        if pending == 0 { out += stored.prefix(offered).map(record) }
        pending = 0
        if chatter { var f = wrap(40, 0, 0, [1, 2, 3, 4, 5, 6, 7, 8]); f[f.count - 1] ^= 0xFF; out.append(f) }
        out.append(meta(2, le(stored[offered - 1]) + [0, 0] + (family == .whoop5 ? [0, 0, 0, 0] : [0, 0, 0, 0]) + le(stored[offered - 1]) + [7, 7, 7, 7]))
    }

    func hear(_ f: [UInt8]) {
        if f == DeviceFamily.whoop5ClientHello { return }
        XCTAssertTrue(verifyFrame(f, family: family).ok)
        let seq = f[at + 1], cmd = f[at + 2], body = Array(f[(at + 3)...])
        heard.append(cmd)
        bodies[cmd] = body
        func say(_ b: [UInt8]) { out.append(wrap(family == .whoop5 ? 38 : 36, 9, cmd, [seq, refuses.contains(cmd) ? 0 : 1] + b)) }
        switch cmd {
        case 10:
            // Older firmware only takes the long form, and acknowledges both.
            if family == .whoop4, takesShort || f.count == 20 { clock = (0..<4).reduce(0) { $0 | Int(body[$1]) << (8 * $1) } }
            say([])
        case 11: if let clock { say(le(clock) + [0, 0]) }
        case 20: if ignoresRepeat { deaf = true }; if endsAfterStop { closing = true }; left = 0; if onlyEndAgain { pending = offered }; offered = 0; say([0])
        // One that says nothing the next time, and one whose end of the whole transfer comes late.
        case 22 where deaf: deaf = false
        case 22 where closing: closing = false; out.append(meta(1, [UInt8](repeating: 0, count: 14))); out.append(meta(3, [UInt8](repeating: 0, count: 14)))
        case 22: left = perRound; out.append(meta(1, [UInt8](repeating: 0, count: 14))); offer()
        case 23:
            XCTAssertEqual(Array(body[5..<9]), [7, 7, 7, 7])
            stored.removeFirst(offered); offered = 0; offer()
        case 26: say([0x4E, 0x03])
        case 34: if let a = stored.first, let b = stored.last { say([0] + le(a) + le(b)) }
        case 67: say([1, 0] + le(1_800_000_000) + [0, 0, 0, 0, 0])
        default: say([0])
        }
    }
}

final class SessionTests: XCTestCase {
    private var saved: [Streams] = [], syncs: [Sync] = [], now = 1_790_000_000.0, saveWorks = true, refused = false, names: [Bool] = [], traces: [Trace] = [], taps: [Int] = []

    /// Lets phone and band talk until both are done or the time is up.
    private func run(_ s: inout Session, _ b: FakeBand, _ first: [Act], until: Double) {
        var acts = first
        while true {
            var next: [Act] = []
            for a in acts {
                switch a {
                case let .write(f, confirmed): b.hear(f); if confirmed { next += s.written(ok: true, now: now) }
                case .subscribe: b.out = []; next += s.subscribed(now: now)
                case let .save(c):
                    // Not acknowledged before it is saved.
                    let n = b.stored.count
                    next += s.saved(c.number, ok: saveWorks, now: now)
                    XCTAssertEqual(b.stored.count, n)
                    if saveWorks { saved.append(c.streams) }
                    XCTAssertEqual(c.unread, [])
                case let .sync(x): syncs.append(x)
                case .refused: refused = true
                case let .trace(t): traces.append(t)
                case let .tap(t): taps.append(t)
                case let .named(ok): names.append(ok)
                case .pulse, .facts, .log: break
                }
            }
            if next.isEmpty, !b.out.isEmpty { next = s.received(b.out.removeFirst(), now: now); if next.isEmpty, !b.out.isEmpty { acts = []; continue } }
            if next.isEmpty, b.out.isEmpty {
                guard let w = s.wakeAt, w <= until else { now = until; return }
                now = max(now, w); next = s.tick(now: now)
                if next.isEmpty, (s.wakeAt ?? .infinity) <= now { return XCTFail("does not move on") }
            }
            acts = next
        }
    }
    private var hours: [Int] { saved.flatMap { $0.hr.map(\.ts) } }

    func testBothFamiliesHandOverEverythingOnceAndInOrder() {
        for family in DeviceFamily.allCases {
            saved = []; syncs = []; now = 1_790_000_000
            let all = Array(1_789_999_000..<1_789_999_990), b = FakeBand(family, stored: all, clock: 1_790_000_000)
            var s = Session(family: family)
            run(&s, b, s.start(now: now), until: now + 1_000)
            XCTAssertEqual(hours, all, "\(family)")
            XCTAssertEqual(b.stored, [])
            guard case .done = s.sync else { return XCTFail("\(s.sync)") }
            // Later the band is asked again for what is new.
            b.stored = Array(1_790_000_100..<1_790_000_800)
            run(&s, b, [], until: now + 1_000)
            XCTAssertEqual(hours.count, all.count + 700)
            if family == .whoop4 { XCTAssertEqual(s.facts.battery, 84.6) }
        }
    }

    func testABandWithAWrongClockIsSetAndItsOldRecordsAreMovedToTheRightTime() {
        // The band thinks it is 1971 and only takes the long form.
        let b = FakeBand(.whoop4, stored: [], clock: 40_000_000); b.takesShort = false
        var s = Session(family: .whoop4)
        run(&s, b, s.start(now: now), until: now + 60)
        XCTAssertEqual(b.clock.map { abs($0 - Int(now)) < 100 }, true)
        XCTAssertFalse(s.facts.clockWrong)
    }

    func testNothingIsAcknowledgedThatCouldNotBeSaved() {
        saveWorks = false
        let b = FakeBand(.whoop5, stored: Array(1_789_999_000..<1_789_999_100))
        var s = Session(family: .whoop5)
        run(&s, b, s.start(now: now), until: now + 100)
        XCTAssertEqual(b.stored.count, 100); XCTAssertFalse(b.heard.contains(23)); XCTAssertEqual(s.sync, .failed(.notSaved))
        saveWorks = true
        run(&s, b, [], until: now + 1_000)
        XCTAssertEqual(hours, Array(1_789_999_000..<1_789_999_100))
    }

    func testABandThatGoesSilentIsAskedAgain() {
        let b = FakeBand(.whoop4, stored: Array(1_789_990_000..<1_789_990_200), clock: 1_790_000_000); b.silentAfter = 2
        var s = Session(family: .whoop4)
        run(&s, b, s.start(now: now), until: now + 40)
        XCTAssertEqual(hours.count, 80)
        b.silentAfter = .max
        run(&s, b, [], until: now + 200)
        XCTAssertEqual(hours, Array(1_789_990_000..<1_789_990_200))
    }

    func testARefusalIsReportedAndAnAlarmReachesTheBand() {
        var s = Session(family: .whoop5)
        _ = s.start(now: now)
        XCTAssertTrue(s.written(ok: false, now: now).contains { if case .refused = $0 { true } else { false } })

        let b = FakeBand(.whoop4, stored: [], clock: 1_790_000_000)
        s = Session(family: .whoop4, alarm: .some(Date(timeIntervalSince1970: 1_800_000_000)))
        run(&s, b, s.start(now: now), until: now + 30)
        XCTAssertTrue(b.heard.contains(66)); XCTAssertEqual(s.facts.alarm, Date(timeIntervalSince1970: 1_800_000_000))
        run(&s, b, s.setAlarm(nil, now: now), until: now + 5)
        XCTAssertTrue(b.heard.contains(69)); XCTAssertNil(s.facts.alarm)
    }

    func testTheOwnBandIsRecognised() {
        func found(_ name: String, _ signal: Int, _ family: DeviceFamily = .whoop5, held: Bool = false) -> Band.Found { Band.Found(id: UUID(), name: name, family: family, signal: signal, isHeld: held) }
        XCTAssertEqual(found("WHOOP 5AM0123456", -60).model, "MG"); XCTAssertEqual(found("WHOOP 5AG0123456", -60).model, "5.0")
        XCTAssertEqual(found("WHOOP 4A0123456", -60, .whoop4).model, "4.0"); XCTAssertNil(found("Kim's band", -60).model)
        let near = found("WHOOP 5AG0123456", -45), far = found("WHOOP 4A0123456", -80, .whoop4), close = found("WHOOP 4A0999999", -50, .whoop4)
        XCTAssertNil(Band.obvious([])); XCTAssertEqual(Band.obvious([far]), far); XCTAssertEqual(Band.obvious([far, near]), near)
        // Two next to each other, or one that the WHOOP app still holds: only the person can know.
        XCTAssertNil(Band.obvious([near, close])); XCTAssertNil(Band.obvious([found("WHOOP", 0, held: true)])); XCTAssertNil(Band.obvious([far, found("WHOOP", 0, held: true)]))
    }

    func testOnlyHarmlessCommandsExist() {
        // Erasing, power off, firmware and configuration, by their numbers. 123 only says which wrist a recording of the heart is made on.
        let never: Set<UInt8> = [25, 32, 36, 37, 38, 99, 119, 120, 142, 143, 144]
        XCTAssertTrue(Command.allCases.allSatisfy { !never.contains($0.rawValue) })
    }

    func testRestartingAndRenamingOnlyGoWhereTheyWork() {
        for family in [DeviceFamily.whoop4, .whoop5] {
            let b = FakeBand(family, stored: [])
            var s = Session(family: family)
            XCTAssertTrue(s.restart(now: now).isEmpty); XCTAssertTrue(s.rename("Kim", now: now).isEmpty)
            run(&s, b, s.start(now: now), until: now + 30)
            // Never by itself.
            XCTAssertTrue(Set(b.heard).isDisjoint(with: [29, 77, 122, 140]))
            run(&s, b, s.restart(now: now) + s.rename("Kim", now: now), until: now + 5)
            XCTAssertEqual(b.heard.contains(29), family == .whoop5); XCTAssertEqual(b.heard.contains(77), family == .whoop4); XCTAssertEqual(b.heard.contains(140), family == .whoop5)
        }
        var s = Session(family: .whoop4)
        run(&s, FakeBand(.whoop4, stored: []), s.start(now: now), until: now + 30)
        guard case let .write(f, true)? = s.rename("Kim", now: now).first else { return XCTFail() }
        XCTAssertEqual(Array(f[6..<13]), [77, 0, 0] + Array("Kim".utf8) + [0])
    }

    func testALaterBandSaysWhetherItTookTheName() {
        for refuses in [false, true] {
            let b = FakeBand(.whoop5, stored: [])
            if refuses { b.refuses = [140] }
            var s = Session(family: .whoop5); names = []
            run(&s, b, s.start(now: now), until: now + 30)
            run(&s, b, s.rename("Kim's band at home", now: now), until: now + 5)
            XCTAssertEqual(names, [!refuses])
            // At most 15 bytes, and how many comes first.
            let name = Array("Kim's band at h".utf8)
            XCTAssertEqual(Array(b.bodies[140]!.prefix(17)), [1, 15] + name)
        }
    }

    func testAnAlarmFeelsAsWishedAndABuzzCanBeStopped() {
        for family in [DeviceFamily.whoop4, .whoop5] {
            let b = FakeBand(family, stored: [], clock: 1_790_000_000)
            var s = Session(family: family)
            XCTAssertTrue(s.stopBuzz(now: now).isEmpty)
            run(&s, b, s.start(now: now), until: now + 30)
            run(&s, b, s.setAlarm(Date(timeIntervalSince1970: now + 9_000), Wake(feel: .gentle, seconds: 500), now: now), until: now + 5)
            let body = b.bodies[66]!
            if family == .whoop5 {
                XCTAssertEqual(Array(body[8..<20]), WakeFeel.gentle.effects + [0, 0, 7, 120])
                run(&s, b, s.buzz(like: .strong, now: now), until: now + 5)
                XCTAssertEqual(Array(b.bodies[19]!.prefix(12)), [1] + WakeFeel.strong.effects + [0, 0, 2])
            } else { XCTAssertEqual(Array(body[5..<9]), [0, 0, 0, 0]) }
            run(&s, b, s.stopBuzz(now: now), until: now + 5)
            XCTAssertEqual(b.bodies[122]!.first, family == .whoop5 ? 1 : 0)
            // Stopping a buzz never takes the alarm away.
            XCTAssertFalse(b.heard.contains(69))
        }
        // What the band accepts: no effect above 251.
        XCTAssertTrue(WakeFeel.allCases.allSatisfy { $0.effects.count == 8 && $0.effects.allSatisfy { $0 <= 251 } })
        XCTAssertEqual(AlarmPayload.setAlarmRev4(wakeEpochMs: 1_700_000_000_123).suffix(12), [47, 152, 0, 0, 0, 0, 0, 0, 0, 0, 7, 30])
    }

    func testANameFitsAndTheBandStaysTheSame() {
        XCTAssertEqual(Band.clean("  Kim\n "), "Kim"); XCTAssertEqual(Band.clean(" \n"), "")
        XCTAssertEqual(Band.clean(String(repeating: "é", count: 20)).utf8.count, 24)
        XCTAssertEqual(Band.clean(String(repeating: "a", count: 22) + "👩‍👧"), String(repeating: "a", count: 22))
        let store = UserDefaults(suiteName: "names")!, id = UUID()
        defer { store.removePersistentDomain(forName: "names") }
        XCTAssertNil(Band.known(id, in: store)); Band.remember("4A0123456", for: id, in: store); XCTAssertEqual(Band.known(id, in: store), "4A0123456")
    }

    /// What an MG sends while it records: the header, and four samples.
    private func packet(_ b: FakeBand, _ n: Int, progress: Int, touched: Bool = true, result: UInt8 = 0) -> [UInt8] {
        var body: [UInt8] = [UInt8(n), 0, 0, 0] + [UInt8](repeating: 0, count: 6) + [3, touched ? touch : 0, result, progress == 100 ? 2 : 1, UInt8(progress), 0, 62, 61, 0, 0, 0, 4, 0]
        for v in [n, -n, 400, -400] { let u = UInt16(bitPattern: Int16(v)); body += [UInt8(u & 255), UInt8(u >> 8)] }
        return b.wrap(43, revision, 0, body)
    }
    private let touch: UInt8 = 10, revision: UInt8 = 17

    func testAnMGRecordsTheHeartAndIsAlwaysToldToStop() {
        let b = FakeBand(.whoop5, stored: [])
        var s = Session(family: .whoop5)
        run(&s, b, s.start(now: now), until: now + 30)
        b.heard = []
        run(&s, b, s.startTrace(leftWrist: true, now: now), until: now + 1)
        XCTAssertEqual(b.heard, [123, 139, 125, 20, 124]); XCTAssertEqual(traces, [.preparing, .waiting]); XCTAssertEqual(s.facts.isTracing, true)
        b.heard = []; traces = []
        b.out = [packet(b, 1, progress: 0, touched: false), packet(b, 2, progress: 10), packet(b, 3, progress: 60), packet(b, 4, progress: 100, result: 1)]
        run(&s, b, [], until: now + 1)
        XCTAssertEqual(traces.count, 3); XCTAssertEqual(traces.last, .done("sinusRhythm", pulse: 62, samples: [2, -2, 400, -400, 3, -3, 400, -400, 4, -4, 400, -400]))
        XCTAssertEqual(b.heard, [124, 125, 139]); XCTAssertNil(s.facts.isTracing)
        // The history goes on afterwards.
        run(&s, b, [], until: now + 10)
        XCTAssertTrue(b.heard.contains(22))

        // Nobody touches it.
        b.heard = []; traces = []
        run(&s, b, s.startTrace(leftWrist: false, now: now), until: now + 80)
        XCTAssertEqual(traces.last, .failed(.noTouch)); XCTAssertEqual(b.heard.filter { [124, 125, 139].contains($0) }.suffix(3), [124, 125, 139])
        // Broken off by the person.
        traces = []
        run(&s, b, s.startTrace(leftWrist: false, now: now), until: now + 1)
        run(&s, b, s.stopTrace(now: now), until: now + 1)
        XCTAssertEqual(traces, [.preparing, .waiting, .failed(.stopped)])
        // The connection was lost meanwhile: the next one ends it.
        var facts = Facts(); facts.isTracing = true
        b.heard = []; s = Session(family: .whoop5, facts: facts)
        run(&s, b, s.start(now: now), until: now + 1)
        XCTAssertTrue(b.heard.contains(139)); XCTAssertNil(s.facts.isTracing)
    }

    func testTheTimesBetweenBeatsAreRead() {
        XCTAssertEqual(Band.beats([0x10, 60, 0xE8, 0x03, 0x00, 0x04], .whoop5), [1_000, 1_024])
        XCTAssertEqual(Band.beats([0x19, 60, 0, 1, 1, 0x00, 0x04], .whoop4), [1_000]); XCTAssertEqual(Band.beats([0x00, 60], .whoop4), [])
    }

    func testTheStandardPulseIsRead() {
        XCTAssertEqual(Band.pulse([0x00, 61]), 61); XCTAssertEqual(Band.pulse([0x01, 0x2C, 0x00]), 44); XCTAssertNil(Band.pulse([0x00, 0])); XCTAssertNil(Band.pulse([]))
    }

    /// The band tells by itself how full the pack is, and when it was taken off.
    func testTheBatteryPack() {
        var s = Session(family: .whoop5)
        _ = s.start(now: 0); _ = s.written(ok: true, now: 1); _ = s.subscribed(now: 2)
        let hex = Array("f5481c000100005e005301574242354150303030303030310000003902010c00")
        let record = stride(from: 0, to: hex.count, by: 2).map { UInt8(String(hex[$0...$0 + 1]), radix: 16)! }, now = 1_790_000_000
        func event(_ n: UInt8, at: Int, _ body: [UInt8]) -> [UInt8] { puffinCommandFrame(cmd: n, seq: 0, payload: [0] + (0..<4).map { UInt8(truncatingIfNeeded: at >> (8 * $0)) } + body, type: 48) }
        func pack(_ f: [UInt8]) -> Double?? { s.received(f, now: Double(now)).compactMap { if case let .facts(x) = $0 { x.pack } else { nil } }.last }
        XCTAssertNil(pack(event(109, at: now - 9_000, record)) ?? nil, "old news from the history")
        XCTAssertEqual((pack(event(109, at: now, record)) ?? nil) ?? 0, 56.9, accuracy: 0.001)
        XCTAssertEqual(pack(event(22, at: now, [0, 0, 0, 0])), .some(.none))
    }

    /// Asking less often only moves the next round, and a shorter wish takes effect at once.
    func testRhythm() {
        var s = Session(family: .whoop5, rhythm: 3_600)
        _ = s.start(now: 0); _ = s.written(ok: true, now: 1); _ = s.subscribed(now: 2)
        XCTAssertEqual(s.rhythm, 3_600)
        _ = s.setRhythm(60, now: 3); XCTAssertEqual(s.rhythm, 300)
        XCTAssertLessThan(s.wakeAt ?? .infinity, 303)
    }

    /// How often the band was asked for history.
    private func asks(_ b: FakeBand) -> Int { b.heard.filter { $0 == 22 }.count }

    func testComingBackIntoReachWaitsUntilHistoryIsDue() {
        for family in DeviceFamily.allCases {
            now = 1_790_000_000
            let b = FakeBand(family, stored: Array(1_789_999_000..<1_789_999_100), clock: 1_790_000_000)
            // Ten minutes after the last transfer, with half an hour between two.
            var s = Session(family: family, rhythm: 1_800, synced: now - 600)
            run(&s, b, s.start(now: now), until: now + 1_100); XCTAssertEqual(asks(b), 0, "\(family)")
            run(&s, b, [], until: now + 200); XCTAssertGreaterThan(asks(b), 0, "\(family)"); XCTAssertEqual(b.stored, [])
        }
        func soon(_ make: () -> Session) -> Int {
            now = 1_790_000_000
            let b = FakeBand(.whoop5, stored: Array(1_789_999_000..<1_789_999_100), clock: 1_790_000_000)
            var s = make(); run(&s, b, s.start(now: now), until: now + 30); return asks(b)
        }
        // Long ago, never, a clock that was set back, and a wish from before the connection: all right away.
        XCTAssertGreaterThan(soon { Session(family: .whoop5, rhythm: 1_800, synced: now - 2_000) }, 0)
        XCTAssertGreaterThan(soon { Session(family: .whoop5, rhythm: 1_800) }, 0)
        XCTAssertGreaterThan(soon { Session(family: .whoop5, rhythm: 1_800, synced: 1_790_050_000) }, 0)
        XCTAssertGreaterThan(soon { Session(family: .whoop5, rhythm: 1_800, synced: 1_789_999_900, isWanted: true) }, 0)
        XCTAssertGreaterThan(soon { var s = Session(family: .whoop5, rhythm: 1_800, synced: 1_789_999_900); _ = s.syncNow(now: 1_790_000_000); return s }, 0)
    }

    func testALongerRhythmAlsoMovesWhatWasPlanned() {
        let b = FakeBand(.whoop5, stored: [], clock: 1_790_000_000)
        var s = Session(family: .whoop5, rhythm: 900)
        run(&s, b, s.start(now: now), until: now + 60)
        let first = asks(b)
        run(&s, b, s.setRhythm(3_600, now: now), until: now + 3_000); XCTAssertEqual(asks(b), first)
        run(&s, b, [], until: now + 700); XCTAssertGreaterThan(asks(b), first)
    }

    func testAnAlarmWaitsForTheHistoryButNotForLong() {
        let b = FakeBand(.whoop5, stored: Array(1_789_999_000..<1_789_999_990), clock: 1_790_000_000)
        b.silentAfter = 1
        var s = Session(family: .whoop5)
        run(&s, b, s.start(now: now), until: now + 5)
        guard case .running = s.sync else { return XCTFail("\(s.sync)") }
        func isAlarm(_ a: Act) -> Bool { if case let .write(f, _) = a { f.count > 10 && f[10] == Command.setAlarm.rawValue } else { false } }
        XCTAssertFalse(s.setAlarm(Date(timeIntervalSince1970: now + 9_000), now: now).contains(where: isAlarm))
        XCTAssertFalse(s.tick(now: now + 20).contains(where: isAlarm))
        XCTAssertTrue(s.tick(now: now + 61).contains(where: isAlarm))
        // Without a transfer it goes out at once.
        var free = Session(family: .whoop5, synced: 1_789_999_990)
        run(&free, FakeBand(.whoop5, stored: [], clock: 1_790_000_000), free.start(now: now), until: now + 1)
        XCTAssertTrue(free.setAlarm(Date(timeIntervalSince1970: now + 9_000), now: now).contains(where: isAlarm))
    }

    func testSilenceIsNamedOnceAndNotAtNight() {
        var c = Calendar(identifier: .gregorian); c.timeZone = TimeZone(identifier: "UTC")!
        func at(_ h: Double) -> Date { Date(timeIntervalSince1970: 1_790_035_200 + h * 3_600) }
        let zero = c.component(.hour, from: at(0)), noon = Double(12 - zero)
        func tells(_ gap: Double, told: Date? = nil, hour: Double = 0) -> Bool { let n = at(noon + hour); return Silence.isWorthTelling(since: n.addingTimeInterval(-gap * 3_600), told: told, now: n, calendar: c) }
        XCTAssertFalse(tells(11.9)); XCTAssertTrue(tells(12)); XCTAssertFalse(tells(20, hour: 11)); XCTAssertFalse(tells(20, hour: -6))
        XCTAssertFalse(tells(20, told: at(noon - 20))); XCTAssertTrue(tells(20, told: at(noon - 90)))
        // Planned ahead: twelve hours later, or at eight in the morning when that is at night.
        for (last, due) in [(-2.0, 10.0), (9, 21), (10, 32), (15, 32), (20, 32)] { XCTAssertEqual(Silence.due(after: at(noon - 12 + last), calendar: c), at(noon - 12 + due), "\(last)") }
    }

    func testEventsDoNotKeepAStuckTransferOpen() {
        let b = FakeBand(.whoop4, stored: Array(1_789_999_000..<1_789_999_100), clock: 1_790_000_000)
        b.silentAfter = 0
        var s = Session(family: .whoop4)
        run(&s, b, s.start(now: now), until: now + 5)
        guard case .running = s.sync else { return XCTFail("\(s.sync)") }
        for _ in 0..<6 { now += 15; _ = s.received(b.wrap(48, 0, 3, [0, 0, 0, 0, 0, 0, 0, 0]), now: now); _ = s.tick(now: now) }
        XCTAssertEqual(s.sync, .failed(.silent))
        // And the next try works again.
        b.silentAfter = .max
        run(&s, b, s.syncNow(now: now), until: now + 30); XCTAssertEqual(b.stored, [])
    }

    func testAPulseThatWasCutOffIsNotTaken() {
        XCTAssertNil(Band.pulse([0x08, 72])); XCTAssertNil(Band.pulse([0x01, 72])); XCTAssertNil(Band.pulse([0x10, 72, 0, 4, 255]))
        XCTAssertEqual(Band.beats([0x10, 72, 0, 4, 255], .whoop5), [])
        XCTAssertEqual(Band.pulse([0x08, 72, 1, 0]), 72); XCTAssertEqual(Band.pulse([0x10, 72]), 72); XCTAssertEqual(Band.pulse([0x10, 72, 0, 4]), 72)
    }
}

final class IdleTests: XCTestCase {
    func testWithoutBluetoothNothingIsSearchedFor() {
        XCTAssertEqual(Band.idle(.poweredOff), .off); XCTAssertEqual(Band.idle(.unsupported), .off); XCTAssertEqual(Band.idle(.unauthorized), .denied)
        XCTAssertEqual(Band.idle(.poweredOn), .none); XCTAssertEqual(Band.idle(.unknown), .none)
    }
}
