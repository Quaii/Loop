import Analytics
import Foundation
import Vault
import WhoopProtocol

/// Made-up data to look around with. It lives in a folder of its own and is never mixed with a person's own.
/// The last two days come from a simulated band and go the whole way through storage and calculation. The days before are only results.
public enum Sample {
    static let band = "sample"

    public static func make(in folder: URL, now: Int = Int(Date().timeIntervalSince1970), offset: Int = TimeZone.current.secondsFromGMT()) async throws -> Health {
        try? FileManager.default.removeItem(at: folder)
        let health = try Health(folder: folder), today = Vault.day(now + offset)
        var g = Simulated.Random(11), days: [DayRecord] = []
        for d in today - 45..<today - 1 { days.append(result(d, last: today, offset: offset, &g)) }
        // A day is at least as hard as the workout in it, which the notes below tell of.
        for (back, least) in [(2, 67.0), (3, 46), (10, 44)] { if let i = days.firstIndex(where: { $0.day == Vault.key(today - back) }) { days[i].daily = days[i].daily.with(avgHrv: days[i].daily.avgHrv, recovery: days[i].daily.recovery, strain: max(days[i].daily.strain ?? 0, least)) } }
        _ = try await health.results.save(days)
        for d in today - 2...today {
            var s = Simulated.day(d, sleep: 82_800 + 300 * (d % 4)..<110_400 + 420 * (d % 5), resting: 52 + Double(d % 3), workout: d % 3 == 1 ? nil : 61_200..<64_200, extras: false, ahead: offset)
            if d == today { s = until(now, s) }
            if !s.hr.isEmpty { try await health.vault.add(s, from: band) }
        }
        for d in [today - 1, today] {
            if var r = await Scorer.score(Vault.key(d), offset: offset, band: band, family: .whoop5, person: Person(), vault: health.vault, history: days) {
                // The simulated band knows no real stages, so this night gets some that look like a person's. Its length stays as it was calculated.
                if let n = r.night, r.sleeps.count == 1, let s = r.sleeps.first, let asleep = r.daily.totalSleepMin {
                    let deep = asleep * 0.2, rem = asleep * 0.23, (json, _) = cycles(from: n.lowerBound, light: asleep - deep - rem, deep: deep, rem: rem, awake: Double(n.count) / 60 - asleep, &g)
                    r.sleeps = [CachedSleepSession(startTs: s.startTs, endTs: s.endTs, efficiency: s.efficiency, restingHr: s.restingHr, avgHrv: s.avgHrv, stagesJSON: json)]
                    r.daily = r.daily.with(light: asleep - deep - rem, deep: deep, rem: rem, wakes: 5)
                }
                days.append(r)
                _ = try await health.results.save([r])
            }
        }
        try await health.notebook.put(notes(today, now: now, offset: offset, days: days))
        var w = Wishes()
        w.goals = [.init(.sleep, 8), .init(.steps, 9_000), .init(.workouts, 3), .init(.water, 2_000)]; w.tracksCycle = true
        try await health.set(w)
        return health
    }

    /// What somebody might enter in six weeks.
    private static func notes(_ today: Int, now: Int, offset: Int, days: [DayRecord]) -> [Entry] {
        var g = Simulated.Random(5), out: [Entry] = []
        func at(_ d: Int, _ hour: Double) -> Int { d * 86_400 - offset + Int(hour * 3_600) }
        func add(_ c: Entry.Content, _ d: Int, _ hour: Double) { if at(d, hour) <= now { out.append(Entry(c, at: at(d, hour))) } }
        let recovery = Dictionary(days.compactMap { r in r.daily.recovery.map { (r.day, $0) } }, uniquingKeysWith: { $1 })
        for back in 0..<42 {
            let d = today - back, next = recovery[Vault.key(d + 1)] ?? 62, off = Double(back)
            if back % 3 == 0 { add(.weight(kg: 76.26 - (42 - off) * 0.03 + (back == 0 ? 0 : g.normal() * 0.25), fat: back % 6 == 0 ? 19.4 - (42 - off) * 0.02 : nil), d, 7.2) }
            add(.mood(min(max(Int((next / 24 + 0.4 + g.normal() * 0.5).rounded()), 1), 5)), d, 21)
            add(.habit("alcohol", next < 52 && g.unit() < 0.75), d, 21); add(.habit("lateMeal", g.unit() < 0.35), d, 21)
            add(.habit("lateCaffeine", next < 60 && g.unit() < 0.5), d, 21); add(.habit("stress", g.unit() < 0.3), d, 21)
            if back < 14 {
                add(.caffeine(mg: 95), d, 8); if back % 2 == 0 { add(.caffeine(mg: 60), d, 13.5) }
                for h in [8.0, 10.5, 13, 15.5, 18.5].prefix(back == 0 ? 5 : 4 + back % 2) { add(.water(ml: h == 13 ? 500 : 350), d, h) }
            }
            if back % 4 == 1 { add(.variability(ms: 52 + g.normal() * 6, bpm: 58 + g.normal() * 3), d, 7.5) }
            if back >= 6, (back - 6) % 28 < 5 { add(.bleeding([1, 3, 3, 2, 1][4 - (back - 6) % 28]), d, 9) }
        }
        add(.sign("cramps"), today - 10, 9)
        for (back, ferritin, vitamin) in [(38, 61.0, 34.0), (220, 38.0, 18.0)] {
            for v in [BloodValue(marker: "ferritin", value: ferritin, unit: "µg/L", low: 30, high: 300), .init(marker: "vitaminD", value: vitamin, unit: "ng/mL", low: 30, high: 100), .init(marker: "ldl", value: back == 38 ? 104 : 121, unit: "mg/dL", low: nil, high: 116), .init(marker: "hba1c", value: 5.2, unit: "%", low: 4, high: 5.6)] { add(.blood(v), today - back, 8.5) }
        }
        var run = Session(sport: "running", start: at(today - 2, 7), end: at(today - 2, 7) + 2_460)
        run.pulse = 148; run.highest = 171; run.kcal = 486; run.strain = 12.6
        // A loop through a park.
        var lat = 48.1530, lon = 11.5920, turn = 0.6
        let way = Route(points: (0...205).map { i in
            let p = Route.Point(t: run.start + i * 12, lat: lat, lon: lon, alt: 512 + 6 * sin(Double(i) / 30))
            let step = 31 + 4 * sin(Double(i) / 17); turn += 2 * .pi / 205 + 0.05 * sin(Double(i) / 6)
            lat += step * cos(turn) / 111_320; lon += step * sin(turn) / (111_320 * cos(lat * .pi / 180)); return p
        })
        run.route = way.packed; run.meters = way.meters; run.climb = way.climb
        var lift = Session(sport: "strength", start: at(today - 3, 17.5), end: at(today - 3, 17.5) + 3_300)
        lift.pulse = 118; lift.highest = 152; lift.kcal = 312; lift.strain = 8.1
        lift.sets = [("squat", 5, 80.0), ("squat", 5, 85), ("squat", 4, 90), ("benchPress", 8, 60), ("benchPress", 7, 62.5), ("row", 10, 50), ("row", 9, 55)].map { LiftSet(exercise: $0.0, reps: $0.1, kg: $0.2) }
        var before = lift; before.start -= 7 * 86_400; before.end -= 7 * 86_400; before.sets = lift.sets.map { LiftSet(exercise: $0.exercise, reps: $0.reps, kg: $0.kg - 5) }
        for s in [run, lift, before] { out.append(Entry(.workout(s), at: s.start)) }
        out.append(Entry(.heart(HeartTrace(result: "sinusRhythm", pulse: 62, samples: heartbeat(seconds: 30, bpm: 62, &g))), at: at(today - 1, 8)))
        return out
    }

    /// A made-up heartbeat, 100 values a second.
    public static func heartbeat(seconds: Int, bpm: Double) -> [Int] { var g = Simulated.Random(3); return heartbeat(seconds: seconds, bpm: bpm, &g) }
    private static func heartbeat(seconds: Int, bpm: Double, _ g: inout Simulated.Random) -> [Int] {
        // Each wave of a beat: where in it, how wide and how high.
        let waves: [(Double, Double, Double)] = [(0.16, 0.026, 90), (0.29, 0.009, -110), (0.315, 0.011, 1_050), (0.345, 0.01, -240), (0.55, 0.045, 260)]
        var beat = 0.0, length = 60 / bpm
        return (0..<seconds * 100).map { i in
            beat += 0.01
            if beat >= length { beat = 0; length = 60 / bpm * (1 + g.normal() * 0.025) }
            return Int(waves.reduce(14 * sin(Double(i) / 130)) { $0 + $1.2 * exp(-pow((beat - $1.0) / $1.1, 2) / 2) } + g.normal() * 9)
        }
    }

    private static func until(_ now: Int, _ s: Streams) -> Streams {
        var s = s
        s.hr.removeAll { $0.ts > now }; s.rr.removeAll { $0.ts > now }; s.gravity.removeAll { $0.ts > now }; s.skinTemp.removeAll { $0.ts > now }
        s.steps.removeAll { $0.ts > now }; s.sleepState.removeAll { $0.ts > now }; s.battery.removeAll { $0.ts > now }
        return s
    }

    /// Five cycles, with most deep sleep early and most dreams late, as nights go. No two are alike.
    private static func cycles(from start: Int, light: Double, deep: Double, rem: Double, awake: Double, _ g: inout Simulated.Random) -> (String?, Int) {
        var stages: [[String: Any]] = [], t = start, exact = Double(start)
        func put(_ stage: String, _ minutes: Double) { exact += minutes * 60; let end = Int(exact.rounded()); if end > t { stages.append(["start": t, "end": end, "stage": stage]) }; t = end }
        /// Shares that add up to one, each a bit off from the usual.
        func shares(_ usual: [Double]) -> [Double] { let x = usual.map { $0 * (0.55 + g.unit() * 0.9) }, all = x.reduce(0, +); return x.map { $0 / all } }
        let lights = shares([0.24, 0.17, 0.2, 0.17, 0.22]), deeps = shares([0.38, 0.3, 0.2, 0.12, 0]), rems = shares([0.08, 0.17, 0.22, 0.25, 0.28])
        for c in 0..<5 {
            let a = 0.25 + g.unit() * 0.5, share = lights[c]
            put("light", light * share * a * 0.6); put("deep", deep * deeps[c]); put("light", light * share * a * 0.4)
            if c == 1 || c == 3 { put("wake", awake * 0.3) }
            put("light", light * share * (1 - a)); put("rem", rem * rems[c]); put("wake", awake * [0.05, 0, 0.1, 0, 0.25][c])
        }
        return ((try? JSONSerialization.data(withJSONObject: stages, options: .sortedKeys)).flatMap { String(data: $0, encoding: .utf8) }, t)
    }

    private static func result(_ d: Int, last: Int, offset: Int, _ g: inout Simulated.Random) -> DayRecord {
        let key = Vault.key(d), asleep = min(max(450 + g.normal() * 42, 300), 560), deep = asleep * (0.19 + g.normal() * 0.02), rem = asleep * (0.23 + g.normal() * 0.025)
        let start = d * 86_400 - offset - 3_600 + Int(g.normal() * 1_800), awake = 18 + g.unit() * 20
        let light = asleep - deep - rem, (json, t) = cycles(from: start, light: light, deep: deep, rem: rem, awake: awake, &g)
        // Warmer in the second half of the cycle that the entries below tell of.
        let place = ((last - 10 - d) % 28 + 28) % 28, warmer = 1...14 ~= place ? 0.35 : 0.0
        let hrv = 54 + g.normal() * 5, resting = Int((48 + g.normal() * 1.6).rounded())
        let recovery = min(max(62 + (hrv - 54) * 4 - Double(resting - 48) * 4 + (asleep - 450) * 0.1 + g.normal() * 5, 8), 98)
        let daily = DailyMetric(day: key, totalSleepMin: asleep, efficiency: asleep / (asleep + awake), deepMin: deep, remMin: rem, lightMin: light, disturbances: 5,
                                restingHr: resting, avgHrv: hrv, recovery: recovery, strain: min(max(52 + g.normal() * 14, 15), 92), exerciseCount: 0,
                                respRateBpm: 14.6 + g.normal() * 0.3, steps: Int(9_500 + g.normal() * 2_200), activeKcalEst: 2_060 + g.normal() * 130, skinTempC: 34.7 + g.normal() * 0.1 + warmer)
        var r = DayRecord(day: key, origin: .band, recipe: Scorer.recipe, daily: daily,
                         sleeps: [CachedSleepSession(startTs: start, endTs: t, efficiency: daily.efficiency, restingHr: resting, avgHrv: hrv, stagesJSON: json)],
                         rest: min(98, asleep / 5), needHours: 8)
        r.night = start..<t
        // From the day itself, so that everything else in the sample stays as it was.
        r.bed = BedTimes(lay: start - (9 + d * 7 % 17) * 60, asleep: start, woke: t, up: t + (4 + d * 11 % 23) * 60)
        let average = min(max(1.05 + g.normal() * 0.25, 0.4), 2), high = Int(max(0, average - 0.6) * 90), medium = Int(average * 260)
        r.consistency = min(max(84 + g.normal() * 6, 55), 98)
        let active = Int(max(0, (daily.strain ?? 0) - 30) * 1.4)
        r.zones = [900, active / 2, active / 4, active / 8, active / 12, active / 30]
        // Few steps at night, most on the way to work, at noon and in the evening.
        let shape = [0, 0, 0, 0, 0, 0, 1, 5, 9, 4, 4, 5, 10, 7, 4, 4, 6, 11, 12, 8, 5, 3, 2, 0].map { Double($0) * (0.6 + g.unit() * 0.8) }, sum = shape.reduce(0, +)
        r.stepHours = shape.map { Int($0 / sum * Double(daily.steps ?? 0)) }
        r.stress = StressDay(levels: [], calm: 62 + g.normal(), average: average, low: 900 - high - medium, medium: medium, high: high)
        return r
    }
}
