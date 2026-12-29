import Analytics
import Foundation
import Vault

/// How much a person could lift once, exercise by exercise.
public struct LiftCourse: Equatable, Sendable, Identifiable {
    public struct Point: Equatable, Sendable { public let at: Int, best: Double, volume: Double }
    public let exercise: String
    /// One for each workout, the oldest first.
    public let points: [Point]
    public var id: String { exercise }
    public var best: Point? { points.max { ($0.best, -$0.at) < ($1.best, -$1.at) } }

    /// The exercise done last comes first. Sets without a weight say nothing about strength.
    public static func all(_ sessions: [Session]) -> [LiftCourse] {
        var found: [String: [Point]] = [:]
        for s in sessions.sorted(by: { $0.start < $1.start }) {
            for (name, sets) in Dictionary(grouping: s.sets.filter { $0.kg > 0 && $0.reps > 0 }, by: \.exercise) {
                found[name, default: []].append(Point(at: s.start, best: sets.map(\.best).max() ?? 0, volume: sets.reduce(0) { $0 + $1.kg * Double($1.reps) }))
            }
        }
        return found.map { LiftCourse(exercise: $0, points: $1) }.sorted { ($0.points.last?.at ?? 0, $1.exercise) > ($1.points.last?.at ?? 0, $0.exercise) }
    }
}

extension Route {
    /// The least seconds in which this distance was covered anywhere on the way. Nil if the way is shorter.
    public func fastest(_ length: Double) -> Int? {
        guard points.count > 1, length > 0 else { return nil }
        var way = [0.0]
        for (a, b) in zip(points, points.dropFirst()) { way.append(way[way.count - 1] + Self.meters(a, b)) }
        guard let all = way.last, all >= length else { return nil }
        /// The time at a place on the way, between the two points around it.
        func time(_ m: Double, _ i: Int) -> Double {
            let d = way[i] - way[i - 1]
            return Double(points[i - 1].t) + (d > 0 ? Double(points[i].t - points[i - 1].t) * (m - way[i - 1]) / d : 0)
        }
        var least = Double.infinity, end = 1
        // The fastest stretch begins or ends at a point.
        for i in 0..<points.count - 1 where way[i] + length <= all {
            while way[end] < way[i] + length { end += 1 }
            least = min(least, time(way[i] + length, end) - Double(points[i].t))
        }
        var begin = 1
        for i in 1..<points.count where way[i] >= length {
            while way[begin] < way[i] - length { begin += 1 }
            least = min(least, Double(points[i].t) - time(way[i] - length, begin))
        }
        return least.isFinite && least > 0 ? Int(least.rounded()) : nil
    }
}

/// The best time over one distance in one sport.
public struct FastestTime: Equatable, Sendable, Identifiable {
    public let meters: Double, seconds: Int, at: Int
    /// The best before this one.
    public let before: Int?
    public var id: Double { meters }
    public static let distances: [Double] = [1_000, 5_000, 10_000, 21_097.5, 42_195]

    public static func all(_ sessions: [Session]) -> [FastestTime] {
        let ways = sessions.sorted { $0.start < $1.start }.compactMap { s in s.route.flatMap(Route.init(packed:)).map { (s.start, $0) } }
        return distances.compactMap { d in
            var best: FastestTime?
            for (at, r) in ways { if let t = r.fastest(d), t < best?.seconds ?? .max { best = FastestTime(meters: d, seconds: t, at: at, before: best?.seconds) } }
            return best
        }
    }
}

/// What a sport asks of the person: the strain it brings, and how the next morning differs from the mornings after days without training.
public struct SportCost: Equatable, Sendable, Identifiable {
    public let sport: String, times: Int, strain: Double, minutes: Double
    /// Points of recovery. Nil while there are too few mornings.
    public let morning: Double?
    public var id: String { sport }
    static let fewest = 3

    /// - Parameter workouts: by day. A day with two sports says nothing about either, so only the strain of each is taken from it.
    public static func all(_ workouts: [String: [WorkoutRow]], recovery: [String: Double]) -> [SportCost] {
        func next(_ day: String) -> Double? { Vault.day(key: day).flatMap { recovery[Vault.key($0 + 1)] } }
        let rest = recovery.keys.filter { workouts[$0, default: []].isEmpty }.compactMap(next)
        let usual = rest.count >= fewest ? rest.reduce(0, +) / Double(rest.count) : nil
        var found: [String: (strain: [Double], minutes: [Double], morning: [Double])] = [:]
        for (day, rows) in workouts {
            let named = rows.filter { !$0.sport.isEmpty }
            for w in named {
                if let s = w.strain { found[w.sport, default: ([], [], [])].strain.append(Scale.strain(s)) }
                found[w.sport, default: ([], [], [])].minutes.append(Double(w.endTs - w.startTs) / 60)
            }
            if let one = named.first?.sport, rows.allSatisfy({ $0.sport == one }), let r = next(day) { found[one, default: ([], [], [])].morning.append(r) }
        }
        func mean(_ v: [Double]) -> Double { v.reduce(0, +) / Double(max(v.count, 1)) }
        return found.filter { $1.minutes.count >= fewest && !$1.strain.isEmpty }
            .map { s, v in SportCost(sport: s, times: v.minutes.count, strain: mean(v.strain), minutes: mean(v.minutes), morning: usual.flatMap { u in v.morning.count >= fewest ? mean(v.morning) - u : nil }) }
            .sorted { ($0.strain, $1.sport) > ($1.strain, $0.sport) }
    }
}

/// A strength workout to do again.
public struct LiftPlan: Codable, Equatable, Sendable, Identifiable {
    public var id = UUID(), name: String, sets: [LiftSet]
    public init(name: String, sets: [LiftSet]) { self.name = name; self.sets = sets }

    /// What is still to do. A set counts for the first one of its exercise that is open, whatever weight it had in the end.
    public func left(after done: [LiftSet]) -> [LiftSet] {
        var left = sets
        for d in done { if let i = left.firstIndex(where: { $0.exercise == d.exercise }) { left.remove(at: i) } }
        return left
    }
}
