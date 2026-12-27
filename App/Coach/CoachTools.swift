import Engine
import FoundationModels
import SwiftUI
import Vault

/// A chart inside an answer. Only what is shown is kept, not the values.
struct CoachChart: Codable, Equatable, Identifiable {
    var value: String, days: Int
    var id: String { "\(value)\(days)" }
}

/// What the coach may look up by itself. It can only read, and never sees cycle, mood, notes or blood tests.
struct CoachTools: Sendable {
    let lookup: Lookup
    private static let values = Lookup.Value.allCases.map(\.rawValue)

    /// As JSON schemas, for every service that is asked over the web.
    static var schemas: [(name: String, about: String, input: [String: Any])] {
        func object(_ p: [String: Any], _ needed: [String]) -> [String: Any] { ["type": "object", "properties": p, "required": needed] }
        let value: [String: Any] = ["type": "string", "enum": values, "description": "Which value of the day."], days: [String: Any] = ["type": "integer", "description": "How many days back from today, 3 to 730."]
        return [
            ("get_days", "Every measured value and the workouts of each day between two dates, at most 62 days. Use it for questions about certain days that are not in the numbers you already have.", object(["from": ["type": "string", "description": "First day, yyyy-MM-dd."], "to": ["type": "string", "description": "Last day, yyyy-MM-dd."]], ["from", "to"])),
            ("get_trend", "Average, lowest and highest of one value over the last days, compared with the same time before. Use it for questions about change over weeks or months.", object(["value": value, "days": days], ["value", "days"])),
            ("compare", "How strongly two values go together over all days. Set next_day to true to compare the first value with the second one of the following day.", object(["first": value, "second": value, "next_day": ["type": "boolean"]], ["first", "second"])),
            ("show_chart", "Shows the person a chart of one value over the last days below your answer. Use it when a course over time says more than a sentence, at most twice per answer.", object(["value": value, "days": days], ["value", "days"])),
        ]
    }

    struct Result { let text: String, isError: Bool, chart: CoachChart? }

    /// Checks what the model wants before anything runs.
    func run(_ name: String, _ input: [String: Any]) -> Result {
        func bad(_ t: String) -> Result { Result(text: t, isError: true, chart: nil) }
        func value(_ k: String) -> Lookup.Value? { (input[k] as? String).flatMap(Lookup.Value.init) }
        let days = (input["days"] as? NSNumber)?.intValue
        switch name {
        case "get_days":
            guard let a = input["from"] as? String, let b = input["to"] as? String else { return bad("Error: from and to are needed as yyyy-MM-dd.") }
            let t = lookup.days(from: a, to: b); return Result(text: t, isError: t.hasPrefix("Error"), chart: nil)
        case "get_trend":
            guard let v = value("value"), let days else { return bad("Error: value must be one of \(Self.values.joined(separator: ", ")), and days a whole number.") }
            return Result(text: lookup.trend(v, days: days), isError: false, chart: nil)
        case "compare":
            guard let a = value("first"), let b = value("second") else { return bad("Error: first and second must be from \(Self.values.joined(separator: ", ")).") }
            return Result(text: lookup.together(a, b, nextDay: input["next_day"] as? Bool ?? false), isError: false, chart: nil)
        case "show_chart":
            guard let v = value("value"), let days else { return bad("Error: value must be one of \(Self.values.joined(separator: ", ")), and days a whole number.") }
            let n = min(max(days, 7), 365)
            return Result(text: "The chart is shown. " + lookup.trend(v, days: n), isError: false, chart: CoachChart(value: v.rawValue, days: n))
        default: return bad("Error: there is no tool called \(name).")
        }
    }
}

/// Stops a model that looks things up again and again.
actor LookupCount {
    private var n = 0
    func isTooMany() -> Bool { n += 1; return n > 4 }
    static let enough = "No more lookups for this question. Answer now with what you have."
}

/// The same for the model on the iPhone. It can hold little text, so it only gets the short ones.
@available(iOS 26, *) struct AppleTrend: Tool {
    let tools: CoachTools, count: LookupCount
    static let about = "Exactly the value asked for: recovery, sleep_hours, sleep_score, strain, stress, hrv (heart rate variability), resting_pulse, breathing (breaths per minute), skin_temperature, steps, energy_kcal, deep_minutes, rem_minutes, regularity"
    let name = "get_trend", description = "Average, lowest and highest of one value over the last days, and the average of the same time before. Always use it for questions about weeks or months, or about a change."
    @Generable struct Arguments {
        @Guide(description: AppleTrend.about) var value: String
        @Guide(description: "How many days back, 3 to 365") var days: Int
    }
    func call(arguments a: Arguments) async throws -> String { if await count.isTooMany() { return LookupCount.enough }; return tools.run(name, ["value": a.value, "days": NSNumber(value: a.days)]).text }
}
@available(iOS 26, *) struct AppleDay: Tool {
    let tools: CoachTools, count: LookupCount
    let name = "get_day", description = "All values and workouts of one certain day. Always use it when a date is asked for that is not in the numbers you have."
    @Generable struct Arguments { @Guide(description: "The day as yyyy-MM-dd") var day: String }
    func call(arguments a: Arguments) async throws -> String { if await count.isTooMany() { return LookupCount.enough }; return tools.lookup.day(a.day) }
}
@available(iOS 26, *) struct AppleChart: Tool {
    let tools: CoachTools, count: LookupCount, shown: @Sendable (CoachChart) async -> Void
    let name = "show_chart", description = "Shows the person a chart of one value over the last days."
    @Generable struct Arguments {
        @Guide(description: AppleTrend.about) var value: String
        @Guide(description: "How many days back, 7 to 365") var days: Int
    }
    func call(arguments a: Arguments) async throws -> String { if await count.isTooMany() { return LookupCount.enough }; let r = tools.run(name, ["value": a.value, "days": NSNumber(value: a.days)]); if let c = r.chart { await shown(c) }; return r.text }
}

extension Lookup.Value {
    var title: String {
        switch self {
        case .recovery: tr("Recovery"); case .sleepHours: tr("Time asleep"); case .sleepScore: tr("Sleep score"); case .strain: tr("Strain"); case .stress: tr("Stress"); case .hrv: tr("Heart rate variability"); case .restingPulse: tr("Resting heart rate")
        case .breathing: tr("Breaths per minute"); case .skinTemperature: tr("Skin temperature"); case .steps: tr("Steps"); case .energy: tr("Energy"); case .deep: tr("Deep sleep"); case .rem: tr("REM sleep"); case .regularity: tr("Regularity")
        }
    }
    var tone: Tone { switch self { case .recovery, .hrv, .breathing, .skinTemperature: .health; case .sleepHours, .sleepScore, .regularity: .sleep; case .strain, .energy: .strain; case .stress: .stress; case .restingPulse: .heart; case .steps: .steps; case .deep: .deep; case .rem: .rem } }
    func shown(_ v: Double) -> String {
        switch self {
        case .sleepHours: (v * 60).hoursAndMinutes; case .deep, .rem: v.hoursAndMinutes; case .recovery, .sleepScore, .regularity: "\(v.digits(0)) %"; case .hrv: "\(v.digits(0)) ms"; case .restingPulse: "\(v.digits(0)) bpm"
        case .strain, .stress, .breathing: v.digits(1); case .skinTemperature: Vital.warmth.text(v); case .steps: v.digits(0); case .energy: "\(v.digits(0)) kcal"
        }
    }
}

/// The chart below an answer. It reads the days itself, so it is always right, whatever the coach writes.
struct CoachChartView: View {
    let chart: CoachChart
    @Environment(Model.self) private var model
    @Environment(\.tones) private var tones
    @State private var touched: Date?

    var body: some View {
        if let v = Lookup.Value(rawValue: chart.value) {
            let today = Calendar.current.startOfDay(for: .now), from = Calendar.current.date(byAdding: .day, value: 1 - chart.days, to: today) ?? today
            let points = model.days.filter { $0.key >= from }.compactMap { d, r in v.of(r).map { (day: d, value: $0) } }.sorted { $0.day < $1.day }
            let mean = points.reduce(0) { $0 + $1.value } / Double(max(points.count, 1)), picked = touched.flatMap { t in points.min { abs($0.day.timeIntervalSince(t)) < abs($1.day.timeIntervalSince(t)) } }
            VStack(alignment: .leading, spacing: 8) {
                Text(verbatim: v.title).font(.subheadline.weight(.semibold))
                Headline(value: v.shown(picked?.value ?? mean), caption: picked.map { $0.day.formatted(.inApp.weekday(.abbreviated).day().month(.abbreviated)) } ?? tr("on average"), isWide: true, font: .title2)
                if points.count > 1 {
                    FlowChart(points: points.map { .init(at: $0.day, value: $0.value) }.calm(1), color: tones(v.tone), height: 110,
                              ends: (points[0].day.formatted(.inApp.day().month(.abbreviated)), points[points.count - 1].day.formatted(.inApp.day().month(.abbreviated))), margin: 14, touched: $touched)
                }
            }
            .lineLimit(1).padding(14).frame(maxWidth: 300).background(Bubble.theirs).clipShape(.rect(cornerRadius: 20))
        }
    }
}
