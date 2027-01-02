import CoreBluetooth
import Foundation
import os
@preconcurrency import WhoopProtocol

/// The band this phone belongs to, remembered between launches.
public struct Paired: Codable, Equatable, Sendable {
    /// The phone's own name for the band.
    public let peripheral: UUID
    public let family: String
    public var name: String
    /// Where its recordings are kept. The serial number, so that another phone gets the same one.
    public var id: String
    public var facts = Facts()
    /// "4.0", "5.0" or "MG". Nil while a band of the fifth generation has not said which of the two it is.
    public var model: String?
    /// What the person calls it.
    public var nickname: String?

    public init(peripheral: UUID, family: String, name: String, id: String, model: String? = nil) { self.peripheral = peripheral; self.family = family; self.name = name; self.id = id; self.model = model }
}

/// The Bluetooth side: finds the band, keeps the connection and passes everything between it and `Session`.
public final class Band: NSObject, @unchecked Sendable {
    public enum State: Equatable, Sendable {
        case off, denied, none, searching, connecting, connected
        /// The band turned this phone down several times: another app holds it, or an old pairing is in the way.
        case refused
    }
    public struct Found: Identifiable, Equatable, Sendable {
        public let id: UUID, name: String, family: DeviceFamily, signal: Int
        /// Another app on this phone, usually WHOOP's, is connected to it right now.
        public var isHeld = false
        public var model: String? { Band.model(family, name) }

        public init(id: UUID, name: String, family: DeviceFamily, signal: Int, isHeld: Bool = false) { self.id = id; self.name = name; self.family = family; self.signal = signal; self.isHeld = isHeld }
    }

    /// The one band that can only be the person's own: the only free one, or one that is far closer than any other.
    public static func obvious(_ found: [Found]) -> Found? {
        let free = found.filter { !$0.isHeld }.sorted { $0.signal > $1.signal }
        guard let first = free.first else { return nil }
        return free.count == 1 && !found.contains(where: \.isHeld) || free.count > 1 && first.signal > -60 && first.signal - free[1].signal >= 18 ? first : nil
    }

    /// The serial number tells the MG from the 5.0. It is also part of the name, unless the person changed that.
    static func model(_ family: DeviceFamily, _ serial: String?, hardware: String? = nil, number: String? = nil) -> String? {
        if family == .whoop4 { return "4.0" }
        switch Whoop5Variant.from(serial: serial, hardwareRevision: hardware, modelNumber: number) { case .mg: return "MG"; case .fiveZero: return "5.0"; case .unknown: return nil }
    }
    public struct Handlers: Sendable {
        /// Saves a chunk. Only when it returns without an error the band may forget it.
        public var save: @Sendable (Chunk, _ band: String) async throws -> Void
        public var state: @Sendable (State) -> Void
        public var found: @Sendable ([Found]) -> Void
        public var paired: @Sendable (Paired) -> Void
        public var pulse: @Sendable (Int) -> Void
        public var sync: @Sendable (Sync) -> Void
        /// The times between beats, in milliseconds, while the pulse is live.
        public var beats: @Sendable ([Double]) -> Void = { _ in }
        public var tapped: @Sendable () -> Void = {}
        public var trace: @Sendable (Trace) -> Void = { _ in }
        /// Whether a 5.0 or MG took the new name over.
        public var named: @Sendable (Bool) -> Void = { _ in }
        /// The phone still has a pairing the band no longer knows. Only the person can remove it, in the Settings app.
        public var stale: @Sendable (Bool) -> Void = { _ in }
        /// A step of the connection, in words for whoever looks for a fault. Never has a name, a number of the band or a value of the body.
        public var step: @Sendable (String) -> Void = { _ in }
        public init(save: @escaping @Sendable (Chunk, String) async throws -> Void, state: @escaping @Sendable (State) -> Void, found: @escaping @Sendable ([Found]) -> Void,
                    paired: @escaping @Sendable (Paired) -> Void, pulse: @escaping @Sendable (Int) -> Void, sync: @escaping @Sendable (Sync) -> Void) {
            self.save = save; self.state = state; self.found = found; self.paired = paired; self.pulse = pulse; self.sync = sync
        }
    }

    private static let heart = CBUUID(string: "180D"), rate = CBUUID(string: "2A37"), power = CBUUID(string: "180F"), level = CBUUID(string: "2A19"),
                       about = CBUUID(string: "180A"), serial = CBUUID(string: "2A25"), modelNumber = CBUUID(string: "2A24"), hardware = CBUUID(string: "2A27")
    private static let families = Dictionary(uniqueKeysWithValues: DeviceFamily.allCases.map { (CBUUID(string: $0.serviceUUIDString), $0) })
    private static let mostRefusals = 5
    /// Somebody is looking at the page that connects a band and may be about to tap it, so there is no giving up.
    private var isPatient = false
    /// The band refused once on this connection and is asked a second time.
    private var hasRefused = false
    /// What a band of the fifth generation only shows after it was paired. Asking earlier disturbs the pairing.
    private var later: [CBCharacteristic] = []

    private let queue = DispatchQueue(label: "pulse.band"), log = Logger(subsystem: "Pulse", category: "band"), handlers: Handlers
    private var central: CBCentralManager!, peripheral: CBPeripheral?, session: Session?, paired: Paired?, connection = 0
    private var write: CBCharacteristic?, channels: [CBCharacteristic] = [], open: Set<CBUUID> = [], parts: [CBUUID: Reassembler] = [:]
    private var found: [UUID: (Found, CBPeripheral)] = [:], searching = false, searches = 0, refusals = 0, timer: DispatchWorkItem?
    private var alarm: Date??, wake = Wake(), rhythm = 900.0, live = false, rateChannel: CBCharacteristic?, unsent: [[UInt8]] = [], told: [CBUUID: String] = [:], taps: [Int] = [], isTracing = false
    /// When a transfer last reached the present, and whether one is wished for as soon as there is a connection.
    private var synced: Double?, isWanted = false
    private var state = State.none { didSet { if state != oldValue { handlers.state(state) } } }

    /// Creating it asks for Bluetooth, so do that when the person wants a band.
    public init(paired: Paired?, alarm: Date??, wake: Wake = Wake(), synced: Date? = nil, handlers: Handlers) {
        self.synced = paired == nil ? nil : synced?.timeIntervalSince1970
        self.paired = paired; self.alarm = alarm; self.wake = wake; self.handlers = handlers
        super.init()
        var options: [String: Any] = [CBCentralManagerOptionShowPowerAlertKey: false]
        #if os(iOS)
        // Lets iOS start Pulse again for the band after it was closed to free memory.
        options[CBCentralManagerOptionRestoreIdentifierKey] = "pulse.band"
        #endif
        central = CBCentralManager(delegate: self, queue: queue, options: options)
    }

    // MARK: Wishes

    public func search() { queue.async { self.searching = true; self.searches += 1; self.found = [:]; self.look() } }

    public func stopSearching() {
        queue.async {
            self.searching = false
            if self.central.state == .poweredOn { self.central.stopScan() }
            if self.state == .searching { self.state = .none }
        }
    }

    public func pair(_ id: UUID) {
        queue.async {
            guard let (f, p) = self.found[id] else { return }
            self.searching = false; self.central.stopScan(); self.refusals = 0
            self.letGo(); self.synced = nil
            self.paired = self.paired(for: f)
            self.connect(p)
        }
    }

    public func paired(for f: Found) -> Paired { Paired(peripheral: f.id, family: f.family.rawValue, name: f.name, id: Self.known(f.id) ?? Self.id(f.name, f.id), model: f.model) }

    /// While this is on, a band that turns the phone down is asked again and again, until it is in pairing mode.
    public func setPatient(_ on: Bool) {
        queue.async {
            guard self.isPatient != on else { return }
            self.isPatient = on
            if on, self.state == .refused { self.refusals = 0; self.reconnect() }
        }
    }

    /// Forgets the band. Its recordings stay.
    public func unpair() { queue.async { self.letGo(); self.paired = nil; self.state = self.idle } }

    /// Tries again after the band turned this phone down.
    public func retry() { queue.async { self.refusals = 0; self.reconnect() } }

    public func syncNow() { queue.async { if self.session == nil { self.isWanted = true }; self.run { $0.syncNow(now: $1) } } }
    /// How many seconds lie between two rounds of history.
    public func setRhythm(_ seconds: Double) { queue.async { guard self.rhythm != seconds else { return }; self.rhythm = seconds; self.run { $0.setRhythm(seconds, now: $1) } } }
    public func buzz(_ times: Int = 2) { queue.async { self.run { $0.buzz(times, now: $1) } } }
    public func buzz(like feel: WakeFeel) { queue.async { self.run { $0.buzz(like: feel, now: $1) } } }
    public func stopBuzz() { queue.async { self.run { $0.stopBuzz(now: $1) } } }
    public func restart() { queue.async { self.run { $0.restart(now: $1) } } }
    /// Nil takes the person's name for it away again.
    public func rename(_ name: String?) {
        queue.async {
            guard let p = self.paired else { return }
            let name = name.map { Self.clean($0) }.flatMap { $0.isEmpty ? nil : $0 }
            self.paired?.nickname = name
            self.handlers.paired(self.paired!)
            guard let name, self.state == .connected else { return }
            Self.remember(p.id, for: p.peripheral)
            self.run { $0.rename(name, now: $1) }
        }
    }
    /// As long as fits in what a WHOOP 4.0 sends out, 24 bytes, without cutting a letter in half.
    public static func clean(_ name: String, most: Int = 24) -> String {
        var n = String(String.UnicodeScalarView(name.unicodeScalars.map { CharacterSet.controlCharacters.contains($0) && $0 != "\u{200D}" ? " " : $0 })).trimmingCharacters(in: .whitespacesAndNewlines)
        while n.utf8.count > most { n.removeLast() }
        return n.trimmingCharacters(in: .whitespaces)
    }
    /// A renamed band no longer has its serial number in its name. Without this it would count as another one when it is paired again.
    private static let numbers = "bandNumbers"
    static func remember(_ id: String, for peripheral: UUID, in store: UserDefaults = .standard) {
        var all = store.dictionary(forKey: numbers) as? [String: String] ?? [:]
        all[peripheral.uuidString] = id; store.set(all, forKey: numbers)
    }
    static func known(_ peripheral: UUID, in store: UserDefaults = .standard) -> String? { (store.dictionary(forKey: numbers) as? [String: String])?[peripheral.uuidString] }

    public func startTrace(leftWrist: Bool) { queue.async { if self.state == .connected { self.run { $0.startTrace(leftWrist: leftWrist, now: $1) } } else { self.handlers.trace(.failed(.lost)) } } }
    public func stopTrace() { queue.async { self.run { $0.stopTrace(now: $1) } } }
    public func setAlarm(_ at: Date?, _ wake: Wake = Wake()) { queue.async { self.alarm = .some(at); self.wake = wake; self.run { $0.setAlarm(at, wake, now: $1) } } }

    /// The pulse of this moment. Costs the band power, so only while somebody looks at it.
    public func setLive(_ on: Bool) {
        queue.async {
            self.live = on
            if let c = self.rateChannel { self.peripheral?.setNotifyValue(on, for: c) }
            self.run { $0.setLive(on, now: $1) }
        }
    }

    // MARK: Inside, always on `queue`

    /// Whether a message has everything its first byte announces, and no half beat at the end. One that was cut off says nothing reliable.
    private static func isWhole(_ b: [UInt8]) -> Bool {
        guard let flags = b.first else { return false }
        let fixed = 2 + (flags & 1 == 0 ? 0 : 1) + (flags & 8 == 0 ? 0 : 2)
        return b.count >= fixed && (flags & 16 == 0 || (b.count - fixed) % 2 == 0)
    }

    static func pulse(_ b: [UInt8]) -> Int? {
        guard isWhole(b) else { return nil }
        let v = b[0] & 1 == 0 ? Int(b[1]) : Int(b[1]) | Int(b[2]) << 8
        return 25...240 ~= v ? v : nil
    }

    /// The same message also has the times between the beats. The standard counts in 1024ths of a second, but a WHOOP 5.0 sends milliseconds.
    static func beats(_ b: [UInt8], _ family: DeviceFamily?) -> [Double] {
        guard isWhole(b), let flags = b.first, flags & 16 != 0 else { return [] }
        let from = 1 + (flags & 1 == 0 ? 1 : 2) + (flags & 8 == 0 ? 0 : 2)
        guard b.count >= from + 2 else { return [] }
        return stride(from: from, to: b.count - 1, by: 2).map { Double(Int(b[$0]) | Int(b[$0 + 1]) << 8) * (family == .whoop5 ? 1 : 1_000 / 1_024) }.filter { 250...2_500 ~= $0 }
    }

    /// "WHOOP 4A0123456" advertises its serial number.
    static func id(_ name: String, _ id: UUID) -> String {
        let last = name.split(separator: " ").last.map(String.init) ?? ""
        return last.count >= 8 && last.allSatisfy { $0.isASCII && ($0.isLetter || $0.isNumber) } ? last.uppercased() : String(id.uuidString.prefix(8))
    }

    /// What is going on while nothing is: a wish can't change that Bluetooth is off, and iOS doesn't say it a second time.
    static func idle(_ s: CBManagerState) -> State { switch s { case .poweredOn, .unknown: .none; case .unauthorized: .denied; default: .off } }
    private var idle: State { Self.idle(central.state) }

    private var now: Double { Date().timeIntervalSince1970 }

    private func look() {
        guard central.state == .poweredOn else { state = idle; return }
        state = .searching
        central.scanForPeripherals(withServices: Array(Self.families.keys), options: [CBCentralManagerScanOptionAllowDuplicatesKey: false])
        lookForHeld()
    }

    /// A band the WHOOP app is connected to does not advertise, but the phone knows it. Asked again and again, to notice when it is let go.
    private func lookForHeld() {
        guard searching, central.state == .poweredOn else { return }
        var held: Set<UUID> = []
        for (s, f) in Self.families { for p in central.retrieveConnectedPeripherals(withServices: [s]) { held.insert(p.identifier); note(p, p.name ?? "WHOOP", f, 0, isHeld: true) } }
        let gone = found.filter { $0.value.0.isHeld && !held.contains($0.key) }.map(\.key)
        if !gone.isEmpty { gone.forEach { found[$0] = nil }; tell() }
        queue.asyncAfter(deadline: .now() + 2) { [weak self, searches] in if self?.searches == searches { self?.lookForHeld() } }
    }

    private func note(_ p: CBPeripheral, _ name: String, _ family: DeviceFamily, _ signal: Int, isHeld: Bool = false) {
        let new = Found(id: p.identifier, name: name, family: family, signal: signal, isHeld: isHeld)
        guard found[p.identifier]?.0 != new else { return }
        found[p.identifier] = (new, p)
        tell()
    }

    private func tell() { handlers.found(found.values.map(\.0).sorted { $0.signal > $1.signal }) }

    private func reconnect() {
        guard central.state == .poweredOn else { state = idle; return }
        guard let paired else { return }
        if let p = peripheral, p.state == .connected || p.state == .connecting { return }
        guard let p = central.retrievePeripherals(withIdentifiers: [paired.peripheral]).first else { state = .none; return }
        connect(p)
    }

    /// Has no time limit: iOS connects whenever the band is near again, even while Pulse is not running.
    private func connect(_ p: CBPeripheral) {
        // Goes on by itself as soon as Bluetooth is on.
        guard central.state == .poweredOn else { state = idle; return }
        peripheral = p; p.delegate = self; state = .connecting
        if p.state == .connected { begin(p) } else { central.connect(p, options: nil) }
    }

    private func letGo() {
        ended()
        if let p = peripheral, central.state == .poweredOn { central.cancelPeripheralConnection(p) }
        peripheral = nil
    }

    private func ended() {
        connection += 1
        timer?.cancel(); timer = nil
        // What was cut off goes on right after the next connection.
        if case .running = session?.sync { synced = nil; handlers.sync(.idle) }
        if isTracing { isTracing = false; handlers.trace(.failed(.lost)) }
        session = nil; write = nil; channels = []; open = []; parts = [:]; rateChannel = nil; unsent = []; told = [:]; later = []; hasRefused = false
    }

    private func run(_ step: (inout Session, Double) -> [Act]) {
        guard var s = session else { return }
        let acts = step(&s, now)
        session = s
        acts.forEach(perform)
        timer?.cancel(); timer = nil
        guard let at = session?.wakeAt, at.isFinite else { return }
        let w = DispatchWorkItem { [weak self] in self?.run { $0.tick(now: $1) } }
        timer = w
        queue.asyncAfter(deadline: .now() + max(0.05, at - now), execute: w)
    }

    private func perform(_ a: Act) {
        switch a {
        case let .write(f, confirmed):
            guard let p = peripheral, let c = write else { return }
            if confirmed || !c.properties.contains(.writeWithoutResponse) { p.writeValue(Data(f), for: c, type: .withResponse) } else { unsent.append(f); flush() }
        case .subscribe:
            report("Paired")
            handlers.stale(false)
            later.forEach(ask); later = []
            open = Set(channels.map(\.uuid))
            // After iOS restarted the app, channels say they are open but bring nothing until they are opened again.
            for c in channels { if c.isNotifying { peripheral?.setNotifyValue(false, for: c) }; peripheral?.setNotifyValue(true, for: c) }
            if live, let c = rateChannel { peripheral?.setNotifyValue(true, for: c) }
        case let .save(c):
            guard let band = paired?.id else { return }
            let link = connection
            Task { [handlers, log] in
                var ok = true
                do { try await handlers.save(c, band) } catch { ok = false; log.error("Not saved: \(error)") }
                self.queue.async { if self.connection == link { self.run { $0.saved(c.number, ok: ok, now: $1) } } }
            }
        case let .pulse(b): handlers.pulse(b)
        case let .facts(f):
            guard paired != nil, paired?.facts != f else { return }
            paired?.facts = f
            // Named after the phone's number only until the band tells its own, and only before anything is stored.
            handlers.paired(paired!)
        case let .sync(s):
            if case let .done(at) = s { refusals = 0; synced = at.timeIntervalSince1970 }
            handlers.sync(s)
        case let .tap(t): if !taps.contains(t) { taps.append(t); taps = taps.suffix(20); handlers.tapped() }
        case let .trace(t): isTracing = !t.isOver; handlers.trace(t)
        case let .named(ok): report(ok ? "Name taken over" : "Name refused"); handlers.named(ok)
        case .refused: turnedDown()
        case let .log(t): report(t)
        }
    }

    private func flush() {
        while let p = peripheral, let c = write, !unsent.isEmpty, p.canSendWriteWithoutResponse { p.writeValue(Data(unsent.removeFirst()), for: c, type: .withoutResponse) }
    }

    private func turnedDown() {
        // iOS may be pairing at this very moment, so the connection stays and the band is asked once more.
        let link = connection
        if !hasRefused {
            hasRefused = true
            queue.asyncAfter(deadline: .now() + 2) { if self.connection == link { self.run { $0.start(now: $1) } } }
            return
        }
        // The rest happens in `gone`.
        if let p = peripheral { central.cancelPeripheralConnection(p) }
    }

    private func ask(_ c: CBCharacteristic) {
        peripheral?.readValue(for: c)
        if c.uuid == Self.level { peripheral?.setNotifyValue(true, for: c) }
    }

    private func report(_ step: String) { log.info("\(step)"); handlers.step(step) }
    private static func words(_ e: Error?) -> String { e.map { let n = $0 as NSError; return "\(n.domain) \(n.code)" } ?? "no error" }

    private func setLevel(_ v: Double) {
        guard paired != nil, session?.family == .whoop5, 0...100 ~= v, paired?.facts.battery != v else { return }
        paired?.facts.battery = v
        handlers.paired(paired!)
    }
}

extension Band: CBCentralManagerDelegate, CBPeripheralDelegate {
    public func centralManager(_ central: CBCentralManager, willRestoreState dict: [String: Any]) {
        guard let paired, let p = (dict[CBCentralManagerRestoredStatePeripheralsKey] as? [CBPeripheral])?.first(where: { $0.identifier == paired.peripheral }) else { return }
        peripheral = p; p.delegate = self
    }

    public func centralManagerDidUpdateState(_ central: CBCentralManager) {
        switch central.state {
        case .poweredOn:
            if searching { look() } else if let p = peripheral, p.state == .connected {
                // Handed back by iOS after a restart. The conversation starts anew, nothing is lost by that.
                connect(p)
            } else if paired != nil { reconnect() } else { state = .none }
        default:
            ended(); state = Self.idle(central.state)
            // Without Bluetooth nothing is near any more.
            if !found.isEmpty { found = [:]; tell() }
        }
    }

    public func centralManager(_ central: CBCentralManager, didDiscover p: CBPeripheral, advertisementData: [String: Any], rssi: NSNumber) {
        guard let services = advertisementData[CBAdvertisementDataServiceUUIDsKey] as? [CBUUID], let family = services.lazy.compactMap({ Self.families[$0] }).first else { return }
        note(p, advertisementData[CBAdvertisementDataLocalNameKey] as? String ?? p.name ?? "WHOOP", family, rssi.intValue)
    }

    public func centralManager(_ central: CBCentralManager, didConnect p: CBPeripheral) { report("Connected"); begin(p) }

    private func begin(_ p: CBPeripheral) {
        p.discoverServices(nil)
        // Long enough to answer the question iOS asks when it pairs. After that a stuck start is better begun again.
        let link = connection
        queue.asyncAfter(deadline: .now() + 60) { if self.connection == link, self.state != .connected, p.state == .connected { self.central.cancelPeripheralConnection(p) } }
    }

    public func centralManager(_ central: CBCentralManager, didFailToConnect p: CBPeripheral, error: Error?) { gone(p, error) }
    public func centralManager(_ central: CBCentralManager, didDisconnectPeripheral p: CBPeripheral, error: Error?) { gone(p, error) }

    private func gone(_ p: CBPeripheral, _ error: Error?) {
        guard p.identifier == peripheral?.identifier else { return }
        let code = (error as? CBError)?.code, isStale = code == .peerRemovedPairingInformation
        // A band that isn't in pairing mode often gives no answer at all and hangs up after three seconds.
        let isRefusal = isStale || code == .encryptionTimedOut || hasRefused && session?.phase != .ready || session?.phase == .bonding
        report("Ended: \(Self.words(error)), \(session.map { "\($0.phase)" } ?? "before the first message")")
        guard central.state == .poweredOn else { ended(); state = idle; return }
        if isRefusal { refusals += 1; if isPatient || refusals >= 2 { state = .refused } }
        if isStale { handlers.stale(true) }
        ended()
        if isPatient, paired != nil, refusals > 0 {
            let link = connection
            queue.asyncAfter(deadline: .now() + 1.5) { if self.connection == link, self.paired != nil, self.central.state == .poweredOn { self.central.connect(p, options: nil) } }
            return
        }
        guard refusals < Self.mostRefusals, paired != nil else { state = paired == nil ? .none : .refused; return }
        // Shorter than the ten seconds iOS lets the app run after a disconnection. A longer wait would only end when the person opens the app.
        let wait = min(Double(refusals) * 2, 6), link = connection
        if refusals == 0 { state = .connecting; central.connect(p, options: nil) } else {
            queue.asyncAfter(deadline: .now() + wait) { if self.connection == link, self.paired != nil, self.central.state == .poweredOn { self.central.connect(p, options: nil) } }
        }
    }

    public func peripheral(_ p: CBPeripheral, didDiscoverServices error: Error?) {
        for s in p.services ?? [] where Self.families[s.uuid] != nil || [Self.heart, Self.power, Self.about].contains(s.uuid) { p.discoverCharacteristics(nil, for: s) }
    }

    public func peripheral(_ p: CBPeripheral, didDiscoverCharacteristicsFor s: CBService, error: Error?) {
        guard p.identifier == peripheral?.identifier else { return }
        let all = s.characteristics ?? []
        if let family = Self.families[s.uuid] {
            write = all.first { $0.uuid == CBUUID(string: family.commandCharacteristicUUIDString) }
            channels = all.filter { $0.uuid != write?.uuid && $0.properties.contains(.notify) }
            channels.forEach { parts[$0.uuid] = Reassembler(family: family) }
            guard write != nil, session == nil else { return }
            session = Session(family: family, facts: paired?.facts ?? Facts(), alarm: alarm, wake: wake, rhythm: rhythm, synced: synced, isWanted: isWanted)
            isWanted = false
            if live { run { $0.setLive(true, now: $1) } }
            report("First message, \(family.rawValue)")
            run { $0.start(now: $1) }
        }
        for c in all {
            if c.uuid == Self.rate { rateChannel = c; if live, state == .connected { p.setNotifyValue(true, for: c) } }
            if [Self.level, Self.serial, Self.modelNumber, Self.hardware].contains(c.uuid) {
                if paired?.family == DeviceFamily.whoop5.rawValue, session.map({ [.new, .bonding].contains($0.phase) }) ?? true { later.append(c) } else { ask(c) }
            }
        }
    }

    public func peripheral(_ p: CBPeripheral, didWriteValueFor c: CBCharacteristic, error: Error?) {
        if let error { report("Write failed: \(Self.words(error))") }
        run { $0.written(ok: error == nil, now: $1) }
    }

    public func peripheralIsReady(toSendWriteWithoutResponse p: CBPeripheral) { flush() }

    public func peripheral(_ p: CBPeripheral, didUpdateNotificationStateFor c: CBCharacteristic, error: Error?) {
        if let error { report("Channel not opened: \(Self.words(error))") }
        guard c.isNotifying || error != nil, open.remove(c.uuid) != nil, open.isEmpty else { return }
        state = .connected; refusals = 0
        report("Ready")
        run { $0.subscribed(now: $1) }
    }

    public func peripheral(_ p: CBPeripheral, didUpdateValueFor c: CBCharacteristic, error: Error?) {
        guard error == nil, let d = c.value else { return }
        let b = [UInt8](d)
        switch c.uuid {
        case Self.rate:
            if let v = Self.pulse(b) { handlers.pulse(v) }
            let beats = Self.beats(b, session?.family); if !beats.isEmpty { handlers.beats(beats) }
        case Self.level: if let v = b.first { setLevel(Double(v)) }
        case Self.serial, Self.modelNumber, Self.hardware:
            told[c.uuid] = String(decoding: b, as: UTF8.self)
            guard let family = paired.flatMap({ DeviceFamily(rawValue: $0.family) }), let model = Self.model(family, told[Self.serial], hardware: told[Self.hardware], number: told[Self.modelNumber]), paired?.model != model else { return }
            paired?.model = model
            handlers.paired(paired!)
        default:
            guard let part = parts[c.uuid] else { return }
            let drops = part.headerChecksumDrops + part.belowMinimumLengthDrops, all = part.feed(b)
            if part.headerChecksumDrops + part.belowMinimumLengthDrops > drops { session?.skipped() }
            for f in all { run { $0.received(f, now: $1) } }
        }
    }
}
