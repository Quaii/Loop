import ActivityKit
import SwiftUI
import WidgetKit

@main struct PulseWidgets: WidgetBundle {
    var body: some Widget {
        ScoresWidget(); SleepWidget(); BedWidget(); HeartWidget(); WorkoutActivity()
        if #available(iOS 18, *) { WaterControl(); CoffeeControl(); StartControl() }
    }
}

private struct Moment: TimelineEntry { let date: Date, snapshot: Snapshot? }

private struct Provider: TimelineProvider {
    func placeholder(in context: Context) -> Moment { Moment(date: .now, snapshot: .example) }
    func getSnapshot(in context: Context, completion: @escaping (Moment) -> Void) { completion(Moment(date: .now, snapshot: context.isPreview ? .example : Snapshot.saved)) }
    /// The app says when there is something new.
    func getTimeline(in context: Context, completion: @escaping (Timeline<Moment>) -> Void) { completion(Timeline(entries: [Moment(date: .now, snapshot: .saved)], policy: .after(.now + 3_600))) }
}

struct ScoresWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "scores", provider: Provider()) { m in
            ScoresView(s: m.snapshot).containerBackground(for: .widget) { Color(uiColor: .systemBackground) }
                .environment(\.locale, m.snapshot?.language.map(Locale.init) ?? .current)
        }
        .configurationDisplayName("Scores").description("Sleep, recovery and strain.")
        .supportedFamilies([.systemSmall, .systemMedium, .accessoryCircular, .accessoryRectangular, .accessoryInline])
    }
}

private struct ScoresView: View {
    let s: Snapshot?
    @Environment(\.widgetFamily) private var family

    private static let violet = Color(red: 0.56, green: 0.48, blue: 1), blue = Color(red: 0.24, green: 0.61, blue: 1)
    private var tint: Color { let v = s?.recovery ?? 100; return v >= 67 ? Color(red: 0.2, green: 0.75, blue: 0.5) : v >= 34 ? Color(red: 0.95, green: 0.7, blue: 0.2) : Color(red: 0.95, green: 0.35, blue: 0.35) }
    private func number(_ v: Double?, _ digits: Int = 0) -> String { v?.formatted(.number.precision(.fractionLength(digits))) ?? "–" }

    var body: some View {
        switch family {
        case .accessoryInline: Text("Recovery \(number(s?.recovery)) %")
        case .accessoryCircular:
            Gauge(value: min((s?.recovery ?? 0) / 100, 1)) { Image(systemName: "heart.fill") } currentValueLabel: { Text(verbatim: number(s?.recovery)) }.gaugeStyle(.accessoryCircular).accessibilityLabel("Recovery")
        case .accessoryRectangular:
            HStack(spacing: 0) { cell("Sleep", number(s?.sleep)); cell("Recovery", number(s?.recovery)); cell("Strain", number(s?.strain, 1)) }
        case .systemMedium:
            VStack(spacing: 12) {
                HStack(spacing: 0) {
                    ring("Sleep", number(s?.sleep), (s?.sleep ?? 0) / 100, Self.violet, 72); ring("Recovery", number(s?.recovery), (s?.recovery ?? 0) / 100, tint, 72); ring("Strain", number(s?.strain, 1), (s?.strain ?? 0) / 21, Self.blue, 72)
                }
                if s == nil { Text("Open Pulse once").font(.caption).foregroundStyle(.secondary) }
            }
        default:
            VStack(spacing: 6) {
                ring("Recovery", number(s?.recovery), (s?.recovery ?? 0) / 100, tint, 84)
                if s == nil { Text("Open Pulse once").font(.caption2).foregroundStyle(.secondary) }
                else { HStack(spacing: 10) { Label(number(s?.sleep), systemImage: "moon.fill"); Label(number(s?.strain, 1), systemImage: "figure.run") }.font(.caption.weight(.medium)).foregroundStyle(.secondary).labelStyle(Tight()) }
            }
            .lineLimit(1)
        }
    }

    private struct Tight: LabelStyle { func makeBody(configuration: Configuration) -> some View { HStack(spacing: 3) { configuration.icon; configuration.title.monospacedDigit() } } }
    private func cell(_ name: LocalizedStringKey, _ v: String) -> some View { VStack(spacing: 1) { Text(verbatim: v).font(.title3.weight(.semibold)).monospacedDigit(); Text(name).font(.caption2) }.lineLimit(1).minimumScaleFactor(0.6).frame(maxWidth: .infinity) }
    private func ring(_ name: LocalizedStringKey, _ v: String, _ part: Double, _ color: Color, _ size: CGFloat) -> some View {
        VStack(spacing: 6) {
            ZStack {
                Circle().stroke(Color.primary.opacity(0.12), lineWidth: 7)
                Circle().trim(from: 0, to: min(max(part, 0), 1)).stroke(color, style: StrokeStyle(lineWidth: 7, lineCap: .round)).rotationEffect(.degrees(-90))
                Text(verbatim: v).font(.title3.weight(.semibold)).monospacedDigit().minimumScaleFactor(0.6)
            }
            .frame(width: size, height: size)
            Text(name).font(.caption.weight(.medium)).foregroundStyle(.secondary)
        }
        .lineLimit(1).frame(maxWidth: .infinity).accessibilityElement(children: .combine)
    }
}

// MARK: Single values

/// One value with its icon, small on the Home Screen or on the Lock Screen.
private struct ValueView: View {
    let icon: String, name: LocalizedStringKey, value: String, more: String
    @Environment(\.widgetFamily) private var family
    var body: some View {
        switch family {
        case .accessoryInline: Label { Text(verbatim: value) } icon: { Image(systemName: icon) }
        case .accessoryRectangular:
            VStack(alignment: .leading, spacing: 1) {
                Label { Text(name) } icon: { Image(systemName: icon) }.font(.caption)
                Text(verbatim: value).font(.title2.weight(.semibold)).monospacedDigit()
                if !more.isEmpty { Text(verbatim: more).font(.caption2).foregroundStyle(.secondary) }
            }
            .lineLimit(1).minimumScaleFactor(0.6).frame(maxWidth: .infinity, alignment: .leading)
        default:
            VStack(alignment: .leading, spacing: 4) {
                Label { Text(name) } icon: { Image(systemName: icon) }.font(.subheadline.weight(.semibold)).foregroundStyle(.secondary)
                Spacer(minLength: 0)
                Text(verbatim: value).font(.system(size: 32, weight: .semibold)).monospacedDigit()
                Text(verbatim: more).font(.footnote).foregroundStyle(.secondary)
            }
            .lineLimit(1).minimumScaleFactor(0.6).frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
        }
    }
}
private func time(_ minutes: Double?) -> String { minutes.map { "\(Int($0) / 60):" + String(format: "%02d", Int($0) % 60) } ?? "–" }
private func value(_ kind: String, _ name: LocalizedStringKey, _ about: LocalizedStringKey, _ view: @escaping (Snapshot?) -> ValueView) -> some WidgetConfiguration {
    StaticConfiguration(kind: kind, provider: Provider()) { m in
        view(m.snapshot).containerBackground(for: .widget) { Color(uiColor: .systemBackground) }.environment(\.locale, m.snapshot?.language.map(Locale.init) ?? .current)
    }
    .configurationDisplayName(name).description(about).supportedFamilies([.systemSmall, .accessoryRectangular, .accessoryInline])
}

struct SleepWidget: Widget {
    var body: some WidgetConfiguration { value("sleep", "Sleep", "How long you slept.") { s in ValueView(icon: "moon.fill", name: "Sleep", value: time(s?.asleep), more: s?.sleep.map { "\(Int($0.rounded())) %" } ?? "") } }
}
struct BedWidget: Widget {
    var body: some WidgetConfiguration {
        value("bed", "Bedtime", "When to be in bed tonight.") { s in
            // From last night's data. The day after it would be wrong.
            let bed = s?.bed.flatMap { $0.timeIntervalSinceNow > -6 * 3_600 ? $0 : nil }
            return ValueView(icon: "bed.double.fill", name: "Bedtime", value: bed?.formatted(date: .omitted, time: .shortened) ?? "–", more: bed == nil ? "" : time(s?.need.map { $0 * 60 }))
        }
    }
}
struct HeartWidget: Widget {
    var body: some WidgetConfiguration { value("heart", "Heart", "Heart rate variability and resting pulse of the night.") { s in ValueView(icon: "waveform.path.ecg", name: "HRV", value: s?.variability.map { "\(Int($0.rounded())) ms" } ?? "–", more: s?.resting.map { "\($0) bpm" } ?? "") } }
}

// MARK: Control Center

@available(iOS 18, *) struct WaterControl: ControlWidget {
    var body: some ControlWidgetConfiguration { StaticControlConfiguration(kind: "water") { ControlWidgetButton(action: QuickWaterIntent()) { Label("Glass of water", systemImage: "drop.fill") } }.displayName("Glass of water") }
}
@available(iOS 18, *) struct CoffeeControl: ControlWidget {
    var body: some ControlWidgetConfiguration { StaticControlConfiguration(kind: "coffee") { ControlWidgetButton(action: QuickCoffeeIntent()) { Label("Coffee", systemImage: "cup.and.saucer.fill") } }.displayName("Coffee") }
}
@available(iOS 18, *) struct StartControl: ControlWidget {
    var body: some ControlWidgetConfiguration { StaticControlConfiguration(kind: "workout") { ControlWidgetButton(action: OpenWorkoutIntent()) { Label("Start a workout", systemImage: "figure.run") } }.displayName("Start a workout") }
}

// MARK: The workout on the Lock Screen

struct WorkoutActivity: Widget {
    var body: some WidgetConfiguration {
        ActivityConfiguration(for: WorkoutAttributes.self) { c in
            VStack(spacing: 12) {
                HStack(spacing: 8) {
                    Image(systemName: c.attributes.icon); Text(verbatim: c.attributes.name)
                    Spacer(minLength: 8)
                    Clock(state: c.state).font(.title2.weight(.semibold)).multilineTextAlignment(.trailing)
                }
                .font(.headline)
                HStack(spacing: 14) { Values(state: c.state); Spacer(minLength: 0); Buttons(state: c.state) }
            }
            .lineLimit(1).padding(16).environment(\.locale, c.attributes.language.map(Locale.init) ?? .current)
        } dynamicIsland: { c in
            DynamicIsland {
                DynamicIslandExpandedRegion(.leading) { Label(c.attributes.name, systemImage: c.attributes.icon).font(.headline).lineLimit(1) }
                DynamicIslandExpandedRegion(.trailing) { Clock(state: c.state).font(.headline).multilineTextAlignment(.trailing) }
                DynamicIslandExpandedRegion(.bottom) { HStack(spacing: 14) { Values(state: c.state); Spacer(minLength: 0); Buttons(state: c.state) } }
            } compactLeading: { Image(systemName: c.attributes.icon) } compactTrailing: { Text(verbatim: c.state.pulse.map(String.init) ?? "–").monospacedDigit() } minimal: { Text(verbatim: c.state.pulse.map(String.init) ?? "–").monospacedDigit().minimumScaleFactor(0.6) }
        }
    }

    private struct Clock: View {
        let state: WorkoutAttributes.ContentState
        var body: some View {
            if let p = state.pausedAt { Text(Duration.seconds(max(0, p.timeIntervalSince(state.start))), format: .time(pattern: .hourMinuteSecond)).monospacedDigit().opacity(0.6) }
            else { Text(timerInterval: state.start...state.start.addingTimeInterval(86_400), countsDown: false).monospacedDigit() }
        }
    }
    private struct Values: View {
        let state: WorkoutAttributes.ContentState
        var body: some View {
            HStack(spacing: 14) {
                Label { Text(verbatim: state.pulse.map(String.init) ?? "–") } icon: { Image(systemName: "heart.fill").foregroundStyle(.red) }
                if let end = state.restUntil, end > .now { Label { Text(timerInterval: .now...end, countsDown: true).frame(maxWidth: 64) } icon: { Image(systemName: "hourglass") } }
                else if let m = state.meters { Text(Measurement(value: m, unit: UnitLength.meters).formatted(.measurement(width: .abbreviated, usage: .road))) }
                else if let k = state.kcal { Text(verbatim: "\(k) kcal") }
            }
            .font(.title3.weight(.semibold)).monospacedDigit()
        }
    }
    private struct Buttons: View {
        let state: WorkoutAttributes.ContentState
        var body: some View {
            HStack(spacing: 8) {
                if let end = state.restUntil, end > .now {
                    Button(intent: LongerRestIntent()) { Text(verbatim: "+15 s") }
                    Button(intent: SkipRestIntent()) { Image(systemName: "forward.end.fill") }.accessibilityLabel("Skip the rest")
                } else {
                Button(intent: LapIntent()) { Image(systemName: "flag.fill") }.accessibilityLabel("Lap")
                Button(intent: PauseWorkoutIntent()) { Image(systemName: state.pausedAt == nil ? "pause.fill" : "play.fill") }.accessibilityLabel(state.pausedAt == nil ? "Pause" : "Go on")
                }
            }
            .buttonStyle(.bordered).tint(.primary)
        }
    }
}
