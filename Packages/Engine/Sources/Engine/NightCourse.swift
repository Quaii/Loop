import Analytics
import Foundation
import Vault

/// The course of a night for the charts. Getting up in between splits what the calculations store into several stretches of sleep.
/// Here they are one night again, with the time out of bed as time awake.
public struct NightCourse: Equatable, Sendable {
    /// In the order people know from sleep charts, awake on top.
    public enum Stage: String, CaseIterable, Identifiable, Sendable {
        case wake, rem, light, deep
        public var id: String { rawValue }
    }
    public struct Piece: Equatable, Sendable {
        public var start: Int, end: Int, stage: Stage
        public init(start: Int, end: Int, stage: Stage) { self.start = start; self.end = end; self.stage = stage }
    }

    public let start: Int, end: Int, asleep: Double, pieces: [Piece]

    public init?(_ r: DayRecord) {
        let all = r.sleeps.filter { $0.endTs > $0.effectiveStartTs }.sorted { $0.effectiveStartTs < $1.effectiveStartTs }
        // Naps lie outside the night. Imported days know no night, so there the longest sleep is it.
        var night = r.night.map { n in all.filter { $0.effectiveStartTs < n.upperBound && $0.endTs > n.lowerBound } } ?? []
        if night.isEmpty { night = all.max { $0.endTs - $0.effectiveStartTs < $1.endTs - $1.effectiveStartTs }.map { [$0] } ?? [] }
        guard let first = night.first, let last = night.map(\.endTs).max(), let total = r.daily.totalSleepMin else { return nil }
        struct Saved: Decodable { let start: Int, end: Int, stage: String }
        var out: [Piece] = []
        for s in night {
            let saved = s.stagesJSON.flatMap { try? JSONDecoder().decode([Saved].self, from: Data($0.utf8)) } ?? []
            let own = saved.compactMap { p in (SleepStageVocabulary.isWake(p.stage) ? .wake : Stage(rawValue: p.stage)).map { Piece(start: max(p.start, s.effectiveStartTs), end: min(p.end, s.endTs), stage: $0) } }.filter { $0.end > $0.start }
            if let before = out.last?.end, let next = own.first?.start, next > before { out.append(Piece(start: before, end: next, stage: .wake)) }
            out += own
        }
        start = first.effectiveStartTs; end = last; asleep = total; pieces = Self.joined(out)
    }

    /// Sleep during the day, with the minutes asleep in each.
    public static func naps(_ r: DayRecord) -> [(time: Range<Int>, asleep: Double)] {
        guard let end = r.night?.upperBound else { return [] }
        return r.sleeps.filter { $0.effectiveStartTs >= end && $0.endTs > $0.effectiveStartTs }.sorted { $0.effectiveStartTs < $1.effectiveStartTs }.map { ($0.effectiveStartTs..<$0.endTs, Scorer.asleepMinutes($0)) }
    }

    public init(pieces: [Piece]) {
        self.pieces = Self.joined(pieces); start = pieces.first?.start ?? 0; end = pieces.last?.end ?? 0
        asleep = Double(pieces.filter { $0.stage != .wake }.reduce(0) { $0 + $1.end - $1.start }) / 60
    }

    public func minutes(_ stage: Stage) -> Double { Double(pieces.filter { $0.stage == stage }.reduce(0) { $0 + $1.end - $1.start }) / 60 }
    public func piece(at t: Int) -> Piece? { pieces.first { $0.start <= t && t < $0.end } }

    /// For drawing only: pieces too short to be seen join the longer one beside them, so a night reads as cycles and not as a barcode.
    /// The minutes that are shown always come from `pieces`.
    public func calm(under minutes: Int) -> [Piece] {
        var p = pieces
        while p.count > 1, let i = p.indices.min(by: { p[$0].end - p[$0].start < p[$1].end - p[$1].start }), p[i].end - p[i].start < minutes * 60 {
            let left = i > 0 ? p[i - 1].end - p[i - 1].start : -1, right = i + 1 < p.count ? p[i + 1].end - p[i + 1].start : -1
            p[i].stage = left >= right ? p[i - 1].stage : p[i + 1].stage
            p = Self.joined(p)
        }
        return p
    }

    private static func joined(_ p: [Piece]) -> [Piece] {
        p.reduce(into: []) { out, next in
            if let last = out.last, last.stage == next.stage, last.end >= next.start { out[out.count - 1].end = max(last.end, next.end) } else { out.append(next) }
        }
    }
}
