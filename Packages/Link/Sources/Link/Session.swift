import Foundation
@preconcurrency import WhoopProtocol

/// What is known about a band.
public struct Facts: Equatable, Codable, Sendable {
    public var battery: Double?, charging: Bool?, worn: Bool?
    public var firmware: String?, serial: String?
    /// The charge of the battery pack on a WHOOP 5.0 or MG, in percent. Nil while none is attached. A WHOOP 4.0 doesn't tell.
    public var pack: Double?
    /// When the band last said that a pack is on it. It repeats that every few minutes, so an old time means nothing.
    public var packSeen: Date?
    public func hasPack(at now: Date = .now) -> Bool { packSeen.map { now.timeIntervalSince($0) < 900 } ?? false }
    /// The band says that it holds back its data from other apps (firmware 50.43 and later).
    public var locked = false
    /// The band lost the time and could not be set. It records nothing until that works.
    public var clockWrong = false
    /// The wake time the band says it has stored. Only a WHOOP 4.0 answers this.
    public var alarm: Date?
    /// A recording of the heart was begun and never seen to end. The band is told to stop when it is back.
    public var isTracing: Bool?
    /// Until when the band hands out its data without hearing from the WHOOP app again. Only firmware with the lock tells.
    public var passEnds: Date?
    /// The band can't tell yet whether it is locked.
    public var isLockUnknown: Bool?
    /// The times the band's clock began at zero again and what it recorded since then is still on it, oldest first.
    public var restarts: [ClockRestart]?
    /// A part of the history that keeps arriving with much missing.
    public var stuck: Stuck?
    public init() {}

    public struct Stuck: Equatable, Codable, Sendable { public var part: UInt32, times: Int }

    /// Whether this firmware can hold back the recordings from other apps, which began with 50.42.
    public var canLock: Bool {
        let n = (firmware ?? "").split(separator: ".").prefix(2).compactMap { Int($0) }
        return n.count == 2 && (n[0], n[1]) >= (50, 42)
    }
}

/// A recording of the heart's electricity with an MG, from the first command to the last.
public enum Trace: Equatable, Sendable {
    /// The band waits for a finger on its clasp.
    case preparing, waiting
    /// Percent, the pulse, and everything recorded so far, in microvolts, 100 a second.
    case running(Int, pulse: Int, samples: [Int])
    /// What the band says about it, as `EcgCategory`.
    case done(String, pulse: Int, samples: [Int])
    case failed(Failure)
    public enum Failure: Equatable, Sendable { case refused, noTouch, letGo, unreadable, lost, stopped }
    public var isOver: Bool { switch self { case .done, .failed: true; default: false } }
}

/// What the alarm of the band does when it goes off. Only a WHOOP 5.0 or MG takes it over, a 4.0 always buzzes the same way.
public struct Wake: Equatable, Sendable {
    public var feel: WakeFeel, seconds: Int
    public init(feel: WakeFeel = .normal, seconds: Int = 30) { self.feel = feel; self.seconds = seconds }
}

/// How far the transfer of stored data is.
public enum Sync: Equatable, Sendable {
    case idle, running(upTo: Date?), done(Date)
    case failed(Failure)
    public enum Failure: Equatable, Sendable { case silent, notSaved }
}

/// A piece of history, to be saved before the band may forget it.
public struct Chunk: Sendable {
    public let number: Int
    public let family: DeviceFamily
    public let streams: Streams
    /// Records nobody can read yet. They are kept so that a later version can.
    public let unread: [[UInt8]]
}

/// What has to happen next.
public enum Act: Sendable {
    case write([UInt8], confirmed: Bool)
    case subscribe
    case save(Chunk)
    case pulse(Int)
    case facts(Facts)
    case sync(Sync)
    /// Somebody tapped the band twice, at this time.
    case tap(Int)
    case trace(Trace)
    /// The band took a new name over, or turned it down.
    case named(Bool)
    /// The band did not accept this phone.
    case refused
    case log(String)
}

/// One connection to a band, from hello to goodbye, without any Bluetooth in it: events go in with the time they
/// happened, and what to do comes out. That way every order of events can be tried without a band.
public struct Session {
    enum Phase: Equatable { case new, bonding, subscribing, greeting, ready }
    /// The strap sends on its own when it is done with a part. Longer silence means it stopped.
    static let silence = 60.0, retry = 900.0
    /// How long an alarm waits for a round of history to end before it goes to the band all the same.
    static let alarmWaits = 60.0
    /// Rounds in a row, each up to a few hours of data. More than two weeks fit in no band.
    static let mostRounds = 60
    /// How often a part that came incomplete is asked for again right away, the pause before that, and in how many syncs if much is missing.
    static let mostTries = 2, pause = 2.0, mostStuck = 4, mostVain = 3
    /// Up to so many lost records, about as many seconds, don't hold up the rest.
    static let fewRecords = 60

    public let family: DeviceFamily
    public private(set) var facts: Facts
    public private(set) var sync = Sync.idle { didSet { if sync != oldValue { acts.append(.sync(sync)) } } }
    private(set) var phase = Phase.new
    private var acts: [Act] = [], seq: UInt8 = 0
    private var clock = StrapClockExchange(), asked: [UInt8: Int] = [:]
    /// The first question for the time, which the exchange below doesn't know about.
    private var probe: UInt8?
    /// The band said that it lost the time. It is set again as soon as nothing else is going on, and not over and over.
    private var lostTime = false, setAgain = -Double.infinity
    private var device = 0, wall = 0, oldest: Int?, newest: Int?
    /// When the next round of history is asked for, and until when an answer has to come.
    private var next: Double?, quiet: Double?
    /// When the last transfer reached the present, also one of an earlier connection.
    private var synced: Double?
    /// The time in `next` when it only follows the rhythm, and not a wish or a second try.
    private var regular: Double?
    /// Somebody asked for a transfer before the conversation was open.
    private var isWanted = false
    /// Until when a new alarm waits for the round of history that is running.
    private var armBy: Double?
    private var frames: [[UInt8]] = [], number = 0, waiting: (number: Int, end: [UInt8], trim: UInt32, rows: Int, last: Int?, count: Int?, dated: Int?)?, complete = false
    /// Whole records of earlier tries of the same part, how often it was asked for again, what was missing then, and whether something came broken this time.
    private var kept: [[UInt8]] = [], tries = 0, lacked: Int?, spoiled: [[UInt8]] = [], wasHurt = false, isDamaged = false
    /// Parts that came the same way a second time. After a few of them it is clear that this band just sends it like that.
    private var vain = 0
    /// The number of the last record that is stored, and the last part that was acknowledged.
    private var counted: Int?, answered: [UInt8]?
    /// The time of the last record whose own date is right.
    private var dated: Int?
    private var rounds = 0, rows = 0, last: Int?, trim: UInt32?, before: UInt32?
    /// The wake time to keep on the band: nil leaves the band's own alone, `.some(nil)` clears it.
    private var alarm: Date??, wake = Wake()
    private var live = false
    /// Seconds between two rounds of history. The band keeps everything until then, so asking less often only saves power.
    public private(set) var rhythm: Double

    private struct Tracing {
        var left: [EcgControlPlan.Command], gate: EcgCommandAcknowledgement?, state = EcgReadingState(retriesUsed: 1)
        /// What to say once the band has stopped. Nil as long as it goes on.
        var end: Trace?
        /// Until when a finger has to be on the clasp.
        var until: Double
    }
    private var tracing: Tracing?

    public init(family: DeviceFamily, facts: Facts = Facts(), alarm: Date?? = nil, wake: Wake = Wake(), rhythm: Double = 900, synced: Double? = nil, isWanted: Bool = false) {
        self.rhythm = max(rhythm, 300); self.synced = synced; self.isWanted = isWanted
        self.family = family; self.facts = facts; self.alarm = alarm; self.wake = wake
    }

    /// When `tick` wants to be called.
    public var wakeAt: Double? { (tracing == nil ? [clock.wakeAt, next, quiet, armBy] : [clock.wakeAt, tracing?.gate?.deadline ?? tracing?.until, armBy]).compactMap { $0 }.min() }

    // MARK: Events

    /// The band's channels are known. The first confirmed write makes the phone and the band a pair.
    public mutating func start(now: Double) -> [Act] {
        phase = .bonding
        if let hello = family.clientHello { acts.append(.write(hello, confirmed: true)) } else { send(.battery, [0], confirmed: true) }
        return take()
    }

    /// The band confirmed a write or refused it.
    public mutating func written(ok: Bool, now: Double) -> [Act] {
        guard phase == .bonding else { return [] }
        if ok { phase = .subscribing; acts.append(.subscribe) } else { phase = .new; acts.append(.refused) }
        return take()
    }

    /// The band's channels are open.
    public mutating func subscribed(now: Double) -> [Act] {
        guard phase == .subscribing else { return [] }
        if family == .whoop5 {
            phase = .ready
            // Read before it is set, because afterwards nothing tells how far off it was.
            send(.getClock, [])
            send(.setClock, SetClockPayload.withSubseconds(epochMs: Int64(now * 1000)))
            send(.getClock, [])
            send(.hello5, [HelloLockState.revision])
            settle(now)
        } else {
            phase = .greeting
            // A raw motion stream left on by another app would take most of the radio time.
            send(.rawMotion, [0]); send(.leaveFastSync, [0])
            probe = send(.getClock, [0])
            let out = clock.begin(leadIn: [Command.hello4, .name, .version].map(\.rawValue), now: now)
            apply(out, now)
        }
        return take()
    }

    /// A complete frame from the band.
    public mutating func received(_ f: [UInt8], now: Double) -> [Act] {
        let at = family == .whoop5 ? 8 : 4
        guard f.count > at + 2 else { return [] }
        if tracing != nil { trace(f, now) }
        let type = f[at], history = [47, 48, 49, 50, 52, 56].contains(type)
        // A WHOOP 4.0 also tells of events while it hands over nothing. They must not keep a stuck transfer open (NOOP #2816).
        if history, !(family == .whoop4 && type == 48), quiet != nil, waiting == nil { quiet = now + Self.silence }
        let p = parseFrame(f, family: family)
        if quiet != nil, !p.ok { isDamaged = true }
        if history, quiet != nil {
            switch classifyHistoricalMeta(p) {
            case .start: frames = []; isDamaged = false
            case .end(_, let trim): end(f, trim, now)
            case .complete: if waiting == nil { finish(now) } else { complete = true }
            case .other: if type != 49, type != 56 { frames.append(f) }
            }
        }
        if p.ok {
            switch p.typeName {
            case "COMMAND_RESPONSE": reply(f, p, at, now)
            case "EVENT": event(p, f, now)
            case "REALTIME_DATA": if let b = p.parsed["heart_rate"]?.intValue, 25...240 ~= b { acts.append(.pulse(b)) }
            default: break
            }
        }
        return take() + tick(now: now)
    }

    /// Bytes that belong to no message were passed over. In a transfer that means something is missing.
    public mutating func skipped() { if quiet != nil { isDamaged = true } }

    public mutating func tick(now: Double) -> [Act] {
        if let w = clock.wakeAt, w <= now { let out = clock.tick(now: now); apply(out, now) }
        if let q = quiet, q <= now {
            // The end of a part can get lost too. Then the band waits for an answer that never comes, and a second try helps at once.
            let isCut = frames.contains { History.isRecord($0, family) } && tries < Self.mostTries
            if isCut { tries += 1; wasHurt = true; kept = History.joined(kept, History.whole(frames, family), family) }
            quiet = nil; frames = []; complete = false
            acts.append(.log("The band went silent during a sync"))
            // What came is saved. The band sends the rest again.
            if rows > 0 || isCut, rounds < Self.mostRounds { next = now + 5 } else { sync = .failed(.silent); rounds = 0; next = now + min(rhythm, Self.retry) }
        }
        if let a = armBy, quiet == nil || a <= now { armBy = nil; arm(now) }
        if let t = tracing {
            if let g = t.gate, g.deadline <= now { answered(false, now) }
            else if t.gate == nil, t.end == nil, t.until <= now { stop(.failed(.noTouch), now) }
        } else {
            if lostTime, phase == .ready, quiet == nil, !clock.isBusy, now - setAgain > 60 { setClockAgain(now) }
            if let n = next, n <= now, phase == .ready, quiet == nil { ask(now) }
        }
        return take()
    }

    private mutating func setClockAgain(_ now: Double) {
        lostTime = false; setAgain = now
        acts.append(.log("The band lost the time, it is set again"))
        func four(_ v: Double) -> [UInt8] { let n = UInt32(clamping: Int(v)); return (0..<4).map { UInt8(truncatingIfNeeded: n >> (8 * $0)) } }
        // Read first, as on connecting: that tells what the recordings since then are dated by.
        if family == .whoop5 { send(.getClock, []); send(.setClock, SetClockPayload.withSubseconds(epochMs: Int64(now * 1000))) }
        else { probe = send(.getClock, [0]); send(.setClock, four(now) + [0, 0, 0, 0], confirmed: true); send(.setClock, four(now) + [0, 0, 0, 0, 0], confirmed: true) }
        // An alarm goes by the same clock.
        arm(now)
    }

    /// The chunk is safely on disk, or could not be written.
    public mutating func saved(_ chunk: Int, ok: Bool, now: Double) -> [Act] {
        guard let w = waiting, w.number == chunk else { return [] }
        waiting = nil
        guard ok else {
            // Not telling the band is what keeps the data: it sends it again next time.
            quiet = nil; frames = []; complete = false; rounds = 0; next = now + min(rhythm, Self.retry)
            sync = .failed(.notSaved)
            return take()
        }
        rows += w.rows; last = [last, w.last].compactMap { $0 }.max()
        counted = w.count ?? counted
        note { f in
            if f.stuck != nil { f.stuck = nil }
            // What was recorded after the clock was set right comes with its own date, so that restart is dealt with.
            if let d = w.dated, let r = f.restarts { let left = r.filter { $0.at > d }; f.restarts = left.isEmpty ? nil : left }
        }
        acknowledge(w.end, w.trim, now)
        sync = .running(upTo: last.map { Date(timeIntervalSince1970: Double($0)) })
        if complete { finish(now) }
        return take()
    }

    // MARK: Wishes

    public mutating func syncNow(now: Double) -> [Act] {
        guard phase == .ready else { isWanted = true; return [] }
        guard quiet == nil, tracing == nil else { return [] }
        next = now
        return tick(now: now)
    }

    public mutating func setRhythm(_ seconds: Double, now: Double) -> [Act] {
        rhythm = max(seconds, 300)
        if let n = next {
            if n == regular, let synced { next = max(now, synced + rhythm); regular = next } else if n > now + rhythm { next = now + rhythm }
        }
        return take() + tick(now: now)
    }

    public mutating func setLive(_ on: Bool, now: Double) -> [Act] {
        guard live != on else { return [] }
        live = on
        if phase == .ready { send(.liveHeart, [on ? 1 : 0]) }
        return take()
    }

    public mutating func setAlarm(_ at: Date?, _ wake: Wake = Wake(), now: Double) -> [Act] {
        alarm = .some(at); self.wake = wake
        // In the middle of a transfer it could get in the way of the history.
        if phase == .ready { if quiet != nil { armBy = armBy ?? now + Self.alarmWaits } else { arm(now) } }
        return take()
    }

    /// Lets the band vibrate, to find it or to say something: once is short, more is longer.
    public mutating func buzz(_ times: Int = 2, now: Double) -> [Act] {
        guard phase == .ready else { return [] }
        if family == .whoop5 { send(.maverickBuzz, MaverickHaptics.notificationBuzz(loops: times), confirmed: true) } else {
            send(.buzz, StrapBuzz.presetPayload(pulses: times, family: family), confirmed: true)
        }
        return take()
    }

    /// Plays what the alarm would, to try it. A WHOOP 4.0 has only one way to buzz.
    public mutating func buzz(like feel: WakeFeel, now: Double) -> [Act] {
        guard family == .whoop5 else { return buzz(3, now: now) }
        guard phase == .ready else { return [] }
        send(.maverickBuzz, MaverickHaptics.sample(feel), confirmed: true)
        return take()
    }

    /// Ends a buzz that still goes on. The alarm that is stored for another day stays.
    public mutating func stopBuzz(now: Double) -> [Act] {
        guard phase == .ready else { return [] }
        send(.stopBuzz, [family == .whoop5 ? 1 : 0], confirmed: true)
        return take()
    }

    /// Starts the band anew. What it has stored stays, the connection ends and comes back by itself. A WHOOP 4.0 ignores this, so it isn't sent to one.
    public mutating func restart(now: Double) -> [Act] {
        guard phase == .ready, family == .whoop5, tracing == nil else { return [] }
        send(.restart, [], confirmed: true)
        return take()
    }

    /// The name the band shows in Bluetooth. A WHOOP 4.0 starts anew to take it over. The later ones have a command of their own with room
    /// for 15 bytes, which nobody has confirmed yet, so what the band answers counts.
    public mutating func rename(_ name: String, now: Double) -> [Act] {
        let name = Band.clean(name)
        guard phase == .ready, !name.isEmpty else { return [] }
        if family == .whoop5 {
            let short = Array(Band.clean(name, most: 15).utf8)
            send(.rename5, [1, UInt8(short.count)] + short, confirmed: true)
            return take()
        }
        send(.rename, [0, 0] + Array(name.utf8) + [0], confirmed: true)
        return take()
    }

    /// Records the heart's electricity. Only an MG can, and only this asks it to. What the history was at is broken off; the band sends it again.
    public mutating func startTrace(leftWrist: Bool, now: Double) -> [Act] {
        guard phase == .ready, family == .whoop5, tracing == nil else { return [] }
        quiet = nil; waiting = nil; frames = []; complete = false; rounds = 0; next = nil
        if case .running = sync { sync = .idle }
        tracing = Tracing(left: EcgControlPlan.start(wrist: leftWrist ? .left : .right), gate: nil, end: nil, until: now + 60)
        note { $0.isTracing = true }
        acts.append(.trace(.preparing))
        go(now)
        return take()
    }

    public mutating func stopTrace(now: Double) -> [Act] { if tracing != nil, tracing?.end == nil { stop(.failed(.stopped), now) }; return take() }

    // MARK: Inside a recording

    private mutating func go(_ now: Double) {
        guard var t = tracing else { return }
        guard let c = t.left.first, let command = Command(rawValue: c.opcode) else {
            if let end = t.end {
                tracing = nil; next = now + 5
                acts.append(.trace(end))
            } else { t.gate = nil; t.until = now + 60; tracing = t; acts.append(.trace(.waiting)) }
            return
        }
        t.left.removeFirst()
        t.gate = EcgCommandAcknowledgement(opcode: c.opcode, sequence: send(command, c.payload, confirmed: true), now: now)
        tracing = t
    }

    private mutating func answered(_ ok: Bool, _ now: Double) {
        guard let t = tracing else { return }
        tracing?.gate = nil
        // Every step of stopping is tried, whatever the band says to the one before.
        if t.end == nil, !ok { stop(.failed(.refused), now); return }
        if t.end != nil, !ok { acts.append(.log("The band did not confirm that it stopped recording")) }
        if t.end != nil, ok, t.left.isEmpty { note { $0.isTracing = nil } }
        go(now)
    }

    private mutating func stop(_ end: Trace, _ now: Double) {
        tracing?.end = end; tracing?.gate = nil; tracing?.left = EcgControlPlan.cleanup
        go(now)
    }

    private mutating func trace(_ f: [UInt8], _ now: Double) {
        if let g = tracing?.gate, let r = g.resolve(frame: f, now: now) { answered(r == .accepted, now); return }
        guard let t = tracing, t.end == nil, let p = Whoop5Ecg.r17FromFrame(f) else { return }
        let (state, effects) = t.state.reduce(p), samples = state.accepted.flatMap { $0.samples.map(Int.init) }
        tracing?.state = state
        for e in effects {
            switch e {
            case .clear: break
            case .sendRestart: tracing?.left = EcgControlPlan.restart; go(now)
            case .fail(let why): stop(.failed(why == "interruptions" ? .letGo : .unreadable), now)
            case .terminal(let o):
                if [.completed, .inconclusiveFinal].contains(o.kind) { stop(.done(o.savedCategory.rawValue, pulse: Int(p.averageHR), samples: samples), now) } else { stop(.failed(.unreadable), now) }
            }
        }
        guard tracing?.end == nil, tracing?.gate == nil else { return }
        switch state.phase {
        case .active: tracing?.until = now + 60; acts.append(.trace(.running(Int(p.progress.raw), pulse: Int(p.liveHR), samples: samples)))
        case .contactLost: acts.append(.trace(.waiting))
        default: break
        }
    }

    // MARK: Inside

    private mutating func take() -> [Act] { defer { acts = [] }; return acts }

    @discardableResult
    private mutating func send(_ c: Command, _ body: [UInt8], confirmed: Bool = false) -> UInt8 {
        seq &+= 1
        acts.append(.write(c.frame(family, seq: seq, body), confirmed: confirmed))
        return seq
    }

    /// The conversation is open: what waited for it goes out, and history is due shortly after.
    private mutating func settle(_ now: Double) {
        phase = .ready
        if alarm != nil { arm(now) }
        if live { send(.liveHeart, [1]) }
        if facts.isTracing == true {
            for c in EcgControlPlan.cleanup { if let command = Command(rawValue: c.opcode) { send(command, c.payload, confirmed: true) } }
            note { $0.isTracing = nil }
        }
        // Coming back into reach is no reason to ask for history before it is due.
        let soon = now + StrapClockExchange.offloadDelay
        if !isWanted, let synced, synced <= now, synced + rhythm > soon { next = synced + rhythm; regular = next } else { next = soon }
        isWanted = false
    }

    private mutating func apply(_ out: StrapClockExchange.Output, _ now: Double) {
        for w in out.writes { if let c = Command(rawValue: w.command) { asked[send(c, w.payload, confirmed: w.confirmed)] = w.number } }
        out.log.forEach { acts.append(.log($0)) }
        if let c = out.correlation { device = c.device; wall = c.wall }
        guard out.ended else { return }
        judge()
        if phase == .greeting { settle(now) } else if next != nil { next = now + StrapClockExchange.offloadDelay }
    }

    private mutating func note(_ change: (inout Facts) -> Void) {
        let old = facts
        change(&facts)
        if facts != old { acts.append(.facts(facts)) }
    }

    private mutating func judge() {
        let wrong = clock.verdict.standing == .wrong
        note { $0.clockWrong = wrong }
    }

    private mutating func ask(_ now: Double) {
        if family == .whoop4 {
            switch clock.offloadDue() {
            case .wait: next = now + 0.5; return
            case .checkFirst: let out = clock.begin(now: now); apply(out, now); return
            case .go: break
            }
            send(.battery, [0]); send(.range, [0])
        }
        next = nil; frames = []; isDamaged = false; complete = false; rows = 0; before = trim; rounds += 1
        quiet = now + Self.silence
        if case .running = sync {} else { sync = .running(upTo: nil) }
        send(.history, [0], confirmed: true)
    }

    private mutating func end(_ f: [UInt8], _ trim: UInt32, _ now: Double) {
        let from = family == .whoop5 ? 21 : 17
        guard f.count >= from + 8, waiting == nil else { return }
        let end = Array(f[from..<from + 8]), whole = History.whole(frames, family), came = frames.filter { !whole.contains($0) }
        let got = History.joined(kept, whole, family), lacks = History.missing(got, after: counted, family), wasDamaged = isDamaged
        frames = []; isDamaged = false
        // Asked again, a band may only repeat the end of a part. That says nothing new, so what is known from before still counts.
        let isBare = whole.isEmpty && came.isEmpty && !wasDamaged && (wasHurt || !kept.isEmpty || !spoiled.isEmpty), broken = isBare ? spoiled : came
        // The same end again only means that the band missed the answer.
        if got.isEmpty, !wasDamaged, !isBare, end == answered { acknowledge(end, trim, now); return }
        // The band erases what is acknowledged, so a part with something missing is asked for again. What lacks twice in the same way isn't on the band.
        let isSame = !isBare && tries > 0 && lacks == lacked && broken == spoiled && (!wasDamaged || !broken.isEmpty)
        let isWhole = !isBare && !wasDamaged && !(got.isEmpty && tries == 0) && lacks == 0
        if isSame, !isWhole, !got.isEmpty { vain += 1 }
        if !isWhole, !isSame, vain < Self.mostVain {
            if tries < Self.mostTries, !isBare { spoiled = broken; wasHurt = wasHurt || wasDamaged; again(got, lacks, now); return }
            // A few seconds are no reason to hold back everything after them. More than that gets another chance later.
            if max(lacks, got.isEmpty ? .max : broken.count) > Self.fewRecords {
                let times = (facts.stuck?.part == trim ? facts.stuck?.times ?? 0 : 0) + 1
                note { $0.stuck = Facts.Stuck(part: trim, times: times) }
                if times < Self.mostStuck {
                    // What came whole stays here, in case the band never sends it again.
                    kept = got; lacked = lacks; spoiled = broken; wasHurt = wasHurt || wasDamaged; tries = 0
                    quiet = nil; complete = false; rounds = 0; next = now + min(rhythm, Self.retry)
                    send(.stopHistory, [0], confirmed: true)
                    sync = .failed(.silent)
                    return
                }
            }
            acts.append(.log("A part of the history stayed incomplete: \(lacks) records missing, \(broken.count) broken"))
        }
        forgetTries()
        let all = got + broken
        guard !all.isEmpty else { acknowledge(end, trim, now); return }
        // A WHOOP 5.0 dates every record itself. A 4.0 may be off by what the clock exchange found.
        let t = Int(now), known = family == .whoop4 && wall != 0, isOff = known && abs(wall - device) > histStaleClockThresholdSec
        var parsed = all.map { parseFrame($0, family: family) }, wasMoved = false
        // Only records whose own date is from after a clock restart are moved, and only by what was measured then.
        for i in parsed.indices where parsed[i].ok && !isOff {
            guard let (key, own) = History.date(parsed[i]) else { continue }
            if own >= MIN_PLAUSIBLE_UNIX { if own <= t + 120, key == "unix" { dated = max(dated ?? 0, own) }; continue }
            guard let time = ClockRestart.time(own, in: facts.restarts ?? [], after: dated, now: t) else { continue }
            parsed[i] = parsed[i].dated(key, time); wasMoved = true
        }
        // The range the band names is by its own dates, so it says nothing about records that were moved.
        let least = wasMoved ? nil : oldest, most = wasMoved ? nil : newest
        let s = extractHistoricalStreams(parsed, deviceClockRef: known ? device : t, wallClockRef: known ? wall : t, family: family, sessionOldestUnix: least, sessionNewestUnix: most, wallNow: t)
        // A record without a believable date isn't shown, but it isn't lost either.
        let rule = HistoricalRecordClock(deviceClockRef: known ? device : t, wallClockRef: known ? wall : t, sessionOldestUnix: least, sessionNewestUnix: most, wallNow: t)
        let undated = zip(all, parsed).filter { _, p in p.ok && History.date(p).map { $0.0 == "unix" && !rule.isPlausible(rule.candidate($0.1), stamp: $0.1) } ?? false }.map(\.0)
        let rejected = rejectedHistoricalRecords(all, parsed: parsed, family: family)
        let c = Chunk(number: number, family: family, streams: s, unread: rejected + undated.filter { !rejected.contains($0) })
        waiting = (number, end, trim, s.hr.count + s.gravity.count + s.rr.count, [s.hr.last?.ts, s.gravity.last?.ts].compactMap { $0 }.max(), History.numbers(got, family).max(), dated)
        number += 1
        // Saving takes as long as it takes, the band waits for the answer.
        quiet = .infinity
        acts.append(.save(c))
    }

    /// Asks for the same part once more. The band still has it, because nothing was acknowledged.
    private mutating func again(_ got: [[UInt8]], _ lacks: Int, _ now: Double) {
        kept = got; lacked = lacks; tries += 1
        quiet = nil; complete = false; rounds = max(0, rounds - 1)
        send(.stopHistory, [0], confirmed: true)
        // Late messages of this try have to be through before the next one begins.
        next = now + Self.pause
        acts.append(.log("A part of the history came incomplete, it is asked for again"))
    }

    private mutating func forgetTries() { kept = []; tries = 0; lacked = nil; spoiled = []; wasHurt = false }

    private mutating func acknowledge(_ end: [UInt8], _ trim: UInt32, _ now: Double) {
        send(.historyStored, [1] + end, confirmed: true)
        answered = end
        if trim != .max { self.trim = trim }
        quiet = now + Self.silence
    }

    private mutating func finish(_ now: Double) {
        quiet = nil; complete = false; frames = []
        // The band sends its history in rounds. There is more when this one brought something and did not reach the present.
        let behind = last.map { now - Double($0) > 60 } ?? false
        if rows > 0, trim != before, behind, rounds < Self.mostRounds { next = now + 0.5; return }
        rounds = 0
        next = now + rhythm; regular = next; synced = now
        // The band is read to its end: nothing from before the clock was set can still come.
        if facts.restarts != nil, trim == before, last != nil, !facts.locked { note { $0.restarts = nil } }
        sync = .done(Date(timeIntervalSince1970: now))
    }

    private mutating func arm(_ now: Double) {
        guard let alarm else { return }
        if family == .whoop5 {
            if let alarm { send(.setAlarm, AlarmPayload.setAlarmRev4(wakeEpochMs: Int64(alarm.timeIntervalSince1970 * 1000), feel: wake.feel, seconds: wake.seconds), confirmed: true) } else {
                send(.clearAlarm, AlarmPayload.disableRev2(), confirmed: true)
            }
        } else if let alarm {
            func four(_ v: Double) -> [UInt8] { let n = UInt32(clamping: Int(v)); return (0..<4).map { UInt8(truncatingIfNeeded: n >> (8 * $0)) } }
            // An alarm goes by the band's own clock, so that is set right before, in both forms firmwares understand.
            send(.setClock, four(now) + [0, 0, 0, 0], confirmed: true); send(.setClock, four(now) + [0, 0, 0, 0, 0], confirmed: true)
            send(.setAlarm, [1] + four(alarm.timeIntervalSince1970) + [0, 0, 0, 0], confirmed: true)
            send(.getAlarm, [1])
        } else { send(.clearAlarm, [1], confirmed: true); note { $0.alarm = nil } }
    }

    private mutating func reply(_ f: [UInt8], _ p: ParsedFrame, _ at: Int, _ now: Double) {
        guard let c = Command(rawValue: f[at + 2]) else { return }
        let end = min(f.count, (Int(f[family == .whoop5 ? 2 : 1]) | Int(f[family == .whoop5 ? 3 : 2]) << 8) + (family == .whoop5 ? 4 : 0))
        // Sequence number and result come before the content.
        let body = at + 5 < end ? Array(f[(at + 5)..<end]) : []
        // The time the band had before it was set.
        if c == .getClock, body.count >= 4, f[at + 4] == 1 {
            let own = p.parsed["clock"]?.intValue ?? (0..<4).reduce(0) { $0 | Int(body[$1]) << (8 * $1) }
            let old = facts.restarts ?? [], new = ClockRestart.adding(own, now: Int(now), to: old)
            if new != old { note { $0.restarts = new }; acts.append(.log("The band's clock had started anew")) }
            if let probe, f[at + 3] == probe { self.probe = nil; return }
        }
        if family == .whoop4 {
            let n = f.count > at + 3 ? asked[f[at + 3]] : nil
            let out = clock.reply(command: c.rawValue, number: n, clock: p.parsed["clock"]?.intValue, now: now)
            apply(out, now)
        }
        switch c {
        // 1 is done and 0 is refused. Anything else only says that it is at it.
        case .rename5: if f.count > at + 4, f[at + 4] < 2 { acts.append(.named(f[at + 4] == 1)) }
        case .battery: if let b = p.parsed["battery_pct"]?.doubleValue, 0...100 ~= b { note { $0.battery = b } }
        case .version: if let v = p.parsed["fw_harvard"]?.stringValue { note { $0.firmware = v } }
        case .hello4: if let s = Whoop4HelloSerial.decode(payload: body) { note { $0.serial = s } }
        case .hello5:
            note {
                if let s = p.parsed["strap_serial"]?.stringValue { $0.serial = s }
                if let v = p.parsed["fw_version"]?.stringValue { $0.firmware = v }
                guard let l = p.parsed["lock_state"]?.stringValue else { return }
                $0.locked = l == "locked"
                $0.isLockUnknown = l == "not_initialised" ? true : nil
                // At most 45 days are given at once. More than that is another number in the same place.
                let left = p.parsed["lock_counter_s"]?.intValue ?? 0, ends = Date(timeIntervalSince1970: now + Double(left))
                if !$0.canLock || $0.locked || !(1...60 * 86_400 ~= left) { $0.passEnds = nil }
                // The same end, read a moment later, is no news.
                else if abs(($0.passEnds ?? .distantPast).timeIntervalSince(ends)) > 600 { $0.passEnds = ends }
            }
        case .range where !DataRange.isPendingResponse(f, cmdOff: at + 2):
            newest = DataRange.newestUnix(from: f, wallNowUnix: Int(now), futureSkewSeconds: 86_400); oldest = DataRange.oldestUnix(from: f, cmdOff: at + 2)
            if let newest { let out = clock.newestRecord(newest, now: now); apply(out, now); judge() }
        case .getAlarm where family == .whoop4:
            let t = [2, 1, 0].lazy.compactMap { i -> Int? in
                guard body.count >= i + 4 else { return nil }
                let v = (0..<4).reduce(0) { $0 | Int(body[i + $1]) << (8 * $1) }
                return 1_500_000_000...4_102_444_800 ~= v ? v : nil
            }.first
            note { $0.alarm = t.map { Date(timeIntervalSince1970: Double($0)) } }
        default: break
        }
    }

    /// Events also come with the history. Only fresh ones say how things are now.
    private mutating func event(_ p: ParsedFrame, _ f: [UInt8], _ now: Double) {
        guard let name = p.parsed["event"]?.stringValue else { return }
        // Its own date can't be right, so this comes before the look at that.
        if name.hasPrefix("RTC_LOST") { lostTime = true }
        if let t = p.parsed["event_timestamp"]?.intValue {
            guard abs(now - Double(t)) < 120 else { return }
            if family == .whoop4, quiet == nil { let out = clock.liveTime(t, now: now); apply(out, now) }
            // The history brings the same tap again later. Whoever listens tells them apart by their time.
            if name.hasPrefix("DOUBLE_TAP"), abs(now - Double(t)) < 45 { acts.append(.tap(t)) }
        } else if name.hasPrefix("DOUBLE_TAP") { acts.append(.tap(Int(now))) }
        let isFive = family == .whoop5
        note {
            if let b = p.parsed["battery_pct"]?.doubleValue, 0...100 ~= b { $0.battery = b }
            if let c = p.parsed["battery_charging"]?.intValue { $0.charging = c == 1 }
            if name.hasPrefix("WRIST_ON") { $0.worn = true } else if name.hasPrefix("WRIST_OFF") { $0.worn = false }
            if name.hasPrefix("CHARGING_ON") { $0.charging = true } else if name.hasPrefix("CHARGING_OFF") { $0.charging = false }
            // The band says every few minutes by itself how full the pack on it is.
            if isFive, f.count > 10, Int(f[10]) == BatteryPackInfo.packInfoEvent, let i = BatteryPackInfo.decodeEventFrame(f) {
                if i.displayable { $0.pack = i.socPct }
                $0.packSeen = i.present ? Date(timeIntervalSince1970: now) : nil
            }
            if isFive, name.hasPrefix("BATTERY_PACK_CONNECTED") { $0.packSeen = Date(timeIntervalSince1970: now) }
            if name.hasPrefix("BATTERY_PACK_REMOVED") { $0.packSeen = nil }
            if $0.packSeen == nil { $0.pack = nil }
        }
    }
}
