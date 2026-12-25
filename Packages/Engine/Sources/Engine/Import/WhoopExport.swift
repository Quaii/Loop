import Analytics
import Foundation
import Vault

/// The export of the WHOOP app (More, App Settings, Data Export): a zip with one table each for days, sleeps, workouts and the journal.
/// The journal is private and not read.
public struct WhoopExport: Sendable {
    public enum Trouble: Error, Equatable { case notAnExport, damaged }

    /// Results for the calendar, ready to be saved.
    public let days: [DayRecord]
    /// The same days in WHOOP's own numbers, to compare and to fit the formulas to.
    public let whoop: [WhoopDay]

    /// - Parameter url: the zip, the unpacked folder or a single table.
    public init(_ url: URL) throws {
        var files: [String: Data] = [:], folder: ObjCBool = false
        guard FileManager.default.fileExists(atPath: url.path, isDirectory: &folder) else { throw Trouble.notAnExport }
        if folder.boolValue {
            for f in (FileManager.default.enumerator(at: url, includingPropertiesForKeys: [.fileSizeKey], options: .skipsHiddenFiles)?.allObjects as? [URL]) ?? []
            where f.pathExtension.lowercased() == "csv" && ((try? f.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? .max) <= Zip.most {
                files[f.lastPathComponent.lowercased()] = try? Data(contentsOf: f)
            }
        } else if url.pathExtension.lowercased() == "csv" {
            files["table.csv"] = try Data(contentsOf: url)
        } else {
            do { files = try Zip.tables(in: url) } catch Zip.Trouble.damaged { throw Trouble.damaged } catch { throw Trouble.notAnExport }
        }
        try self.init(tables: files.sorted { $0.key < $1.key }.map(\.value))
    }

    init(tables: [Data]) throws {
        // Files are told apart by what is in them, because their names are translated.
        var cycles: [Row] = [], sleeps: [Row] = [], workouts: [Row] = []
        for t in tables {
            let (head, rows) = Table.read(t)
            if head.contains("workout_start_time") { workouts += rows } else if head.contains("nap") { sleeps += rows } else if head.contains("recovery_score_pct") || head.contains("day_strain") { cycles += rows }
        }
        guard !cycles.isEmpty else { throw Trouble.notAnExport }

        var made: [String: DayRecord] = [:], own: [String: WhoopDay] = [:], begins: [Int: String] = [:]
        for c in cycles {
            let zone = c.zone
            guard let start = c.time("cycle_start_time", zone) else { continue }
            let asleep = c.time("sleep_onset", zone), up = c.time("wake_onset", zone)
            // WHOOP's day begins with falling asleep in the evening. It belongs to the day of getting up.
            let day = Vault.key(Vault.day((up ?? c.time("cycle_end_time", zone) ?? start) + zone))
            begins[start] = day
            let efficiency = c.number("sleep_efficiency_pct"), resting = c.number("resting_heart_rate_bpm"), strain = c.number("day_strain")
            let warmth = c.number("skin_temp_celsius") ?? c.number("skin_temp_f").map { ($0 - 32) * 5 / 9 }
            let daily = DailyMetric(
                day: day, totalSleepMin: c.number("asleep_duration_min"), efficiency: efficiency.map { $0 / 100 }, deepMin: c.number("deep_sws_duration_min"),
                remMin: c.number("rem_duration_min"), lightMin: c.number("light_sleep_duration_min"), disturbances: nil, restingHr: resting.map { Int($0.rounded()) },
                avgHrv: c.number("heart_rate_variability_ms"), recovery: c.number("recovery_score_pct"), strain: strain.map { $0 / 21 * 100 }, exerciseCount: nil,
                spo2Pct: c.number("blood_oxygen_pct"), respRateBpm: c.number("respiratory_rate_rpm"), activeKcalEst: c.number("energy_burned_cal"), skinTempC: warmth)
            var r = DayRecord(day: day, origin: .whoopExport, recipe: 0, daily: daily, rest: c.number("sleep_performance_pct"), needHours: c.number("sleep_need_min").map { $0 / 60 })
            if let asleep, let up, up > asleep {
                r.night = asleep..<up
                r.sleeps = [CachedSleepSession(startTs: asleep, endTs: up, efficiency: daily.efficiency, restingHr: daily.restingHr, avgHrv: daily.avgHrv, stagesJSON: nil)]
            }
            r.consistency = c.number("sleep_consistency_pct")
            // Two cycles can end up on one day after a flight. The one with more sleep is the night.
            if let other = made[day], (other.daily.totalSleepMin ?? 0) >= (daily.totalSleepMin ?? 0) { continue }
            made[day] = r

            var w = WhoopDay(day: day)
            w.recovery = daily.recovery; w.hrv = daily.avgHrv; w.strain = strain; w.performance = r.rest; w.consistency = r.consistency; w.efficiency = efficiency
            w.asleep = daily.totalSleepMin; w.need = c.number("sleep_need_min"); w.debt = c.number("sleep_debt_min")
            own[day] = w
        }

        let nights = made.values.compactMap { r in r.night.map { ($0, r.day) } }.sorted { $0.0.lowerBound < $1.0.lowerBound }
        for s in sleeps where s.yes("nap") {
            let zone = s.zone
            guard let from = s.time("sleep_onset", zone), let to = s.time("wake_onset", zone), to > from else { continue }
            let minutes = s.number("asleep_duration_min") ?? Double(to - from) / 60
            let day = s.time("cycle_start_time", zone).flatMap { begins[$0] } ?? Vault.key(Vault.day(from + zone))
            made[day]?.sleeps.append(CachedSleepSession(startTs: from, endTs: to, efficiency: s.number("sleep_efficiency_pct").map { $0 / 100 }, restingHr: nil, avgHrv: nil, stagesJSON: nil))
            // A nap lowers what the next night needs.
            if let next = nights.first(where: { $0.0.lowerBound >= to }) { let more = (own[next.1]?.naps ?? 0) + minutes; own[next.1]?.naps = more }
        }
        for w in workouts {
            let zone = w.zone
            guard let from = w.time("workout_start_time", zone), let to = w.time("workout_end_time", zone), to > from else { continue }
            let day = w.time("cycle_start_time", zone).flatMap { begins[$0] } ?? Vault.key(Vault.day(from + zone))
            var shares = Dictionary(uniqueKeysWithValues: (1...5).compactMap { z in w.number("hr_zone_\(z)_pct").map { (String(z), $0) } })
            if !shares.isEmpty { shares["0"] = max(0, 100 - shares.values.reduce(0, +)) }
            let json = JSONEncoder(); json.outputFormatting = .sortedKeys
            made[day]?.workouts.append(WorkoutRow(
                startTs: from, endTs: to, sport: w["activity_name"] ?? "", source: "whoop", durationS: Double(to - from), energyKcal: w.number("energy_burned_cal"),
                avgHr: w.number("average_hr_bpm").map { Int($0) }, maxHr: w.number("max_hr_bpm").map { Int($0) }, strain: w.number("activity_strain").map { $0 / 21 * 100 },
                distanceM: w.number("distance_meters"), zonesJSON: shares.isEmpty ? nil : (try? json.encode(shares)).flatMap { String(data: $0, encoding: .utf8) }, notes: nil, steps: nil))
            if let top = w.number("max_hr_bpm") { let peak = max(made[day]?.peak ?? 0, top); made[day]?.peak = peak }
        }
        days = made.values.sorted { $0.day < $1.day }
        whoop = own.values.sorted { $0.day < $1.day }
    }
}

typealias Row = [String: String]

extension Row {
    /// How far the place was ahead of UTC, in seconds: "UTC+01:00", "-0530", "Z".
    var zone: Int {
        guard let s = self["cycle_timezone"], let sign = s.firstIndex(where: { "+-−".contains($0) }) else { return 0 }
        let part = s[s.index(after: sign)...].split(separator: ":"), digits = part.joined().filter(\.isNumber)
        let h = Int(part.count > 1 ? String(part[0]) : String(digits.dropLast(digits.count > 2 ? 2 : 0))) ?? 0, m = digits.count > 2 ? Int(digits.suffix(2)) ?? 0 : 0
        return h <= 14 && m < 60 ? (s[sign] == "+" ? 1 : -1) * (h * 3_600 + m * 60) : 0
    }

    /// A time in seconds since 1970, written as "2024-01-02 06:30:00" in the local time of the place.
    func time(_ key: String, _ zone: Int) -> Int? {
        guard let s = self[key] else { return nil }
        let n = s.split(whereSeparator: { !$0.isNumber }).prefix(6).compactMap { Int($0) }
        guard n.count >= 5, n[0] > 2_000, n[0] < 2_200, (1...12).contains(n[1]), (1...31).contains(n[2]), n[3] < 25, n[4] < 60,
              let day = Vault.day(key: String(format: "%04d-%02d-%02d", n[0], n[1], n[2])) else { return nil }
        let t = day * 86_400 + n[3] * 3_600 + n[4] * 60 + (n.count > 5 ? Swift.min(n[5], 59) : 0)
        return s.hasSuffix("Z") ? t : t - zone
    }

    func number(_ key: String) -> Double? {
        guard var s = self[key]?.trimmingCharacters(in: .whitespaces), !s.isEmpty else { return nil }
        // "62,5" is a decimal comma, "1,234.5" and "1.234,5" group thousands.
        if let c = s.lastIndex(of: ",") {
            if let d = s.lastIndex(of: "."), d > c { s.removeAll { $0 == "," } } else { s = s.replacingOccurrences(of: ".", with: "").replacingOccurrences(of: ",", with: ".") }
        }
        return Double(s).flatMap { $0.isFinite && abs($0) < 1e9 ? $0 : nil }
    }

    func yes(_ key: String) -> Bool { ["true", "yes", "1", "wahr", "ja", "verdadero", "vrai", "oui", "verdadeiro", "vero", "sí", "si", "sim"].contains((self[key] ?? "").trimmingCharacters(in: .whitespaces).lowercased()) }
}

enum Table {
    /// The layout has the same order in every language, so a table in an unknown one is read by position.
    static let known: [Int: [String]] = [
        26: ["cycle_start_time", "cycle_end_time", "cycle_timezone", "recovery_score_pct", "resting_heart_rate_bpm", "heart_rate_variability_ms", "skin_temp_celsius",
             "blood_oxygen_pct", "day_strain", "energy_burned_cal", "max_hr_bpm", "average_hr_bpm", "sleep_onset", "wake_onset", "sleep_performance_pct", "respiratory_rate_rpm",
             "asleep_duration_min", "in_bed_duration_min", "light_sleep_duration_min", "deep_sws_duration_min", "rem_duration_min", "awake_duration_min",
             "sleep_efficiency_pct", "sleep_consistency_pct", "sleep_need_min", "sleep_debt_min"],
    ]

    static func read(_ data: Data) -> ([String], [Row]) {
        let bare = data.starts(with: [0xEF, 0xBB, 0xBF]) ? data.dropFirst(3) : data
        guard let text = String(data: bare, encoding: .utf8) ?? String(data: bare, encoding: .isoLatin1) else { return ([], []) }
        let all = cells(text)
        guard var head = all.first?.map(name) else { return ([], []) }
        if !head.contains(where: { ["cycle_start_time", "sleep_onset"].contains($0) }), let k = known[head.count], all[0][3].contains("%") { head = k }
        return (head, all.dropFirst().filter { $0.count > 1 }.map { r in
            Row(zip(head, r).filter { !$0.0.isEmpty && !$0.1.trimmingCharacters(in: .whitespaces).isEmpty }, uniquingKeysWith: { a, _ in a })
        })
    }

    /// "Heart rate variability (ms)" becomes "heart_rate_variability_ms", and so do its translations.
    static func name(_ s: String) -> String {
        let plain = s.folding(options: .diacriticInsensitive, locale: Locale(identifier: "en_US_POSIX")).lowercased().replacingOccurrences(of: "%", with: "pct")
        let key = plain.split(whereSeparator: { !$0.isASCII || !($0.isLetter || $0.isNumber) }).joined(separator: "_")
        return Columns.foreignAliases[key] ?? key
    }

    static func cells(_ text: String) -> [[String]] {
        let first = text.prefix { !$0.isNewline }, mark: Character = first.filter { $0 == ";" }.count > first.filter { $0 == "," }.count ? ";" : ","
        var rows: [[String]] = [], row: [String] = [], cell = "", quoted = false
        var it = text.makeIterator(), next = it.next()
        while let c = next {
            next = it.next()
            if quoted {
                if c != "\"" { cell.append(c) } else if next == "\"" { cell.append(c); next = it.next() } else { quoted = false }
            } else if c == "\"" { quoted = true } else if c == mark { row.append(cell); cell = "" } else if c.isNewline {
                row.append(cell); rows.append(row); row = []; cell = ""
            } else { cell.append(c) }
        }
        if !cell.isEmpty || !row.isEmpty { row.append(cell); rows.append(row) }
        return rows
    }
}
