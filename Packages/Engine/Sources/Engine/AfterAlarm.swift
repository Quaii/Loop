import Analytics
import Foundation
import WhoopProtocol

/// Lying awake after the alarm. Somebody who stays in bed with the phone hardly moves, so the band often still calls it sleep.
/// After an alarm they noticed, a person counts as awake until their wrist is clearly still again.
enum AfterAlarm {
    /// Only an alarm the wrist answers to within this time was noticed.
    static let answer = 300
    /// This many calm minutes in a row are sleep again. Half as many also happen while reading.
    static let calm = 15
    /// The stager's own measure: a sample moves above this, and a minute is restless with a tenth of them.
    static let step = 0.01, share = 0.1

    /// When the band's own alarm went off. It writes that down by itself.
    static func times(_ events: [WhoopEvent]) -> [Int] { events.filter { $0.kind.contains("ALARM_EXECUTED") }.map(\.ts).sorted() }

    /// Until when the person was awake after an alarm. Nil when they slept through it, `end` when they didn't fall asleep again.
    static func awake(from alarm: Int, until end: Int, _ gravity: [GravitySample]) -> Int? {
        guard end > alarm else { return nil }
        var minutes: [Int: (moved: Int, all: Int)] = [:]
        for p in WorkoutDetector.activitySeries(gravity.filter { $0.ts >= alarm - 2 && $0.ts < end }) where p.ts >= alarm {
            let m = (p.ts - alarm) / 60; minutes[m, default: (0, 0)].all += 1
            if p.intensity > step { minutes[m]!.moved += 1 }
        }
        // A minute without any motion data says nothing, so it doesn't keep anybody awake.
        func isRestless(_ m: Int) -> Bool { minutes[m].map { Double($0.moved) >= share * Double($0.all) } ?? false }
        guard (0..<answer / 60).contains(where: isRestless) else { return nil }
        let count = (end - alarm + 59) / 60
        var still = 0, last = 0
        for m in 0..<count {
            if isRestless(m) { still = 0; last = m + 1 } else { still += 1 }
            if still == calm { return alarm + last * 60 }
        }
        return end
    }

    /// The night with the time awake taken out. Nil when no alarm changes anything.
    static func corrected(_ sessions: [SleepSession], alarms: [Int], _ gravity: [GravitySample]) -> (session: SleepSession, awake: Int, isCut: Bool)? {
        guard let first = alarms.first(where: { a in sessions.contains { $0.start + 3_600 < a && a < $0.end } }), let s = sessions.first(where: { $0.start < first && first < $0.end }) else { return nil }
        var stages = s.stages, end = s.end, spent = 0
        for a in alarms where a > s.start && a < end {
            guard let until = awake(from: a, until: end, gravity) else { continue }
            spent += until - a
            if until >= end { end = a; break }
            stages = stages.flatMap { g -> [StageSegment] in
                guard g.start < until, a < g.end else { return [g] }
                return [StageSegment(start: g.start, end: max(g.start, a), stage: g.stage), StageSegment(start: max(g.start, a), end: min(g.end, until), stage: "wake"), StageSegment(start: min(g.end, until), end: g.end, stage: g.stage)].filter { $0.end > $0.start }
            }
        }
        guard spent >= 60 else { return nil }
        stages = stages.filter { $0.start < end }.map { StageSegment(start: $0.start, end: min($0.end, end), stage: $0.stage) }
        let asleep = stages.filter { !SleepStageVocabulary.isWake($0.stage) }.reduce(0) { $0 + $1.end - $1.start }
        return (SleepSession(start: s.start, end: end, efficiency: Double(asleep) / Double(max(end - s.start, 1)), stages: stages, restingHR: s.restingHR, avgHRV: s.avgHRV, hrOnly: s.hrOnly), spent / 60, end < s.end)
    }
}
