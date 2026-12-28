import Foundation
import WhoopProtocol

/// Everything the band has measured, one file per day and band. There is no database: a day that breaks takes
/// nothing else with it, finished days never change again, and a backup only has to copy what is new.
///
///     recordings/<band>/2026/2026-12-24.day   finished, tightly packed, with a list of its contents
///     recordings/<band>/2026/2026-12-24.log   still coming in, only ever added to
///     damaged/                                 files that did not check out, kept in case they can be saved
public actor Vault {
    public nonisolated let folder: URL
    public private(set) var problems: [Problem] = []
    /// Old days that are thinned already, with the size of their file. A file of another size came from somewhere else and is looked at again.
    private var thin: [String: Int]?
    /// Files that can't be read whole. Looked at once each time the app runs.
    private var broken: Set<String> = []
    /// The day on which everything was in order. Nothing gets old enough before the next one.
    private var restsOn: Int?

    public struct Problem: Equatable, Sendable {
        public let file: String
        public let what: String
    }

    public struct Tidied: Equatable, Sendable {
        public var sealed = 0, thinned = 0, kept: [String] = []
        public init() {}
    }

    /// A finished day is packed two days later, once the band has surely sent everything.
    public static let sealAfterDays = 2
    /// After this many days motion is kept per half minute instead of per second.
    public static let thinAfterDays = 180

    private var recordings: URL { folder.appendingPathComponent("recordings") }

    public init(folder: URL) throws {
        self.folder = folder
        try FileManager.default.createDirectory(at: folder.appendingPathComponent("recordings"),
                                                withIntermediateDirectories: true)
    }

    // MARK: Adding

    /// Keeps a stretch from the band. When this returns, it is on the flash and the band may forget it;
    /// when it throws, the band must be asked to send it again.
    public func add(_ s: Streams, from band: String) throws {
        guard !s.isEmpty else { return }
        for (day, part) in Self.byDay(s) {
            let url = file(band, day, "log")
            let blocks = try Recording.blocks(part, .quick)
            guard !blocks.isEmpty else { continue }
            let fm = FileManager.default
            let isNew = !fm.fileExists(atPath: url.path)
            if isNew {
                restsOn = nil
                try fm.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
                guard fm.createFile(atPath: url.path, contents: nil) else { throw CocoaError(.fileWriteUnknown) }
            }
            let h = try FileHandle(forWritingTo: url)
            defer { try? h.close() }
            let end = try h.seekToEnd()
            do { try h.write(contentsOf: blocks); try Disk.flush(h) } catch {
                try? h.truncate(atOffset: end)   // A full disk must not leave half a block behind.
                throw error
            }
            if isNew { Disk.flushFolder(url.deletingLastPathComponent()) }
        }
    }

    // MARK: Reading

    public func read(_ band: String, from: Int, to: Int, _ parts: Set<Part> = Part.all) -> Streams {
        guard from <= to else { return Streams() }
        var out = Streams()
        for day in Self.day(from)...Self.day(to) { Merging.add(load(band, day, parts).streams, to: &out) }
        out.rr = RRTransportReconciler.reconcile(out.rr, whoop5: out.rr.contains { $0.srcChannel?.isWhoop5Transport ?? false })
        return Merging.slice(out, from: from, to: to)
    }

    private func load(_ band: String, _ day: Int, _ parts: Set<Part>) -> Recording.Read {
        var out = Recording.Read()
        for kind in ["day", "log"] {
            let url = file(band, day, kind)
            guard let d = try? Data(contentsOf: url) else { continue }
            let r = Recording.read(d, parts)
            Merging.add(r.streams, to: &out.streams)
            out.damage += r.damage; out.sealed = out.sealed || r.sealed
            for w in r.damage { note(url, w) }
        }
        return out
    }

    private func note(_ url: URL, _ what: String) {
        let p = Problem(file: name(url), what: what)
        if !problems.contains(p) { problems.append(p) }
    }

    // MARK: Keeping it small

    /// Packs finished days and thins old ones. Safe to stop at any point: every file is replaced whole.
    /// - Parameter looks: how many files may be opened at most, so that a long history never holds up a sync.
    public func tidy(now: Int = Int(Date().timeIntervalSince1970), limit: Int = .max, looks: Int = .max) throws -> Tidied {
        var done = Tidied(), looked = 0
        let today = Self.day(now)
        guard restsOn != today else { return done }
        let before = thin ?? readThin()
        var known = before
        defer { thin = known; if known != before { writeThin(known) } }
        for f in files() {
            guard done.sealed + done.thinned < limit, looked < looks else { return done }
            guard let (band, day) = place(f), !broken.contains(f.path) else { continue }
            let age = today - day
            if f.pathExtension == "log", age >= Self.sealAfterDays {
                looked += 1
                let r = load(band, day, Part.all)
                if !r.damage.isEmpty { try setAside(band, day); done.kept.append(Self.key(day)) }
                let s = age >= Self.thinAfterDays ? Recording.thinned(r.streams) : Recording.finished(r.streams)
                guard !s.isEmpty else { broken.insert(f.path); continue }
                try write(s, to: file(band, day, "day"))
                try FileManager.default.removeItem(at: f)
                if age >= Self.thinAfterDays { let packed = file(band, day, "day"); known[name(packed)] = Self.size(packed) }
                done.sealed += 1
            } else if f.pathExtension == "day", age >= Self.thinAfterDays {
                guard known[name(f)] != Self.size(f) else { continue }
                looked += 1
                guard let d = try? Data(contentsOf: f) else { broken.insert(f.path); continue }
                // Cheap look first: a thinned day has at most one motion row per half minute.
                let m = Recording.read(d, [.motion, .extra5, .extra4, .breath])
                guard m.streams.gravity.count > 2_880 || !m.streams.v18Aux.isEmpty || !m.streams.whoop4Aux.isEmpty
                        || !m.streams.resp.isEmpty else {
                    if m.damage.isEmpty { known[name(f)] = Self.size(f) } else { broken.insert(f.path) }
                    continue
                }
                let r = Recording.read(d)
                guard r.damage.isEmpty else { for w in r.damage { note(f, w) }; broken.insert(f.path); continue }
                try write(Recording.thinned(r.streams), to: f)
                known[name(f)] = Self.size(f)
                done.thinned += 1
            }
        }
        restsOn = today
        return done
    }

    // Only a note to save work. Without it everything is looked at once more.
    private var thinList: URL { folder.appendingPathComponent("thinned") }
    private func readThin() -> [String: Int] {
        let lines = ((try? String(contentsOf: thinList, encoding: .utf8)) ?? "").split(separator: "\n").map { $0.split(separator: " ") }
        return Dictionary(lines.compactMap { l in l.count == 2 ? Int(l[1]).map { (String(l[0]), $0) } : nil }, uniquingKeysWith: { $1 })
    }
    private func writeThin(_ all: [String: Int]) { try? Data(all.sorted { $0.key < $1.key }.map { "\($0) \($1)" }.joined(separator: "\n").utf8).write(to: thinList, options: .atomic) }
    /// Asked anew each time. A URL remembers the size from before a change.
    private static func size(_ f: URL) -> Int { (try? FileManager.default.attributesOfItem(atPath: f.path))?[.size] as? Int ?? -1 }

    /// Writes a finished day and only believes it once it reads back complete.
    private func write(_ s: Streams, to url: URL) throws {
        let d = try Recording.sealed(s)
        let back = Recording.read(d)
        guard back.damage.isEmpty, Part.allCases.allSatisfy({ $0.count(in: back.streams) == $0.count(in: s) }) else {
            throw Damaged("\(name(url)) did not read back complete")
        }
        try Disk.replace(url, with: d)
    }

    /// Copies a day's files out of the way before something new is written in their place.
    private func setAside(_ band: String, _ day: Int) throws {
        let fm = FileManager.default
        let to = folder.appendingPathComponent("damaged")
        try fm.createDirectory(at: to, withIntermediateDirectories: true)
        for kind in ["day", "log"] {
            let f = file(band, day, kind)
            guard fm.fileExists(atPath: f.path) else { continue }
            let t = to.appendingPathComponent("\(band)-\(f.lastPathComponent)-\(Int(Date().timeIntervalSince1970))")
            if !fm.fileExists(atPath: t.path) { try fm.copyItem(at: f, to: t) }
        }
    }

    // MARK: Looking after it

    /// Reads every file from start to end. Slow on a long history: meant for a night on the charger.
    public func inspect() -> [Problem] {
        problems = []
        for f in files() {
            guard let d = try? Data(contentsOf: f) else { note(f, "not readable"); continue }
            for w in Recording.read(d).damage { note(f, w) }
        }
        return problems
    }

    public func days(of band: String) -> [String] {
        Array(Set(files().compactMap(place).filter { $0.0 == band }.map(\.1))).sorted().map(Self.key)
    }

    public func bands() -> [String] { Array(Set(files().compactMap(place).map(\.0))).sorted() }

    /// Adds a day file from a backup or the Mac. What is here already stays; what is missing or broken is filled in.
    public func take(_ data: Data, band: String, day: Int) throws {
        restsOn = nil; broken = []
        let r = Recording.read(data)
        guard !r.streams.isEmpty else { throw Damaged("nothing readable in the copy of \(Self.key(day))") }
        let here = load(band, day, Part.all)
        if !here.damage.isEmpty { try setAside(band, day) }
        let both = Merging.join(here.streams, r.streams)
        try write(both, to: file(band, day, "day"))
        let log = file(band, day, "log")
        if FileManager.default.fileExists(atPath: log.path) { try FileManager.default.removeItem(at: log) }
        problems.removeAll { $0.file.contains(Self.key(day)) && $0.file.contains(band) }
    }

    /// Adds recordings from elsewhere, day by day. What is here already stays, so the same ones can be added twice.
    public func fill(_ s: Streams, from band: String) throws {
        for (day, part) in Self.byDay(s) {
            let here = load(band, day, Part.all).streams, both = Merging.join(here, part)
            guard both != here else { continue }
            try take(Recording.sealed(both), band: band, day: day)
        }
    }

    /// The last day a band has recorded something on.
    public func last(_ band: String) -> Int? { files().compactMap(place).filter { $0.0 == band }.map(\.1).max() }

    /// Forgets all recordings of a band.
    public func remove(_ band: String) throws {
        let f = recordings.appendingPathComponent(Self.safe(band))
        if FileManager.default.fileExists(atPath: f.path) { try FileManager.default.removeItem(at: f) }
    }

    /// Two parts, before a time and from it on.
    public static func split(_ s: Streams, at t: Int) -> (Streams, Streams) { let v = Merging.sorted(s); return (Merging.slice(v, from: 0, to: t - 1), Merging.slice(v, from: t, to: 1 << 40)) }

    // MARK: Files and days

    private func files() -> [URL] {
        let e = FileManager.default.enumerator(at: recordings, includingPropertiesForKeys: [.fileSizeKey])
        return (e?.compactMap { $0 as? URL } ?? []).filter { ["day", "log"].contains($0.pathExtension) }
            .sorted { $0.path < $1.path }
    }

    private func file(_ band: String, _ day: Int, _ kind: String) -> URL {
        let k = Self.key(day)
        return recordings.appendingPathComponent(Self.safe(band)).appendingPathComponent(String(k.prefix(4)))
            .appendingPathComponent("\(k).\(kind)")
    }

    private func place(_ f: URL) -> (String, Int)? {
        let c = f.pathComponents
        guard c.count >= 3, let d = Self.day(key: f.deletingPathExtension().lastPathComponent) else { return nil }
        return (c[c.count - 3], d)
    }

    private func name(_ f: URL) -> String { f.pathComponents.suffix(3).joined(separator: "/") }

    /// A band's name becomes a folder's name, so nothing in it may reach outside.
    public static func safe(_ s: String) -> String {
        let ok = String(s.map { $0.isASCII && ($0.isLetter || $0.isNumber || $0 == "-") ? $0 : "-" })
        return ok.isEmpty ? "band" : ok
    }

    /// Days are counted in UTC: travel and clock changes never move a recording to another file.
    public static func day(_ ts: Int) -> Int { Int((Double(ts) / 86_400).rounded(.down)) }

    private static let calendar: Calendar = {
        var c = Calendar(identifier: .gregorian); c.timeZone = TimeZone(identifier: "UTC")!; return c
    }()

    public static func key(_ day: Int) -> String {
        let c = calendar.dateComponents([.year, .month, .day], from: Date(timeIntervalSince1970: Double(day) * 86_400))
        return String(format: "%04d-%02d-%02d", c.year!, c.month!, c.day!)
    }

    public static func day(key: String) -> Int? {
        let p = key.split(separator: "-").compactMap { Int($0) }
        guard p.count == 3, let d = calendar.date(from: DateComponents(year: p[0], month: p[1], day: p[2])) else { return nil }
        return day(Int(d.timeIntervalSince1970))
    }

    private static func byDay(_ s: Streams) -> [(Int, Streams)] {
        var ts: Set<Int> = []
        func see<T>(_ v: [T], _ t: (T) -> Int) { for x in v { ts.insert(day(t(x))) } }
        see(s.hr) { $0.ts }; see(s.rr) { $0.ts }; see(s.gravity) { $0.ts }; see(s.skinTemp) { $0.ts }
        see(s.spo2) { $0.ts }; see(s.resp) { $0.ts }; see(s.steps) { $0.ts }; see(s.sleepState) { $0.ts }
        see(s.ppgHr) { $0.ts }; see(s.battery) { $0.ts }; see(s.v18Aux) { $0.ts }; see(s.whoop4Aux) { $0.ts }
        see(s.ecgWaveform) { $0.ts }; see(s.events) { $0.ts }
        let ordered = Merging.sorted(s)
        return ts.sorted().map { ($0, Merging.slice(ordered, from: $0 * 86_400, to: $0 * 86_400 + 86_399)) }
    }
}
