import CoreBluetooth
import Engine
import Foundation
import Link
import Observation
import UIKit
import WhoopProtocol

/// The band as the screens see it.
@MainActor @Observable class Strap {
    fileprivate(set) var state = Band.State.none
    fileprivate(set) var found: [Band.Found] = []
    fileprivate(set) var paired: Paired?
    fileprivate(set) var sync = Sync.idle
    fileprivate(set) var beat: Int?
    /// Several bands are near, so the person has to say which one is theirs.
    fileprivate(set) var mustChoose = false
    /// This iPhone has an old pairing in its settings that the band no longer knows.
    fileprivate(set) var isStale = false
    /// The last steps of the connection, to find out why a band doesn't connect.
    @ObservationIgnored private(set) var steps: [String] = []
    /// The only band around is still connected to the WHOOP app on this iPhone.
    var isHeld: Bool { paired == nil && !found.isEmpty && found.allSatisfy(\.isHeld) }
    var lastSync: Date? { UserDefaults.standard.object(forKey: Self.syncKey) as? Date }

    /// Saves a piece of history. The band forgets it once this has returned.
    @ObservationIgnored var take: @Sendable (Chunk, String) async throws -> Void = { _, _ in }
    /// A transfer ended, well or not. What came is saved.
    @ObservationIgnored var arrived: () -> Void = {}
    /// The times between beats in milliseconds, for whoever is measuring.
    @ObservationIgnored var beats: ([Double]) -> Void = { _ in }
    @ObservationIgnored var pulsed: (Int) -> Void = { _ in }
    /// During a workout no page may switch the live pulse off.
    @ObservationIgnored var keepsLive = false { didSet { if !keepsLive, oldValue { setLive(false) } } }
    /// The same while the pulse stays in the Dynamic Island.
    @ObservationIgnored var keepsPulse = false { didSet { if keepsPulse != oldValue { setLive(keepsPulse) } } }
    @ObservationIgnored var carried: (Int) -> Void = { _ in }
    @ObservationIgnored var tapped: () -> Void = {}
    @ObservationIgnored var changedFacts: () -> Void = {}
    /// The ECG that is being recorded, or the last one.
    fileprivate(set) var trace: Trace?
    /// A restart the person asked for.
    enum Restart: Equatable { case waiting, away, ignored }
    fileprivate(set) var restarting: Restart?
    @ObservationIgnored private var watch: Task<Void, Never>?
    @ObservationIgnored private var band: Band?
    @ObservationIgnored private var alarm: Date??
    @ObservationIgnored private var wished = Wake()
    /// Until when a rhythm goes on, and which alarm was stopped, for the button that stops it.
    fileprivate(set) var playsUntil: Date?
    fileprivate(set) var stoppedAlarm: Date?
    /// Whether a 5.0 or MG took over the name it was just given.
    enum Naming: Equatable { case waiting, done, refused }
    fileprivate(set) var naming: Naming?
    @ObservationIgnored private var nameWatch: Task<Void, Never>?
    @ObservationIgnored private var decision: Task<Void, Never>?
    @ObservationIgnored private var asks = false

    private static let key = "band", syncKey = "lastSync"

    init() { paired = UserDefaults.standard.data(forKey: Self.key).flatMap { try? JSONDecoder().decode(Paired.self, from: $0) } }

    /// Has to run right at the start of the app, also when iOS starts it unseen because the band has something to say.
    func start(alarm: Date??, wake: Wake? = nil) {
        self.alarm = alarm; wished = wake ?? Wake()
        if paired != nil { open() }
    }

    /// The band once worked with this iPhone and now turns it down. Nothing syncs until it is paired again.
    var needsPairing: Bool { state == .refused && paired?.facts.firmware != nil }

    /// What is wrong and what helps, in words.
    var trouble: String? {
        let facts = paired?.facts
        switch state {
        case .off: return tr("Bluetooth is off. Turn it on in Control Center.")
        case .denied: return tr("The app may not use Bluetooth. Allow it in the Settings app, under Loop.")
        case .refused where isStale: return tr("This iPhone still has an old pairing with the band. Open the Settings app, Bluetooth, tap the i next to the band and choose Forget. Then take the band off, hold it upright for a moment and tap it until it blinks blue.")
        case .refused: return tr("The band refused the connection. Close the WHOOP app and remove the band from the Bluetooth settings of this iPhone. Then take the band off, hold it upright for a moment and tap it until it blinks blue.")
        default: break
        }
        if facts?.locked == true { return tr("The band's firmware keeps its recordings from other apps. The live heart rate may still work, the history doesn't.") }
        if facts?.clockWrong == true { return tr("The band has lost the time and can't be set. Charge it for a while, then sync again.") }
        return nil
    }

    private func open() {
        guard band == nil else { return }
        let take = take
        var handlers = Band.Handlers(
            save: { try await take($0, $1) },
            state: { [weak self] s in Task { @MainActor in self?.state = s; if s != .connected { self?.beat = nil }; self?.moved(s) } },
            found: { [weak self] f in Task { @MainActor in self?.saw(f) } },
            paired: { [weak self] p in Task { @MainActor in self?.keep(p) } },
            pulse: { [weak self] b in Task { @MainActor in self?.beat = b; self?.pulsed(b); self?.carried(b) } },
            sync: { [weak self] s in Task { @MainActor in self?.changed(s) } })
        handlers.beats = { [weak self] b in Task { @MainActor in self?.beats(b) } }
        handlers.tapped = { [weak self] in Task { @MainActor in self?.tapped() } }
        handlers.trace = { [weak self] t in Task { @MainActor in self?.trace = t } }
        handlers.named = { [weak self] ok in Task { @MainActor in self?.nameWatch?.cancel(); self?.naming = ok ? .done : .refused } }
        handlers.stale = { [weak self] s in Task { @MainActor in self?.isStale = s } }
        handlers.step = { [weak self] s in let at = Date.now; Task { @MainActor in self?.record(s, at) } }
        band = Band(paired: paired, alarm: alarm, wake: wished, synced: lastSync, handlers: handlers)
        band?.setPatient(isPatient)
        setRhythm()
    }

    private func record(_ step: String, _ at: Date) { steps.append(at.formatted(.iso8601.time(includingFractionalSeconds: true)) + " " + step); steps = steps.suffix(300) }

    /// On while the page that connects a band is open: then the app never gives up on it.
    @ObservationIgnored private var isPatient = false
    func setPatient(_ on: Bool) { isPatient = on; band?.setPatient(on) }

    /// Everything about the connection that helps to find a fault. No name, no serial number and nothing about the body.
    var report: String {
        let f = paired?.facts
        return (["Loop \(Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "")", "iOS \(UIDevice.current.systemVersion)", "Band \(paired?.model ?? paired?.family ?? "-"), firmware \(f?.firmware ?? "-"), locked \(f?.locked ?? false)", "State \(state), old pairing \(isStale)", ""] + steps).joined(separator: "\n")
    }

    private func keep(_ p: Paired?) {
        paired = p
        UserDefaults.standard.set(p.flatMap { try? JSONEncoder().encode($0) }, forKey: Self.key)
        changedFacts()
    }

    private func changed(_ s: Sync) {
        sync = s; Cards.sync(s)
        switch s { case .running(let at?): record("Saved, up to \(Int(Date.now.timeIntervalSince(at) / 60)) minutes ago", .now); case .running: record("Sync begins", .now); case .done: record("Sync done", .now); case .failed(let f): record("Sync failed: \(f)", .now); default: break }
        if case .done(let at) = s { UserDefaults.standard.set(at, forKey: Self.syncKey); Notices.arrived(); Notices.quiet(since: at, isNear: true) }
        if case .running = s {} else { arrived() }
    }

    /// Connects the band by itself when it is clear which one it is.
    func search() { asks = false; look() }
    /// The one that was connected belongs to somebody else, so now the person picks.
    func searchForAnother() { unpair(); asks = true; look() }

    /// Whether it makes sense to look for a band, which it doesn't while Bluetooth is off. Before iOS has asked for Bluetooth it does, because the page explains why.
    func canLook() async -> Bool {
        guard paired == nil else { return true }
        if state == .none, CBCentralManager.authorization == .allowedAlways {
            open()
            for _ in 0..<8 where state == .none { try? await Task.sleep(for: .milliseconds(50)) }
        }
        return state != .off
    }

    private func look() { decision?.cancel(); decision = nil; found = []; mustChoose = false; open(); band?.search() }

    private func saw(_ f: [Band.Found]) {
        guard paired == nil else { return }
        found = f
        if asks { mustChoose = !f.isEmpty; return }
        guard decision == nil, f.contains(where: { !$0.isHeld }) else { return }
        // A moment for other bands to show up, and for the person to see what was found.
        decision = Task {
            try? await Task.sleep(for: .seconds(1.8))
            guard !Task.isCancelled, paired == nil else { return }
            decision = nil
            if let own = Band.obvious(found) { pair(own) } else { mustChoose = found.contains { !$0.isHeld } }
        }
    }

    func stopSearching() { decision?.cancel(); decision = nil; band?.stopSearching() }
    func pair(_ f: Band.Found) { decision?.cancel(); decision = nil; mustChoose = false; keep(band?.paired(for: f)); band?.pair(f.id) }
    func unpair() { band?.unpair(); keep(nil); sync = .idle; Notices.quiet(since: nil, isNear: false) }
    func retry() { band?.retry() }
    /// The person is back in the app: a band that was given up on in the night gets a new chance.
    /// It isn't asked again when it has just been.
    func wake() { if state == .refused { retry() } else if lastSync.map({ Date.now.timeIntervalSince($0) > 180 }) ?? true { syncNow() } }
    func setRhythm() { band?.setRhythm(WakeAlarm.saved?.isWindow() == true ? 300 : SitReminder.isOn() && (paired?.facts.battery ?? 100) > 30 ? min(900, Rhythm.current.seconds(battery: paired?.facts.battery)) : Rhythm.current.seconds(battery: paired?.facts.battery)) }
    func syncNow() { band?.syncNow() }
    /// For the times iOS wakes the app by itself: only when the chosen time has passed.
    func syncIfDue() { if lastSync.map({ abs(Date.now.timeIntervalSince($0)) >= Rhythm.current.seconds(battery: paired?.facts.battery) - 60 }) ?? true { syncNow() } }
    func buzz(_ times: Int = 2) { band?.buzz(times) }
    /// Lets the band play what the alarm would.
    func feel(_ f: WakeFeel) { playing?.cancel(); band?.buzz(like: f); playsUntil = .now + 4 }
    func stopBuzz() {
        playing?.cancel(); playsUntil = nil; stoppedAlarm = WakeAlarm.saved?.buzzing()
        band?.stopBuzz()
    }
    /// The alarm vibrates right now, as far as the clock can tell, and nobody has stopped it.
    var isAlarmOn: Bool { WakeAlarm.saved?.buzzing().map { $0 != stoppedAlarm } ?? false }
    var isBuzzing: Bool { isAlarmOn || playsUntil.map { $0 > .now } ?? false }

    /// Only the band itself can say that it starts anew: by letting go of the connection. One in the middle of a transfer ends that first, which took nine seconds in NOOP's tests.
    func restart() { band?.restart(); awaitRestart() }
    fileprivate func awaitRestart() {
        restarting = .waiting; watch?.cancel()
        watch = Task { [weak self] in
            try? await Task.sleep(for: .seconds(14)); guard !Task.isCancelled else { return }
            if self?.restarting == .waiting { self?.restarting = .ignored }
            try? await Task.sleep(for: .seconds(60)); guard !Task.isCancelled else { return }
            self?.restarting = nil
        }
    }
    fileprivate func moved(_ s: Band.State) {
        // The message that nothing arrives then says what has to be done.
        if Notices.needsPairing != needsPairing { Notices.needsPairing = needsPairing; if needsPairing, let lastSync { Notices.quiet(since: lastSync, isNear: false) } }
        if s == .connected { if restarting == .away { watch?.cancel(); restarting = nil } } else if restarting != nil { restarting = .away }
    }
    func rename(_ name: String) {
        guard var p = paired else { return }
        let clean = Band.clean(name)
        p.nickname = clean.isEmpty ? nil : clean; keep(p); band?.rename(clean)
        guard p.family != DeviceFamily.whoop4.rawValue, state == .connected, !clean.isEmpty else { naming = nil; return }
        naming = .waiting; nameWatch?.cancel()
        // No answer is no yes.
        nameWatch = Task { [weak self] in try? await Task.sleep(for: .seconds(12)); if !Task.isCancelled { self?.naming = .refused } }
    }
    func forgetNaming() { nameWatch?.cancel(); naming = nil }
    func play(_ e: VibrationEvent) { if !Quiet.holds(e), let v = Vibrations.shared.pattern(e) { play(v) } }
    /// Plays a rhythm. A new one takes the place of one that still goes on.
    func play(_ v: Vibration) {
        playing?.cancel()
        playsUntil = .now + (v.beats.last ?? 0) + Vibration.beat
        let start = ContinuousClock.now
        playing = Task { [weak self] in
            for c in v.commands {
                try? await Task.sleep(until: start + .seconds(c.at), clock: .continuous)
                guard !Task.isCancelled else { return }
                self?.buzz(c.times)
            }
        }
    }
    @ObservationIgnored private var playing: Task<Void, Never>?
    func startTrace(leftWrist: Bool) { trace = .preparing; band?.startTrace(leftWrist: leftWrist) }
    func stopTrace() { band?.stopTrace() }
    func forgetTrace() { trace = nil }
    func setLive(_ on: Bool) { guard on || !(keepsLive || keepsPulse) else { return }; band?.setLive(on); if !on { beat = nil } }

    func setNextAlarm(_ a: WakeAlarm?) {
        guard let a else { return }
        let at = a.next()
        guard alarm != .some(at) || wished != a.wake else { return }
        alarm = .some(at); wished = a.wake
        band?.setAlarm(at, a.wake)
    }
}

/// The band of the sample. It is made up and talks to nothing, but everything on the screens can be tried with it.
final class SampleStrap: Strap {
    @ObservationIgnored private var synced = Date.now.addingTimeInterval(-240)
    @ObservationIgnored private var step: Task<Void, Never>?
    @ObservationIgnored private var pulse: Task<Void, Never>?
    @ObservationIgnored private var recording: Task<Void, Never>?

    private static let found = Band.Found(id: UUID(), name: "WHOOP 5A0000000", family: .whoop5, signal: -48)
    private static var band: Paired {
        var p = Paired(peripheral: found.id, family: found.family.rawValue, name: tr("Sample band"), id: "sample", model: "5.0")
        p.facts.battery = 76; p.facts.charging = false; p.facts.worn = true; p.facts.firmware = "50.35.3.0"
        #if targetEnvironment(simulator)
        // To look at what a band with a lock shows, with `-sampleLock closed` or `open`.
        if let lock = UserDefaults.standard.string(forKey: "sampleLock") { p.facts.firmware = "50.44.1.0"; p.facts.locked = lock == "closed"; p.facts.passEnds = lock == "open" ? .now.addingTimeInterval(31 * 86_400) : nil }
        #endif
        p.facts.pack = 57; p.facts.packSeen = .distantFuture; p.facts.charging = true
        return p
    }

    override init() {
        super.init()
        paired = Self.band; state = .connected; sync = .done(synced)
        #if targetEnvironment(simulator)
        // To look at a band that lost its pairing, with `-sampleRefused YES`.
        if UserDefaults.standard.bool(forKey: "sampleRefused") { state = .refused }
        #endif
    }

    override var lastSync: Date? { synced }
    override var trouble: String? { state == .refused ? super.trouble : nil }

    private func then(_ seconds: Double, _ what: @escaping @MainActor () -> Void) {
        step?.cancel()
        step = Task { try? await Task.sleep(for: .seconds(seconds)); if !Task.isCancelled { what() } }
    }

    override func start(alarm: Date??, wake: Wake? = nil) {}
    override func canLook() async -> Bool { true }
    override func search() {
        found = []; mustChoose = false; state = .searching
        then(2.4) { [weak self] in self?.found = [Self.found]; self?.then(1.4) { self?.pair(Self.found) } }
    }
    override func searchForAnother() { unpair(); search() }
    override func pair(_ f: Band.Found) {
        paired = Self.band; state = .connecting
        then(1.2) { [weak self] in self?.state = .connected; self?.setLive(true) }
    }
    override func unpair() { step?.cancel(); setLive(false); paired = nil; found = []; state = .none; sync = .idle }
    override func stopSearching() { if paired == nil { step?.cancel(); found = []; state = .none } }
    override func syncNow() {
        sync = .running(upTo: nil)
        then(1.8) { [weak self] in self?.synced = .now; self?.sync = .done(.now) }
    }
    /// There is no band, so the iPhone plays it.
    override func buzz(_ times: Int = 2) {
        guard Haptics.isOn else { return }
        Task { let g = UIImpactFeedbackGenerator(style: .heavy); for _ in 0..<times { g.impactOccurred(); try? await Task.sleep(for: .seconds(Vibration.beat)) } }
    }
    override func feel(_ f: WakeFeel) {
        playsUntil = .now + 2
        guard Haptics.isOn else { return }
        Task { let g = UIImpactFeedbackGenerator(style: f == .gentle ? .soft : f == .normal ? .medium : .heavy); for _ in 0..<3 { g.impactOccurred(); try? await Task.sleep(for: .seconds(0.6)) } }
    }
    override func setLive(_ on: Bool) {
        if !on, keepsLive || keepsPulse { return }
        if on, pulse != nil { return }
        pulse?.cancel(); pulse = nil; beat = nil
        guard on, state == .connected else { return }
        pulse = Task { [weak self] in
            var now = 63
            while !Task.isCancelled {
                // During a workout it climbs, so that the zones can be seen.
                let goal = self?.keepsLive == true ? 148 : 63
                now = min(max(now + Int.random(in: -2...2) + (goal - now).signum() * (abs(goal - now) > 6 ? 2 : 0), 57), 156)
                self?.beat = now; self?.pulsed(now); self?.carried(now)
                self?.beats([60_000 / Double(now) + Double.random(in: -45...45)])
                try? await Task.sleep(for: .seconds(1.1))
            }
        }
    }
    override func startTrace(leftWrist: Bool) {
        recording?.cancel(); trace = .preparing
        recording = Task { [weak self] in
            try? await Task.sleep(for: .seconds(1)); guard !Task.isCancelled else { return }
            self?.trace = .waiting
            try? await Task.sleep(for: .seconds(1.5))
            let all = Sample.heartbeat(seconds: 30, bpm: 62)
            for i in 1...60 where !Task.isCancelled { self?.trace = .running(i * 100 / 60, pulse: 62, samples: Array(all.prefix(i * 50))); try? await Task.sleep(for: .seconds(0.25)) }
            if !Task.isCancelled { self?.trace = .done("sinusRhythm", pulse: 62, samples: all) }
        }
    }
    override func stopTrace() { recording?.cancel(); trace = .failed(.stopped) }
    override func restart() {
        awaitRestart()
        then(2.5) { [weak self] in self?.state = .connecting; self?.moved(.connecting); self?.then(3) { self?.state = .connected; self?.moved(.connected); self?.setLive(true) } }
    }
    override func rename(_ name: String) {
        let n = Band.clean(name); paired?.nickname = n.isEmpty ? nil : n
        guard !n.isEmpty else { naming = nil; return }
        naming = .waiting; Task { [weak self] in try? await Task.sleep(for: .seconds(1.5)); self?.naming = .done }
    }
    override func retry() {}
    override func wake() {}
    override func setRhythm() {}
    override func setNextAlarm(_ a: WakeAlarm?) {}
}
