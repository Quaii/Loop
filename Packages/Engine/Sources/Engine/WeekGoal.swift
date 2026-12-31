import Foundation
import Vault

/// Something to reach in a week. What is meant for a day is an average over the days, the others add up. Weight is simply the last one.
public struct WeekGoal: Codable, Equatable, Hashable, Sendable, Identifiable {
    public enum Kind: String, Codable, CaseIterable, Sendable {
        /// Hours a night, strain and steps a day, workouts, minutes, milliliters a day, kilograms, and days.
        case sleep, strain, steps, workouts, strength, water, weight, habit
        public var step: Double { switch self { case .sleep: 0.25; case .strain: 0.5; case .strength: 15; case .steps: 500; case .water: 250; case .weight: 0.5; case .workouts, .habit: 1 } }
        public var range: ClosedRange<Double> { switch self { case .sleep: 5...12; case .strain: 2...20; case .strength: 15...1_200; case .steps: 1_000...40_000; case .workouts: 1...14; case .water: 500...6_000; case .weight: 30...250; case .habit: 1...7 } }
        /// For somebody with too few days to learn from.
        public var usual: Double { switch self { case .sleep: 8; case .strain: 10; case .strength: 60; case .steps: 8_000; case .workouts: 3; case .water: 2_000; case .weight: 70; case .habit: 4 } }
        /// Today still grows, so it only counts once it helps the average.
        var grows: Bool { [.strain, .steps, .water].contains(self) }
    }
    public static let most = 6
    public var kind: Kind, target: Double
    /// Which habit it is about.
    public var habit: String?
    public var id: String { kind.rawValue + (habit ?? "") }
    public init(_ kind: Kind, _ target: Double, habit: String? = nil) { self.kind = kind; self.target = target; self.habit = habit }

    /// What the last weeks brought, by the number of the day: hours, strain up to 21, steps, minutes and so on, or 1 and 0 for a day on which the habit went well or didn't.
    public typealias Course = [Int: Double]

    /// How far a week is. Nil while there is nothing to say yet.
    /// - Parameter today: the day that isn't over yet.
    public func reached(_ course: Course, week: Range<Int>, today: Int) -> Double? {
        if kind == .weight { return course.filter { $0.key < week.upperBound }.max { $0.key < $1.key }?.value }
        let here = course.filter { week.contains($0.key) && $0.key <= today }
        switch kind {
        case .strength, .workouts, .habit: return here.values.reduce(0, +)
        case .sleep, .weight: return Self.mean(Array(here.values))
        case .strain, .steps, .water:
            let before = Self.mean(here.filter { $0.key != today }.map(\.value)), all = Self.mean(Array(here.values))
            return before.map { max($0, all ?? 0) } ?? all
        }
    }
    /// Never for a weight: it is reached from either side.
    public func isMet(_ course: Course, week: Range<Int>, today: Int) -> Bool { kind != .weight && (reached(course, week: week, today: today) ?? 0) >= target - 1e-6 }

    /// How it was in the last 30 days, as an average night or day, or as what a week had. Nil when there are too few days.
    public static func lately(_ kind: Kind, _ course: Course, today: Int) -> Double? {
        let days = course.filter { today - 30..<today ~= $0.key }.values
        switch kind {
        case .weight: return nil
        case .sleep, .strain, .steps, .water: return days.count < 5 ? nil : mean(Array(days))
        case .strength, .workouts: return days.isEmpty ? nil : days.reduce(0, +) / 30 * 7
        case .habit: return days.count < 5 ? nil : days.reduce(0, +) / Double(days.count) * 7
        }
    }

    /// A little more than usual, in whole steps. Strain stays as it is, because more isn't better there.
    public static func suggested(_ kind: Kind, _ course: Course, today: Int) -> Double {
        if kind == .weight, let last = course.max(by: { $0.key < $1.key })?.value { return min(max((last / kind.step).rounded() * kind.step, kind.range.lowerBound), kind.range.upperBound) }
        guard let now = lately(kind, course, today: today) else { return kind.usual }
        let more: Double = switch kind { case .sleep: min((now * 4).rounded() / 4 + 0.25, max(9, now)); case .strain: now; case .strength: now + 10; case .steps: now + 500; case .water, .weight: now; case .workouts, .habit: now + 1 }
        let stepped = (more / kind.step).rounded() * kind.step
        return min(max(stepped, kind.range.lowerBound), kind.range.upperBound)
    }

    private static func mean(_ v: [Double]) -> Double? { v.isEmpty ? nil : v.reduce(0, +) / Double(v.count) }
}

/// What counts as strength training, from lifting to yoga.
public enum StrengthTime {
    private static let own: Set<String> = ["strength", "functional", "core", "crosstraining", "pilates", "barre", "yoga"]
    /// Names from other apps, which stay as they were written there.
    private static let parts = ["strength", "weightlift", "weight lift", "powerlift", "functional fit", "pilates", "barre", "yoga", "crossfit", "cross training", "calisthenics"]
    public static func counts(_ sport: String) -> Bool { let s = sport.lowercased(); return own.contains(s) || parts.contains { s.contains($0) } }
    public static func minutes(_ w: [(sport: String, seconds: Double)]) -> Double { w.reduce(0) { $0 + (counts($1.sport) ? $1.seconds / 60 : 0) } }
}
