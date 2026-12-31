import Analytics
import Foundation
import Vault
import WhoopProtocol

/// Who wears the band. Energy, heart rate zones and strain depend on it.
public struct Person: Codable, Equatable, Sendable {
    public var weightKg = 75.0, heightCm = 178.0, birthYear = 1995
    public var sex = "nonbinary"
    /// Only when the person knows it. Otherwise it is estimated from the age.
    public var maxHeartRate: Double?
    /// Makes the oxygen estimate better. Nil when it was never measured.
    public var waistCm: Double?
    // Everything from here on came later. It has to stay optional, or a file from before could not be read any more.
    /// Together with the year of birth.
    public var birthMonth: Int?, birthDay: Int?
    /// For the estimate of body fat.
    public var neckCm: Double?, hipCm: Double?
    /// Where each of the five zones begins, in beats per minute. Nil leaves them to the calculation.
    public var zoneStarts: [Int]?
    /// Whether a day goes from midnight to midnight. Otherwise it goes from one night's sleep to the next, as WHOOP has it.
    public var countsFromMidnight: Bool?
    /// What the band's steps are multiplied with, when they are always too many or too few.
    public var stepScale: Double?
    /// Steps for each unit of motion, learned from the phone. Only for a WHOOP 4.0.
    public var stepsPerMotion: Double?
    /// Where the band is worn. Nil is the wrist. Elsewhere it counts steps differently.
    public enum Place: String, Codable, Sendable, CaseIterable { case wrist, arm, elsewhere }
    public var place: Place?
    /// What the band's own steps are multiplied with away from the wrist, learned from the phone.
    public var stepsLearned: Double?
    /// Whether the sleep need goes by the person's own nights.
    public var learnsNeed: Bool?

    public init() {}

    public var birthday: Date {
        get { Calendar(identifier: .gregorian).date(from: DateComponents(year: birthYear, month: birthMonth ?? 7, day: birthDay ?? 1)) ?? Date() }
        set { let c = Calendar(identifier: .gregorian).dateComponents([.year, .month, .day], from: newValue); birthYear = c.year ?? birthYear; birthMonth = c.month; birthDay = c.day }
    }


    /// What counted steps are multiplied with. The estimate for a WHOOP 4.0 has already learned where the band is.
    func scale(_ family: DeviceFamily) -> Double? {
        let learned = family == .whoop4 || place ?? .wrist == .wrist ? nil : stepsLearned
        return learned.map { $0 * (stepScale ?? 1) } ?? stepScale
    }

    /// 0 is below the first zone.
    public func zone(_ bpm: Double, resting: Double, highest: Double) -> Int {
        if let z = zoneStarts, z.count == 5 { return z.filter { bpm >= Double($0) }.count }
        let x = (bpm - resting) / (highest - resting)
        return Formulas.zones.filter { x >= $0 }.count
    }
    /// Where the zones begin, in beats per minute.
    public func starts(resting: Double, highest: Double) -> [Int] {
        if let z = zoneStarts, z.count == 5 { return z }
        return Formulas.zones.map { Int((resting + $0 * (highest - resting)).rounded(.up)) }
    }

    public func age(on date: Date = Date()) -> Double { let c = Calendar(identifier: .gregorian).dateComponents([.year, .month, .day], from: date); return years(c.year ?? 2026, c.month ?? 1, c.day ?? 1) }

    /// Without a month only the years are compared.
    private func years(_ year: Int, _ month: Int, _ day: Int) -> Double {
        let isBefore = birthMonth.map { (month, day) < ($0, birthDay ?? 1) } ?? false
        return Double(max(10, year - birthYear - (isBefore ? 1 : 0)))
    }

    /// - Parameter day: `yyyy-MM-dd`.
    func profile(on day: String) -> UserProfile {
        let p = day.split(separator: "-").compactMap { Int($0) }
        return UserProfile(weightKg: weightKg, heightCm: heightCm, age: p.count == 3 ? years(p[0], p[1], p[2]) : age(), sex: sex, maxHR: maxHeartRate)
    }
}

/// Turns the recordings of a day into its result. It reads one day and a half and the results of the days before,
/// never the whole history, so it takes as long after three years as in the first week.
public enum Scorer {
    /// Raised whenever the calculations change what comes out of them.
    public static let recipe = 15
    /// A night can begin long before the day it belongs to.
    static let lookback = 30 * 3_600
    /// Results older than this stay as they are, unless the person asks for a new calculation.
    public static let settledAfterDays = 7
    /// Since this recipe the resting heart rate is measured in deep sleep and reads higher. A day is compared with the four weeks before it,
    /// so those are calculated anew as well, or every night would look unusual.
    static let newPulse = 14, comparedDays = 36

    /// Sleep, stages, heart rate values and workouts come from Forge's calculations. Recovery, sleep score, sleep need and the day's
    /// strain come from `Formulas`, because those are closer to WHOOP's.
    /// - Parameters:
    ///   - day: the person's own calendar day, `yyyy-MM-dd`.
    ///   - offset: how far that day is ahead of UTC when it begins, in seconds.
    ///   - seconds: how long it is. When the clocks change it has 23 or 25 hours.
    ///   - next: when the night after this day began, once that is known. The day ends there unless it is counted from midnight.
    ///   - ill: days that don't count as usual.
    ///   - cycle: then a night in the warmer second half is compared with others from it.
    ///   - isNightWork: then regularity isn't judged.
    ///   - lifts: strength workouts the person recorded, for what they asked of the muscles.
    ///   - history: results of other days. Only those before `day` are used.
    public static func score(_ day: String, offset: Int, seconds: Int = 86_400, band: String, family: DeviceFamily, person: Person, formulas: Formulas = Formulas(), next: Int? = nil,
                             correction: Correction? = nil, ill: Set<String> = [], cycle: Cycle? = nil, isNightWork: Bool = false, lifts: [Session] = [], vault: Vault, history: [DayRecord]) async -> DayRecord? {
        guard let number = Vault.day(key: day) else { return nil }
        let start = number * 86_400 - offset, end = start + seconds - 1
        let s = await vault.read(band, from: start - lookback, to: end)
        guard s.hr.count > 60 else { return nil }

        let before = history.filter { $0.day < day }.sorted { $0.day < $1.day }
        let own = before.filter { $0.origin == .band }.map(\.daily), imported = before.filter { $0.origin != .band }.map(\.daily)
        let base = ChargeBaselines.resolve(imported: imported, own: own, scoredDay: day, hrvEpoch: 0, recoveryEpoch: 0)
        let profile = person.profile(on: day)
        let peaks = Dictionary(before.compactMap { r in r.peak.map { (r.day, $0) } }, uniquingKeysWith: max)
        let highest = MaxHeartRate.resolve(override: person.maxHeartRate, age: profile.age,
                                           measured: MaxHeartRate.measuredLevels(days: [day], peaks: peaks, age: profile.age)[day]?.bpm)
        func today<T>(_ v: [T], _ ts: (T) -> Int) -> [T] { v.filter { ts($0) >= start && ts($0) <= end } }
        let pulse = today(s.hr) { $0.ts }

        // A night the person gave themself is staged like a found one, just between their times.
        var given: [SleepSession] = []
        if let n = correction?.night, n.count >= 1_200 {
            func part<T>(_ v: [T], _ ts: (T) -> Int) -> [T] { v.filter { n.contains(ts($0)) } }
            let stages = SleepStager.stageV2Family(.aura, start: n.lowerBound, end: n.upperBound, grav: part(s.gravity) { $0.ts }, hr: part(s.hr) { $0.ts }, rr: part(s.rr) { $0.ts }, resp: part(s.resp) { $0.ts }, band: s.sleepState.map { ($0.ts, $0.state) }, isGiven: true)
            let asleep = stages.filter { !SleepStageVocabulary.isWake($0.stage) }.reduce(0) { $0 + $1.end - $1.start }
            given = [SleepSession(start: n.lowerBound, end: n.upperBound, efficiency: Double(asleep) / Double(n.count), stages: stages, restingHR: nil, avgHRV: nil)]
        }

        let earlier = before.suffix(28).compactMap(\.daily.restingHr).map(Double.init)
        let ceiling = Fitness.ceiling(person, years: profile.age, resting: earlier.isEmpty ? 60 : earlier.reduce(0, +) / Double(earlier.count))
        func analyze(_ given: [SleepSession]) -> AnalyticsEngine.DayResult { AnalyticsEngine.analyzeDay(
            day: day, hr: s.hr, rr: s.rr, resp: s.resp, gravity: s.gravity, steps: s.steps,
            dayHr: pulse, dayRr: today(s.rr) { $0.ts }, hrFamily: family,
            daySteps: today(s.steps) { $0.ts }, dayGravity: today(s.gravity) { $0.ts },
            skinTemp: s.skinTemp, skinTempFamily: family, spo2: s.spo2, profile: profile,
            baselines: AnalyticsEngine.ProfileBaselines(hrv: base.hrv, restingHR: base.restingHR, resp: base.resp.usable ? base.resp : nil),
            maxHR: highest, tzOffsetSeconds: offset,
            wristOff: AnalyticsEngine.offWristIntervals(events: s.events, windowEnd: end, hr: s.hr),
            bandSleepState: s.sleepState.map { ($0.ts, $0.state) }, providedSleep: given, deepHrvWindow: true, workoutPeakMET: ceiling, method: .v3, stagingRecipe: .aura) }
        var r = analyze(given)
        // An alarm the person noticed ends the night, or a part of it. Times they entered themself count more.
        let alarms = AfterAlarm.times(s.events), waking = given.isEmpty && !alarms.isEmpty ? AfterAlarm.corrected(r.sleepSessions.filter { b in r.mainNightBlocks.contains { $0.start < b.end && b.start < $0.end } }, alarms: alarms, s.gravity) : nil
        if let waking { r = analyze([waking.session]) }

        // The search for sleep above needs the lowest five minutes. Everything shown and compared goes by the calm of deep sleep.
        let rest = RestingPulse.of(r.sleepSessions.filter { b in r.mainNightBlocks.contains { $0.start < b.end && b.start < $0.end } }, s.hr) ?? r.daily.restingHr
        let main = r.mainNightBlocks.map { $0.start..<$0.end }
        let night = main.isEmpty ? nil : main.map(\.lowerBound).min()!..<main.map(\.upperBound).max()!
        // WHOOP measures HRV in deep sleep. A night without any reads about 14 % higher as a whole, so it is brought down to match.
        let hrv = r.daily.avgHrv ?? r.cachedSleep.filter { s in night?.contains(s.startTs) == true }.compactMap(\.avgHrv).max().map { $0 * 0.86 }
        let healthy = before.filter { !ill.contains($0.day) }
        let resting = healthy.suffix(28).compactMap(\.daily.restingHr).map(Double.init) + (before.isEmpty ? [rest].compactMap { $0 }.map(Double.init) : [])
        let calm = resting.isEmpty ? Double(rest ?? 60) : resting.reduce(0, +) / Double(resting.count)

        func named(_ time: Range<Int>) -> String { correction?.names.last { $0.time.overlaps(time) }?.name ?? "" }

        var need: Double?, performance: Double?, consistency: Double?, recovery: Double?
        if let night, let asleep = r.daily.totalSleepMin, let efficiency = r.daily.efficiency {
            let last = before.last.flatMap { $0.day == Vault.key(number - 1) ? $0 : nil }
            let naps = (last?.sleeps ?? []).filter { n in n.effectiveStartTs > (last?.night?.upperBound ?? .max) }.map(asleepMinutes).reduce(0, +)
            let debt = last.flatMap { l in l.needHours.flatMap { n in l.daily.totalSleepMin.map { formulas.debt(needed: n * 60, slept: $0) } } } ?? 0
            need = formulas.need(strain: last?.daily.strain.map(Scale.strain), debt: debt, naps: naps)
            consistency = isNightWork ? nil : Formulas.consistency(tonight: night, before: Dictionary(uniqueKeysWithValues: before.suffix(4).compactMap { r in r.night.flatMap { n in Vault.day(key: r.day).flatMap { d in 1...4 ~= number - d ? (number - d, n) : nil } } }))
            performance = formulas.performance(asleep: asleep, need: need!, consistency: consistency, efficiency: efficiency * 100)
            if let hrv { recovery = formulas.recovery(hrv: hrv, before: Cycle.alike(healthy, on: day, cycle).compactMap(\.daily.avgHrv), performance: performance!, consistency: consistency) }
        }

        // What adds up over a day adds up from one night's sleep to the next, like WHOOP does it, or from midnight if the person prefers that.
        let isPlain = person.countsFromMidnight == true
        let from = isPlain ? start : night?.lowerBound ?? start, until = isPlain ? end : next.flatMap { abs($0 - end) < 43_200 && $0 > from ? $0 - 1 : nil } ?? end
        var more = Streams.empty
        if until > end { more = await vault.read(band, from: end + 1, to: until, [.heart, .steps, .motion]) }
        func whole<T>(_ v: [T], _ m: [T], _ ts: (T) -> Int) -> [T] { (v + m).filter { ts($0) >= from && ts($0) <= until } }
        let whilePulse = whole(s.hr, more.hr) { $0.ts }
        var steps = counted(whole(s.steps, more.steps) { $0.ts }, person)
        if steps == nil, family == .whoop4, let factor = person.stepsPerMotion { steps = StepsEstimate.steps(motion: StepsEstimate.motion(whole(s.gravity, more.gravity) { $0.ts }), factor: factor) }
        if let n = steps, let scale = person.scale(family) { steps = Int((Double(n) * scale).rounded()) }

        var minutes: [Int: (Int, Int)] = [:]
        for h in whilePulse where h.bpm > 0 { let m = minutes[h.ts / 60] ?? (0, 0); minutes[h.ts / 60] = (m.0 + h.bpm, m.1 + 1) }
        let up = minutes.filter { m, _ in !r.cachedSleep.contains { m * 60 >= $0.effectiveStartTs && m * 60 < $0.endTs } }
        let top = highest.bpm ?? Double(StrainScorer.defaultMaxHR())

        // What was found, without what the person took out, and with what they added.
        let naps = r.cachedSleep.filter { s in !(correction?.removedNaps ?? []).contains { $0.overlaps(s.effectiveStartTs..<max(s.endTs, s.effectiveStartTs + 1)) } || night?.contains(s.effectiveStartTs) == true }
        let sleeps = naps + (correction?.naps ?? []).filter { n in !naps.contains { n.overlaps($0.effectiveStartTs..<max($0.endTs, $0.effectiveStartTs + 1)) } }.map { nap($0, s) }
        var rows = r.workouts.filter { w in correction?.removed.contains { $0.overlaps(w.start..<w.end) } != true }.map { w in row(w.start..<w.end, named(w.start..<w.end), pulse, profile, person, resting: calm, highest: top, ceiling: ceiling, strain: w.strain) }
        for a in correction?.added ?? [] {
            rows.removeAll { a.time.overlaps($0.startTs..<$0.endTs) }
            rows.append(row(a.time, named(a.time), pulse, profile, person, resting: calm, highest: top, ceiling: ceiling, strain: nil))
        }
        // Strength workouts from elsewhere that the band didn't notice.
        for l in lifts where l.sport == Lifting.sport && l.start >= start && l.start <= end && l.end - l.start >= 60 {
            let time = l.start..<l.end
            guard !rows.contains(where: { time.overlaps($0.startTs..<$0.endTs) }), correction?.removed.contains(where: { $0.overlaps(time) }) != true else { continue }
            rows.append(row(time, Lifting.sport, pulse, profile, person, resting: calm, highest: top, ceiling: ceiling, strain: nil).with(sport: Lifting.sport))
        }
        rows = rows.sorted { $0.startTs < $1.startTs }.map { correction?.named($0) ?? $0 }
        var lifted = 0.0, pulseStrain: [Int: Double] = [:]
        for (i, w) in rows.enumerated() {
            func shared(_ l: Session) -> Int { min(l.end, w.endTs) - max(l.start, w.startTs) }
            let own = lifts.filter { shared($0) > 0 }.max { shared($0) < shared($1) }
            guard (w.sport.isEmpty ? own?.sport : w.sport) == Lifting.sport else { continue }
            let load = Lifting.load(seconds: own?.seconds ?? w.endTs - w.startTs, sets: own?.sets ?? [], bests: Lifting.bests(lifts, until: w.endTs))
            pulseStrain[w.startTs] = w.strain ?? 0; lifted += load
            rows[i] = w.with(strain: Lifting.strain(w.strain, adding: load))
        }
        let load = Formulas.strain(minutes: minutes.sorted { $0.key < $1.key }.map(\.value).map { Double($0.0) / Double($0.1) }, resting: calm, highest: top, lifting: lifted) / 21 * 100
        // A day is never easier than its hardest workout.
        let strain = max(load, rows.compactMap(\.strain).max() ?? 0)

        var record = DayRecord(day: day, origin: .band, recipe: recipe, daily: r.daily.with(avgHrv: hrv, recovery: recovery, strain: strain).with(steps: steps, resting: rest), sleeps: sleeps.sorted { $0.startTs < $1.startTs },
                               workouts: rows, rest: performance, needHours: need.map { $0 / 60 })
        record.night = night
        record.bed = BedTimes.find(main.sorted { $0.lowerBound < $1.lowerBound }, given: correction?.night, s, family: family)
        // Nobody fell asleep before the first sleep in the picture of the night.
        if correction?.night == nil, !s.sleepState.isEmpty, let a = record.bed?.asleep, let first = r.sleepSessions.filter({ b in main.contains { $0.lowerBound < b.end && b.start < $0.upperBound } })
            .flatMap(\.stages).filter({ !SleepStageVocabulary.isWake($0.stage) }).map(\.start).min(), first > a, first < record.bed?.woke ?? .max { record.bed?.asleep = first }
        if let waking, let night {
            record.afterAlarm = waking.awake
            if waking.isCut, night.upperBound == waking.session.end { record.bed?.woke = night.upperBound; if let up = record.bed?.up, up < night.upperBound { record.bed?.up = nil } }
        }
        if let night, correction?.lay != nil || correction?.up != nil {
            var bed = record.bed ?? BedTimes(asleep: night.lowerBound, woke: night.upperBound)
            if let lay = correction?.lay { bed.asleep = bed.asleep ?? night.lowerBound; bed.lay = min(lay, bed.asleep!) }
            if let up = correction?.up { bed.woke = bed.woke ?? night.upperBound; bed.up = max(up, bed.woke!) }
            record.bed = bed
        }
        record.stepHours = stepHours(today(s.steps) { $0.ts }, family == .whoop4 ? today(s.gravity) { $0.ts } : [], start: start, person)
        if correction?.night == nil, waking?.isCut != true, let night, let last = s.hr.map(\.ts).max(), last - night.upperBound < 1_800 { record.stillAsleep = true; record.bed?.woke = nil; record.bed?.up = nil }
        record.consistency = consistency
        record.ownOxygen = night.flatMap { ownOxygen(s.v18Aux, $0) }
        record.pulseStrain = pulseStrain.isEmpty ? nil : pulseStrain
        record.stress = StressScorer.score(start: start, pulse: pulse, gravity: today(s.gravity) { $0.ts }, sleeps: sleeps.map { $0.effectiveStartTs..<max($0.endTs, $0.effectiveStartTs) },
                                           workouts: rows.map { $0.startTs..<max($0.endTs, $0.startTs) }, before: before)
        if top > calm {
            var zones = [Int](repeating: 0, count: 6)
            for m in up.values { zones[person.zone(Double(m.0) / Double(m.1), resting: calm, highest: top)] += 1 }
            record.zones = zones
        }
        record.peak = rows.compactMap { w in StrainScorer.sustainedPeak(pulse.filter { $0.ts >= w.startTs && $0.ts <= w.endTs }) }.max()
        return record
    }

    /// The band measures for half a minute every twenty minutes of sleep. Between 70 and 100 the byte is a percentage, everything else in it is a code.
    /// Nil for a night with too few of them, and for bands that send none.
    static func ownOxygen(_ v: [V18AuxSample], _ night: Range<Int>) -> Double? {
        let good = v.filter { night.contains($0.ts) }.compactMap(\.auxByte82).filter { 70...100 ~= $0 }
        return good.count < 60 ? nil : Double(good.reduce(0, +)) / Double(good.count)
    }

    /// On the wrist only real walks count, not every movement of the hand. Elsewhere the number is brought in line with the phone instead.
    static func counted(_ v: [StepSample], _ person: Person) -> Int? {
        guard person.place ?? .wrist == .wrist, let walks = WalkSteps.find(v) else { return StepsCounter.stepsInWindow(v) }
        return walks.reduce(0) { $0 + $1.steps }
    }

    /// Steps of each hour of the calendar day, for comparing with other days.
    static func stepHours(_ steps: [StepSample], _ gravity: [GravitySample], start: Int, _ person: Person) -> [Int]? {
        let walks = person.place ?? .wrist == .wrist ? WalkSteps.find(steps) : nil
        let byHour = Dictionary(grouping: steps) { ($0.ts - start) / 3_600 }, walked = walks.map { Dictionary(grouping: $0) { ($0.ts - start) / 3_600 } }, moved = Dictionary(grouping: gravity) { ($0.ts - start) / 3_600 }
        let all = (0..<24).map { h -> Int in
            var n = 0.0
            // The last count before the hour belongs to it, or the steps in between are lost.
            if let walked { n = Double(walked[h]?.reduce(0) { $0 + $1.steps } ?? 0) }
            else if let v = byHour[h] { n = Double(StepsCounter.stepsInWindow((h > 0 ? byHour[h - 1]?.max { $0.ts < $1.ts } : nil).map { [$0] + v } ?? v) ?? 0) }
            else if let g = moved[h], let factor = person.stepsPerMotion { n = Double(StepsEstimate.steps(motion: StepsEstimate.motion(g), factor: factor) ?? 0) }
            return Int((n * (person.scale(byHour.isEmpty ? .whoop4 : .whoop5) ?? 1)).rounded())
        }
        return all.contains { $0 > 0 } ? all : nil
    }

    /// A nap the person entered, with its stages where there are recordings of it.
    private static func nap(_ n: Range<Int>, _ s: Streams) -> CachedSleepSession {
        func part<T>(_ v: [T], _ ts: (T) -> Int) -> [T] { v.filter { n.contains(ts($0)) } }
        let hr = part(s.hr) { $0.ts }
        let stages = hr.count < 60 ? [] : SleepStager.stageV2Family(.aura, start: n.lowerBound, end: n.upperBound, grav: part(s.gravity) { $0.ts }, hr: hr, rr: part(s.rr) { $0.ts }, resp: part(s.resp) { $0.ts }, band: part(s.sleepState) { $0.ts }.map { ($0.ts, $0.state) }, isGiven: true)
        // The person says they slept, so a reading of only being awake doesn't count.
        let asleep = stages.filter { !SleepStageVocabulary.isWake($0.stage) }.reduce(0) { $0 + $1.end - $1.start }, json = asleep * 3 < n.count ? nil : try? JSONSerialization.data(withJSONObject: stages.map { ["start": $0.start, "end": $0.end, "stage": $0.stage] as [String: Any] }, options: .sortedKeys)
        return CachedSleepSession(startTs: n.lowerBound, endTs: n.upperBound, efficiency: json == nil ? 0.9 : Double(asleep) / Double(n.count), restingHr: nil, avgHrv: nil, stagesJSON: json.flatMap { String(data: $0, encoding: .utf8) })
    }

    /// Percent of a workout spent in each of WHOOP's zones, "0" being below the first.
    static func zones(_ hr: [HRSample], _ person: Person, resting: Double, highest: Double) -> [String: Double] {
        guard !hr.isEmpty, highest > resting else { return [:] }
        var n = [Int](repeating: 0, count: 6)
        for h in hr { n[person.zone(Double(h.bpm), resting: resting, highest: highest)] += 1 }
        return Dictionary(uniqueKeysWithValues: n.enumerated().map { (String($0), Double($1) / Double(hr.count) * 100) })
    }

    /// Minutes asleep in one stretch of sleep, without the time awake.
    static func asleepMinutes(_ s: CachedSleepSession) -> Double {
        struct Stage: Decodable { let start, end: Int; let stage: String }
        guard let json = s.stagesJSON, let all = try? JSONDecoder().decode([Stage].self, from: Data(json.utf8)) else {
            return Double(s.endTs - s.effectiveStartTs) / 60 * (s.efficiency ?? 0.9)
        }
        return Double(all.filter { !SleepStageVocabulary.isWake($0.stage) }.reduce(0) { $0 + $1.end - $1.start }) / 60
    }

    private static func row(_ time: Range<Int>, _ sport: String, _ day: [HRSample], _ profile: UserProfile, _ person: Person, resting: Double, highest: Double, ceiling: Double, strain: Double?) -> WorkoutRow {
        let hr = day.filter { time.contains($0.ts) && $0.bpm > 0 }, json = JSONEncoder()
        json.outputFormatting = .sortedKeys
        return WorkoutRow(startTs: time.lowerBound, endTs: time.upperBound, sport: "", source: "band", durationS: Double(time.count),
                          energyKcal: hr.isEmpty ? nil : WorkoutEnergyEstimate.boutKcal(hr, sport: sport, profile: profile, hrMax: highest, restingHR: resting, peakMET: ceiling),
                          avgHr: hr.isEmpty ? nil : hr.reduce(0) { $0 + $1.bpm } / hr.count, maxHr: hr.map(\.bpm).max(),
                          strain: strain ?? StrainScorer.strain(hr, maxHR: highest, restingHR: resting, lowIntensity: .counted), distanceM: nil,
                          zonesJSON: (try? json.encode(zones(hr, person, resting: resting, highest: highest))).flatMap { String(data: $0, encoding: .utf8) }, notes: nil, steps: nil)
    }
}

extension DailyMetric {
    func with(avgHrv: Double?, recovery: Double?, strain: Double?) -> DailyMetric {
        DailyMetric(day: day, totalSleepMin: totalSleepMin, efficiency: efficiency, deepMin: deepMin, remMin: remMin, lightMin: lightMin,
                    disturbances: disturbances, restingHr: restingHr, avgHrv: avgHrv, recovery: recovery, strain: strain, exerciseCount: exerciseCount,
                    spo2Pct: spo2Pct, skinTempDevC: skinTempDevC, respRateBpm: respRateBpm, steps: steps, activeKcalEst: activeKcalEst,
                    spo2Red: spo2Red, spo2Ir: spo2Ir, avgSdnn: avgSdnn, energyCoverageSeconds: energyCoverageSeconds, skinTempC: skinTempC, sleepHrOnly: sleepHrOnly)
    }
}

extension DailyMetric {
    func with(steps: Int?, resting: Int?) -> DailyMetric {
        DailyMetric(day: day, totalSleepMin: totalSleepMin, efficiency: efficiency, deepMin: deepMin, remMin: remMin, lightMin: lightMin,
                    disturbances: disturbances, restingHr: resting, avgHrv: avgHrv, recovery: recovery, strain: strain, exerciseCount: exerciseCount,
                    spo2Pct: spo2Pct, skinTempDevC: skinTempDevC, respRateBpm: respRateBpm, steps: steps, activeKcalEst: activeKcalEst,
                    spo2Red: spo2Red, spo2Ir: spo2Ir, avgSdnn: avgSdnn, energyCoverageSeconds: energyCoverageSeconds, skinTempC: skinTempC, sleepHrOnly: sleepHrOnly)
    }
}

extension DailyMetric {
    func with(light: Double, deep: Double, rem: Double, wakes: Int) -> DailyMetric {
        DailyMetric(day: day, totalSleepMin: totalSleepMin, efficiency: efficiency, deepMin: deep, remMin: rem, lightMin: light,
                    disturbances: wakes, restingHr: restingHr, avgHrv: avgHrv, recovery: recovery, strain: strain, exerciseCount: exerciseCount,
                    spo2Pct: spo2Pct, skinTempDevC: skinTempDevC, respRateBpm: respRateBpm, steps: steps, activeKcalEst: activeKcalEst,
                    spo2Red: spo2Red, spo2Ir: spo2Ir, avgSdnn: avgSdnn, energyCoverageSeconds: energyCoverageSeconds, skinTempC: skinTempC, sleepHrOnly: sleepHrOnly)
    }
}

extension WorkoutRow {
    func with(strain: Double? = nil, sport: String? = nil) -> WorkoutRow {
        WorkoutRow(startTs: startTs, endTs: endTs, sport: sport ?? self.sport, source: source, durationS: durationS, energyKcal: energyKcal, avgHr: avgHr, maxHr: maxHr,
                   strain: strain ?? self.strain, distanceM: distanceM, zonesJSON: zonesJSON, notes: notes, steps: steps)
    }
}

/// How results are shown.
public enum Scale {
    /// Strain is calculated from 0 to 100 and shown from 0 to 21.
    public static func strain(_ stored: Double) -> Double { stored / 100 * 21 }

    public enum Recovery: Sendable { case low, medium, high }
    public static func recovery(_ v: Double) -> Recovery { v >= 67 ? .high : v >= 34 ? .medium : .low }
}
