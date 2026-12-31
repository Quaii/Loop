import Foundation
import Vault

/// What the person wants to reach and to keep track of. Kept with the settings, so a backup has it.
public struct Wishes: Codable, Equatable, Sendable {
    /// Which habits the journal asks about, by their names in `Habit` or in the person's own words.
    public var habits: [String] = ["alcohol", "lateMeal", "lateCaffeine", "stress"]
    public var tracksCycle = false
    // From here on optional, or a file from before could not be read any more.
    public var pauses: [Pause]?
    public var trial: Trial?
    /// Strength workouts to do again.
    public var plans: [LiftPlan]?
    /// How much of the sleep need is enough, up to 1. Nil is all of it.
    public var sleepShare: Double?
    /// What to reach in a week, at most `WeekGoal.most`.
    public var week: [WeekGoal]?
    /// Questions that are answered with a number.
    public var counted: [String]?
    public func isCounted(_ habit: String) -> Bool { counted?.contains(habit) == true }
    public static let sleepShares = [1, 0.85, 0.7]

    public init() {}

    private enum Keys: String, CodingKey { case goals, habits, tracksCycle, pauses, trial, plans, sleepShare, week, counted }
    /// Goals for a day, as they were until version 0.42. They live on in the week. Food and energy have no goal any more.
    private struct Older: Codable { var kind: String, target: Double }

    public init(from decoder: any Decoder) throws {
        let c = try decoder.container(keyedBy: Keys.self)
        habits = try c.decode([String].self, forKey: .habits); tracksCycle = try c.decode(Bool.self, forKey: .tracksCycle)
        pauses = try c.decodeIfPresent([Pause].self, forKey: .pauses); trial = try c.decodeIfPresent(Trial.self, forKey: .trial)
        plans = try c.decodeIfPresent([LiftPlan].self, forKey: .plans); sleepShare = try c.decodeIfPresent(Double.self, forKey: .sleepShare)
        counted = try c.decodeIfPresent([String].self, forKey: .counted)
        var all = try c.decodeIfPresent([WeekGoal].self, forKey: .week) ?? []
        for g in try c.decodeIfPresent([Older].self, forKey: .goals) ?? [] {
            guard let kind = WeekGoal.Kind(rawValue: g.kind), !all.contains(where: { $0.kind == kind }) else { continue }
            all.append(WeekGoal(kind, g.target))
        }
        week = all.isEmpty ? nil : all
    }

    public func encode(to encoder: any Encoder) throws {
        var c = encoder.container(keyedBy: Keys.self)
        // An older version of the app needs the name to be there.
        try c.encode([Older](), forKey: .goals)
        try c.encode(habits, forKey: .habits); try c.encode(tracksCycle, forKey: .tracksCycle)
        try c.encodeIfPresent(pauses, forKey: .pauses); try c.encodeIfPresent(trial, forKey: .trial); try c.encodeIfPresent(plans, forKey: .plans)
        try c.encodeIfPresent(sleepShare, forKey: .sleepShare); try c.encodeIfPresent(week, forKey: .week); try c.encodeIfPresent(counted, forKey: .counted)
    }
}

/// Whether something the person does goes along with better or worse nights.
public struct Influence: Equatable, Sendable, Identifiable {
    public let habit: String, withIt: Int, without: Int
    /// Points of recovery the following night differs by on average, and how far that can be off.
    public let points: Double, range: Double
    public var id: String { habit }
    /// More than chance alone would easily do.
    public var isClear: Bool { abs(points) > range }

    static let fewest = 4

    /// - Parameters:
    ///   - answers: for each day what the person said about each habit.
    ///   - recovery: by day. What somebody does today shows in the recovery of tomorrow.
    public static func all(_ answers: [String: [String: Bool]], recovery: [String: Double]) -> [Influence] {
        var yes: [String: [Double]] = [:], no: [String: [Double]] = [:]
        for (day, said) in answers {
            guard let d = Vault.day(key: day), let r = recovery[Vault.key(d + 1)] else { continue }
            for (h, did) in said { if did { yes[h, default: []].append(r) } else { no[h, default: []].append(r) } }
        }
        return yes.compactMap { h, a in
            guard let b = no[h], a.count >= fewest, b.count >= fewest else { return nil }
            let (ma, va) = Self.spread(a), (mb, vb) = Self.spread(b)
            return Influence(habit: h, withIt: a.count, without: b.count, points: ma - mb, range: 2 * (va / Double(a.count) + vb / Double(b.count)).squareRoot())
        }
        .sorted { ($0.isClear ? 1 : 0, abs($0.points)) > ($1.isClear ? 1 : 0, abs($1.points)) }
    }

    private static func spread(_ v: [Double]) -> (Double, Double) { let m = v.reduce(0, +) / Double(v.count); return (m, v.reduce(0) { $0 + ($1 - m) * ($1 - m) } / Double(max(v.count - 1, 1))) }
}

/// How closely two values go together.
public struct Kinship: Equatable, Sendable {
    /// From -1 to 1.
    public let r: Double, days: Int
    public enum Strength: Sendable { case none, slight, clear }
    public var strength: Strength { abs(r) < max(0.2, 2 / Double(days).squareRoot()) ? .none : abs(r) < 0.5 ? .slight : .clear }

    /// Nil under ten days, or when one of them never changes.
    public init?(_ pairs: [(Double, Double)]) {
        guard pairs.count >= 10 else { return nil }
        let n = Double(pairs.count), a = pairs.reduce(0) { $0 + $1.0 } / n, b = pairs.reduce(0) { $0 + $1.1 } / n
        let ab = pairs.reduce(0) { $0 + ($1.0 - a) * ($1.1 - b) }, aa = pairs.reduce(0) { $0 + ($1.0 - a) * ($1.0 - a) }, bb = pairs.reduce(0) { $0 + ($1.1 - b) * ($1.1 - b) }
        guard aa > 1e-12, bb > 1e-12 else { return nil }
        r = ab / (aa * bb).squareRoot(); days = pairs.count
    }
}

/// Caffeine still in the body. Half of it is gone after about five hours, and it takes three quarters of an hour to arrive.
public enum Caffeine {
    public static func left(_ drunk: [(at: Int, mg: Double)], at t: Int) -> Double {
        let out = log(2) / 5.0, into = log(2) / 0.2
        return drunk.reduce(0) { sum, d in
            let h = Double(t - d.at) / 3_600
            return h <= 0 ? sum : sum + d.mg * into / (into - out) * (exp(-out * h) - exp(-into * h))
        }
    }
}

/// The menstrual cycle, from the days with bleeding the person entered. An estimate, not for contraception.
public struct Cycle: Equatable, Sendable {
    public enum Phase: Sendable { case period, before, fertile, after }
    /// First days of the periods, oldest first, as day numbers.
    public let starts: [Int]
    /// The usual length, from the last six cycles.
    public let length: Int, period: Int

    /// Nil without any bleeding.
    public init?(bleeding days: [String]) {
        let all = Set(days.compactMap { Vault.day(key: $0) }).sorted()
        guard !all.isEmpty else { return nil }
        // Up to two days without any still belong to the same period.
        var runs: [[Int]] = []
        for d in all { if let last = runs.last?.last, d - last <= 3 { runs[runs.count - 1].append(d) } else { runs.append([d]) } }
        // Spotting in the middle of a cycle is no new period.
        var firsts: [Int] = [], lengths: [Int] = []
        for r in runs { if let last = firsts.last, r[0] - last < 15 { continue }; firsts.append(r[0]); lengths.append(r.last! - r[0] + 1) }
        starts = firsts
        let gaps = zip(firsts.dropFirst(), firsts).map { $0 - $1 }.filter { 15...60 ~= $0 }.suffix(6).sorted()
        length = gaps.isEmpty ? 28 : gaps[gaps.count / 2]
        let sorted = lengths.suffix(6).sorted()
        period = min(max(sorted.count > 1 ? sorted[sorted.count / 2] : max(sorted.first ?? 5, 4), 2), 10)
    }

    public var next: Int { (starts.last ?? 0) + length }
    /// Day of the cycle, beginning with 1. Nil before the first period.
    public func day(_ d: Int) -> Int? { starts.last { $0 <= d }.map { d - $0 + 1 } }
    /// The second half is always about 14 days long, so it is counted back from the next period.
    public func ovulation(_ start: Int) -> Int { let next = starts.first { $0 > start } ?? start + length; return next - 14 }

    /// After ovulation the skin is warmer, the pulse higher and the HRV lower, in every healthy cycle. So a night is compared with nights from the same half,
    /// as soon as there are enough of them.
    public static func alike(_ before: [DayRecord], on day: String, _ cycle: Cycle?) -> [DayRecord] {
        guard let cycle, let d = Vault.day(key: day), let now = cycle.phase(d) else { return before }
        let same = before.filter { r in Vault.day(key: r.day).flatMap(cycle.phase).map { ($0 == .after) == (now == .after) } ?? false }
        return same.count >= 7 ? same : before
    }

    public func phase(_ d: Int) -> Phase? {
        // Beyond today the cycles are thought to go on as usual.
        guard let last = starts.last, let first = starts.first, d >= first else { return nil }
        let start = d >= last ? last + (d - last) / length * length : starts.last { $0 <= d }!
        if d - start < period { return .period }
        let o = d >= last ? start + length - 14 : ovulation(start)
        return o - 5...o + 1 ~= d ? .fertile : d < o ? .before : .after
    }
}

/// The last week against the one before it.
public struct WeekReport: Equatable, Sendable {
    public struct Line: Equatable, Sendable {
        public let now: Double?, before: Double?
        public var change: Double? { now.flatMap { n in before.map { n - $0 } } }
    }
    public let first: String, last: String
    public let sleep: Line, recovery: Line, strain: Line, stress: Line, variability: Line, resting: Line, steps: Line, workouts: Line
    public let best: String?, hardest: String?, longest: String?

    /// The days that end with `day`, against those right before them. A month that still goes on is compared with the whole one before, except for
    /// how many workouts there were.
    public init(_ all: [String: DayRecord], workouts count: (String) -> Int, ending day: String, length: Int = 7, before earlier: Int? = nil) {
        let end = Vault.day(key: day) ?? 0, long = earlier ?? length
        func days(_ back: Int, _ n: Int) -> [DayRecord] { (0..<n).compactMap { all[Vault.key(end - back - $0)] } }
        let now = days(0, length), before = days(length, long)
        func line(_ v: (DayRecord) -> Double?) -> Line {
            func mean(_ d: [DayRecord]) -> Double? { let x = d.compactMap(v); return x.count < 3 ? nil : x.reduce(0, +) / Double(x.count) }
            return Line(now: mean(now), before: mean(before))
        }
        first = Vault.key(end - length + 1); last = day
        sleep = line { $0.daily.totalSleepMin }; recovery = line { $0.daily.recovery }; strain = line { $0.daily.strain.map(Scale.strain) }; stress = line { $0.stress?.average }
        variability = line { $0.daily.avgHrv }; resting = line { $0.daily.restingHr.map(Double.init) }; steps = line { $0.daily.steps.map(Double.init) }
        func sum(_ back: Int, _ n: Int) -> Double { Double((0..<n).reduce(0) { $0 + count(Vault.key(end - back - $1)) }) }
        workouts = Line(now: sum(0, length), before: before.isEmpty || long > length + 3 ? nil : sum(length, long))
        func top(_ v: (DayRecord) -> Double?) -> String? { now.compactMap { r in v(r).map { (r.day, $0) } }.max { $0.1 < $1.1 }?.0 }
        best = top { $0.daily.recovery }; hardest = top { $0.daily.strain }; longest = top { $0.daily.totalSleepMin }
    }
}

/// Several values of one night beyond their usual range often come before a cold, or after too much of something.
public enum Warning {
    /// Only the direction that is no good counts. Two are needed, because a single one is often chance.
    /// - Parameter before: at least the last four weeks, and more when there is a cycle.
    public static func unusual(_ r: DayRecord, before: [DayRecord], cycle: Cycle? = nil) -> [Vital] {
        let before = Cycle.alike(before, on: r.day, cycle)
        // With too few nights from this half, its three usual changes say nothing.
        let isNew = cycle.flatMap { c in Vault.day(key: r.day).flatMap(c.phase) } == .after && before.last.flatMap { l in Vault.day(key: l.day).flatMap { cycle?.phase($0) } } != .after
        let found = Vital.allCases.filter { v in
            if isNew, [.warmth, .resting, .variability].contains(v) { return false }
            guard !v.isTrial(r), let now = v.value(r), let range = v.usual(before) else { return false }
            switch v { case .variability, .oxygen: return now < range.lowerBound; case .resting, .breathing, .warmth: return now > range.upperBound }
        }
        return found.count >= 2 ? found : []
    }
}
