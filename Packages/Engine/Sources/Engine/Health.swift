import Foundation
import Vault

/// The average pulse of a few minutes.
public struct PulsePoint: Equatable, Identifiable, Sendable {
    public let start: Int, bpm: Double
    /// Counts up after each gap, so a line isn't drawn across it.
    public let stretch: Int
    public var id: Int { start }
}

/// What the app learned from a WHOOP export: the person's own constants, how close they come, and WHOOP's scores to compare with.
public struct Tuning: Codable, Equatable, Sendable {
    public var formulas = Formulas(), report = Formulas.Report(), whoop: [WhoopDay] = []

    public init() {}
}

/// Everything the screens ask for, in one folder that can be copied as it is.
public actor Health {
    public nonisolated let folder: URL
    public let vault: Vault, results: Results, notebook: Notebook
    public internal(set) var tuning = Tuning(), person = Person(), wishes = Wishes(), corrections: [String: Correction] = [:]
    /// Which kind each band is, by its id. The kinds measure some things on different scales.
    var families: [String: String] = [:]
    /// Days with recordings that are not calculated yet. Kept on disk, because the app can be stopped in between.
    var unscored: Set<Int> = []
    /// Calculated, but not on the disk yet. They still count as unscored there.
    var unsaved: Set<Int> = []
    /// What a band had recorded before it was connected here, and what the person said about it.
    public internal(set) var claims: [String: Claim] = [:]

    /// Where the phone was. Nil until it was asked for, as with the sample.
    public internal(set) var zones: Zones?

    public init(folder: URL) throws {
        self.folder = folder
        Self.mend(folder)
        vault = try Vault(folder: folder)
        results = try Results(folder: folder)
        notebook = Notebook(folder: folder)
        wishes = Self.read(Wishes.self, folder, "wishes") ?? Wishes()
        tuning = Self.read(Tuning.self, folder, "tuning") ?? Tuning()
        person = Self.read(Person.self, folder, "person") ?? Person()
        corrections = Self.read([String: Correction].self, folder, "corrections") ?? [:]
        families = Self.read([String: String].self, folder, "bands") ?? [:]
        claims = Self.read([String: Claim].self, folder, "claims") ?? [:]
        unscored = Set((try? String(contentsOf: folder.appendingPathComponent("unscored"), encoding: .utf8))?.split(separator: " ").compactMap { Int($0) } ?? [])
    }

    /// Small settings are kept as readable files beside the results, so a backup has them too.
    static func read<T: Decodable>(_ type: T.Type, _ folder: URL, _ name: String) -> T? {
        (try? Data(contentsOf: folder.appendingPathComponent("settings/\(name).json"))).flatMap { try? JSONDecoder().decode(T.self, from: $0) }
    }

    func write(_ value: some Encodable, _ name: String) throws {
        let e = JSONEncoder(); e.outputFormatting = [.sortedKeys, .prettyPrinted]
        try FileManager.default.createDirectory(at: folder.appendingPathComponent("settings"), withIntermediateDirectories: true)
        try e.encode(value).write(to: folder.appendingPathComponent("settings/\(name).json"), options: .atomic)
    }

    /// Takes over the export of the WHOOP app. Days the band has recorded here stay as they are.
    /// - Returns: how many days the export has.
    @discardableResult
    public func importWhoop(_ url: URL) async throws -> Int {
        let export = try WhoopExport(url)
        try await results.save(export.days)
        var all = Dictionary(tuning.whoop.map { ($0.day, $0) }, uniquingKeysWith: { $1 })
        for d in export.whoop { all[d.day] = d }
        var t = Tuning()
        t.whoop = all.values.sorted { $0.day < $1.day }
        (t.formulas, t.report) = Formulas.fitted(to: t.whoop)
        tuning = t
        try write(t, "tuning")
        // The days of the last week are worth another look with the new constants.
        try mark(Set(await recent(Vault.day(Int(Date().timeIntervalSince1970)))))
        return export.days.count
    }

    public struct Taken: Equatable, Sendable { public var recorded = 0, results = 0, answers = 0, lifts = 0, origin = FileOrigin.whoop; public init() {} }

    /// Takes over a backup of the NOOP app: its recordings, its results for days without any, and what the person changed or set there.
    /// Nothing that is here already is replaced. The days are calculated by the next `update`.
    public func importNoop(_ url: URL, progress: @Sendable (Double) -> Void = { _ in }) async throws -> Taken {
        let backup = try NoopBackup(url), results = try backup.results(Self.offset)
        var taken = Taken(); taken.origin = backup.origin
        var days = try backup.bands.map { ($0, try backup.days(of: $0)) }
        days.removeAll { $0.1.isEmpty }
        guard !results.isEmpty || !days.isEmpty || backup.hasNotes(Self.offset) else { throw NoopBackup.Trouble.notABackup }
        try await self.results.save(results)
        taken.results = results.count
        for (day, c) in try backup.corrections(Self.offset) where corrections[day] == nil { corrections[day] = c }
        try write(corrections, "corrections")
        if person == Person() { person = backup.person(person, year: Calendar.current.component(.year, from: Date())); try write(person, "person") }

        try await take(backup.notes(Self.offset), &taken)

        let all = days.reduce(0) { $0 + $1.1.count }
        for (band, dates) in days {
            let id = Vault.safe("noop-" + band.id)
            for d in dates {
                let s = try backup.recordings(of: band, on: d)
                if families[id] != band.family.rawValue { families[id] = band.family.rawValue; try write(families, "bands") }
                try await vault.fill(s, from: id)
                // Marked one by one, so that nothing is lost when the app is stopped in between.
                var ends: Set<Int> = []
                if let a = s.hr.first?.ts, let b = s.hr.last?.ts { ends = [Vault.day(a + Self.offset(a)), Vault.day(b + Self.offset(b))] }
                try mark(ends.union(ends.map { $0 + 1 }))
                taken.recorded += 1
                progress(Double(taken.recorded) / Double(all))
            }
        }
        return taken
    }

    /// Takes over a file of any app in `FileOrigin`, except this one's own: that may need a password, see `restore`.
    public func importFile(_ url: URL, progress: @Sendable (Double) -> Void = { _ in }) async throws -> Taken {
        guard let from = FileOrigin.of(url), from != .loop else { throw NoopTrouble.notABackup }
        switch from {
        case .whoop:
            var taken = Taken()
            taken.results = try await importWhoop(url)
            return taken
        case .edge, .atria:
            let past = try from == .edge ? EdgeCopy.read(url, Self.offset) : AtriaExport.read(url, Self.offset)
            guard !past.days.isEmpty || !past.notes.isEmpty else { throw NoopTrouble.notABackup }
            var taken = Taken(); taken.origin = from
            taken.results = past.days.count
            try await results.save(past.days.values.sorted { $0.day < $1.day })
            try await take(past.notes, &taken)
            return taken
        default: return try await importNoop(url, progress: progress)
        }
    }

    private func take(_ all: [Entry], _ taken: inout Taken) async throws {
        let notes = await unknown(all)
        try await notebook.add(notes)
        var asked: [String: Int] = [:]
        for n in notes { switch n.content { case .habit(let h, _): taken.answers += 1; asked[h, default: 0] += 1; case .workout: taken.lifts += 1; default: break } }
        // The journal goes on with the questions the person answered most.
        let new = asked.filter { $0.value >= 3 && !wishes.habits.contains($0.key) }.sorted { ($0.value, $1.key) > ($1.value, $0.key) }.prefix(12).map(\.key)
        if !new.isEmpty { wishes.habits += new; try write(wishes, "wishes") }
    }

    /// Leaves out what is here already, and answers to questions the person has answered here for the same day.
    private func unknown(_ new: [Entry]) async -> [Entry] {
        let all = await notebook.changed(since: 0), known = Set(all.map(\.id))
        func key(_ e: Entry) -> String? { if case .habit(let h, _) = e.content { "\(Vault.day(e.at + Self.offset(e.at)))\(h)" } else { nil } }
        let said = Set(all.compactMap(key))
        return new.filter { e in !known.contains(e.id) && !(key(e).map(said.contains) ?? false) }
    }

    /// After a backup was joined in.
    public func readAgain() async {
        await notebook.readAgain()
        wishes = Self.read(Wishes.self, folder, "wishes") ?? wishes
        tuning = Self.read(Tuning.self, folder, "tuning") ?? tuning
        person = Self.read(Person.self, folder, "person") ?? person
        corrections = Self.read([String: Correction].self, folder, "corrections") ?? corrections
        families = Self.read([String: String].self, folder, "bands") ?? families
        try? joinZones()
    }

    public func set(_ w: Wishes) async throws {
        let old = wishes.pauses ?? []
        wishes = w; try write(w, "wishes")
        // Being ill changes what counts as usual.
        if old != w.pauses ?? [] { try mark(Set(await recent(Vault.day(Int(Date().timeIntervalSince1970))))) }
    }

    public func set(_ p: Person) async throws {
        guard p != person else { return }
        person = p
        try write(p, "person")
        try mark(Set(await recent(Vault.day(Int(Date().timeIntervalSince1970)))))
    }

    /// A made-up name for this person's backup. It comes back with a restored backup, so the next iPhone goes on with the same one.
    public func owner() throws -> String {
        if let known = Self.read(String.self, folder, "owner") { return known }
        let new = UUID().uuidString
        try write(new, "owner")
        return new
    }

    func setCorrection(_ c: Correction?, on day: String) throws {
        corrections[day] = c
        try write(corrections, "corrections")
    }

    public func days() async -> [DayRecord] { await results.all() }

    /// The pulse between two times, averaged over `step` seconds.
    public func pulse(from: Int, to: Int, step: Int = 300) async -> [PulsePoint] {
        var sums: [Int: (Int, Int)] = [:]
        for band in await vault.bands() where !Claim.isAside(band) {
            for h in await vault.read(band, from: from, to: to, [.heart]).hr where h.bpm > 0 {
                let slot = from + (h.ts - from) / step * step, s = sums[slot] ?? (0, 0)
                sums[slot] = (s.0 + h.bpm, s.1 + 1)
            }
        }
        var last = Int.min, stretch = 0
        return sums.sorted { $0.key < $1.key }.map { slot, sum in
            if last != .min, slot - last > step * 3 { stretch += 1 }
            last = slot
            return PulsePoint(start: slot, bpm: Double(sum.0) / Double(sum.1), stretch: stretch)
        }
    }
}
