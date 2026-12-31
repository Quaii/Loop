import Foundation
import Vault

/// Recordings from before a band was connected here. A used band brings the nights of somebody else, so they lie aside until the person says whose they are.
public struct Claim: Codable, Equatable, Sendable {
    /// Everything before this lies aside.
    public var since: Int
    /// Nil until the person has answered.
    public var isKept: Bool?

    private static let mark = "aside-"
    static func aside(_ band: String) -> String { mark + Vault.safe(band) }
    static func isAside(_ band: String) -> Bool { band.hasPrefix(mark) }
}

extension Health {
    public struct Older: Equatable, Sendable { public let band: String, days: Int, first: String, last: String }

    /// What lies aside and waits for an answer.
    public func older() async -> Older? {
        for (band, c) in claims where c.isKept == nil {
            let days = await vault.days(of: Claim.aside(band)).sorted()
            if let a = days.first, let b = days.last { return Older(band: band, days: days.count, first: a, last: b) }
        }
        return nil
    }

    /// Takes the older recordings in, or deletes them here. The band itself is told nothing.
    public func settle(_ o: Older, keep: Bool) async throws {
        let aside = Claim.aside(o.band)
        if keep {
            for key in await vault.days(of: aside) {
                guard let d = Vault.day(key: key) else { continue }
                try await vault.fill(await vault.read(aside, from: d * 86_400, to: d * 86_400 + 86_399), from: o.band)
                try mark([d - 1, d, d + 1, d + 2])
            }
        }
        // Noted before the copy goes, so that nothing is asked twice.
        claims[o.band]?.isKept = keep
        try write(claims, "claims")
        try await vault.remove(aside)
    }
}

/// Undoing a restored backup: a copy of everything from before it lies beside the folder for a week.
extension Health {
    static let parts = ["recordings", "results", "settings"]
    nonisolated var copy: URL { folder.deletingLastPathComponent().appendingPathComponent(folder.lastPathComponent + " before") }

    /// When the backup was restored that can still be undone.
    public nonisolated var goesBack: Date? { (try? String(contentsOf: copy.appendingPathComponent("made"), encoding: .utf8)).flatMap(Double.init).map(Date.init(timeIntervalSince1970:)) }

    /// Has to be called before a backup is joined in. The files are cloned, which takes no room until they change.
    public func keepCopy(now: Date = Date()) throws {
        let fm = FileManager.default
        try? fm.removeItem(at: copy)
        try fm.createDirectory(at: copy, withIntermediateDirectories: true)
        for p in Self.parts { try fm.createDirectory(at: folder.appendingPathComponent(p), withIntermediateDirectories: true) }
        for p in Self.parts + ["unscored"] where fm.fileExists(atPath: folder.appendingPathComponent(p).path) { try fm.copyItem(at: folder.appendingPathComponent(p), to: copy.appendingPathComponent(p)) }
        // Written last: without it the copy isn't complete and doesn't count.
        try Data("\(now.timeIntervalSince1970)".utf8).write(to: copy.appendingPathComponent("made"), options: .atomic)
    }

    public nonisolated func forgetCopy(olderThan seconds: Double = 7 * 86_400, now: Date = Date()) { if let g = goesBack, now.timeIntervalSince(g) >= seconds { try? FileManager.default.removeItem(at: copy) } }

    /// Puts everything back as it was before the backup. What the band sent and the person entered since then stays.
    public func goBack() async throws {
        guard let made = goesBack else { return }
        let entered = await notebook.changed(since: Int(made.timeIntervalSince1970)), bands = families, answers = claims
        try await Notebook(folder: copy).put(entered)
        let old = (try? String(contentsOf: copy.appendingPathComponent("unscored"), encoding: .utf8))?.split(separator: " ").compactMap { Int($0) } ?? []
        let fm = FileManager.default
        for p in Self.parts {
            let here = folder.appendingPathComponent(p), gone = folder.appendingPathComponent(p + ".gone"), there = copy.appendingPathComponent(p)
            // Moved already, before the app was stopped the last time.
            guard fm.fileExists(atPath: there.path) else { continue }
            try? fm.removeItem(at: gone)
            if fm.fileExists(atPath: here.path) { try fm.moveItem(at: here, to: gone) }
            try fm.moveItem(at: there, to: here)
        }
        for p in Self.parts { try? fm.removeItem(at: folder.appendingPathComponent(p + ".gone")) }
        try? fm.removeItem(at: copy)

        await results.readAgain(); await notebook.readAgain()
        wishes = Self.read(Wishes.self, folder, "wishes") ?? Wishes()
        tuning = Self.read(Tuning.self, folder, "tuning") ?? Tuning()
        person = Self.read(Person.self, folder, "person") ?? Person()
        corrections = Self.read([String: Correction].self, folder, "corrections") ?? [:]
        // A band that was connected meanwhile is still known.
        families = (Self.read([String: String].self, folder, "bands") ?? [:]).merging(bands) { a, _ in a }; try write(families, "bands")
        claims = (Self.read([String: Claim].self, folder, "claims") ?? [:]).merging(answers) { _, b in b }; try write(claims, "claims")
        try joinZones()
        try mark(Set(old))
    }

    /// The app was stopped in the middle of it: what had been moved away comes back.
    static func mend(_ folder: URL) {
        let fm = FileManager.default
        for p in parts {
            let here = folder.appendingPathComponent(p), gone = folder.appendingPathComponent(p + ".gone")
            guard fm.fileExists(atPath: gone.path) else { continue }
            if fm.fileExists(atPath: here.path) { try? fm.removeItem(at: gone) } else { try? fm.moveItem(at: gone, to: here) }
        }
    }
}

/// Deleting everything, for good.
extension Health {
    /// Takes away all files and forgets what is held in memory. Nothing may be calculating meanwhile.
    public func erase() async {
        let fm = FileManager.default
        for f in [folder, copy] { for u in (try? fm.contentsOfDirectory(at: f, includingPropertiesForKeys: nil)) ?? [] { try? fm.removeItem(at: u) } }
        try? fm.removeItem(at: copy)
        wishes = Wishes(); tuning = Tuning(); person = Person(); corrections = [:]; families = [:]; claims = [:]; unscored = []; unsaved = []
        await results.readAgain(); await notebook.readAgain()
    }
}
