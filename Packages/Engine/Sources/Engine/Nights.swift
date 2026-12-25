import Foundation
import Vault

/// How much sleep this person does best with, learned from their own nights.
///
/// It goes by heart rate variability and resting pulse of the morning, never by recovery: that one already counts the sleep need,
/// so it would only confirm itself.
public struct LearnedNeed: Equatable, Sendable {
    /// Minutes, already mixed with the general 7.6 hours: with few nights it stays close to those.
    public let minutes: Double, nights: Int
    static let fewest = 30, usual = 456.0

    public init?(_ days: [DayRecord], without: Set<String> = []) {
        let all = days.filter { !without.contains($0.day) && $0.stillAsleep != true }.sorted { $0.day < $1.day }.suffix(120)
        let known = all.compactMap { r in r.daily.totalSleepMin.flatMap { m in r.daily.avgHrv.flatMap { h in r.daily.restingHr.map { (asleep: m, hrv: log(max(h, 1)), pulse: Double($0)) } } } }.filter { 240...660 ~= $0.asleep }
        guard known.count >= Self.fewest else { return nil }
        func z(_ v: [Double]) -> [Double] {
            let m = v.reduce(0, +) / Double(v.count), s = max((v.reduce(0) { $0 + ($1 - m) * ($1 - m) } / Double(v.count)).squareRoot(), 1e-6)
            return v.map { ($0 - m) / s }
        }
        let calm = z(known.map { $0.hrv }), pulse = z(known.map { $0.pulse })
        let good: [Double] = known.indices.map { calm[$0] - pulse[$0] }
        // Half-hour steps. The need is the shortest sleep after which the morning is about as good as it ever gets.
        var groups: [Int: [Double]] = [:]
        for i in known.indices { groups[Int(known[i].asleep / 30), default: []].append(good[i]) }
        var steps: [(at: Double, good: Double)] = []
        for (k, v) in groups where v.count >= 5 { steps.append((Double(k) * 30 + 15, v.reduce(0, +) / Double(v.count))) }
        steps.sort { $0.at < $1.at }
        guard steps.count >= 2, let best = steps.map(\.good).max(), let first = steps.first(where: { $0.good >= best - 0.25 }) else { return nil }
        let trust = min(Double(known.count) / 120, 1) * 0.7
        minutes = min(max(Self.usual * (1 - trust) + first.at * trust, 390), 570); nights = known.count
    }
}

/// Sleep that is missing, night by night, and how it goes away again.
public struct SleepDebt: Equatable, Sendable {
    public struct Night: Equatable, Sendable, Identifiable { public let day: String, missing: Double; public var id: String { day } }
    /// The last two weeks, oldest first. Negative when more was slept than needed.
    public let nights: [Night]
    /// Minutes the coming night asks for on top.
    public let carried: Double
    /// How many nights of enough sleep it takes until less than a quarter of an hour is left.
    public let nightsToGo: Int

    public init?(_ days: [DayRecord], until day: String, formulas: Formulas) {
        guard let end = Vault.day(key: day) else { return nil }
        let all = days.filter { $0.day <= day && $0.day > Vault.key(end - 14) && $0.stillAsleep != true }.sorted { $0.day < $1.day }
        nights = all.compactMap { r in r.needHours.flatMap { n in r.daily.totalSleepMin.map { Night(day: r.day, missing: n * 60 - $0) } } }
        guard let last = nights.last else { return nil }
        carried = last.day == day ? formulas.debt(needed: max(0, last.missing), slept: 0) : 0
        // Sleeping what the coming night really asks for clears it. Sleeping only the plain need carries the same share on each time.
        var left = carried, n = 0
        while left >= 15, n < 14 { left *= formulas.need[4]; n += 1 }
        nightsToGo = n
    }
}

/// When the pulse of a night came down to its calm level.
public struct Settled: Equatable, Sendable {
    /// Minutes after falling asleep.
    public let minutes: Int, at: Int, calm: Double

    public init?(_ pulse: [PulsePoint], asleep: Int, up: Int) {
        let night = pulse.filter { $0.start >= asleep && $0.start < up }.sorted { $0.start < $1.start }
        guard night.count >= 12, up - asleep > 3 * 3_600 else { return nil }
        let sorted = night.map(\.bpm).sorted(), low = sorted[sorted.count / 5]
        // It has to stay down for a while, a single low value is chance.
        guard let i = night.indices.first(where: { i in let next = night[i..<min(i + 4, night.count)]; return next.reduce(0) { $0 + $1.bpm } / Double(next.count) <= low + 3 }) else { return nil }
        at = night[i].start; minutes = max(0, (at - asleep) / 60); calm = low
    }
}

/// The person's own clock: when the middle of their nights lies.
public struct BodyClock: Equatable, Sendable {
    /// Minutes after midnight. Falling asleep before midnight is negative.
    public let asleep: Int, up: Int
    /// How many minutes later the nights before free days lie.
    public let shift: Int?
    public var middle: Int { (asleep + up) / 2 }

    /// - Parameters:
    ///   - nights: day number, falling asleep and getting up, in minutes after that day's midnight.
    ///   - isFree: whether nothing calls that morning, by day number.
    public init?(_ nights: [(day: Int, asleep: Int, up: Int)], isFree: (Int) -> Bool) {
        guard nights.count >= 5 else { return nil }
        func middle(_ v: [Int]) -> Int { let s = v.sorted(); return s[s.count / 2] }
        asleep = middle(nights.map(\.asleep)); up = middle(nights.map(\.up))
        let free = nights.filter { isFree($0.day) }.map { ($0.asleep + $0.up) / 2 }, rest = nights.filter { !isFree($0.day) }.map { ($0.asleep + $0.up) / 2 }
        shift = free.count >= 2 && rest.count >= 3 ? middle(free) - middle(rest) : nil
    }

    /// Sleep times for the days before and after a flight, already in the time of the place where the person is then.
    /// Going to bed later is easier than earlier: an hour and a half a day westwards, one eastwards.
    public struct Step: Equatable, Sendable, Identifiable { public let day: Int, asleep: Int, up: Int, isThere: Bool; public var id: Int { day } }
    /// - Parameter hours: how much later the clocks are there. Beyond half a day it is shorter the other way round.
    public func plan(hours: Double, before: Int = 3) -> [Step] {
        var ahead = hours * 60
        if ahead > 720 { ahead -= 1_440 } else if ahead < -720 { ahead += 1_440 }
        guard ahead != 0 else { return [] }
        let pace = ahead > 0 ? 60.0 : 90.0, days = Int((abs(ahead) / pace).rounded(.up)), sign = ahead > 0 ? -1.0 : 1.0
        return (1...max(days, 1)).map { i in
            let moved = sign * min(Double(i) * pace, abs(ahead)), isThere = i > before, local = isThere ? hours * 60 : 0
            func wrap(_ m: Double, from low: Double) -> Int { var v = m; while v < low { v += 1_440 }; while v >= low + 1_440 { v -= 1_440 }; return Int(v.rounded()) }
            let a = wrap(Double(asleep) + moved + local, from: -720)
            return Step(day: i - before - 1 + (i > before ? 1 : 0), asleep: a, up: a + up - asleep, isThere: isThere)
        }
    }
}

/// A person tries out one habit: two days with it, two without, and so on. Taking turns keeps the week and the weather out of it.
public struct Trial: Codable, Equatable, Sendable {
    public var habit: String, first: String, days: Int
    public init(habit: String, first: String, days: Int = 16) { self.habit = habit; self.first = first; self.days = days }

    public var last: String { Vault.key((Vault.day(key: first) ?? 0) + days - 1) }
    /// Nil outside the trial.
    public func isWith(_ day: String) -> Bool? {
        guard let a = Vault.day(key: first), let d = Vault.day(key: day), 0..<days ~= d - a else { return nil }
        return (d - a) / 2 % 2 == 0
    }
    /// What came out so far, only from days on which the person said what they did.
    public func result(_ answers: [String: [String: Bool]], values: [String: Double]) -> Influence? {
        Influence.all(answers.filter { isWith($0.key) != nil }.compactMapValues { a in a[habit].map { [habit: $0] } }, recovery: values).first
    }
}

/// The turn of the cycle, seen in the skin temperature of the nights: about a quarter degree warmer from one day to the next, and it stays.
public enum CycleWarmth {
    static let least = 0.18

    /// First warm days, oldest first, by day number.
    public static func rises(_ warmth: [Int: Double]) -> [Int] {
        let days = warmth.keys.sorted()
        var out: [Int] = []
        for d in days {
            let before = (1...7).compactMap { warmth[d - $0] }, after = (0..<4).compactMap { warmth[d + $0] }
            guard before.count >= 5, after.count >= 3 else { continue }
            let low = before.reduce(0, +) / Double(before.count), high = after.reduce(0, +) / Double(after.count)
            guard high - low >= least, let own = warmth[d], own > low + least / 2, after.filter({ $0 > low + least / 2 }).count >= 3 else { continue }
            if let l = out.last, d - l < 18 { continue }
            out.append(d)
        }
        return out
    }

    /// When the next period probably begins. A rise after the last period says it better than the calendar does.
    public static func next(_ warmth: [Int: Double], cycle: Cycle?, today: Int) -> (day: Int, fromWarmth: Bool)? {
        if let rise = rises(warmth).last, today - rise < 20, cycle?.starts.last.map({ $0 < rise }) ?? true { return (rise + 14, true) }
        return cycle.map { ($0.next, false) }
    }
}

/// A time that isn't like the others. While ill, the days say nothing about what is usual. While working at night, regularity says nothing.
public struct Pause: Codable, Equatable, Sendable {
    public enum Kind: String, Codable, Sendable { case ill, nights }
    public var kind: Kind, first: String, last: String?
    public init(_ kind: Kind, from first: String, to last: String? = nil) { self.kind = kind; self.first = first; self.last = last }
    public func contains(_ day: String) -> Bool { first <= day && last.map { day <= $0 } ?? true }
}

extension Wishes {
    public func pause(on day: String) -> Pause.Kind? { pauses?.last { $0.contains(day) }?.kind }
    /// Days that must not count as usual.
    public func illDays(_ days: some Sequence<String>) -> Set<String> { pauses?.isEmpty ?? true ? [] : Set(days.filter { pause(on: $0) == .ill }) }
    /// Begins or ends a special time today.
    public mutating func setPause(_ kind: Pause.Kind?, on day: String) {
        var all = pauses ?? []
        let before = Vault.day(key: day).map { Vault.key($0 - 1) } ?? day
        // One that only began today was a mistake.
        all.removeAll { $0.last == nil && $0.first == day }
        for i in all.indices where all[i].last == nil { all[i].last = before }
        if let kind { all.append(Pause(kind, from: day)) }
        pauses = all
    }
}
