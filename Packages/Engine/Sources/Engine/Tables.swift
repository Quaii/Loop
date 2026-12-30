import Analytics
import Foundation
import Vault

/// Days, sleeps, workouts and the journal as four tables, for Excel, Numbers or another app. They have the names and columns of WHOOP's own export,
/// so whatever reads that can read these. What Loop doesn't know stays empty.
public struct Tables: Sendable {
    public let files: [(name: String, text: String)]

    public static func name(_ now: Date = Date()) -> String { "Loop tables \(Vault.key(Vault.day(Int(now.timeIntervalSince1970) + Health.offset(Int(now.timeIntervalSince1970))))).zip" }

    public func write(to url: URL, now: Date = Date()) throws {
        let zip = try ZipMaker(url, now: now)
        for f in files { try zip.add(f.name, Data(f.text.utf8)) }
        try zip.close()
    }

    /// - Parameters:
    ///   - workouts: by day. More than the days have when some were only recorded in the app.
    ///   - offset: how far the clock on the wall was ahead of UTC at a time.
    public init(_ days: [DayRecord], workouts: [String: [WorkoutRow]], entries: [Entry], offset: (Int) -> Int = Health.offset) {
        var cycles: [[String]] = [], sleeps: [[String]] = [], trainings: [[String]] = [], journal: [[String]] = []
        let known = Dictionary(days.map { ($0.day, $0) }, uniquingKeysWith: { $1 })
        let answers = Dictionary(grouping: entries.compactMap { e -> (day: String, habit: String, yes: Bool, at: Int, note: String)? in
            let day = Vault.key(Vault.day(e.at + offset(e.at)))
            switch e.content {
            case .habit(let h, let yes): return (day, h, yes, e.at, "")
            case .amount(let h, let n): return (day, h, n > 0, e.at, Self.n(n, n == n.rounded() ? 0 : 1))
            default: return nil
            }
        }, by: \.day)

        for day in Set(known.keys).union(workouts.keys).union(answers.keys).sorted() {
            guard let number = Vault.day(key: day) else { continue }
            let r = known[day], noon = number * 86_400 + 43_200, zone = r?.night.map { offset($0.upperBound) } ?? offset(noon - offset(noon))
            func time(_ t: Int) -> String { let l = t + zone, s = l - Vault.day(l) * 86_400; return Vault.key(Vault.day(l)) + String(format: " %02d:%02d:%02d", s / 3_600, s / 60 % 60, s % 60) }
            // WHOOP's day begins with falling asleep. A day without a night begins at midnight.
            let start = time(r?.night?.lowerBound ?? number * 86_400 - zone)
            let end = r?.night == nil ? "" : known[Vault.key(number + 1)]?.night.map { time($0.lowerBound) } ?? ""
            let place = String(format: "UTC%@%02d:%02d", zone < 0 ? "-" : "+", abs(zone) / 3_600, abs(zone) / 60 % 60)

            let d = r?.daily, asleep = d?.totalSleepMin, bed = r?.night.map { Double($0.count) / 60 }
            let night = [Self.n(asleep), Self.n(bed), Self.n(d?.lightMin), Self.n(d?.deepMin), Self.n(d?.remMin), Self.n(bed.flatMap { b in asleep.map { max(0, b - $0) } })]
            let quality = [Self.n(d?.efficiency.map { $0 * 100 }, 1), Self.n(r?.consistency), Self.n(r?.needHours.map { $0 * 60 }), ""]
            if let r, let d {
                cycles.append([start, end, place, Self.n(d.recovery), Self.n(d.restingHr.map(Double.init)), Self.n(d.avgHrv, 1), Self.n(d.skinTempC, 1), Self.n(d.spo2Pct, 1), Self.n(d.strain.map(Scale.strain), 1),
                               Self.n(d.activeKcalEst), "", "", r.night.map { time($0.lowerBound) } ?? "", r.night.map { time($0.upperBound) } ?? "", Self.n(r.rest), Self.n(d.respRateBpm, 1)] + night + quality)
                if let n = r.night { sleeps.append([start, time(n.lowerBound), time(n.upperBound), place, "false", Self.n(r.rest), Self.n(d.respRateBpm, 1)] + night + quality) }
                for s in r.sleeps where s.endTs > s.effectiveStartTs && !(r.night.map { $0.overlaps(s.effectiveStartTs..<s.endTs) } ?? false) {
                    let length = Double(s.endTs - s.effectiveStartTs) / 60, slept = s.efficiency.map { $0 * length }
                    sleeps.append([start, time(s.effectiveStartTs), time(s.endTs), place, "true", "", "", Self.n(slept), Self.n(length), "", "", "", Self.n(slept.map { length - $0 }), Self.n(s.efficiency.map { $0 * 100 }, 1), "", "", ""])
                }
            }
            for w in workouts[day] ?? r?.workouts ?? [] {
                let zones = w.zonesJSON.flatMap { try? JSONDecoder().decode([String: Double].self, from: Data($0.utf8)) } ?? [:]
                trainings.append([start, time(w.startTs), time(w.endTs), place, Self.activity(w.sport), Self.n(w.strain.map(Scale.strain), 1), Self.n(w.energyKcal), Self.n(w.maxHr.map(Double.init)), Self.n(w.avgHr.map(Double.init))]
                    + (1...5).map { Self.n(zones[String($0)], 1) } + [Self.n(w.distanceM)])
            }
            // The last word on a question counts.
            let said = Dictionary((answers[day] ?? []).sorted { $0.at < $1.at }.map { ($0.habit, ($0.yes, $0.note)) }, uniquingKeysWith: { $1 })
            for (h, a) in said.sorted(by: { $0.key < $1.key }) { journal.append([start, place, HabitBook.question(h), a.0 ? "true" : "false", a.1]) }
        }
        let stages = "Asleep duration (min),In bed duration (min),Light sleep duration (min),Deep (SWS) duration (min),REM duration (min),Awake duration (min),Sleep efficiency %,Sleep consistency %,Sleep need (min),Sleep debt (min)"
        files = [
            ("physiological_cycles.csv", Self.table("Cycle start time,Cycle end time,Cycle timezone,Recovery score %,Resting heart rate (bpm),Heart rate variability (ms),Skin temp (celsius),Blood oxygen %,Day Strain,Energy burned (cal),Max HR (bpm),Average HR (bpm),Sleep onset,Wake onset,Sleep performance %,Respiratory rate (rpm)," + stages, cycles)),
            ("sleeps.csv", Self.table("Cycle start time,Sleep onset,Wake onset,Cycle timezone,Nap,Sleep performance %,Respiratory rate (rpm)," + stages, sleeps)),
            ("workouts.csv", Self.table("Cycle start time,Workout start time,Workout end time,Cycle timezone,Activity name,Activity Strain,Energy burned (cal),Max HR (bpm),Average HR (bpm),HR Zone 1 %,HR Zone 2 %,HR Zone 3 %,HR Zone 4 %,HR Zone 5 %,Distance (meters)", trainings)),
            ("journal_entries.csv", Self.table("Cycle start time,Cycle timezone,Question text,Answered yes/no,Notes", journal)),
        ]
    }

    /// With a mark at the beginning, as WHOOP has it: without it Excel takes "é" for two letters.
    private static func table(_ head: String, _ rows: [[String]]) -> String { "\u{FEFF}" + ([head] + rows.map { $0.map(cell).joined(separator: ",") }).joined(separator: "\r\n") + "\r\n" }

    private static func cell(_ s: String) -> String {
        // A spreadsheet would work out what begins like this instead of showing it. Numbers of Loop never do.
        let s = s.first.map { "=@+-\t".contains($0) } == true && Double(s) == nil ? "'" + s : s
        return s.contains { ",\"\n\r".contains($0) || $0.isNewline } ? "\"" + s.replacingOccurrences(of: "\"", with: "\"\"") + "\"" : s
    }

    private static func n(_ v: Double?, _ digits: Int = 0) -> String { v.flatMap { $0.isFinite ? String(format: "%.\(digits)f", $0) : nil } ?? "" }

    /// "trailRunning" becomes "Trail Running". Names from elsewhere already are words.
    static func activity(_ sport: String) -> String {
        if let known = ["strength": "Weightlifting", "functional": "Functional Fitness", "hiit": "HIIT", "football": "Soccer", "treadmill": "Running", "other": "Activity", "": "Activity"][sport] { return known }
        guard sport.first?.isLowercase == true, sport.allSatisfy({ $0.isLetter }) else { return sport }
        let words = sport.reduce(into: "") { $0 += ($1.isUppercase ? " " : "") + String($1) }
        return words.prefix(1).uppercased() + words.dropFirst()
    }
}
