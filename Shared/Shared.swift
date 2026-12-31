import ActivityKit
import AppIntents
import Foundation

/// The folder that the app and its widgets both see. Without one, which depends on how the app was signed, the widgets stay empty.
enum SharedFolder {
    static var url: URL? {
        // Sideloading apps rename the group and write the new name down here.
        let given = Bundle.main.object(forInfoDictionaryKey: "ALTAppGroups") as? [String] ?? [], own = Bundle.main.object(forInfoDictionaryKey: "AppGroupIdentifier") as? String
        return (given + [own].compactMap { $0 }).lazy.compactMap { FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: $0) }.first
    }
}

/// What the widgets show.
struct Snapshot: Codable, Equatable {
    var day = Date.now, sleep: Double?, recovery: Double?, strain: Double?, asleep: Double?, variability: Double?, resting: Int?, language: String?
    /// When to be in bed tonight, and the words for how the night was.
    var bed: Date?, need: Double?
    /// The night in pieces of start, end and stage: 0 awake, 1 REM, 2 light, 3 deep.
    var night: [[Int]]?
    /// The pulse of a day: which half hour, and its average.
    var pulse: [[Int]]?, pulseDay: Date?
    /// Start and end of today's workouts.
    var workouts: [[Int]]?

    static var saved: Snapshot? { SharedFolder.url.flatMap { try? Data(contentsOf: $0.appending(path: "widget.json")) }.flatMap { try? JSONDecoder().decode(Snapshot.self, from: $0) } }
    func save() -> Bool {
        guard let url = SharedFolder.url, let d = try? JSONEncoder().encode(self) else { return false }
        return (try? d.write(to: url.appending(path: "widget.json"), options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])) != nil
    }
    static let example = Snapshot(sleep: 86, recovery: 72, strain: 9.4, asleep: 452, variability: 58, resting: 52, bed: Calendar.current.date(bySettingHour: 22, minute: 45, second: 0, of: .now), need: 8.1,
        night: { let s = Int(Calendar.current.startOfDay(for: .now).timeIntervalSince1970) - 3_600; var t = s; return [(20, 2), (50, 3), (45, 2), (20, 1), (60, 2), (35, 3), (40, 2), (30, 1), (6, 0), (55, 2), (40, 1), (40, 2), (35, 1)].map { m, k in t += m * 60; return [t - m * 60, t, k] } }(),
        pulse: (0..<34).map { h in [h, h < 13 ? 54 + h % 3 : h == 25 || h == 26 ? 138 : 68 + h * 7 % 13] }, pulseDay: Calendar.current.startOfDay(for: .now),
        workouts: [[Int(Calendar.current.startOfDay(for: .now).timeIntervalSince1970) + 45_000, Int(Calendar.current.startOfDay(for: .now).timeIntervalSince1970) + 48_600]])
}

struct WorkoutAttributes: ActivityAttributes {
    struct ContentState: Codable, Hashable {
        /// As if the workout had begun then and never paused.
        var start: Date
        var pausedAt: Date?
        var pulse: Int?, zone = 0, kcal: Int?, meters: Double?, laps = 0
        /// The end of the break after a set. Optional, because an activity from an older version doesn't have it.
        var restUntil: Date?
    }
    let name: String, icon: String, language: String?
}

/// Syncing, the time until bed, the alarm, and the value that is always there.
struct CardAttributes: ActivityAttributes {
    enum Kind: String, Codable { case sync, bed, alarm, always }
    /// One value with its name in the language of the app.
    struct Value: Codable, Hashable { var icon: String, name: String, text: String, tone: String }
    struct ContentState: Codable, Hashable {
        /// Bed: when the countdown began and when it ends. Alarm: when it rings. Syncing: from where the band began and how far it is.
        var from: Date?, until: Date?
        var isSnoozed = false, snooze: Int?, isDone = false
        /// What is always there, and what else there is to know. Optional, because an activity from an older version doesn't have it.
        var main: Value?, others: [Value]?
    }
    let kind: Kind, begins: Date, language: String?
}

struct SnoozeIntent: LiveActivityIntent {
    static var title: LocalizedStringResource = "Snooze"
    static var isDiscoverable = false
    func perform() async throws -> some IntentResult { await MainActor.run { WorkoutControl.snooze() }; return .result() }
}

/// The buttons on the Lock Screen. They run inside the app, which sets what they do.
struct StopAlarmIntent: LiveActivityIntent {
    static var title: LocalizedStringResource = "Stop"
    static var isDiscoverable = false
    func perform() async throws -> some IntentResult { await MainActor.run { WorkoutControl.stopAlarm() }; return .result() }
}

enum WorkoutControl {
    enum Act { case pause, lap, longer, skip }
    @MainActor static var act: (Act) -> Void = { _ in }
    @MainActor static var begin: () async -> Void = {}
    @MainActor static var coach: () -> Void = {}
    @MainActor static var snooze: () -> Void = {}
    @MainActor static var stopAlarm: () -> Void = {}
}

struct PauseWorkoutIntent: LiveActivityIntent {
    static var title: LocalizedStringResource = "Pause or go on"
    static var isDiscoverable = false
    func perform() async throws -> some IntentResult { await MainActor.run { WorkoutControl.act(.pause) }; return .result() }
}
struct LongerRestIntent: LiveActivityIntent {
    static var title: LocalizedStringResource = "15 seconds more rest"
    static var isDiscoverable = false
    func perform() async throws -> some IntentResult { await MainActor.run { WorkoutControl.act(.longer) }; return .result() }
}
struct SkipRestIntent: LiveActivityIntent {
    static var title: LocalizedStringResource = "Skip the rest"
    static var isDiscoverable = false
    func perform() async throws -> some IntentResult { await MainActor.run { WorkoutControl.act(.skip) }; return .result() }
}

/// What was tapped in Control Center while the app wasn't open. The app takes it over the next time it runs.
struct Waiting: Codable {
    enum What: String, Codable {
        case water, coffee, mood1, mood2, mood3, mood4, mood5
        init?(mood: Int) { self.init(rawValue: "mood\(mood)") }
        var mood: Int? { rawValue.hasPrefix("mood") ? Int(rawValue.dropFirst(4)) : nil }
    }
    let id: UUID, what: What, at: Date
    private static var folder: URL? { SharedFolder.url?.appending(path: "waiting", directoryHint: .isDirectory) }

    /// A file for each, so that the app and the button never write to the same one.
    static func add(_ what: What) throws {
        guard let folder else { throw CocoaError(.fileNoSuchFile) }
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let w = Waiting(id: UUID(), what: what, at: .now)
        try JSONEncoder().encode(w).write(to: folder.appending(path: "\(w.id).json"), options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
    }
    static var all: [Waiting] { (folder.flatMap { try? FileManager.default.contentsOfDirectory(at: $0, includingPropertiesForKeys: nil) } ?? []).compactMap { (try? Data(contentsOf: $0)).flatMap { try? JSONDecoder().decode(Waiting.self, from: $0) } } }
    func remove() { if let f = Self.folder { try? FileManager.default.removeItem(at: f.appending(path: "\(id).json")) } }
}
struct QuickWaterIntent: AppIntent {
    static var title: LocalizedStringResource = "Glass of water"
    static var isDiscoverable = false
    func perform() async throws -> some IntentResult { try Waiting.add(.water); return .result() }
}
struct QuickCoffeeIntent: AppIntent {
    static var title: LocalizedStringResource = "Coffee"
    static var isDiscoverable = false
    func perform() async throws -> some IntentResult { try Waiting.add(.coffee); return .result() }
}
struct OpenWorkoutIntent: AppIntent {
    static var title: LocalizedStringResource = "Start a workout"
    static var isDiscoverable = false
    static var openAppWhenRun = true
    func perform() async throws -> some IntentResult { await WorkoutControl.begin(); return .result() }
}

struct OpenCoachIntent: AppIntent {
    static var title: LocalizedStringResource = "Ask the coach"
    static var isDiscoverable = false
    static var openAppWhenRun = true
    func perform() async throws -> some IntentResult { await WorkoutControl.coach(); return .result() }
}

struct LapIntent: LiveActivityIntent {
    static var title: LocalizedStringResource = "Lap"
    static var isDiscoverable = false
    func perform() async throws -> some IntentResult { await MainActor.run { WorkoutControl.act(.lap) }; return .result() }
}
