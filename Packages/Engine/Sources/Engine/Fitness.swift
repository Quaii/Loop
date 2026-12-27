import Analytics
import Foundation
import Vault
import WhoopProtocol

/// How the training of the last week relates to what the body is used to.
public struct TrainingLoad: Equatable, Sendable {
    public enum Standing: Sendable { case less, usual, more, muchMore }
    /// The load of a usual day in the last week and in the last four, on the scale of the strain from 0 to 21.
    public let week: Double, month: Double
    /// Week against month. Between 0.8 and 1.3 the body gets what it is used to.
    public let ratio: Double
    public var standing: Standing { ratio < 0.8 ? .less : ratio <= 1.3 ? .usual : ratio <= 1.5 ? .more : .muchMore }

    /// Nil until two weeks of the last four are known. Strain is made linear first, because its last points count for much more than the first.
    public init?(_ days: [String: Double], on day: String) {
        guard let today = Vault.day(key: day) else { return nil }
        let loads = (0..<28).map { days[Vault.key(today - $0)].map { StrainScorer.effortLoad(forEffortValue: $0) } }
        let week = loads.prefix(7).compactMap { $0 }, month = loads.compactMap { $0 }
        guard week.count >= 4, month.count >= 14 else { return nil }
        let w = week.reduce(0, +) / Double(week.count), m = month.reduce(0, +) / Double(month.count)
        guard m > 0 else { return nil }
        self.week = Scale.strain(StrainScorer.effortValue(load: w)); self.month = Scale.strain(StrainScorer.effortValue(load: m)); ratio = w / m
    }
}

/// How fit the body is, from what the band measures at rest and over the week.
///
/// The oxygen estimate is the model of Nes and others (2011, Med Sci Sports Exerc 43:2024) from the HUNT study in Norway. It misses a measurement
/// in a laboratory by 5 to 6 on average. The body's age is Forge's `VitalityEngine`: how much sleep, pulse, steps and fitness raise or lower
/// the risk of dying in large studies, expressed in years.
public struct Fitness: Equatable, Sendable {
    public struct Part: Equatable, Sendable, Identifiable {
        public enum Kind: String, Sendable, CaseIterable { case resting = "rhr", oxygen = "vo2max", sleep, regularity = "consistency", variability = "hrv", steps }
        public let kind: Kind
        /// Years this adds. Below zero it makes younger.
        public let years: Double, value: Double
        public var id: Kind { kind }
    }
    /// Milliliters of oxygen per kilogram and minute, and what is usual at this age.
    public let oxygen: Double, usualOxygen: Double
    /// Whether the waist was measured. Without it, it comes from height and weight.
    public let isMeasured: Bool
    /// Nil until enough is known.
    public let age: Double?, parts: [Part]

    static let fewestNights = 7

    /// From the days that end with `day`, four weeks unless another length is given.
    public init?(_ all: [DayRecord], on day: String, person: Person, length: Int = 28) {
        guard let today = Vault.day(key: day) else { return nil }
        let from = Vault.key(today - length + 1), days = all.filter { $0.day >= from && $0.day <= day }
        func mean(_ v: [Double], least: Int = Self.fewestNights) -> Double? { v.count < least ? nil : v.reduce(0, +) / Double(v.count) }
        guard let resting = mean(days.compactMap(\.daily.restingHr).map(Double.init)) else { return nil }
        let years = person.age(on: Date(timeIntervalSince1970: Double(today) * 86_400))
        oxygen = Self.oxygen(person, years: years, resting: resting, activity: Self.activity(days))
        usualOxygen = Self.oxygen(person, years: years, resting: 65, activity: 5)
        isMeasured = person.waistCm != nil

        let sleep = mean(days.compactMap(\.daily.totalSleepMin).map { $0 / 60 }), steps = mean(days.compactMap(\.daily.steps).map(Double.init)), variability = mean(days.compactMap(\.daily.avgHrv))
        let regular = mean(days.compactMap(\.consistency)).map { $0 / 100 } ?? VitalityEngine.sleepConsistency(nightlyHours: days.compactMap(\.daily.totalSleepMin).map { $0 / 60 })
        let r = VitalityEngine.compute(.init(chronoAge: years, restingHR: resting, vo2max: oxygen, expectedVO2max: usualOxygen, sleepHours: sleep, sleepConsistency: regular,
                                             rmssd: variability, rmssdNorm: VitalityEngine.rmssdNorm(forAge: years), steps: steps))
        age = r?.bodyAge
        let values: [Part.Kind: Double?] = [.resting: resting, .oxygen: oxygen, .sleep: sleep, .regularity: regular.map { $0 * 100 }, .variability: variability, .steps: steps]
        let sum = r?.contributions.reduce(0) { $0 + $1.lnHazard } ?? 0, perHazard = abs(sum) > 1e-9 ? ((r?.bodyAge ?? years) - years) / sum : 0
        parts = (r?.contributions ?? []).compactMap { c in Part.Kind(rawValue: c.key).flatMap { k in values[k].flatMap { $0 }.map { Part(kind: k, years: c.lnHazard * (perHazard > 0 ? perHazard : 8.66), value: $0) } } }
    }

    /// How fast the body ages: 1 is a year in a year, below 0 is getting younger. It asks what age half a year would lead to if all of it went
    /// like the last four weeks. The idea is NOOP Forge's. Nil until two months are known, because before that both spans are nearly the same.
    public static func pace(_ all: [DayRecord], on day: String, person: Person) -> Double? {
        guard let today = Vault.day(key: day), all.contains(where: { $0.day <= Vault.key(today - 56) && $0.day > Vault.key(today - 182) }),
              let now = Fitness(all, on: day, person: person)?.age, let long = Fitness(all, on: day, person: person, length: 182)?.age else { return nil }
        return min(max(1 + (now - long) / 0.5, -1), 3)
    }

    static func oxygen(_ person: Person, years: Double, resting: Double, activity: Double) -> Double {
        // Without a tape measure: the usual waist for this height and weight.
        let waist = person.waistCm ?? person.heightCm * 0.49 * pow(person.weightKg / pow(person.heightCm / 100, 2) / 24, 0.75)
        // Coefficients of the study: start, age, waist, resting pulse, activity. Without an answer it lies between the two.
        let men = [100.27, 0.296, 0.369, 0.155, 0.226], women = [74.74, 0.247, 0.259, 0.114, 0.198]
        let k = person.sex == "male" ? men : person.sex == "female" ? women : zip(men, women).map { ($0 + $1) / 2 }
        return min(max(k[0] - k[1] * years - k[2] * waist - k[3] * resting + k[4] * activity, 15), 80)
    }

    /// The hardest this person can go, in multiples of resting. Without it a workout would be counted like a stroll.
    static func ceiling(_ person: Person, years: Double, resting: Double) -> Double { min(max(oxygen(person, years: years, resting: resting, activity: 5) / 3.5, 6), 16) }

    /// How often, how long and how hard somebody moves, from 0 to 15 as in the study's questions.
    static func activity(_ days: [DayRecord]) -> Double {
        let zones = days.compactMap(\.zones).filter { $0.count == 6 }.map { z in (all: Double(z[1...].reduce(0, +)), hard: Double(z[3...].reduce(0, +))) }
        if zones.count >= 7 {
            let active = zones.filter { $0.all >= 15 }, week = Double(active.count) / Double(zones.count) * 7
            guard !active.isEmpty else { return 0 }
            let long = active.reduce(0) { $0 + $1.all } / Double(active.count), hard = active.reduce(0) { $0 + $1.hard } / max(active.reduce(0) { $0 + $1.all }, 1)
            return (week < 0.8 ? 0.25 : week < 1.6 ? 0.5 : week < 2.6 ? 1 : week < 4.6 ? 2.5 : 5) * (hard < 0.15 ? 1 : hard < 0.5 ? 2 : 3) * (long < 30 ? 0.38 : long < 60 ? 0.75 : 1)
        }
        // Imported days have no zones, only their strain.
        let strain = days.compactMap(\.daily.strain), active = strain.filter { $0 >= 45 }
        guard strain.count >= 4, !active.isEmpty else { return 0 }
        let week = Double(active.count) / Double(strain.count) * 7
        return (week < 0.8 ? 0.25 : week < 1.6 ? 0.5 : week < 2.6 ? 1 : week < 4.6 ? 2.5 : 5) * min(3, active.reduce(0, +) / Double(active.count) / 30)
    }
}

/// A workout while it goes on: what the pulse says so far.
public struct LiveWorkout: Sendable {
    public let resting: Double, highest: Double
    private let person: Person, profile: UserProfile, ceiling: Double, sport: String
    private var samples: [HRSample] = []
    public private(set) var pulse: Int?, peak = 0, zones = [Int](repeating: 0, count: 6)

    public init(person: Person, sport: String = "", resting: Double, highest: Double?) {
        let p = person.profile(on: "")
        profile = p; self.person = person; self.sport = sport; ceiling = Fitness.ceiling(person, years: p.age, resting: resting)
        self.resting = resting
        self.highest = max(highest ?? MaxHeartRate.resolve(override: person.maxHeartRate, age: p.age).bpm ?? 190, resting + 40)
    }

    public mutating func add(_ bpm: Int, at t: Int) {
        guard bpm > 0 else { return }
        pulse = bpm; peak = max(peak, bpm)
        if samples.last?.ts == t { return }
        let gap = samples.last.map { min(t - $0.ts, 5) } ?? 1
        samples.append(HRSample(ts: t, bpm: bpm)); zones[zone(bpm)] += max(gap, 0)
    }

    /// 0 is below the first zone.
    public func zone(_ bpm: Int) -> Int { person.zone(Double(bpm), resting: resting, highest: highest) }
    /// Where a zone begins, in beats per minute.
    public func start(of zone: Int) -> Int { zone < 1 ? 0 : person.starts(resting: resting, highest: highest)[min(zone, 5) - 1] }
    public var average: Int? { samples.isEmpty ? nil : samples.reduce(0) { $0 + $1.bpm } / samples.count }
    /// On the scale up to 21.
    public var strain: Double? { samples.count < 60 ? nil : StrainScorer.strain(samples, maxHR: highest, restingHR: resting, lowIntensity: .counted).map(Scale.strain) }
    public var kcal: Double? { samples.count < 30 ? nil : WorkoutEnergyEstimate.boutKcal(samples, sport: sport, profile: profile, hrMax: highest, restingHR: resting, peakMET: ceiling) }
    /// The last minutes, for a small line.
    public var recent: [Int] { samples.suffix(180).map(\.bpm) }
}

/// A minute of beats at rest.
public enum Measurement {
    /// How much the time between the beats changes, in milliseconds. Nil when too few beats were clean.
    public static func variability(_ beats: [Double]) -> (ms: Double, bpm: Double)? {
        let r = HRVAnalyzer.analyze(rawRR: beats, maxRejectedFraction: 0.25)
        guard let ms = r.rmssd, let mean = r.meanNN, mean > 0 else { return nil }
        return (ms, 60_000 / mean)
    }
}
