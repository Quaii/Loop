import Foundation
import Vault

extension Correction {
    /// Gives a nap other times. The found one stays hidden, or it would come back beside the new one.
    public mutating func moveNap(_ old: Range<Int>, to new: Range<Int>) {
        naps = (naps ?? []).filter { !$0.overlaps(old) && !$0.overlaps(new) } + [new]
        if removedNaps?.contains(old) != true { removedNaps = (removedNaps ?? []) + [old] }
    }

    /// Gives a workout other times. It keeps its name.
    public mutating func moveWorkout(_ old: Range<Int>, to new: Range<Int>, name: String) {
        added.removeAll { $0.time.overlaps(old) || $0.time.overlaps(new) }
        names.removeAll { $0.time.overlaps(old) || $0.time.overlaps(new) }
        removed.removeAll { $0.overlaps(new) }
        // What was found is covered by the new one. Only when the two have nothing in common does it have to go by itself.
        if !old.overlaps(new) { removed.append(old) }
        added.append(.init(time: new))
        if !name.isEmpty { names.append(.init(time: new, name: name)) }
    }
}

extension Session {
    /// The workout from one time to another, for somebody who forgot to stop it. What lies outside of it is gone.
    public func cut(to time: Range<Int>) -> Session {
        var s = self
        let shift = time.lowerBound - start
        s.start = time.lowerBound; s.end = time.upperBound
        s.paused = min(paused, max(0, time.count - 1))
        s.laps = laps.map { $0 - shift }.filter { $0 > 0 && $0 < time.count }
        if let r = route.flatMap(Route.init(packed:)) {
            let left = Route(points: r.points.filter { time.contains($0.t) })
            if left.points.count > 1 { s.route = left.packed; s.meters = left.meters; s.climb = left.climb } else { s.route = nil; s.meters = nil; s.climb = nil }
        }
        return s
    }
}

extension Influence {
    /// Turns the number of each day into yes or no: something against nothing. Where there is hardly a day with nothing, a lot against a little.
    public static func sides(_ amounts: [String: Double]) -> [String: Bool] {
        let sorted = amounts.values.sorted()
        guard !sorted.isEmpty else { return [:] }
        if sorted.count(where: { $0 <= 0 }) >= fewest { return amounts.mapValues { $0 > 0 } }
        let middle = sorted.count % 2 == 1 ? sorted[sorted.count / 2] : (sorted[sorted.count / 2 - 1] + sorted[sorted.count / 2]) / 2
        return amounts.mapValues { $0 > middle }
    }
}

/// A time of the day in which the band stays still. It may go past midnight.
public struct QuietHours: Equatable, Sendable {
    /// Minutes after midnight.
    public var from: Int, to: Int
    public init(from: Int, to: Int) { self.from = from; self.to = to }
    public func contains(_ minute: Int) -> Bool { from <= to ? minute >= from && minute < to : minute >= from || minute < to }
}

/// The average of each weekday, 1 for Sunday to 7 for Saturday.
public enum Weekdays {
    public static func average(_ values: [(weekday: Int, value: Double)]) -> [Int: Double] {
        Dictionary(grouping: values, by: \.weekday).mapValues { v in v.reduce(0) { $0 + $1.value } / Double(v.count) }
    }
}
