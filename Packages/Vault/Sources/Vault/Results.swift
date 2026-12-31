import Analytics
import Foundation

/// The stress of a day, in pieces of ten minutes.
public struct StressDay: Codable, Equatable, Sendable {
    public static let unknown = -1, moving = -2
    /// Tenths on the scale from 0 to 3, or one of the two above. The first piece begins at midnight.
    public var levels: [Int]
    /// The person's pulse in the calmest waking hours of this day.
    public var calm: Double?
    /// Of the time awake, as the minutes at each level are.
    public var average: Double, low: Int, medium: Int, high: Int

    public init(levels: [Int], calm: Double?, average: Double, low: Int, medium: Int, high: Int) {
        self.levels = levels; self.calm = calm; self.average = average; self.low = low; self.medium = medium; self.high = high
    }
}

/// The four times around a night, in seconds since 1970. What the recordings don't tell is nil.
public struct BedTimes: Codable, Equatable, Sendable {
    /// Lying down after the last steps, and the first steps after waking.
    public var lay: Int?, asleep: Int?, woke: Int?, up: Int?

    public init(lay: Int? = nil, asleep: Int? = nil, woke: Int? = nil, up: Int? = nil) { self.lay = lay; self.asleep = asleep; self.woke = woke; self.up = up }

    /// Minutes from lying down to sleep.
    public var fallingAsleep: Double? { lay.flatMap { l in asleep.map { Double(max(0, $0 - l)) / 60 } } }
    /// Minutes from waking to getting up.
    public var gettingUp: Double? { woke.flatMap { w in up.map { Double(max(0, $0 - w)) / 60 } } }
}

/// Everything worked out or entered for one day. Small, and kept for good.
public struct DayRecord: Codable, Equatable, Sendable {
    public enum Origin: String, Codable, Sendable { case band, whoopExport, noop }

    public var day: String
    public var origin: Origin
    /// Which version of the calculations made it.
    public var recipe: Int
    public var daily: DailyMetric
    public var sleeps: [CachedSleepSession]
    public var workouts: [WorkoutRow]
    /// Sleep score, 0 to 100, and what the person needed that night.
    public var rest: Double?
    public var needHours: Double?
    /// From falling asleep to getting up, without naps.
    public var night: Range<Int>?
    /// How long it took to fall asleep and to get up.
    public var bed: BedTimes?
    /// The recordings end while the person still sleeps, so the scores of the night are not final.
    public var stillAsleep: Bool?
    /// How alike the last nights were, 0 to 100.
    public var consistency: Double?
    /// The highest pulse held in a workout. It teaches the app the person's highest heart rate.
    public var peak: Double?
    public var stress: StressDay?
    /// Minutes awake in each heart rate zone. The first is below zone 1.
    public var zones: [Int]?
    /// Steps in each hour from midnight.
    public var stepHours: [Int]?
    /// What the pulse alone gave strength workouts, 0 to 100, by when they began. Their strain has the muscles in it too.
    public var pulseStrain: [Int: Double]?
    /// Minutes awake in bed after the band's alarm, which are not part of the sleep.
    public var afterAlarm: Int?
    /// Blood oxygen in percent as a 5.0 or MG seems to work it out itself. Not confirmed, so it is kept apart from WHOOP's own number and nothing is scored with it.
    public var ownOxygen: Double?

    public init(day: String, origin: Origin, recipe: Int, daily: DailyMetric, sleeps: [CachedSleepSession] = [],
                workouts: [WorkoutRow] = [], rest: Double? = nil, needHours: Double? = nil) {
        self.day = day; self.origin = origin; self.recipe = recipe; self.daily = daily
        self.sleeps = sleeps; self.workouts = workouts; self.rest = rest; self.needHours = needHours
    }

    public var hasScores: Bool { daily.recovery != nil || daily.avgHrv != nil || daily.totalSleepMin != nil }
}

private extension DayRecord.Origin {
    var rank: Int { switch self { case .band: 2; case .whoopExport: 1; case .noop: 0 } }
}

/// The results, one readable JSON file per month, each with a checksum and the version before it beside it.
public actor Results {
    public nonisolated let folder: URL
    private var months: [String: [String: DayRecord]] = [:]
    /// Changed, but not on the disk yet.
    private var waiting: Set<String> = []
    /// Files that are known to be whole, so that they needn't be read before each change.
    private var whole: Set<String> = []
    public private(set) var problems: [Vault.Problem] = []

    public init(folder: URL) throws {
        self.folder = folder.appendingPathComponent("results")
        try FileManager.default.createDirectory(at: self.folder, withIntermediateDirectories: true)
        var bad: [Vault.Problem] = []
        let names = (try? FileManager.default.contentsOfDirectory(atPath: self.folder.path)) ?? []
        let keys = Set(names.filter { $0.hasSuffix(".json") }.map { String($0.prefix(7)) })
        for m in keys {
            let now = self.folder.appendingPathComponent("\(m).json"), before = self.folder.appendingPathComponent("\(m).before.json")
            if let r = try? Self.open(now) { months[m] = r } else {
                bad.append(.init(file: "results/\(m)", what: "not readable, used the version before"))
                months[m] = (try? Self.open(before)) ?? [:]
            }
        }
        problems = bad
    }

    /// After the files were replaced.
    public func readAgain() {
        months = [:]; waiting = []; whole = []
        for name in (try? FileManager.default.contentsOfDirectory(atPath: folder.path)) ?? [] where name.hasSuffix(".json") && !name.contains("before") { months[String(name.prefix(7))] = try? Self.open(folder.appendingPathComponent(name)) }
    }

    public func all() -> [DayRecord] { months.values.flatMap(\.values).sorted { $0.day < $1.day } }
    public func day(_ key: String) -> DayRecord? { months[String(key.prefix(7))]?[key] }

    /// Saves days. A day that already has scores is never replaced by one without: a new version of the app, a
    /// band still sending or thinned recordings must not be able to empty the past.
    /// - Parameter later: only kept in mind until `flush`, for several days in a row that lie in the same file.
    @discardableResult
    public func save(_ days: [DayRecord], later: Bool = false) throws -> Int {
        var touched: Set<String> = [], n = 0
        for d in days {
            let m = String(d.day.prefix(7))
            if let old = months[m]?[d.day] {
                if old == d || (old.hasScores && !d.hasScores) { continue }
                // What the band measured itself outranks an import, and WHOOP's own numbers those of another app.
                if old.hasScores, old.origin.rank > d.origin.rank { continue }
            }
            months[m, default: [:]][d.day] = d
            touched.insert(m); n += 1
        }
        waiting.formUnion(touched)
        if !later { try flush() }
        return n
    }

    public func flush() throws { for m in waiting.sorted() { try write(m); waiting.remove(m) } }

    private func write(_ m: String) throws {
        let e = JSONEncoder(); e.outputFormatting = [.sortedKeys]
        let body = try e.encode((months[m] ?? [:]).values.sorted { $0.day < $1.day })
        let now = folder.appendingPathComponent("\(m).json")
        if whole.contains(m) || (try? Self.open(now)) != nil {
            // Cloned instead of written once more, and swapped in whole.
            let before = folder.appendingPathComponent("\(m).before.json"), temp = before.appendingPathExtension("writing")
            try? FileManager.default.removeItem(at: temp)
            try FileManager.default.copyItem(at: now, to: temp)
            guard rename(temp.path, before.path) == 0 else { throw CocoaError(.fileWriteUnknown) }
        }
        whole.remove(m)
        try Disk.replace(now, with: Data("PLSR1 \(hex(fingerprint(body)))\n".utf8) + body)
        whole.insert(m)
    }

    static func open(_ url: URL) throws -> [String: DayRecord] { try parse(Data(contentsOf: url)) }

    static func parse(_ d: Data) throws -> [String: DayRecord] {
        guard let nl = d.firstIndex(of: 10), let head = String(data: d[..<nl], encoding: .utf8) else { throw Damaged("no first line") }
        let body = Data(d[d.index(after: nl)...]), w = head.split(separator: " ")
        guard w.count == 2, w[0] == "PLSR1", w[1] == hex(fingerprint(body)) else { throw Damaged("checksum") }
        return Dictionary(try JSONDecoder().decode([DayRecord].self, from: body).map { ($0.day, $0) }, uniquingKeysWith: { $1 })
    }
}
