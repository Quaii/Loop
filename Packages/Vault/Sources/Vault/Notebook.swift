import Foundation

/// A set of an exercise with weights.
public struct LiftSet: Codable, Equatable, Hashable, Sendable {
    /// The name in `Exercise`, or one the person typed.
    public var exercise: String, reps: Int, kg: Double
    public init(exercise: String, reps: Int, kg: Double) { self.exercise = exercise; self.reps = reps; self.kg = kg }
    /// The most that could be lifted once, after Epley.
    public var best: Double { reps < 2 ? kg : kg * (1 + Double(min(reps, 12)) / 30) }
}

/// A workout the person started themself, or that came from Apple Health. The pulse comes from the band's recordings.
public struct Session: Codable, Equatable, Sendable {
    public var sport: String, start: Int, end: Int
    /// Packed by `Route`.
    public var route: String?
    public var meters: Double?, climb: Double?
    public var sets: [LiftSet] = [], laps: [Int] = []
    /// Seconds the person paused.
    public var paused = 0
    /// Measured while it went on. Used until the band has sent its recordings.
    public var pulse: Int?, highest: Int?, kcal: Double?, strain: Double?
    public init(sport: String, start: Int, end: Int) { self.sport = sport; self.start = start; self.end = end }
    public var seconds: Int { max(0, end - start - paused) }
    /// Kilograms moved in all sets together.
    public var volume: Double { sets.reduce(0) { $0 + $1.kg * Double($1.reps) } }
}

public struct Food: Codable, Equatable, Hashable, Sendable {
    public var name: String, kcal: Double, protein: Double?, carbs: Double?, fat: Double?
    public init(name: String, kcal: Double, protein: Double? = nil, carbs: Double? = nil, fat: Double? = nil) { self.name = name; self.kcal = kcal; self.protein = protein; self.carbs = carbs; self.fat = fat }
}

/// A recording of the heart's electricity, as the band sent it.
public struct HeartTrace: Codable, Equatable, Sendable {
    /// What the band itself said about it.
    public var result: String, pulse: Int, samples: [Int], rate: Int
    public init(result: String, pulse: Int, samples: [Int], rate: Int = 100) { self.result = result; self.pulse = pulse; self.samples = samples; self.rate = rate }
}

/// A value from a blood test. The app no longer has them (since 0.33). This only stays so that older notebooks and backups can still be read.
public struct BloodValue: Codable, Equatable, Hashable, Sendable {
    public var marker: String, value: Double, unit: String, low: Double?, high: Double?
    public init(marker: String, value: Double, unit: String, low: Double? = nil, high: Double? = nil) { self.marker = marker; self.value = value; self.unit = unit; self.low = low; self.high = high }
}

/// One thing the person entered.
public struct Entry: Codable, Equatable, Identifiable, Sendable {
    public enum Content: Codable, Equatable, Sendable {
        case weight(kg: Double, fat: Double?)
        case water(ml: Double)
        case caffeine(mg: Double)
        case food(Food)
        case mood(Int)
        case note(String)
        /// Whether something happened that day.
        case habit(String, Bool)
        /// The same with a number, as in how many coffees.
        case amount(String, Double)
        /// 1 to 3, from light to heavy.
        case bleeding(Int)
        case sign(String)
        case variability(ms: Double, bpm: Double)
        case heart(HeartTrace)
        case blood(BloodValue)
        case workout(Session)
    }
    public let id: UUID
    /// When it happened, and when it was last changed.
    public var at: Int, changed: Int
    /// "health" for what came from Apple Health.
    public var source: String?
    /// Nil once it was deleted. The empty entry stays, so that an old backup doesn't bring it back.
    public var content: Content?

    public init(_ content: Content, at: Int, id: UUID = UUID(), source: String? = nil, changed: Int = Int(Date().timeIntervalSince1970)) { self.content = content; self.at = at; self.id = id; self.source = source; self.changed = changed }
}

/// Everything the person enters by hand, one readable file per month. It lies with the settings, so every backup has it.
public actor Notebook {
    private let folder: URL
    private var pages: [String: [UUID: Entry]] = [:]

    public init(folder: URL) {
        self.folder = folder.appendingPathComponent("settings")
        pages = Self.load(self.folder)
    }

    public static func isPage(_ name: String) -> Bool { name.hasPrefix("notes-") && name.hasSuffix(".json") }

    /// After a backup was joined in.
    public func readAgain() { pages = Self.load(folder) }

    /// Newest first.
    public func all() -> [Entry] { pages.values.flatMap(\.values).filter { $0.content != nil }.sorted { $0.at > $1.at } }

    public func put(_ entries: [Entry]) throws {
        var touched: Set<String> = []
        for e in entries {
            let month = Self.month(e.at)
            // Moved to another month, it leaves the old one.
            for (m, page) in pages where m != month && page[e.id] != nil { pages[m]?[e.id] = nil; touched.insert(m) }
            guard pages[month]?[e.id] != e else { continue }
            pages[month, default: [:]][e.id] = e
            touched.insert(month)
        }
        for m in touched { try Self.write(pages[m] ?? [:], to: file(m)) }
    }

    /// Adds entries from elsewhere that were never here. One the person changed or deleted meanwhile stays as it is.
    @discardableResult public func add(_ entries: [Entry]) throws -> Int {
        let known = Set(pages.values.flatMap(\.keys)), new = entries.filter { !known.contains($0.id) }
        try put(new)
        return new.count
    }

    /// Everything that was entered, changed or deleted after a time.
    public func changed(since t: Int) -> [Entry] { pages.values.flatMap(\.values).filter { $0.changed >= t } }

    public func remove(_ ids: Set<UUID>, now: Int = Int(Date().timeIntervalSince1970)) throws {
        try put(pages.values.flatMap(\.values).filter { ids.contains($0.id) }.map { var e = $0; e.content = nil; e.changed = now; return e })
    }

    /// Adds what a backup has. Of two versions the one changed last stays.
    static func join(_ data: Data, into url: URL) throws {
        let new = try read(data)
        var page = (try? read(Data(contentsOf: url))) ?? [:]
        for (id, e) in new where page[id].map({ $0.changed < e.changed }) ?? true { page[id] = e }
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try write(page, to: url)
    }

    // MARK: Files

    private func file(_ month: String) -> URL { folder.appendingPathComponent("notes-\(month).json") }
    /// Counted in UTC, like the recordings.
    static func month(_ t: Int) -> String { String(Vault.key(Vault.day(t)).prefix(7)) }

    private static func load(_ folder: URL) -> [String: [UUID: Entry]] {
        var out: [String: [UUID: Entry]] = [:]
        for name in (try? FileManager.default.contentsOfDirectory(atPath: folder.path)) ?? [] where isPage(name) {
            let url = folder.appendingPathComponent(name)
            guard let d = try? Data(contentsOf: url) else { continue }
            if let page = try? read(d) { out[String(name.dropFirst(6).prefix(7))] = page }
            // Kept beside the new file, in case somebody can still save it.
            else { try? FileManager.default.moveItem(at: url, to: folder.appendingPathComponent("\(name).damaged-\(Int(Date().timeIntervalSince1970))")) }
        }
        return out
    }

    /// An entry of a newer version of the app doesn't make the others unreadable.
    private struct Maybe: Decodable { let entry: Entry?; init(from d: Decoder) throws { entry = try? Entry(from: d) } }

    private static func read(_ d: Data) throws -> [UUID: Entry] { Dictionary(try JSONDecoder().decode([Maybe].self, from: d).compactMap(\.entry).map { ($0.id, $0) }, uniquingKeysWith: { $1 }) }

    private static func write(_ page: [UUID: Entry], to url: URL) throws {
        let e = JSONEncoder(); e.outputFormatting = [.sortedKeys]
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Disk.replace(url, with: e.encode(page.values.sorted { ($0.at, $0.id.uuidString) < ($1.at, $1.id.uuidString) }))
    }
}

/// The way of a workout outside. Packed as a line of text, five or six letters for each point.
public struct Route: Equatable, Sendable {
    public struct Point: Equatable, Sendable {
        public var t: Int, lat: Double, lon: Double, alt: Double
        public init(t: Int, lat: Double, lon: Double, alt: Double) { self.t = t; self.lat = lat; self.lon = lon; self.alt = alt }
    }
    public var points: [Point]
    public init(points: [Point]) { self.points = points }

    public init?(packed: String) {
        var v: [Int] = [], n = 0, shift = 0
        for b in packed.utf8 {
            let x = Int(b) - 63
            guard x >= 0, shift < 60 else { return nil }
            n |= (x & 31) << shift; shift += 5
            if x < 32 { v.append(n & 1 == 1 ? ~(n >> 1) : n >> 1); n = 0; shift = 0 }
        }
        guard shift == 0, v.count % 4 == 0 else { return nil }
        var t = 0, a = 0, o = 0, h = 0
        points = stride(from: 0, to: v.count, by: 4).map { i in t += v[i]; a += v[i + 1]; o += v[i + 2]; h += v[i + 3]; return Point(t: t, lat: Double(a) / 1e5, lon: Double(o) / 1e5, alt: Double(h)) }
    }

    public var packed: String {
        var out: [UInt8] = [], last = [0, 0, 0, 0]
        for p in points {
            let now = [p.t, Int((p.lat * 1e5).rounded()), Int((p.lon * 1e5).rounded()), Int(p.alt.rounded())]
            for (a, b) in zip(now, last) { var n = (a - b) < 0 ? ~((a - b) << 1) : (a - b) << 1; while n >= 32 { out.append(UInt8((n & 31 | 32) + 63)); n >>= 5 }; out.append(UInt8(n + 63)) }
            last = now
        }
        return String(decoding: out, as: UTF8.self)
    }

    public static func meters(_ a: Point, _ b: Point) -> Double {
        let r = Double.pi / 180, x = (b.lon - a.lon) * r * cos((a.lat + b.lat) / 2 * r), y = (b.lat - a.lat) * r
        return (x * x + y * y).squareRoot() * 6_371_000
    }

    public var meters: Double { zip(points, points.dropFirst()).reduce(0) { $0 + Self.meters($1.0, $1.1) } }

    /// Meters upwards. Small ups and downs are the receiver's, not the hill's.
    public var climb: Double {
        guard var low = points.first?.alt else { return 0 }
        var sum = 0.0
        for p in points { if p.alt < low { low = p.alt } else if p.alt - low >= 3 { sum += p.alt - low; low = p.alt } }
        return sum
    }

    /// Seconds for each full kilometer, or whatever length is asked for.
    public func splits(every length: Double = 1_000) -> [Int] {
        guard let first = points.first else { return [] }
        var out: [Int] = [], way = 0.0, began = Double(first.t)
        for (a, b) in zip(points, points.dropFirst()) {
            let d = Self.meters(a, b)
            while d > 0, way + d >= length * Double(out.count + 1) {
                let at = Double(a.t) + Double(b.t - a.t) * (length * Double(out.count + 1) - way) / d
                out.append(Int((at - began).rounded())); began = at
            }
            way += d
        }
        return out
    }
}
