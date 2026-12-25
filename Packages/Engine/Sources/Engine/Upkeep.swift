import Analytics
import Foundation
import Vault
import WhoopProtocol

/// What the person changed about a day. It is kept apart from the results, so a new calculation never loses it.
public struct Correction: Codable, Equatable, Sendable {
    public struct Workout: Codable, Equatable, Sendable {
        public var time: Range<Int>
        public init(time: Range<Int>) { self.time = time }
    }
    public struct Name: Codable, Equatable, Sendable {
        public var time: Range<Int>, name: String
        public init(time: Range<Int>, name: String) { self.time = time; self.name = name }
    }
    /// From falling asleep to getting up.
    public var night: Range<Int>?
    public var added: [Workout] = [], removed: [Range<Int>] = [], names: [Name] = []
    /// Sleep during the day. Both came later than the rest, so older files don't have them.
    public var naps: [Range<Int>]?, removedNaps: [Range<Int>]?

    public init() {}

    var isEmpty: Bool { self == Correction() }

    /// Found by overlap: with later data a workout can begin some minutes earlier than when it was named.
    func named(_ w: WorkoutRow) -> WorkoutRow {
        guard let n = names.last(where: { $0.time.overlaps(w.startTs..<w.endTs) }) else { return w }
        return WorkoutRow(startTs: w.startTs, endTs: w.endTs, sport: n.name, source: w.source, durationS: w.durationS, energyKcal: w.energyKcal, avgHr: w.avgHr, maxHr: w.maxHr,
                          strain: w.strain, distanceM: w.distanceM, zonesJSON: w.zonesJSON, notes: w.notes, steps: w.steps)
    }
}

/// From raw recordings to results: what happens after every sync.
extension Health {
    /// Records nobody can read yet are kept up to this size, the oldest go first.
    static let mostUnread = 4 << 20

    /// Saves what a band sent. When this returns, it is on the disk, and the band may forget it.
    public func take(_ s: Streams, unread: [[UInt8]] = [], from band: String, _ family: DeviceFamily) async throws {
        if families[band] != family.rawValue { families[band] = family.rawValue; try write(families, "bands") }
        if !unread.isEmpty { try keep(unread, band) }
        guard !s.isEmpty else { return }
        try await vault.add(s, from: band)
        var days: Set<Int> = []
        for t in s.hr.map(\.ts) + s.gravity.map(\.ts) + s.rr.map(\.ts) { days.insert(Vault.day(t + Self.offset(t))) }
        // A night counts for the day it ends on.
        try mark(days.union(days.map { $0 + 1 }))
    }

    /// Calculates every day that got something new, oldest first, because each one builds on those before it.
    /// - Parameter most: how many days at once. More are left for the next call, see `hasMore`.
    /// - Returns: the results that changed.
    @discardableResult
    public func update(now: Int = Int(Date().timeIntervalSince1970), most: Int = .max) async throws -> [DayRecord] {
        let today = Vault.day(now + Self.offset(now))
        var changed: [DayRecord] = []
        // A new version of the app calculates more, or better. The last days get that too.
        let old = await results.all().filter { $0.origin == .band && $0.recipe < Scorer.recipe }.compactMap { Vault.day(key: $0.day) }.filter { $0 > today - Scorer.settledAfterDays }
        if !old.isEmpty { try mark(Set(old)) }
        var left = most
        while left > 0, let d = unscored.min() {
            left -= 1
            // Taken off here first, so that recordings arriving during the calculation mark it again. On disk it stays until the result is saved.
            unscored.remove(d)
            if d <= today, let r = await score(d) {
                let old = await results.day(r.day)
                try await results.save([r])
                // The day before ends where this night begins, and this one builds on it.
                if person.countsFromMidnight != true, let from = r.night?.lowerBound, from != old?.night?.lowerBound, await results.day(Vault.key(d - 1))?.origin == .band { try mark([d - 1, d]) }
                if old != r { changed.append(r) }
            }
            try note()
            await Task.yield()
        }
        // A little at a time, so that it never holds anything up.
        _ = try? await vault.tidy(now: now, limit: 3)
        return changed
    }

    /// Changes a day by hand and calculates it anew.
    public func correct(_ day: String, _ change: (inout Correction) -> Void) async throws {
        guard let number = Vault.day(key: day) else { return }
        var c = corrections[day] ?? Correction()
        change(&c)
        try setCorrection(c.isEmpty ? nil : c, on: day)
        if let old = await results.day(day), old.origin != .band {
            // An imported day has no recordings to calculate from, but its workouts can be named.
            var new = old
            new.workouts = old.workouts.map { c.named($0) }
            try await results.save([new])
        } else { try mark([number, number + 1]) }
        try await update()
    }

    /// Days up to today that are still to be calculated.
    public var hasMore: Bool { let now = Int(Date().timeIntervalSince1970), today = Vault.day(now + Self.offset(now)); return unscored.contains { $0 <= today } }

    private func score(_ d: Int) async -> DayRecord? {
        let key = Vault.key(d), offset = Self.offset(d * 86_400), start = d * 86_400 - offset, seconds = (d + 1) * 86_400 - Self.offset((d + 1) * 86_400) - start
        // Of two bands worn on one day, the one with more recorded.
        var best: (String, Int)?
        for b in await vault.bands() {
            let n = await vault.read(b, from: start, to: start + seconds - 1, [.heart]).hr.count
            if n > (best?.1 ?? 0) { best = (b, n) }
        }
        guard let band = best?.0, let family = families[band].flatMap(DeviceFamily.init(rawValue:)) else { return nil }
        let all = await results.all(), ill = wishes.illDays(all.map(\.day))
        return await Scorer.score(key, offset: offset, seconds: seconds, band: band, family: family, person: person, formulas: formulas(all, ill), next: await results.day(Vault.key(d + 1)).flatMap { $0.origin == .band ? $0.night?.lowerBound : nil }, correction: corrections[key], ill: ill, isNightWork: wishes.pause(on: key) == .nights, vault: vault, history: all)
    }

    /// With the person's own sleep need, where they want that.
    private func formulas(_ all: [DayRecord], _ ill: Set<String>) -> Formulas {
        var f = tuning.formulas
        if person.learnsNeed == true, let own = LearnedNeed(all, without: ill) { f.need[0] = own.minutes }
        return f
    }

    /// Days the phone has counted steps on, to learn from what the band's motion is worth. Only a WHOOP 4.0 needs it.
    /// - Returns: how many days both have counted.
    @discardableResult public func learnSteps(_ phone: [String: Int]) async throws -> Int {
        guard let band = families.first(where: { $0.value == DeviceFamily.whoop4.rawValue })?.key else { return 0 }
        var known = Self.read([String: StepsEstimate.Day].self, folder, "steps") ?? [:]
        for (day, steps) in phone where steps > 300 {
            guard let d = Vault.day(key: day) else { continue }
            let start = d * 86_400 - Self.offset(d * 86_400), s = await vault.read(band, from: start, to: start + 86_399, [.heart, .motion])
            // A band that lay on the table for half the day would teach the wrong thing.
            guard Set(s.hr.map { $0.ts / 3_600 }).count >= 14 else { continue }
            known[day] = .init(motion: StepsEstimate.motion(s.gravity), steps: Double(steps))
        }
        known = Dictionary(uniqueKeysWithValues: known.sorted { $0.key > $1.key }.prefix(60).map { ($0.key, $0.value) })
        try write(known, "steps")
        if let f = StepsEstimate.factor(Array(known.values)), abs(f / (person.stepsPerMotion ?? .infinity) - 1) > 0.02 { var p = person; p.stepsPerMotion = f; try await set(p) }
        return known.count
    }

    func recent(_ today: Int) async -> [Int] { await results.all().filter { $0.origin == .band }.compactMap { Vault.day(key: $0.day) }.filter { $0 > today - Scorer.settledAfterDays } }

    func mark(_ days: Set<Int>) throws {
        guard !days.isSubset(of: unscored) else { return }
        unscored.formUnion(days)
        try note()
    }

    private func note() throws { try Data(unscored.sorted().map(String.init).joined(separator: " ").utf8).write(to: folder.appendingPathComponent("unscored"), options: .atomic) }

    /// How far the phone's place is ahead of UTC at a time.
    public static func offset(_ t: Int) -> Int { TimeZone.current.secondsFromGMT(for: Date(timeIntervalSince1970: Double(t))) }

    private func keep(_ frames: [[UInt8]], _ band: String) throws {
        let dir = folder.appendingPathComponent("unread"), now = dir.appendingPathComponent("\(Vault.safe(band)).bin"), before = dir.appendingPathComponent("\(Vault.safe(band)).before.bin")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        if ((try? FileManager.default.attributesOfItem(atPath: now.path))?[.size] as? Int ?? 0) > Self.mostUnread / 2 {
            try? FileManager.default.removeItem(at: before)
            try FileManager.default.moveItem(at: now, to: before)
        }
        if !FileManager.default.fileExists(atPath: now.path) { try Data().write(to: now) }
        let h = try FileHandle(forWritingTo: now)
        defer { try? h.close() }
        try h.seekToEnd()
        for f in frames { try h.write(contentsOf: withUnsafeBytes(of: UInt16(clamping: f.count).littleEndian) { Data($0) } + Data(f)) }
        try h.synchronize()
    }
}
