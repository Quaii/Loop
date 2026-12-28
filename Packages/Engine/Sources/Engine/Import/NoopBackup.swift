import Analytics
import Foundation
import SQLite3
import Vault
import WhoopProtocol

/// A backup of the NOOP app, from iPhone, Mac or Android: a zip (`.noopbak`) with a database and a few settings, or the bare database.
/// It holds what the band recorded, so days are calculated anew here. NOOP's own results fill the days without recordings.
/// Read from its published source, github.com/ryanbr/noop.
public enum NoopTrouble: Error, Equatable {
    case notABackup, damaged
    /// Edge's copy with a password, and its tables for a spreadsheet, which hold too little.
    case locked, onlyTables
}

final class NoopBackup {
    typealias Trouble = NoopTrouble

    struct Band: Equatable { let id: String, family: DeviceFamily }

    /// Nothing before this can come from a band this app knows. A lost clock writes such times.
    private static let earliest = 1_500_000_000

    let bands: [Band]
    /// NOOP itself or a fork of it that kept its kind of backup.
    let origin: FileOrigin
    private(set) var settings: [String: Any] = [:]
    private let db: Database, scratch: URL
    private let latest: Int

    init(_ url: URL, now: Int = Int(Date().timeIntervalSince1970)) throws {
        latest = now + 86_400
        scratch = FileManager.default.temporaryDirectory.appendingPathComponent("noop-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: scratch, withIntermediateDirectories: true)
        do {
            var file = url
            if let zip = try? Zip(url) {
                guard let e = zip.entries.first(where: { $0.name.hasSuffix(".sqlite") || $0.name.hasSuffix(".db") }) else { throw Trouble.notABackup }
                file = scratch.appendingPathComponent("backup.sqlite")
                do { try zip.write(e, to: file) } catch is Zip.Trouble { throw Trouble.damaged }
                if let s = zip.entries.first(where: { $0.name == "settings.json" }), s.size < 1 << 20, let d = try? zip.read(s) { settings = (try? JSONSerialization.jsonObject(with: d)) as? [String: Any] ?? [:] }
            }
            let h = try FileHandle(forReadingFrom: file), head = try h.read(upToCount: 16)
            try h.close()
            guard head == Data("SQLite format 3\0".utf8) else { throw Trouble.notABackup }
            db = try Database(file)
            guard db.has("hrSample"), db.has("dailyMetric") else { throw Trouble.notABackup }
            let own = FileOrigin.of(db) ?? .noop
            origin = own == .noop ? FileOrigin.named(url) ?? .noop : own
            bands = try Self.bands(db)
        } catch {
            try? FileManager.default.removeItem(at: scratch)
            throw error
        }
    }

    deinit { try? FileManager.default.removeItem(at: scratch) }

    /// NOOP also keeps rings and watches of other makers. Their sensors have other scales, so only WHOOP bands are read.
    private static func bands(_ db: Database) throws -> [Band] {
        var known: [String: (brand: String, model: String)] = [:]
        if db.has("pairedDevice") { try db.each("SELECT id, brand, model FROM pairedDevice") { known[$0.text(0) ?? ""] = ($0.text(1) ?? "", $0.text(2) ?? "") } }
        var ids: [String] = []
        // Walks the index from id to id, instead of reading millions of rows.
        try db.each("WITH RECURSIVE d(id) AS (SELECT min(deviceId) FROM hrSample UNION ALL SELECT (SELECT min(deviceId) FROM hrSample WHERE deviceId > d.id) FROM d WHERE d.id IS NOT NULL) SELECT id FROM d WHERE id IS NOT NULL") {
            if let id = $0.text(0) { ids.append(id) }
        }
        return try ids.filter { isWhoop($0, known[$0]?.brand) }.map { id in
            let model = (known[id]?.model ?? "").lowercased()
            if model.contains("4") { return Band(id: id, family: .whoop4) }
            if model.contains("5") || model.contains("mg") { return Band(id: id, family: .whoop5) }
            // The first band of an install is only called "WHOOP". What it sent gives it away: only the newer ones count steps and name their beats so.
            var isNew = false
            if db.columns("rrInterval").contains("srcChannel") { try db.each("SELECT 1 FROM rrInterval WHERE deviceId = ? AND srcChannel IN (5, 6, 7) LIMIT 1", [.text(id)]) { _ in isNew = true } }
            for t in ["sleepStateSample", "stepSample"] where !isNew && db.has(t) { try db.each("SELECT 1 FROM \(t) WHERE deviceId = ? LIMIT 1", [.text(id)]) { _ in isNew = true } }
            return Band(id: id, family: isNew ? .whoop5 : .whoop4)
        }
    }

    private static func isWhoop(_ id: String, _ brand: String?) -> Bool {
        if let brand, !brand.isEmpty { return brand.lowercased() == "whoop" }
        return id == "my-whoop" || id.hasPrefix("whoop-") || id.hasPrefix("whoop:")
    }

    // MARK: Recordings

    /// The days, counted in UTC, on which a band recorded a pulse.
    func days(of band: Band) throws -> [Int] {
        var out: [Int] = [], next: Int? = Self.earliest
        while let from = next {
            next = nil
            try db.each("SELECT min(ts) FROM hrSample WHERE deviceId = ? AND ts >= ? AND ts < ?", [.text(band.id), .int(from), .int(latest)]) { r in
                if let t = r.int(0) { out.append(Vault.day(t)); next = (Vault.day(t) + 1) * 86_400 }
            }
        }
        return out
    }

    func recordings(of band: Band, on day: Int) throws -> Streams {
        var s = Streams()
        func read(_ table: String, _ columns: [String], _ rest: String = "ORDER BY ts", _ row: (Database.Row, Int) -> Void) throws {
            guard db.has(table) else { return }
            // Backups of older versions have fewer columns. Those read as empty.
            let there = db.columns(table), list = columns.map { there.contains($0) ? $0 : "NULL" }.joined(separator: ", ")
            try db.each("SELECT ts, \(list) FROM \(table) WHERE deviceId = ? AND ts >= ? AND ts < ? \(rest)", [.text(band.id), .int(day * 86_400), .int(day * 86_400 + 86_400)]) { r in if let t = r.int(0) { row(r, t) } }
        }
        try read("hrSample", ["bpm"]) { r, t in if let b = r.int(1), (0...250).contains(b) { s.hr.append(HRSample(ts: t, bpm: b)) } }
        // `ord` is the order in which the band sent the beats of a second.
        let hasOrder = db.columns("rrInterval").contains("ord")
        var stored = IndexSet()   // The beats that come from the band's memory, not from the live heart rate.
        try read("rrInterval", ["rrMs", "srcChannel", "tsSuspect", "transport"], hasOrder ? "ORDER BY ts, ord, rowid" : "ORDER BY ts, rowid") { r, t in
            guard let ms = r.int(1), (200...3_000).contains(ms), r.int(3) != 1 else { return }
            let channel = r.int(2).flatMap(RRSourceChannel.init(rawValue:))
            // Before NOOP named its sources, the beats of a WHOOP 5 were kept in two units, with nothing to tell them apart.
            if band.family == .whoop5, channel?.isWhoop5Transport != true { return }
            if r.int(2) == 8 || r.int(2) == nil && [nil, 2].contains(r.int(4)) { stored.insert(s.rr.count) }
            s.rr.append(RRInterval(ts: t, rrMs: ms, srcChannel: channel))
        }
        try read("gravitySample", ["x", "y", "z", "dynAccel"]) { r, t in if let x = r.number(1), let y = r.number(2), let z = r.number(3) { s.gravity.append(GravitySample(ts: t, x: x, y: y, z: z, dynAccel: r.number(4))) } }
        try read("skinTempSample", ["raw", "aux1Raw", "aux2Raw"]) { r, t in if let v = r.int(1) { s.skinTemp.append(SkinTempSample(ts: t, raw: v, aux1Raw: r.int(2), aux2Raw: r.int(3))) } }
        try read("spo2Sample", ["red", "ir"]) { r, t in if let a = r.int(1), let b = r.int(2) { s.spo2.append(SpO2Sample(ts: t, red: a, ir: b)) } }
        try read("respSample", ["raw"]) { r, t in if let v = r.int(1) { s.resp.append(RespSample(ts: t, raw: v)) } }
        try read("stepSample", ["counter", "activityClass"]) { r, t in if let v = r.int(1) { s.steps.append(StepSample(ts: t, counter: v, activityClass: r.int(2))) } }
        try read("sleepStateSample", ["state", "rawByte"]) { r, t in if let v = r.int(1) { s.sleepState.append(SleepStateSample(ts: t, state: v, rawByte: r.int(2))) } }
        try read("battery", ["soc", "mv", "charging"]) { r, t in s.battery.append(BatterySample(ts: t, soc: r.number(1), mv: r.int(2), charging: r.int(3).map { $0 != 0 })) }
        if band.family == .whoop4 { Self.leaveOutStandIns(&s, stored: stored) }
        // Of the events only these matter for a day: when the band was taken off and put on.
        try read("event", ["kind"], "AND kind LIKE 'WRIST_O%' ORDER BY ts") { r, t in if let k = r.text(1) { s.events.append(WhoopEvent(ts: t, kind: k, payload: [:])) } }
        return s
    }

    /// Where a WHOOP 4.0 has no beat to report it writes exactly 333, 500 or 2400 ms (`Whoop4RRStandIn`). NOOP keeps those as beats, which spoils the HRV.
    /// The bit that marks them isn't in a backup, so as in NOOP Forge's `Whoop4RRStandInRepair` the heart rate of the same second has to speak clearly against
    /// the value, and the value has to pile up, which real beats don't do: they spread over the milliseconds around it.
    static func leaveOutStandIns(_ s: inout Streams, stored: IndexSet) {
        let pulse = Dictionary(s.hr.map { ($0.ts, $0.bpm) }) { a, _ in a }, records = Set(s.resp.map(\.ts))
        var gone = IndexSet()
        for value in Whoop4RRStandIn.valuesMs {
            func speaksAgainst(_ bpm: Int) -> Bool { value == 333 ? bpm < 150 : value == 500 ? bpm < 100 : bpm > 30 }
            let near = stored.filter { i in
                let r = s.rr[i]
                return abs(r.rrMs - value) <= 20 && records.contains(r.ts) && pulse[r.ts].map { $0 > 0 && speaksAgainst($0) } == true
            }
            let counts = Dictionary(grouping: near) { s.rr[$0].rrMs }.mapValues(\.count), here = counts[value] ?? 0
            guard here >= 20, here >= 10 * (counts.filter { $0.key != value }.values.max() ?? 0) else { continue }
            for i in near where s.rr[i].rrMs == value { gone.insert(i) }
        }
        if !gone.isEmpty { s.rr = s.rr.enumerated().filter { !gone.contains($0.offset) }.map(\.element) }
    }

    // MARK: Results

    /// NOOP keeps the numbers of an imported WHOOP export under the band's own id and its own under the same id with "-noop" behind it.
    /// Where both exist, WHOOP's come first, as in NOOP.
    private func rank(_ id: String) -> Int? {
        let isOwn = id.hasSuffix("-noop"), bare = isOwn ? String(id.dropLast(5)) : id
        guard bands.contains(where: { $0.id == bare }) || Self.isWhoop(bare, nil) else { return nil }
        return isOwn ? 1 : 0
    }

    /// - Parameter offset: how far the person's place is ahead of UTC at a time.
    func results(_ offset: (Int) -> Int) throws -> [DayRecord] {
        typealias Values = [String: Double]
        let names = ["totalSleepMin", "efficiency", "deepMin", "remMin", "lightMin", "disturbances", "restingHr", "avgHrv", "recovery", "strain", "exerciseCount", "spo2Pct", "skinTempDevC", "respRateBpm", "steps", "activeKcalEst", "skinTempC"]
        let there = db.columns("dailyMetric")
        var days: [String: [Int: Values]] = [:]
        try db.each("SELECT deviceId, day, \(names.map { there.contains($0) ? $0 : "NULL" }.joined(separator: ", ")) FROM dailyMetric") { r in
            guard let id = r.text(0), let rank = rank(id), let day = r.text(1), let n = Vault.day(key: day), n * 86_400 >= Self.earliest, n * 86_400 < latest else { return }
            for (i, name) in names.enumerated() { if let v = r.number(i + 2) { days[Vault.key(n), default: [:]][rank, default: [:]][name] = v } }
        }
        if db.has("metricSeries") {
            try db.each("SELECT deviceId, day, key, value FROM metricSeries WHERE key IN ('sleep_performance', 'rest', 'sleep_need_min', 'sleep_consistency')") { r in
                guard let id = r.text(0), let rank = rank(id), let day = r.text(1), days[day] != nil, let key = r.text(2), let v = r.number(3) else { return }
                days[day]?[rank, default: [:]][key == "rest" ? "sleep_performance" : key] = v
            }
        }
        var out: [String: DayRecord] = [:]
        for (day, by) in days {
            let v = (by[0] ?? [:]).merging(by[1] ?? [:]) { first, _ in first }
            func whole(_ k: String) -> Int? { v[k].map { Int($0.rounded()) } }
            // Older versions saved some shares as percent.
            let efficiency = v["efficiency"].map { $0 > 1.5 ? $0 / 100 : $0 }
            var r = DayRecord(day: day, origin: .noop, recipe: 0, daily: DailyMetric(
                day: day, totalSleepMin: v["totalSleepMin"], efficiency: efficiency, deepMin: v["deepMin"], remMin: v["remMin"], lightMin: v["lightMin"], disturbances: whole("disturbances"),
                restingHr: whole("restingHr"), avgHrv: v["avgHrv"], recovery: v["recovery"], strain: v["strain"], exerciseCount: whole("exerciseCount"), spo2Pct: v["spo2Pct"], skinTempDevC: v["skinTempDevC"],
                respRateBpm: v["respRateBpm"], steps: whole("steps"), activeKcalEst: v["activeKcalEst"], skinTempC: v["skinTempC"]), rest: v["sleep_performance"], needHours: v["sleep_need_min"].map { $0 / 60 })
            r.consistency = v["sleep_consistency"]
            out[day] = r
        }

        // A night belongs to the day of getting up.
        for s in try sleeps() {
            let day = Vault.key(Vault.day(s.endTs + offset(s.endTs)))
            guard out[day]?.sleeps.contains(where: { $0.effectiveStartTs < s.endTs && s.effectiveStartTs < $0.endTs }) == false else { continue }
            out[day]?.sleeps.append(s)
        }
        for w in try workouts() {
            let day = Vault.key(Vault.day(w.startTs + offset(w.startTs)))
            guard out[day]?.workouts.contains(where: { $0.startTs < w.endTs && w.startTs < $0.endTs }) == false else { continue }
            out[day]?.workouts.append(w)
        }
        return out.values.map { r in
            var r = r
            r.sleeps.sort { $0.startTs < $1.startTs }; r.workouts.sort { $0.startTs < $1.startTs }
            if let main = r.sleeps.max(by: { $0.endTs - $0.effectiveStartTs < $1.endTs - $1.effectiveStartTs }), main.endTs - main.effectiveStartTs > 2 * 3_600 { r.night = main.effectiveStartTs..<main.endTs }
            return r
        }.sorted { $0.day < $1.day }
    }

    private func isPlausible(_ from: Int, _ to: Int, most: Int) -> Bool { from >= Self.earliest && to < latest && to > from && to - from < most }

    private func sleeps() throws -> [CachedSleepSession] {
        guard db.has("sleepSession") else { return [] }
        let there = db.columns("sleepSession"), more = ["startTsAdjusted", "userEdited"].map { there.contains($0) ? $0 : "NULL" }.joined(separator: ", ")
        var out: [(Int, CachedSleepSession)] = []
        try db.each("SELECT deviceId, startTs, endTs, efficiency, restingHr, avgHrv, stagesJSON, \(more) FROM sleepSession ORDER BY startTs") { r in
            guard let id = r.text(0), let rank = rank(id), let from = r.int(1), let to = r.int(2), isPlausible(r.int(7) ?? from, to, most: 20 * 3_600) else { return }
            out.append((rank, CachedSleepSession(startTs: from, endTs: to, efficiency: r.number(3).map { $0 > 1.5 ? $0 / 100 : $0 }, restingHr: r.int(4), avgHrv: r.number(5), stagesJSON: r.text(6),
                                                 userEdited: r.int(8) == 1, startTsAdjusted: r.int(7))))
        }
        return out.enumerated().sorted { ($0.element.0, $0.offset) < ($1.element.0, $1.offset) }.map(\.element.1)
    }

    private func workouts() throws -> [WorkoutRow] {
        guard db.has("workout") else { return [] }
        var out: [(Int, WorkoutRow)] = []
        try db.each("SELECT deviceId, startTs, endTs, sport, source, durationS, energyKcal, avgHr, maxHr, strain, distanceM, zonesJSON FROM workout ORDER BY startTs") { r in
            guard let id = r.text(0), let rank = rank(id), let from = r.int(1), let to = r.int(2), isPlausible(from, to, most: 86_400), let sport = r.text(3), let source = r.text(4) else { return }
            // What the person entered comes before what was found.
            out.append((source == "manual" ? -1 : rank, WorkoutRow(
                startTs: from, endTs: to, sport: sport == "detected" ? "" : sport, source: source, durationS: r.number(5) ?? Double(to - from), energyKcal: r.number(6), avgHr: r.int(7), maxHr: r.int(8),
                strain: r.number(9), distanceM: r.number(10), zonesJSON: r.text(11), notes: nil, steps: nil)))
        }
        return out.enumerated().sorted { ($0.element.0, $0.offset) < ($1.element.0, $1.offset) }.map(\.element.1)
    }

    /// What the person changed or entered by hand, as changes to the days calculated here.
    func corrections(_ offset: (Int) -> Int) throws -> [String: Correction] {
        var out: [String: Correction] = [:]
        for s in try sleeps() where s.userEdited && s.endTs - s.effectiveStartTs > 2 * 3_600 {
            let day = Vault.key(Vault.day(s.endTs + offset(s.endTs))), span = s.effectiveStartTs..<s.endTs
            if (out[day]?.night?.count ?? 0) < span.count { out[day, default: Correction()].night = span }
        }
        for w in try workouts() where w.source == "manual" {
            let day = Vault.key(Vault.day(w.startTs + offset(w.startTs))), span = w.startTs..<w.endTs
            out[day, default: Correction()].added.append(.init(time: span))
            if !w.sport.isEmpty { out[day]?.names.append(.init(time: span, name: w.sport)) }
        }
        for s in try lifts() {
            let day = Vault.key(Vault.day(s.start + offset(s.start))), span = s.start..<s.end
            guard out[day]?.added.contains(where: { $0.time.overlaps(span) }) != true else { continue }
            out[day, default: Correction()].added.append(.init(time: span)); out[day]?.names.append(.init(time: span, name: s.sport))
        }
        return out
    }

    /// The journal, the sets with weights and the values from blood tests. Each gets an id made from what it is, so reading the backup twice doesn't double it.
    func notes(_ offset: (Int) -> Int) throws -> [Entry] {
        func day(_ key: String, hour: Int) -> Int? { Vault.day(key: key).flatMap { d in d * 86_400 >= Self.earliest && d * 86_400 < latest ? d * 86_400 - offset(d * 86_400) + hour * 3_600 : nil } }
        var out: [Entry] = []
        if db.has("journal") {
            var said: [String: (rank: Int, entry: Entry)] = [:]
            try db.each("SELECT deviceId, day, question, answeredYes, notes FROM journal") { r in
                // NOOP writes an answer down on the morning after, next to the recovery it goes with. Here it belongs to the day it is about.
                guard let id = r.text(0), let key = r.text(1), let q = r.text(2), let yes = r.int(3), let at = day(key, hour: 21 - 24) else { return }
                let habit = Self.habit(q), rank = rank(id) ?? 2
                guard !habit.isEmpty else { return }
                if said[key + habit].map({ $0.rank > rank }) ?? true { said[key + habit] = (rank, Entry(.habit(habit, yes != 0), at: at, id: Self.id("journal", key, habit), source: "noop", changed: at)) }
                if let n = r.text(4)?.trimmingCharacters(in: .whitespacesAndNewlines), !n.isEmpty { out.append(Entry(.note(n), at: at, id: Self.id("note", key, habit), source: "noop", changed: at)) }
            }
            out += said.values.map(\.entry)
        }
        for s in try lifts() { out.append(Entry(.workout(s), at: s.start, id: Self.id("lift", "\(s.start)", s.sport), source: "noop", changed: s.end)) }
        if db.has("labMarker") {
            try db.each("SELECT id, markerKey, category, takenAt, value, unit, referenceText FROM labMarker WHERE value IS NOT NULL") { r in
                guard let id = r.text(0), let key = r.text(1), r.text(2) == "bloodPanel", let at = r.int(3), at >= Self.earliest, at < latest, let v = r.number(4), let unit = r.text(5) else { return }
                let (low, high) = Self.range(r.text(6) ?? "")
                out.append(Entry(.blood(BloodValue(marker: Self.markers[key] ?? Self.words(key.hasPrefix("custom_") ? String(key.dropFirst(7)) : key), value: v, unit: unit, low: low, high: high)), at: at, id: Self.id("lab", id, key), source: "noop", changed: at))
            }
        }
        return Array(Dictionary(out.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a }).values).sorted { $0.at < $1.at }
    }

    func hasNotes(_ offset: (Int) -> Int) -> Bool { !((try? notes(offset)) ?? []).isEmpty }

    /// The sessions with their sets. Warming up doesn't count.
    private func lifts() throws -> [Session] {
        guard db.has("liftSession"), db.has("liftSet") else { return [] }
        var sets: [String: [LiftSet]] = [:], out: [Session] = []
        try db.each("SELECT sessionId, exercise, reps, weightKg FROM liftSet WHERE isWarmup = 0 ORDER BY sessionId, ord, setIndex") { r in
            guard let s = r.text(0), let e = r.text(1), let reps = r.int(2), 1...1_000 ~= reps else { return }
            sets[s, default: []].append(LiftSet(exercise: Self.exercise(e), reps: reps, kg: min(max(r.number(3) ?? 0, 0), 1_000)))
        }
        try db.each("SELECT id, startTs, endTs FROM liftSession WHERE endTs IS NOT NULL ORDER BY startTs") { r in
            guard let id = r.text(0), let from = r.int(1), let to = r.int(2), isPlausible(from, to, most: 86_400), let all = sets[id], !out.contains(where: { $0.start == from }) else { return }
            var s = Session(sport: "strength", start: from, end: to); s.sets = all
            out.append(s)
        }
        return out
    }

    static func id(_ parts: String...) -> UUID {
        var b = Array(fingerprint(Data(parts.joined(separator: "\u{1}").utf8)).prefix(16))
        b[6] = b[6] & 0x0F | 0x50; b[8] = b[8] & 0x3F | 0x80
        return UUID(uuid: (b[0], b[1], b[2], b[3], b[4], b[5], b[6], b[7], b[8], b[9], b[10], b[11], b[12], b[13], b[14], b[15]))
    }

    /// NOOP's own questions are habits here too. Any other keeps its words, without the "Did you".
    static func habit(_ question: String) -> String {
        let q = question.split(whereSeparator: \.isWhitespace).joined(separator: " "), l = q.lowercased()
        if let known = habits.first(where: { l == $0.0 }) { return known.1 }
        var w = q
        for start in ["did you have ", "did you use ", "did you ", "have you "] where l.hasPrefix(start) { w = String(q.dropFirst(start.count)); break }
        while w.hasSuffix("?") { w.removeLast() }
        return w.prefix(1).uppercased() + w.dropFirst().prefix(59)
    }
    private static let habits = [("did you drink any alcohol?", "alcohol"), ("have any alcoholic drinks?", "alcohol"), ("did you have caffeine late in the day?", "lateCaffeine"), ("did you view a screen in bed?", "screen"), ("did you eat close to bedtime?", "lateMeal"),
                                 ("did you feel stressed?", "stress"), ("did you use a sauna?", "sauna"), ("did you feel sick or ill?", "ill"), ("did you take magnesium?", "magnesium"), ("did you read before bed?", "reading")]
    private static let markers = ["total_cholesterol": "cholesterol", "ldl": "ldl", "hdl": "hdl", "triglycerides": "triglycerides", "fasting_glucose": "glucose", "hba1c": "hba1c", "ferritin": "ferritin", "iron": "iron", "haemoglobin": "hemoglobin", "vitamin_d": "vitaminD",
                                  "vitamin_b12": "b12", "folate": "folate", "tsh": "tsh", "crp": "crp", "creatinine": "creatinine", "alt": "alt"]
    private static let exercises = ["squat": "squat", "back squat": "squat", "front squat": "frontSquat", "deadlift": "deadlift", "romanian deadlift": "romanianDeadlift", "bench press": "benchPress", "incline bench press": "inclineBench", "overhead press": "overheadPress", "shoulder press": "overheadPress",
                                    "bent over row": "row", "barbell row": "row", "pull up": "pullUp", "lat pulldown": "latPulldown", "dip": "dip", "push up": "pushUp", "bicep curl": "curl", "biceps curl": "curl", "hammer curl": "hammerCurl", "triceps extension": "tricepsExtension", "lateral raise": "lateralRaise", "face pull": "facePull",
                                    "leg press": "legPress", "lunge": "lunge", "leg curl": "legCurl", "leg extension": "legExtension", "calf raise": "calfRaise", "hip thrust": "hipThrust", "plank": "plank"]
    static func exercise(_ name: String) -> String {
        let l = name.lowercased().replacingOccurrences(of: "-", with: " ").replacingOccurrences(of: " (barbell)", with: "").trimmingCharacters(in: .whitespaces)
        return exercises[l] ?? (l.hasSuffix("s") ? exercises[String(l.dropLast())] : nil) ?? String(name.prefix(60))
    }
    static func words(_ key: String) -> String { let w = key.replacingOccurrences(of: "_", with: " "); return w.prefix(1).uppercased() + w.dropFirst() }
    /// "30 - 400", "< 5" or "> 40", as people copy it from the report.
    static func range(_ text: String) -> (Double?, Double?) {
        let t = text.replacingOccurrences(of: ",", with: "."), n = t.split { !($0.isNumber || $0 == ".") }.compactMap { Double($0) }
        if n.count == 2, n[0] < n[1] { return (n[0], n[1]) }
        if n.count == 1 { if t.contains("<") || t.contains("≤") { return (nil, n[0]) }; if t.contains(">") || t.contains("≥") { return (n[0], nil) } }
        return (nil, nil)
    }

    /// Weight, height, age and the like, if they were set there.
    func person(_ now: Person, year: Int) -> Person {
        var p = now
        func number(_ k: String, _ ok: ClosedRange<Double>) -> Double? { (settings["profile." + k] as? NSNumber)?.doubleValue.clamped(to: ok) }
        if let v = number("weightKg", 25...300) { p.weightKg = v }
        if let v = number("heightCm", 100...230) { p.heightCm = v }
        if let v = number("age", 10...110) { p.birthYear = year - Int(v) }
        if let v = number("hrMax", 120...230) { p.maxHeartRate = v }
        if let s = (settings["profile.sex"] as? String)?.lowercased(), ["male", "female", "nonbinary"].contains(s) { p.sex = s }
        return p
    }
}

private extension Double {
    func clamped(to r: ClosedRange<Double>) -> Double? { r.contains(self) ? self : nil }
}

/// Just enough of SQLite to read a file that nobody else has open.
final class Database {
    enum Value { case int(Int), text(String) }

    struct Row {
        let statement: OpaquePointer
        private func isEmpty(_ i: Int) -> Bool { sqlite3_column_type(statement, Int32(i)) == SQLITE_NULL }
        func int(_ i: Int) -> Int? { isEmpty(i) ? nil : Int(sqlite3_column_int64(statement, Int32(i))) }
        func number(_ i: Int) -> Double? { isEmpty(i) ? nil : sqlite3_column_double(statement, Int32(i)).finite }
        func text(_ i: Int) -> String? { sqlite3_column_text(statement, Int32(i)).map { String(cString: $0) } }
    }

    private var db: OpaquePointer?
    private var tables: [String: Set<String>] = [:]

    init(_ url: URL) throws {
        // "immutable": there is no second file beside a backup, and none may be made.
        var c = URLComponents(url: url, resolvingAgainstBaseURL: false)
        c?.queryItems = [URLQueryItem(name: "immutable", value: "1")]
        guard let name = c?.string, sqlite3_open_v2(name, &db, SQLITE_OPEN_READONLY | SQLITE_OPEN_URI, nil) == SQLITE_OK else { sqlite3_close(db); db = nil; throw NoopBackup.Trouble.damaged }
        // The file comes from outside, so views and the like in it may not call anything.
        sqlite3_exec(db, "PRAGMA trusted_schema = OFF", nil, nil, nil)
        var names: [String] = []
        try each("SELECT name FROM sqlite_master WHERE type = 'table'") { if let n = $0.text(0), n.allSatisfy({ $0.isASCII && ($0.isLetter || $0.isNumber || $0 == "_") }) { names.append(n) } }
        for n in names { var all: Set<String> = []; try each("PRAGMA table_info(\(n))") { if let c = $0.text(1) { all.insert(c) } }; tables[n] = all }
    }

    deinit { sqlite3_close(db) }

    func has(_ table: String) -> Bool { tables[table] != nil }
    func columns(_ table: String) -> Set<String> { tables[table] ?? [] }

    func each(_ sql: String, _ values: [Value] = [], _ row: (Row) -> Void) throws {
        var s: OpaquePointer?
        guard sqlite3_prepare_v2(db, sql, -1, &s, nil) == SQLITE_OK, let s else { throw NoopBackup.Trouble.damaged }
        defer { sqlite3_finalize(s) }
        for (i, v) in values.enumerated() {
            switch v {
            case .int(let n): sqlite3_bind_int64(s, Int32(i + 1), Int64(n))
            case .text(let t): sqlite3_bind_text(s, Int32(i + 1), t, -1, unsafeBitCast(-1, to: sqlite3_destructor_type.self))
            }
        }
        while true {
            switch sqlite3_step(s) {
            case SQLITE_ROW: row(Row(statement: s))
            case SQLITE_DONE: return
            default: throw NoopBackup.Trouble.damaged
            }
        }
    }
}

private extension Double { var finite: Double? { isFinite ? self : nil } }
