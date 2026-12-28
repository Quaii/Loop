import Analytics
import Foundation
import Vault

/// The apps whose files can be taken over. Which one a file comes from is read from what is in it, so nobody has to say it.
public enum FileOrigin: String, CaseIterable, Sendable {
    case loop, noop, whoop, forge, aura, zhoop, atria, edge

    /// Nil for a file of none of them.
    public static func of(_ url: URL) -> FileOrigin? {
        if BackupLock.isLocked(url) { return .loop }
        var isFolder: ObjCBool = false
        guard FileManager.default.fileExists(atPath: url.path, isDirectory: &isFolder) else { return nil }
        if isFolder.boolValue || url.pathExtension.lowercased() == "csv" { return .whoop }
        let head = EdgeCopy.head(url)
        if head.starts(with: EdgeCopy.lock) || head.starts(with: [0x1F, 0x8B]) { return .edge }
        if head == Data("SQLite format 3\0".utf8) { return (try? Database(url)).flatMap(of) }
        guard let zip = try? Zip(url) else { return nil }
        let paths = Set(zip.entries.map(\.path)), names = Set(zip.entries.map(\.name))
        if paths.contains("backup.json") { return .loop }
        if names.contains("rollups.json"), names.contains("sleeps.json") { return .atria }
        // The three forks of NOOP kept its kind of file. `NoopBackup` looks for their own tables once it is unpacked.
        if names.contains(where: { $0.hasSuffix(".sqlite") || $0.hasSuffix(".db") }) { return named(url) ?? .noop }
        if names.contains(where: { $0.hasPrefix("openstrap_") }) { return .edge }
        return names.contains { $0.hasSuffix(".csv") } ? .whoop : nil
    }

    static func of(_ db: Database) -> FileOrigin? {
        if db.has("metric_series"), db.has("day_result") { return .edge }
        guard db.has("hrSample"), db.has("dailyMetric") else { return nil }
        if db.has("trainingWorkoutNative") || db.has("coreSetting") || db.has("hevyWorkout") { return .forge }
        return db.has("foodLog") && db.has("workoutFeel") || db.has("progressPhoto") ? .aura : .noop
    }

    /// Zhoop's tables are the same as NOOP's. Only the name it gives the file tells them apart.
    static func named(_ url: URL) -> FileOrigin? {
        let n = url.lastPathComponent.lowercased()
        return n.hasPrefix("zhoop") ? .zhoop : n.hasPrefix("aura") ? .aura : nil
    }
}

/// What an app worked out and what the person entered there, without recordings.
struct Past {
    var days: [String: DayRecord] = [:], notes: [Entry] = []

    static let earliest = 1_500_000_000
    static func isPlausible(_ from: Int, _ to: Int, most: Int) -> Bool { from >= earliest && to > from && to - from < most && to < Int(Date().timeIntervalSince1970) + 86_400 }

    struct Piece: Codable { let start, end: Int, stage: String }
    /// The names of the stages as they are kept here. Time that nobody watched is left out.
    static func json(_ all: [Piece]) -> String? {
        let known = all.compactMap { p -> Piece? in
            let name = ["awake": "wake", "wake": "wake", "light": "light", "rem": "rem", "deep": "deep", "sws": "deep"][p.stage.lowercased()]
            return p.end > p.start ? name.map { Piece(start: p.start, end: p.end, stage: $0) } : nil
        }.sorted { $0.start < $1.start }
        let e = JSONEncoder(); e.outputFormatting = .sortedKeys
        return known.isEmpty ? nil : (try? e.encode(known)).flatMap { String(data: $0, encoding: .utf8) }
    }

    static func sport(_ name: String) -> String {
        let l = name.lowercased().replacingOccurrences(of: "_", with: " ").trimmingCharacters(in: .whitespaces)
        let known = ["run": "running", "running": "running", "walk": "walking", "walking": "walking", "hike": "hiking", "hiking": "hiking", "ride": "cycling", "cycling": "cycling", "strength": "strength",
                     "strength training": "strength", "weightlifting": "strength", "yoga": "yoga", "swim": "swimming", "swimming": "swimming", "rowing": "rowing", "hiit": "hiit", "pilates": "pilates",
                     "other": "", "workout": "", "auto": "", "detected": ""]
        return known[l] ?? NoopBackup.words(l)
    }

    /// Sleeps and workouts go to days that have results. A night is the longest sleep of the day of getting up.
    mutating func add(_ s: CachedSleepSession, on day: String) {
        guard days[day] != nil, days[day]?.sleeps.contains(where: { $0.startTs < s.endTs && s.startTs < $0.endTs }) == false else { return }
        days[day]?.sleeps.append(s)
        if s.endTs - s.startTs > 2 * 3_600, s.endTs - s.startTs > days[day]?.night?.count ?? 0 { days[day]?.night = s.startTs..<s.endTs }
    }
    mutating func add(_ w: WorkoutRow, on day: String) {
        guard days[day]?.workouts.contains(where: { $0.startTs < w.endTs && w.startTs < $0.endTs }) == false else { return }
        days[day]?.workouts.append(w)
    }
}

/// A copy of the database of OpenStrap Edge (`.db` or `.db.gz`). It keeps recordings for a few days only, so its results are taken.
/// Written from what is in the file. None of its code is used.
enum EdgeCopy {
    static let lock = Data("OSBK".utf8)
    static func head(_ url: URL) -> Data { (try? FileHandle(forReadingFrom: url)).flatMap { h in defer { try? h.close() }; return try? h.read(upToCount: 16) } ?? Data() }

    static func read(_ url: URL, _ offset: (Int) -> Int) throws -> Past {
        let head = head(url)
        guard !head.starts(with: lock) else { throw NoopTrouble.locked }
        var file = url
        let open = FileManager.default.temporaryDirectory.appendingPathComponent("edge-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: open) }
        if head.starts(with: [0x1F, 0x8B]) {
            do { try Zip.gunzip(url, to: open) } catch is Zip.Trouble { throw NoopTrouble.damaged }
            file = open
        }
        guard self.head(file) == Data("SQLite format 3\0".utf8) else { throw NoopTrouble.onlyTables }
        let db = try Database(file)
        guard db.has("metric_series") else { throw NoopTrouble.notABackup }

        var past = Past(), all: [String: [String: Double]] = [:]
        let latest = Int(Date().timeIntervalSince1970) + 86_400
        func number(_ day: String) -> Int? { Vault.day(key: day).flatMap { $0 * 86_400 >= Past.earliest && $0 * 86_400 < latest ? $0 : nil } }
        func moment(_ day: String, _ hour: Int) -> Int? { number(day).map { $0 * 86_400 - offset($0 * 86_400) + hour * 3_600 } }
        try db.each("SELECT date, key, value FROM metric_series WHERE value IS NOT NULL") { r in
            guard let d = r.text(0), number(d) != nil, let k = r.text(1), let v = r.number(2) else { return }
            all[d, default: [:]][k] = v
        }
        for (day, v) in all {
            func some(_ k: String, _ ok: ClosedRange<Double>) -> Double? { v[k].flatMap { ok.contains($0) ? $0 : nil } }
            let daily = DailyMetric(
                day: day, totalSleepMin: some("tst_min", 1...1_440), efficiency: some("efficiency", 0...100).map { $0 > 1.5 ? $0 / 100 : $0 }, deepMin: some("deep_min", 0...1_440), remMin: some("rem_min", 0...1_440),
                lightMin: some("light_min", 0...1_440), disturbances: nil, restingHr: some("rhr", 20...150).map { Int($0.rounded()) }, avgHrv: some("rmssd", 1...400), recovery: some("readiness", 0...100),
                strain: some("strain", 0...21).map { $0 / 21 * 100 }, exerciseCount: nil, skinTempDevC: some("skin_temp_dev_c", -10...10), respRateBpm: some("resp_rate", 4...60),
                steps: some("steps", 0...200_000).map { Int($0) }, activeKcalEst: some("calories", 0...20_000))
            let r = DayRecord(day: day, origin: .noop, recipe: 0, daily: daily)
            if r.hasScores || daily.steps != nil { past.days[day] = r }
        }
        if db.has("day_result") {
            // A day calculated by several versions has several rows. The last one counts.
            var nights: [String: [Past.Piece]] = [:]
            try db.each("SELECT day_id, json_extract(payload_json, '$.series.hypnogram') FROM day_result WHERE json_valid(payload_json) ORDER BY algo_version") { r in
                guard let day = r.text(0), let t = r.text(1), let p = try? JSONDecoder().decode([Past.Piece].self, from: Data(t.utf8)), !p.isEmpty else { return }
                nights[day] = p
            }
            for (day, p) in nights {
                guard let from = p.map(\.start).min(), let to = p.map(\.end).max(), Past.isPlausible(from, to, most: 20 * 3_600) else { continue }
                let d = past.days[day]?.daily
                past.add(CachedSleepSession(startTs: from, endTs: to, efficiency: d?.efficiency, restingHr: d?.restingHr, avgHrv: d?.avgHrv, stagesJSON: Past.json(p)), on: day)
            }
        }
        var sets: [String: [LiftSet]] = [:]
        if db.has("strength_set") {
            try db.each("SELECT session_id, exercise_key, reps, load_kg FROM strength_set ORDER BY session_id, seq") { r in
                guard let s = r.text(0), let e = r.text(1), let n = r.int(2), 1...1_000 ~= n else { return }
                sets[s, default: []].append(LiftSet(exercise: NoopBackup.exercise(NoopBackup.words(e)), reps: n, kg: min(max(r.number(3) ?? 0, 0), 1_000)))
            }
        }
        if db.has("sessions") {
            try db.each("SELECT id, start_ts, end_ts, type, calories, strain, max_hr FROM sessions WHERE end_ts IS NOT NULL AND status = 'done' ORDER BY start_ts") { r in
                guard let id = r.text(0), let from = r.int(1), let to = r.int(2), Past.isPlausible(from, to, most: 86_400), let type = r.text(3) else { return }
                let sport = Past.sport(type)
                past.add(WorkoutRow(startTs: from, endTs: to, sport: sport, source: "edge", durationS: Double(to - from), energyKcal: r.number(4), avgHr: nil, maxHr: r.int(6), strain: r.number(5).map { min(max($0, 0), 21) / 21 * 100 },
                                    distanceM: nil, zonesJSON: nil, notes: nil, steps: nil), on: Vault.key(Vault.day(from + offset(from))))
                if let own = sets[id] {
                    var s = Session(sport: "strength", start: from, end: to); s.sets = own
                    past.notes.append(Entry(.workout(s), at: from, id: NoopBackup.id("edge-lift", id), source: "edge", changed: to))
                }
            }
        }
        if db.has("journal") {
            let habits = ["late meal": "lateMeal", "screens late": "screen", "sick": "ill"]
            try db.each("SELECT date, tags_json, note FROM journal") { r in
                guard let day = r.text(0), let at = moment(day, 21) else { return }
                for t in Set(r.text(1).flatMap { try? JSONDecoder().decode([String].self, from: Data($0.utf8)) } ?? []) {
                    let l = t.lowercased(), habit = habits[l] ?? (["alcohol", "stress", "sauna", "travel"].contains(l) ? l : String(NoopBackup.words(t).prefix(60)))
                    if !habit.isEmpty { past.notes.append(Entry(.habit(habit, true), at: at, id: NoopBackup.id("edge-journal", day, habit), source: "edge", changed: at)) }
                }
                if let n = r.text(2)?.trimmingCharacters(in: .whitespacesAndNewlines), !n.isEmpty { past.notes.append(Entry(.note(n), at: at, id: NoopBackup.id("edge-note", day), source: "edge", changed: at)) }
            }
        }
        if db.has("lab_result") {
            let names = ["glucose_fasting": "glucose", "cholesterol_total": "cholesterol", "vitamin_d": "vitaminD", "vitamin_b12": "b12"]
            let known: Set = ["ferritin", "hemoglobin", "hba1c", "ldl", "hdl", "triglycerides", "tsh", "crp", "creatinine", "alt", "folate", "iron"]
            try db.each("SELECT marker, taken_on, value, unit FROM lab_result") { r in
                guard let key = r.text(0), let day = r.text(1), let at = moment(day, 12), let v = r.number(2), let unit = r.text(3) else { return }
                past.notes.append(Entry(.blood(BloodValue(marker: names[key] ?? (known.contains(key) ? key : NoopBackup.words(key)), value: v, unit: unit, low: nil, high: nil)), at: at, id: NoopBackup.id("edge-lab", key, day), source: "edge", changed: at))
            }
        }
        return past
    }
}

/// The export of Atria: a zip with its days, nights and workouts. Its pulse has no movement beside it, so days can't be calculated anew from it.
enum AtriaExport {
    private struct Day: Decodable {
        let day: Date, tzOffsetMinutes, recovery, rhr, sleepPerformance: Int?
        let lnRMSSD, sleepSeconds, sleepNeedSeconds, strain, respiratoryRate, skinTemperatureDeviationCelsius: Double?
    }
    private struct Sleep: Decodable {
        struct Part: Decodable { let start, end: Date, stage: String }
        let start, end: Date, restingHR, hrv: Int?, stageSegments: [Part]?
    }
    private struct Work: Decodable {
        struct Lift: Decodable { let exercise: String, weightKg: Double?, reps: Int? }
        struct Own: Decodable { let start, end: Date, activityType: String?, avgHR, peakHR: Int?, strengthSets: [Lift]? }
        let confirmed: Own, strengthSets: [Lift]?
    }
    /// One entry that can't be read doesn't cost the others.
    private struct Loose<T: Decodable>: Decodable { let value: T?; init(from d: Decoder) throws { value = try? T(from: d) } }

    static func read(_ url: URL, _ offset: (Int) -> Int) throws -> Past {
        let zip: Zip
        do { zip = try Zip(url) } catch { throw NoopTrouble.notABackup }
        let decoder = JSONDecoder(); decoder.dateDecodingStrategy = .iso8601
        func list<T: Decodable>(_ name: String, _ type: T.Type) throws -> [T] {
            guard let e = zip.entries.first(where: { $0.name == name }) else { return [] }
            do { return try decoder.decode([Loose<T>].self, from: zip.read(e)).compactMap(\.value) } catch { throw NoopTrouble.damaged }
        }
        func seconds(_ d: Date) -> Int { Int(max(min(d.timeIntervalSince1970, 1e11), 0)) }
        func key(_ t: Int) -> String { Vault.key(Vault.day(t + offset(t))) }
        func ok(_ v: Double?, _ range: ClosedRange<Double>) -> Double? { v.flatMap { range.contains($0) ? $0 : nil } }

        var past = Past(), minutes: [String: [String: Double]] = [:]
        let sleeps = try list("sleeps.json", Sleep.self).filter { Past.isPlausible(seconds($0.start), seconds($0.end), most: 20 * 3_600) }
        for s in sleeps { for p in s.stageSegments ?? [] { minutes[key(seconds(s.end)), default: [:]][p.stage == "sws" ? "deep" : p.stage, default: 0] += max(0, p.end.timeIntervalSince(p.start)) / 60 } }
        for d in try list("rollups.json", Day.self) {
            let t = seconds(d.day), shift = d.tzOffsetMinutes.flatMap { abs($0) <= 900 ? $0 * 60 : nil } ?? offset(t)
            guard Past.isPlausible(t, t + 1, most: 2) else { continue }
            let day = Vault.key(Vault.day(t + shift)), m = minutes[day]
            let daily = DailyMetric(
                day: day, totalSleepMin: ok(d.sleepSeconds.map { $0 / 60 }, 1...1_440), efficiency: m.flatMap { m in let all = m.values.reduce(0, +); return all > 0 ? 1 - (m["awake"] ?? 0) / all : nil },
                deepMin: m?["deep"], remMin: m?["rem"], lightMin: m?["light"], disturbances: nil, restingHr: ok(d.rhr.map(Double.init), 20...150).map { Int($0) }, avgHrv: ok(d.lnRMSSD.map { exp($0) }, 1...400),
                recovery: ok(d.recovery.map(Double.init), 0...100), strain: ok(d.strain, 0...21).map { $0 / 21 * 100 }, exerciseCount: nil, skinTempDevC: ok(d.skinTemperatureDeviationCelsius, -10...10),
                respRateBpm: ok(d.respiratoryRate, 4...60))
            let r = DayRecord(day: day, origin: .noop, recipe: 0, daily: daily, rest: ok(d.sleepPerformance.map(Double.init), 0...100), needHours: ok(d.sleepNeedSeconds.map { $0 / 3_600 }, 3...16))
            if r.hasScores { past.days[day] = r }
        }
        for s in sleeps {
            let from = seconds(s.start), to = seconds(s.end), day = key(to), parts = (s.stageSegments ?? []).map { Past.Piece(start: seconds($0.start), end: seconds($0.end), stage: $0.stage) }
            past.add(CachedSleepSession(startTs: from, endTs: to, efficiency: past.days[day]?.daily.efficiency, restingHr: s.restingHR.flatMap { $0 > 0 ? $0 : nil }, avgHrv: s.hrv.map(Double.init), stagesJSON: Past.json(parts)), on: day)
        }
        for w in try list("workouts.json", Work.self) {
            let from = seconds(w.confirmed.start), to = seconds(w.confirmed.end)
            guard Past.isPlausible(from, to, most: 86_400) else { continue }
            func beat(_ v: Int?) -> Int? { v.flatMap { $0 > 0 ? $0 : nil } }
            past.add(WorkoutRow(startTs: from, endTs: to, sport: Past.sport(w.confirmed.activityType ?? ""), source: "atria", durationS: Double(to - from), energyKcal: nil, avgHr: beat(w.confirmed.avgHR), maxHr: beat(w.confirmed.peakHR),
                                strain: nil, distanceM: nil, zonesJSON: nil, notes: nil, steps: nil), on: key(from))
            let lifts = [w.confirmed.strengthSets, w.strengthSets].compactMap { $0 }.first { !$0.isEmpty } ?? []
            let sets = lifts.compactMap { l in l.reps.flatMap { 1...1_000 ~= $0 ? LiftSet(exercise: NoopBackup.exercise(l.exercise), reps: $0, kg: min(max(l.weightKg ?? 0, 0), 1_000)) : nil } }
            if !sets.isEmpty {
                var s = Session(sport: "strength", start: from, end: to); s.sets = sets
                past.notes.append(Entry(.workout(s), at: from, id: NoopBackup.id("atria-lift", "\(from)"), source: "atria", changed: to))
            }
        }
        return past
    }
}
