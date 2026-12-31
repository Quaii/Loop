import ActivityKit
import AppIntents
import SwiftUI
import WidgetKit

@main struct PulseWidgets: WidgetBundle {
    var body: some Widget {
        ScoresWidget(); SleepWidget(); BedWidget(); HeartWidget(); NightWidget(); DayPulseWidget(); DialWidget(); LogWidget(); WorkoutActivity(); CardActivity()
        if #available(iOS 18, *) { WaterControl(); CoffeeControl(); StartControl(); CoachControl() }
    }
}

private struct Moment: TimelineEntry { let date: Date, snapshot: Snapshot? }

private struct Provider: TimelineProvider {
    func placeholder(in context: Context) -> Moment { Moment(date: .now, snapshot: .example) }
    func getSnapshot(in context: Context, completion: @escaping (Moment) -> Void) { completion(Moment(date: .now, snapshot: context.isPreview ? .example : Snapshot.saved)) }
    /// The app says when there is something new.
    func getTimeline(in context: Context, completion: @escaping (Timeline<Moment>) -> Void) { 
        let s = Snapshot.saved, bed = s?.bed.flatMap { $0 > .now ? $0 : nil }
        // Once more at bedtime, so that the countdown ends.
        completion(Timeline(entries: [Moment(date: .now, snapshot: s)] + (bed.map { [Moment(date: $0, snapshot: s)] } ?? []), policy: .after(.now + 3_600)))
    }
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
                if s == nil { Text("Open Loop once").font(.caption).foregroundStyle(.secondary) }
            }
        default:
            VStack(spacing: 6) {
                ring("Recovery", number(s?.recovery), (s?.recovery ?? 0) / 100, tint, 84)
                if s == nil { Text("Open Loop once").font(.caption2).foregroundStyle(.secondary) }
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
                Circle().trim(from: 0, to: min(max(part, 0), 1)).stroke(color, style: StrokeStyle(lineWidth: 7, lineCap: .round)).rotationEffect(.degrees(-90)).widgetAccentable()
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
    /// Counts down to this moment instead of the small words.
    var until: Date?
    private var small: Text { if let until, until > .now { Text("in \(Text(until, style: .relative))") } else { Text(verbatim: more) } }
    @Environment(\.widgetFamily) private var family
    var body: some View {
        switch family {
        case .accessoryInline: Label { Text(verbatim: value) } icon: { Image(systemName: icon) }
        case .accessoryRectangular:
            VStack(alignment: .leading, spacing: 1) {
                Label { Text(name) } icon: { Image(systemName: icon) }.font(.caption)
                Text(verbatim: value).font(.title2.weight(.semibold)).monospacedDigit()
                if !more.isEmpty || until != nil { small.font(.caption2).foregroundStyle(.secondary) }
            }
            .lineLimit(1).minimumScaleFactor(0.6).frame(maxWidth: .infinity, alignment: .leading)
        default:
            VStack(alignment: .leading, spacing: 4) {
                Label { Text(name) } icon: { Image(systemName: icon).widgetAccentable() }.font(.subheadline.weight(.semibold)).foregroundStyle(.secondary)
                Spacer(minLength: 0)
                Text(verbatim: value).font(.system(size: 32, weight: .semibold)).monospacedDigit()
                small.font(.footnote).foregroundStyle(.secondary)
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
            return ValueView(icon: "bed.double.fill", name: "Bedtime", value: bed?.formatted(date: .omitted, time: .shortened) ?? "–", more: bed == nil ? "" : time(s?.need.map { $0 * 60 }), until: bed)
        }
    }
}
struct HeartWidget: Widget {
    var body: some WidgetConfiguration { value("heart", "Heart", "Heart rate variability and resting pulse of the night.") { s in ValueView(icon: "waveform.path.ecg", name: "HRV", value: s?.variability.map { "\(Int($0.rounded())) ms" } ?? "–", more: s?.resting.map { "\($0) bpm" } ?? "") } }
}

// MARK: Pictures of the day

private func picture<V: View>(_ kind: String, _ name: LocalizedStringKey, _ about: LocalizedStringKey, _ sizes: [WidgetFamily], _ view: @escaping (Snapshot?, Date) -> V) -> some WidgetConfiguration {
    StaticConfiguration(kind: kind, provider: Provider()) { m in
        view(m.snapshot, m.date).containerBackground(for: .widget) { Color(uiColor: .systemBackground) }.environment(\.locale, m.snapshot?.language.map(Locale.init) ?? .current)
    }
    .configurationDisplayName(name).description(about).supportedFamilies(sizes)
}
private func clock(_ t: Int) -> String { Date(timeIntervalSince1970: Double(t)).formatted(date: .omitted, time: .shortened) }
private let violet = Color(red: 0.56, green: 0.48, blue: 1), blue = Color(red: 0.24, green: 0.61, blue: 1), red = Color(red: 0.95, green: 0.35, blue: 0.4)

/// The night with its stages, and the moon of that night.
struct NightWidget: Widget {
    var body: some WidgetConfiguration { picture("night", "Night", "The stages of your night, with the moon.", [.systemMedium]) { s, _ in NightView(s: s) } }
}
private struct NightView: View {
    let s: Snapshot?
    var body: some View {
        let night = s?.night ?? [], from = night.first?[0] ?? 0, to = max(night.last?[1] ?? 1, from + 1)
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 6) {
                Text(verbatim: time(s?.asleep)).font(.title2.weight(.semibold)).monospacedDigit()
                Text("Sleep").font(.subheadline).foregroundStyle(.secondary)
                Spacer(minLength: 0)
                Image(systemName: Moon.symbol(Date(timeIntervalSince1970: Double(from)))).font(.title3).foregroundStyle(violet).opacity(night.isEmpty ? 0 : 1).accessibilityHidden(true)
            }
            if night.isEmpty { Spacer(minLength: 0); Text("No night yet").font(.footnote).foregroundStyle(.secondary); Spacer(minLength: 0) }
            else {
                GeometryReader { g in
                    let w = g.size.width / Double(to - from), row = (g.size.height - 7) / 3
                    ForEach(night.indices, id: \.self) { i in
                        let p = night[i]
                        RoundedRectangle(cornerRadius: 2.5).fill(violet.opacity([0.3, 0.62, 0.8, 1][min(max(p[2], 0), 3)])).frame(width: max(Double(p[1] - p[0]) * w - 1, 1.5), height: 7).offset(x: Double(p[0] - from) * w, y: Double(p[2]) * row).widgetAccentable()
                    }
                }
                .environment(\.layoutDirection, .leftToRight).accessibilityHidden(true)
                HStack { Text(verbatim: clock(from)); Spacer(); Text(verbatim: clock(to)) }.font(.caption2).foregroundStyle(.secondary).monospacedDigit().environment(\.layoutDirection, .leftToRight)
            }
        }
        .lineLimit(1).frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }
}
enum Moon {
    /// One of the eight pictures, counted from a new moon that is known.
    static func symbol(_ d: Date) -> String {
        let month = 29.530588853, days = (d.timeIntervalSince1970 - 947_182_440) / 86_400, part = (days / month).truncatingRemainder(dividingBy: 1), p = part < 0 ? part + 1 : part
        return "moonphase." + ["new.moon", "waxing.crescent", "first.quarter", "waxing.gibbous", "full.moon", "waning.gibbous", "last.quarter", "waning.crescent"][Int((p * 8).rounded()) % 8]
    }
}

/// The pulse since midnight.
struct DayPulseWidget: Widget {
    var body: some WidgetConfiguration { picture("pulse", "Heart rate", "Your heart rate today.", [.systemSmall, .systemMedium]) { s, now in DayPulseView(s: s, now: now) } }
}
private struct DayPulseView: View {
    let s: Snapshot?, now: Date
    var body: some View {
        // Yesterday's line would look like today's.
        let all = s?.pulseDay.map { Calendar.current.isDate($0, inSameDayAs: now) } == true ? s?.pulse ?? [] : [], low = all.map { $0[1] }.min() ?? 0, high = max(all.map { $0[1] }.max() ?? 1, low + 1)
        VStack(alignment: .leading, spacing: 4) {
            Label { Text("Heart rate") } icon: { Image(systemName: "heart.fill") }.font(.subheadline.weight(.semibold)).foregroundStyle(.secondary)
            Text(verbatim: all.isEmpty ? "–" : "\(low) – \(high)").font(.title2.weight(.semibold)).monospacedDigit()
            GeometryReader { g in
                let at = { (p: [Int]) in CGPoint(x: (Double(p[0]) + 0.5) / 48 * g.size.width, y: (1 - Double(p[1] - low) / Double(high - low)) * (g.size.height - 4) + 2) }
                Path { path in
                    for (i, p) in all.enumerated() { if i > 0, all[i - 1][0] == p[0] - 1 { path.addLine(to: at(p)) } else { path.move(to: at(p)) } }
                }
                .stroke(red, style: StrokeStyle(lineWidth: 2, lineCap: .round, lineJoin: .round)).widgetAccentable()
            }
            .environment(\.layoutDirection, .leftToRight).accessibilityHidden(true)
        }
        .lineLimit(1).minimumScaleFactor(0.6).frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }
}

/// Twenty-four hours as a dial, midnight on top: the night, the workouts, and when to be in bed.
struct DialWidget: Widget {
    var body: some WidgetConfiguration { picture("dial", "24 hours", "Your night, your workouts and your bedtime on a dial.", [.systemSmall]) { s, now in DialView(s: s, now: now) } }
}
private struct DialView: View {
    /// On a tinted Home Screen every color becomes the same one, so an edge would only make the dot larger.
    @Environment(\.widgetRenderingMode) private var mode
    let s: Snapshot?, now: Date
    private func part(_ d: Date) -> Double { d.timeIntervalSince(Calendar.current.startOfDay(for: d)) / 86_400 }
    private func part(_ t: Int) -> Double { part(Date(timeIntervalSince1970: Double(t))) }

    var body: some View {
        let bed = s?.bed.flatMap { $0.timeIntervalSince(now) > -6 * 3_600 ? $0 : nil }, isToday = s?.pulseDay.map { Calendar.current.isDate($0, inSameDayAs: now) } == true
        ZStack {
            Circle().stroke(Color.primary.opacity(0.1), lineWidth: 11)
            if isToday, let n = s?.night, let a = n.first?[0], let b = n.last?[1] { arc(part(a), part(b), violet) }
            if isToday { ForEach(s?.workouts ?? [], id: \.self) { w in arc(part(w[0]), part(w[1]), blue) } }
            if let bed { dot(part(bed), violet, 9) }
            dot(part(now), .primary, 7)
            VStack(spacing: 1) {
                Image(systemName: "bed.double.fill").font(.caption2).foregroundStyle(.secondary).accessibilityLabel("Bedtime")
                Text(verbatim: bed?.formatted(date: .omitted, time: .shortened) ?? "–").font(.headline).monospacedDigit().lineLimit(1).minimumScaleFactor(0.6)
            }
            .padding(.horizontal, 20)
        }
        .padding(6).frame(maxWidth: .infinity, maxHeight: .infinity)
    }
    /// An arc may go past midnight.
    private func arc(_ a: Double, _ b: Double, _ c: Color) -> some View { Circle().trim(from: 0, to: b >= a ? b - a : b - a + 1).stroke(c, style: StrokeStyle(lineWidth: 11, lineCap: .round)).rotationEffect(.degrees(a * 360 - 90)).widgetAccentable() }
    private func dot(_ p: Double, _ c: Color, _ size: CGFloat) -> some View {
        GeometryReader { g in let r = min(g.size.width, g.size.height) / 2, w = p * 2 * .pi - .pi / 2; Circle().fill(c).stroke(mode == .fullColor ? Color(uiColor: .systemBackground) : .clear, lineWidth: 2).frame(width: size, height: size).position(x: g.size.width / 2 + cos(w) * r, y: g.size.height / 2 + sin(w) * r) }
    }
}

// MARK: Logging

/// Water, coffee and the mood with one tap, without opening the app. The app takes it over the next time it runs.
struct LogWidget: Widget {
    private struct Now: TimelineEntry { let date: Date, state: LogState }
    private struct Source: TimelineProvider {
        private static let example = LogState(day: .now, water: 1_250, caffeine: 95, mood: 4)
        func placeholder(in context: Context) -> Now { Now(date: .now, state: Self.example) }
        func getSnapshot(in context: Context, completion: @escaping (Now) -> Void) { completion(Now(date: .now, state: context.isPreview ? Self.example : .now())) }
        func getTimeline(in context: Context, completion: @escaping (Timeline<Now>) -> Void) {
            // A new day begins with nothing.
            let next = Calendar.current.date(byAdding: .day, value: 1, to: Calendar.current.startOfDay(for: .now)) ?? .now + 86_400
            completion(Timeline(entries: [Now(date: .now, state: .now()), Now(date: next, state: .now(next))], policy: .after(next + 60)))
        }
    }
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "log", provider: Source()) { m in
            LogView(s: m.state).containerBackground(for: .widget) { Color(uiColor: .systemBackground) }.environment(\.locale, m.state.language.map(Locale.init) ?? .current)
        }
        .configurationDisplayName("Quick log").description("Water, coffee and your mood with one tap.").supportedFamilies([.systemSmall, .systemMedium])
    }
}
private struct LogView: View {
    let s: LogState
    @Environment(\.widgetFamily) private var family
    var body: some View {
        let water = drink(QuickWaterIntent(), "drop.fill", "Water", "\(Int(s.water)) ml", blue), coffee = drink(QuickCoffeeIntent(), "cup.and.saucer.fill", "Coffee", "\(Int(s.caffeine)) mg", .orange)
        if family == .systemSmall { VStack(spacing: 8) { water; coffee } }
        else {
            VStack(spacing: 10) {
                HStack(spacing: 8) { water; coffee }
                HStack(spacing: 0) {
                    ForEach(1...5, id: \.self) { m in
                        Button(intent: QuickMoodIntent(m)) { MoodButton(mood: m, isPicked: s.mood == m) }.buttonStyle(.plain).frame(maxWidth: .infinity).accessibilityLabel("Mood \(m) of 5")
                    }
                }
            }
        }
    }
    private func drink(_ what: some AppIntent, _ icon: String, _ name: LocalizedStringKey, _ amount: String, _ color: Color) -> some View {
        Button(intent: what) {
            HStack(spacing: 8) {
                Image(systemName: icon).font(.body.weight(.semibold)).foregroundStyle(color).frame(width: 22).widgetAccentable()
                VStack(alignment: .leading, spacing: 0) { Text(name).font(.subheadline.weight(.semibold)); Text(verbatim: amount).font(.caption).foregroundStyle(.secondary).monospacedDigit().contentTransition(.numericText()) }
                Spacer(minLength: 0)
            }
            .lineLimit(1).minimumScaleFactor(0.7).padding(.horizontal, 12).frame(maxWidth: .infinity, maxHeight: .infinity).background(Color.primary.opacity(0.08), in: .rect(cornerRadius: 14))
        }
        .buttonStyle(.plain)
    }
}
private struct MoodButton: View {
    let mood: Int, isPicked: Bool
    @Environment(\.widgetRenderingMode) private var mode
    var body: some View {
        // Tinted, light and dark both turn into one color. There the picked face is a ring instead of a full circle.
        let isFull = isPicked && mode == .fullColor
        FaceDrawing(mood: mood, ink: isFull ? Color(uiColor: .systemBackground) : .primary).frame(width: 38, height: 38).background(Color.primary.opacity(isFull ? 1 : 0.08), in: .circle)
            .overlay { if isPicked, !isFull { Circle().strokeBorder(.primary, lineWidth: 2) } }.contentShape(.circle)
    }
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

@available(iOS 18, *) struct CoachControl: ControlWidget {
    var body: some ControlWidgetConfiguration { StaticControlConfiguration(kind: "coach") { ControlWidgetButton(action: OpenCoachIntent()) { Label("Ask the coach", systemImage: "sparkles") } }.displayName("Ask the coach") }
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
                DynamicIslandExpandedRegion(.leading) { IslandIcon(name: c.attributes.icon, color: .primary) }
                DynamicIslandExpandedRegion(.trailing) { Clock(state: c.state).modifier(IslandValue()) }
                DynamicIslandExpandedRegion(.bottom) { HStack(spacing: 14) { Values(state: c.state); Spacer(minLength: 0); Buttons(state: c.state) }.lineLimit(1).padding(.top, 6) }
            } compactLeading: { Image(systemName: c.attributes.icon) } compactTrailing: { Text(verbatim: c.state.pulse.map(String.init) ?? "–").monospacedDigit() } minimal: { Text(verbatim: c.state.pulse.map(String.init) ?? "–").monospacedDigit().minimumScaleFactor(0.6) }.roomy()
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

// MARK: The open Dynamic Island

/// Its ends are as round as it is high, so nothing may stand close to a corner. Beside the camera there is only room for an icon and a value; words go below, over the whole width.
private extension DynamicIsland {
    func roomy() -> DynamicIsland { contentMargins(.horizontal, 28, for: .expanded).contentMargins(.top, 16, for: .expanded).contentMargins(.bottom, 22, for: .expanded) }
}
private struct IslandIcon: View {
    let name: String, color: Color
    var body: some View { Image(systemName: name).font(.title2.weight(.semibold)).foregroundStyle(color).frame(height: 34, alignment: .leading).accessibilityHidden(true) }
}
private struct IslandValue: ViewModifier {
    func body(content: Content) -> some View { content.font(.title2.weight(.semibold)).multilineTextAlignment(.trailing).lineLimit(1).minimumScaleFactor(0.6).frame(height: 34, alignment: .trailing) }
}

// MARK: Syncing, bed and the alarm on the Lock Screen

struct CardActivity: Widget {
    var body: some WidgetConfiguration {
        ActivityConfiguration(for: CardAttributes.self) { c in
            let look = CardLook(c)
            VStack(spacing: 12) {
                HStack(spacing: 8) {
                    Image(systemName: look.icon).foregroundStyle(look.color); look.title
                    Spacer(minLength: 8)
                    look.value.font(.title2.weight(.semibold))
                }
                .font(.headline)
                if let d = look.detail { d.font(.subheadline).foregroundStyle(.secondary).frame(maxWidth: .infinity, alignment: .leading) }
                look.below
            }
            .lineLimit(1).padding(16).environment(\.locale, c.attributes.language.map(Locale.init) ?? .current)
        } dynamicIsland: { c in
            let look = CardLook(c), locale = c.attributes.language.map(Locale.init) ?? .current
            return DynamicIsland {
                DynamicIslandExpandedRegion(.leading) { IslandIcon(name: look.icon, color: look.color) }
                DynamicIslandExpandedRegion(.trailing) { look.value.modifier(IslandValue()).environment(\.locale, locale) }
                DynamicIslandExpandedRegion(.bottom) {
                    VStack(spacing: 10) {
                        HStack(spacing: 8) { look.title.font(.headline); Spacer(minLength: 0); look.detail?.font(.subheadline).foregroundStyle(.secondary) }
                        look.below
                    }
                    .lineLimit(1).minimumScaleFactor(0.75).padding(.top, 4).environment(\.locale, locale)
                }
            } compactLeading: { Image(systemName: look.icon).foregroundStyle(look.color) } compactTrailing: { look.small.environment(\.locale, locale) } minimal: { if let v = look.minimal { Text(verbatim: v).monospacedDigit().minimumScaleFactor(0.5) } else { Image(systemName: look.icon).foregroundStyle(look.color) } }.roomy()
        }
    }
}

private struct CardLook {
    let kind: CardAttributes.Kind, state: CardAttributes.ContentState, isOld: Bool
    init(_ c: ActivityViewContext<CardAttributes>) { kind = c.attributes.kind; state = c.state; isOld = c.isStale }

    /// Runs towards a time that is still ahead. iOS draws it again as soon as that is over.
    private var goal: Date? { state.until.flatMap { !isOld && $0 > .now && (kind == .bed || state.isSnoozed) ? $0 : nil } }

    var icon: String {
        switch kind { case .sync: state.isDone ? "checkmark" : "arrow.triangle.2.circlepath"; case .bed: "moon.zzz.fill"; case .alarm: goal == nil ? "alarm.fill" : "zzz"; case .always: state.main?.icon ?? "heart.fill" }
    }
    var color: Color { switch kind { case .sync: .green; case .bed: Color(red: 0.62, green: 0.55, blue: 1); case .alarm: .orange; case .always: Self.color(state.main?.tone) } }
    static func color(_ tone: String?) -> Color {
        switch tone { case "pulse": .red; case "green": .green; case "yellow": .yellow; case "strain": .blue; case "steps": Color(red: 0.65, green: 0.85, blue: 0.2); case "energy": .teal; case "bed": Color(red: 0.62, green: 0.55, blue: 1); default: .primary }
    }
    /// The value where there is only room for one thing.
    var minimal: String? { kind == .always && state.main?.tone == "pulse" ? state.main?.text : nil }
    var title: Text { if kind == .always { Text(verbatim: state.main?.name ?? "") } else { Text(name) } }
    /// Says more than the value beside it, or nothing.
    var detail: Text? {
        guard goal != nil, let u = state.until else { return nil }
        return Text(kind == .bed ? "In bed by" : "Alarm") + Text(verbatim: " ") + Text(u, style: .time)
    }
    private var name: LocalizedStringKey {
        switch kind {
        case .always: ""
        case .sync: state.isDone ? "Synced" : isOld ? "Waiting for the band" : "Syncing"
        case .bed: "Time for bed"
        case .alarm: goal == nil ? "Time to get up" : "Snoozed"
        }
    }
    private var share: Double {
        guard let a = state.from, let b = state.until, a < .now else { return 0 }
        return min(max(b.timeIntervalSince(a) / Date.now.timeIntervalSince(a), 0), 1)
    }
    private func countdown(_ end: Date) -> some View { Text(timerInterval: Date.now...max(end, .now), countsDown: true).monospacedDigit().multilineTextAlignment(.trailing) }

    @ViewBuilder var value: some View {
        if kind == .always { always }
        else if kind == .sync { if !state.isDone { Text(share, format: .percent.precision(.fractionLength(0))).monospacedDigit() } }
        else if let goal { countdown(goal).frame(maxWidth: 96, alignment: .trailing) }
        else if let u = state.until { Text(u, format: .dateTime.hour().minute()).monospacedDigit() }
    }
    @ViewBuilder var small: some View {
        if kind == .always { always.minimumScaleFactor(0.7) }
        else if kind == .sync { if state.isDone { EmptyView() } else { Text(share, format: .percent.precision(.fractionLength(0))).monospacedDigit() } }
        else if let goal { countdown(goal).frame(maxWidth: 46) }
        else if let u = state.until { Text(u, format: .dateTime.hour().minute()).monospacedDigit().fixedSize() }
    }
    /// An old pulse is no pulse.
    private var always: some View { Text(verbatim: isOld && state.main?.tone == "pulse" ? "–" : state.main?.text ?? "–").monospacedDigit() }
    @ViewBuilder var below: some View {
        switch kind {
        case .sync: if !state.isDone { ProgressView(value: share).tint(color) }
        case .bed:
            if let goal, let from = state.from, from < goal { ProgressView(timerInterval: from...goal, countsDown: false) { EmptyView() } currentValueLabel: { EmptyView() }.tint(color) }
        case .always:
            if let others = state.others, !others.isEmpty {
                HStack(spacing: 10) {
                    ForEach(others, id: \.name) { v in
                        HStack(spacing: 5) { Image(systemName: v.icon).imageScale(.small).foregroundStyle(Self.color(v.tone)); Text(verbatim: v.text).fontWeight(.semibold).monospacedDigit() }
                            .frame(maxWidth: .infinity, alignment: v == others.first ? .leading : v == others.last ? .trailing : .center).accessibilityElement(children: .ignore).accessibilityLabel(Text(verbatim: "\(v.name) \(v.text)"))
                    }
                }
                .font(.subheadline).lineLimit(1).minimumScaleFactor(0.7)
            }
        case .alarm:
            if goal == nil {
                HStack(spacing: 10) {
                    if state.snooze != nil { Button(intent: SnoozeIntent()) { Text("Snooze").font(.headline).frame(maxWidth: .infinity) } }
                    Button(intent: StopAlarmIntent()) { Text("Stop").font(.headline).frame(maxWidth: .infinity) }
                }
                .lineLimit(1).minimumScaleFactor(0.7).buttonStyle(.bordered).tint(.primary)
            }
        }
    }
}
