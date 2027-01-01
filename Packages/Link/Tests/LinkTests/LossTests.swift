import WhoopProtocol
import XCTest
@testable import Link

/// The band erases what is acknowledged. So nothing may be, that didn't arrive whole or has no believable date and isn't kept either.
final class LossTests: XCTestCase {
    private var now = 1_790_000_000.0, chunks: [Chunk] = [], syncs: [Sync] = []
    private var hours: [Int] { chunks.flatMap { $0.streams.hr.map(\.ts) } }
    private var unread: Int { chunks.reduce(0) { $0 + $1.unread.count } }

    /// Like `run` in the other tests, but everything goes through the real reassembler, and `spoil` may change or drop a message on its way.
    private func run(_ s: inout Session, _ b: FakeBand, _ first: [Act], until: Double, spoil: (Int, [UInt8]) -> [UInt8] = { $1 }) {
        let r = Reassembler(family: b.family)
        var acts = first, n = 0
        while true {
            var next: [Act] = []
            for a in acts {
                switch a {
                case let .write(f, c): b.hear(f); if c { next += s.written(ok: true, now: now) }
                case .subscribe: b.out = []; next += s.subscribed(now: now)
                case let .save(c): chunks.append(c); next += s.saved(c.number, ok: true, now: now)
                case let .sync(x): syncs.append(x)
                default: break
                }
            }
            while next.isEmpty, !b.out.isEmpty {
                var f = b.out.removeFirst()
                if f[b.at] == 47 { n += 1; f = spoil(n, f) }
                let drops = r.headerChecksumDrops + r.belowMinimumLengthDrops, all = r.feed(f)
                if r.headerChecksumDrops + r.belowMinimumLengthDrops > drops { s.skipped() }
                for x in all { next += s.received(x, now: now) }
            }
            if next.isEmpty {
                guard let w = s.wakeAt, w <= until else { now = until; return }
                now = max(now + 0.01, w); next = s.tick(now: now)
            }
            acts = next
        }
    }
    private func start(_ b: FakeBand, _ facts: Facts = Facts()) -> (Session, [Act]) {
        chunks = []; syncs = []; now = 1_790_000_000
        var s = Session(family: b.family, facts: facts); let a = s.start(now: now); return (s, a)
    }

    func testARecordThatComesBrokenIsAskedForAgain() {
        let all = Array(1_789_999_000..<1_789_999_300)
        let ways: [(String, ([UInt8]) -> [UInt8])] = [("content", { var f = $0; f[40] ^= 0xFF; return f }), ("length", { var f = $0; f[2] ^= 1; return f })]
        for family in DeviceFamily.allCases {
            for (name, way) in ways {
                for which in [1, 40, 41, 77] {
                    let b = FakeBand(family, stored: all, clock: 1_790_000_000); var (s, a) = start(b)
                    run(&s, b, a, until: now + 200) { $0 == which ? way($1) : $1 }
                    XCTAssertEqual(Set(hours), Set(all), "\(family) \(name) \(which)"); XCTAssertEqual(b.stored, [])
                    guard case .done = s.sync else { return XCTFail("\(family) \(name) \(which) \(s.sync)") }
                }
            }
        }
    }

    /// Whatever the band does and however bad the connection is, all of it is through in about the time it takes without any trouble.
    func testNothingEverHoldsUpTheSync() {
        let all = Array(1_789_999_000..<1_790_000_000 - 200)
        for family in DeviceFamily.allCases {
            for way in 0..<4 {
                let b = FakeBand(family, stored: all, clock: 1_790_000_000); b.step = [3, 7, 1, 1][way]; b.ignoresRepeat = way == 2; b.endsAfterStop = way == 3
                var (s, a) = start(b), other = 0
                let from = now
                run(&s, b, a, until: now + 400) { n, f in
                    if way == 0 { return f }
                    other += 1
                    return n % 10 == 0 ? { var f = f; f[40] ^= UInt8(1 + other % 200); return f }() : f
                }
                XCTAssertEqual(b.stored, [], "\(family) \(way)")
                XCTAssertLessThanOrEqual(b.heard.filter { $0 == 20 }.count, 2)
                XCTAssertGreaterThanOrEqual(Set(hours).count, all.count * 9 / 10 - 5); XCTAssertGreaterThanOrEqual(Set(hours).count + unread, all.count)
                XCTAssertFalse(syncs.contains(.failed(.silent)) && way < 2, "\(family) \(way)")
                _ = from
            }
        }
    }

    func testUnreadableMessagesThatAreNoHistoryChangeNothing() {
        for family in DeviceFamily.allCases {
            let all = Array(1_789_999_000..<1_789_999_300), b = FakeBand(family, stored: all, clock: 1_790_000_000); var (s, a) = start(b)
            b.chatter = true
            run(&s, b, a, until: now + 200)
            XCTAssertEqual(hours.count, 300); XCTAssertFalse(b.heard.contains(20), "\(family)")
        }
    }

    func testALargePartIsCheckedQuickly() {
        let all = Array(1_789_980_000..<1_789_990_000), b = FakeBand(.whoop5, stored: all); b.perPart = 10_000
        var (s, a) = start(b); let began = Date()
        run(&s, b, a, until: now + 100)
        XCTAssertEqual(hours.count, 10_000); XCTAssertLessThan(Date().timeIntervalSince(began), 20)
        print("10,000 records took", Date().timeIntervalSince(began))
    }

    func testAWholeTransferIsNeverAskedForTwice() {
        for family in DeviceFamily.allCases {
            let b = FakeBand(family, stored: Array(1_789_999_000..<1_789_999_300), clock: 1_790_000_000); var (s, a) = start(b)
            run(&s, b, a, until: now + 200)
            XCTAssertFalse(b.heard.contains(20)); XCTAssertEqual(hours.count, 300)
        }
    }

    func testARecordTheBandItselfCannotReadHoldsUpNothing() {
        let all = Array(1_789_999_000..<1_789_999_300), bad = 1_789_999_050
        let b = FakeBand(.whoop5, stored: all); var (s, a) = start(b)
        run(&s, b, a, until: now + 200) { _, f in f[15] == UInt8(truncatingIfNeeded: bad) && f[16] == UInt8(truncatingIfNeeded: bad >> 8) ? { var f = f; f[40] ^= 0xFF; return f }() : f }
        XCTAssertEqual(Set(hours), Set(all).subtracting([bad])); XCTAssertEqual(unread, 1); XCTAssertEqual(b.stored, [])
    }

    func testABandThatOnlyRepeatsTheEndLosesNothingThatCame() {
        let all = Array(1_789_999_000..<1_789_999_300)
        for family in DeviceFamily.allCases {
            // One broken record is kept as it is, and many of them too, only later.
            for many in [1, 90] {
                let b = FakeBand(family, stored: all, clock: 1_790_000_000); b.onlyEndAgain = true; b.perPart = 100
                var (s, a) = start(b)
                run(&s, b, a, until: now + 8_000) { n, f in var f = f; if n <= many { f[40] ^= 0xFF }; return f }
                XCTAssertEqual(Set(hours).count, 300 - many, "\(family) \(many)"); XCTAssertEqual(unread, many, "\(family) \(many)"); XCTAssertEqual(b.stored, [])
            }
        }
    }

    func testRecordsFromBeforeTheClockWasSetGetTheirRealTime() {
        // The band ran empty, was charged, and has recorded for 5 minutes since. It thinks it is 1 January 1970.
        for family in DeviceFamily.allCases {
            let old = Array(1_789_990_000..<1_789_990_100), own = Array(40_000..<40_300)
            let b = FakeBand(family, stored: old + own, clock: 40_310); var (s, a) = start(b)
            run(&s, b, a, until: now + 1_000)
            let real = own.map { $0 + 1_790_000_000 - 40_310 }
            XCTAssertEqual(hours.count, 400, "\(family)"); XCTAssertEqual(unread, 0)
            for (x, y) in zip(hours, old + real) { XCTAssertEqual(Double(x), Double(y), accuracy: 3, "\(family)") }
            XCTAssertEqual(b.stored, [])
        }
    }

    func testTheRestartIsRememberedOverADisconnection() {
        let own = Array(40_000..<40_300), b = FakeBand(.whoop5, stored: own, clock: 40_310)
        b.silentAfter = 1
        var (s, a) = start(b)
        run(&s, b, a, until: now + 20)
        let kept = try! JSONDecoder().decode(Facts.self, from: JSONEncoder().encode(s.facts)); XCTAssertEqual(kept.restarts?.count, 1)
        b.silentAfter = .max; b.out = []
        var t = Session(family: .whoop5, facts: kept)
        run(&t, b, t.start(now: now), until: now + 1_000)
        XCTAssertEqual(Set(hours).count, 300); XCTAssertEqual(unread, 0); XCTAssertEqual(b.stored, [])
        // Once records with a right date come, it is over.
        b.stored = Array(1_790_000_200..<1_790_000_240)
        run(&t, b, t.syncNow(now: now), until: now + 60)
        XCTAssertNil(t.facts.restarts)
    }

    func testRecordsNobodyCanDateAreKeptAsTheyAre() {
        // Another app has set the clock, so nothing tells when these were made.
        for family in DeviceFamily.allCases {
            let b = FakeBand(family, stored: Array(40_000..<40_100), clock: 1_790_000_000); var (s, a) = start(b)
            run(&s, b, a, until: now + 100)
            XCTAssertEqual(hours, []); XCTAssertEqual(unread, 100, "\(family)"); XCTAssertEqual(b.stored, [])
        }
    }

    func testTwoRestarts() {
        let one = ClockRestart(ahead: -1_000_000, band: 500, at: 1_000_500), two = ClockRestart(ahead: -2_000_000, band: 900, at: 2_000_900)
        XCTAssertEqual(ClockRestart.time(400, in: [one, two], after: nil, now: 2_001_000), 1_000_400)
        XCTAssertEqual(ClockRestart.time(400, in: [one, two], after: 1_500_000, now: 2_001_000), 2_000_400)
        XCTAssertNil(ClockRestart.time(950, in: [one, two], after: nil, now: 2_001_000))
        let t = 1_790_000_000, a = ClockRestart.adding(100, now: t, to: [])
        XCTAssertEqual(ClockRestart.adding(160, now: t + 61, to: a), [ClockRestart(ahead: 100 - t, band: 160, at: t + 61)])
        XCTAssertEqual(ClockRestart.adding(50, now: t + 61, to: a).count, 2); XCTAssertEqual(ClockRestart.adding(t, now: t, to: a), a)
    }

    func testATimeLostWhileConnectedIsSetAgain() {
        for family in DeviceFamily.allCases {
            let b = FakeBand(family, stored: Array(1_789_999_000..<1_789_999_040), clock: 1_790_000_000); var (s, a) = start(b)
            run(&s, b, a, until: now + 60)
            func sets() -> Int { b.heard.filter { $0 == Command.setClock.rawValue }.count }
            let before = sets(); XCTAssertGreaterThan(before, 0)
            b.clock = 500
            func lose() -> [UInt8] { b.wrap(48, 0, 13, [0, 0xF4, 1, 0, 0, 0, 0, 0, 0, 0, 0, 0]) }
            run(&s, b, s.received(lose(), now: now), until: now + 5)
            let after = sets(); XCTAssertGreaterThan(after, before, "\(family)")
            XCTAssertEqual(s.facts.restarts?.last?.band, 500, "\(family)")
            // Said over and over, it isn't answered each time.
            for _ in 0..<5 { run(&s, b, s.received(lose(), now: now), until: now + 1) }
            XCTAssertEqual(sets(), after)
        }
    }

    func testTheLock() {
        func facts(_ firmware: String) -> Facts { var f = Facts(); f.firmware = firmware; return f }
        XCTAssertEqual(["50.35.3.0", "50.41.1.0", "50.42.0.0", "50.44.1.0", "51.1.0.0", "41.17.6.0", ""].map { facts($0).canLock }, [false, false, true, true, true, false, false])
        // What an older version stored can still be read.
        XCTAssertNotNil(try? JSONDecoder().decode(Facts.self, from: Data(#"{"locked":false,"clockWrong":false,"battery":50}"#.utf8)))
    }
}
