import Engine
import SwiftUI
import Vault

extension Model {
    /// Days in a row on which every daily goal was reached.
    var goalStreak: Int {
        let goals = wishes.goals.filter { [.sleep, .steps, .energy, .water].contains($0.kind) }, today = Calendar.current.startOfDay(for: .now)
        guard !goals.isEmpty else { return 0 }
        return Streak.days(until: 0) { i in
            guard i > -400, let d = Calendar.current.date(byAdding: .day, value: i, to: today), days[d] != nil else { return nil }
            return goals.allSatisfy { g in (reached(g.kind, on: d) ?? 0) >= g.target }
        }
    }
    /// Weeks in a row with a workout. Days would punish rest.
    var trainedWeeks: Int {
        guard let week = Calendar.current.dateInterval(of: .weekOfYear, for: .now)?.start else { return 0 }
        return Streak.days(until: 0) { i in
            guard i > -200, let from = Calendar.current.date(byAdding: .weekOfYear, value: i, to: week) else { return false }
            return (0..<7).contains { n in Calendar.current.date(byAdding: .day, value: n, to: from).map { !workouts(on: $0).isEmpty } ?? false }
        }
    }
    var trainedDays: Int {
        let today = Calendar.current.startOfDay(for: .now)
        return Streak.days(until: 0) { i in i > -400 ? Calendar.current.date(byAdding: .day, value: i, to: today).map { !workouts(on: $0).isEmpty } : false }
    }
}

extension Model {
    /// Every day with a workout, and whether it belongs to the weeks in a row that still go on.
    var flames: [Date: Bool] {
        let weeks = trainedWeeks, start = Calendar.current.dateInterval(of: .weekOfYear, for: .now)?.start ?? .now
        // The week that has just begun may still be empty, so one more counts back.
        let first = weeks < 2 ? Date.distantFuture : Calendar.current.date(byAdding: .weekOfYear, value: -weeks, to: start) ?? start
        return Dictionary(uniqueKeysWithValues: days.keys.filter { !workouts(on: $0).isEmpty }.map { ($0, $0 >= first) })
    }
}

/// A small glowing flame in the corner of the calendar with what has gone on for longest. When it ends it just isn't there.
struct Flame: View {
    static let fire = LinearGradient(colors: [Color(dark: 0xFFC24A, light: 0xFFB02E), Color(dark: 0xFF6A2B, light: 0xFF5A1F)], startPoint: .top, endPoint: .bottom)
    @Environment(Model.self) private var model
    @Environment(\.accessibilityReduceMotion) private var isStill
    @Environment(\.isInFront) private var isInFront
    @State private var isOpen = false

    var body: some View {
        let all = [(model.trainedWeeks, 2, tr("Trained, weeks in a row")), (model.trainedDays, 3, tr("Trained, days in a row")), (model.goalStreak, 2, tr("All goals, days in a row"))].filter { $0.0 >= $0.1 }
        if let first = all.first {
            Button { isOpen = true } label: {
                HStack(spacing: 5) {
                    TimelineView(.animation(minimumInterval: 1 / 20, paused: isStill || !isInFront)) { t in
                        // Two waves that never meet at the same place look like fire and not like a pulse.
                        let s = t.date.timeIntervalSinceReferenceDate, wave = sin(s * 2.1) * 0.5 + sin(s * 3.7) * 0.3
                        Image(systemName: "flame.fill").font(.system(size: 19, weight: .semibold))
                            .foregroundStyle(Self.fire)
                            .scaleEffect(x: 1 - wave * 0.03, y: 1 + wave * 0.06, anchor: .bottom)
                            .shadow(color: Color(dark: 0xFF7A2F, light: 0xFF7A2F).opacity(0.5 + wave * 0.18), radius: 7 + wave * 2.5)
                    }
                    Text(verbatim: "\(first.0)").font(.title3.weight(.bold)).monospacedDigit()
                }
                .padding(.horizontal, 8).frame(minWidth: 44, minHeight: 44).contentShape(.rect)
            }
            .buttonStyle(CardPress()).accessibilityElement(children: .ignore).accessibilityLabel(Text(verbatim: first.2)).accessibilityValue(Text(verbatim: "\(first.0)")).accessibilityAddTraits(.isButton)
            .popover(isPresented: $isOpen) {
                VStack(spacing: 10) { ForEach(all, id: \.2) { n, _, words in HStack(spacing: 18) { Text(verbatim: words); Spacer(minLength: 0); Text(verbatim: "\(n)").fontWeight(.bold).monospacedDigit() } } }
                    .font(.subheadline).lineLimit(1).fixedSize().padding(16).presentationCompactAdaptation(.popover)
            }
        }
    }
}

struct TrainingPage: View {
    @Environment(Model.self) private var model
    @State private var day = Calendar.current.startOfDay(for: .now)
    @State private var shown = Date.now
    @State private var isStarting = false

    var body: some View {
        let workouts = model.workouts(on: day), flames = model.flames
        SettingsForm(tr("Training"), small: shown.formatted(.inApp.month(.wide).year()), mood: .sea) { Flame() } content: {
            HomeCalendar(used: Set(flames.keys), selection: $day, named: $shown, flames: flames).padding(.bottom, -18)
            VStack(spacing: 10) {
                if let r = model.days[day] { NavigationLink { ScorePage(score: .strain, day: day) } label: { PlanTile(day: day, record: r) }.buttonStyle(CardPress()) }
                ForEach(workouts, id: \.startTs) { w in NavigationLink { WorkoutPage(workout: w) } label: { WorkoutTile(workout: w, isPlain: true) }.buttonStyle(CardPress()) }
                if Calendar.current.isDateInToday(day) { start }
                else if workouts.isEmpty { Text("No workout on this day.").font(.subheadline).foregroundStyle(.secondary).frame(maxWidth: .infinity).padding(.vertical, 6) }
                CardFlow {
                    if let load = model.load { NavigationLink { FitnessPage() } label: { LoadTile(load: load) }.buttonStyle(CardPress()).isSmallCard() }
                    WeekOfTraining(day: day).isSmallCard()
                }
                QuickRow {
                    QuickTile("Fitness", "figure.run", .health) { FitnessPage() }
                    QuickTile("Goals", "target", .strain) { GoalsPage() }
                    QuickTile("Zones", "heart.fill", .heart) { ZonesPage() }
                }
            }
            WeeksCard("Strain", day: day, tone: .strain, value: { Score.strain.value($0) }) { $0.digits(1) }
        }
        .sheet(isPresented: $isStarting) { StartWorkoutPage().environment(model) }
    }

    private var start: some View {
        let sport = model.training.session?.sport
        return Button { if sport == nil { isStarting = true } else { model.training.isPresented = true } } label: {
            HStack(spacing: 10) {
                Image(systemName: sport.map(Sports.icon) ?? "play.fill").foregroundStyle(.secondary).accessibilityHidden(true)
                Text(sport == nil ? "Start a workout" : "Back to the workout")
                Spacer(minLength: 0)
                CardChevron()
            }
            .font(.subheadline.weight(.semibold)).lineLimit(1).padding(.horizontal, 14).frame(height: 52).cardSurface()
        }
        .buttonStyle(CardPress())
    }
}

/// How hard this week is against the last four.
private struct LoadTile: View {
    let load: TrainingLoad
    @Environment(\.tones) private var tones
    var body: some View {
        let top = max(load.week, load.month, 1) * 1.15
        Tile("Training load", "chart.bar.fill") {
            Figure(load.standing.word, font: .title3)
            Spacer(minLength: 0)
            VStack(spacing: 9) { line(tr("7 days"), load.week, top, tones(.strain)); line(tr("4 weeks"), load.month, top, Color.primary.opacity(0.35)) }
        }
    }
    private func line(_ name: String, _ v: Double, _ top: Double, _ color: Color) -> some View {
        VStack(spacing: 4) {
            HStack { Text(verbatim: name).foregroundStyle(.secondary); Spacer(minLength: 4); Text(verbatim: v.digits(1)).fontWeight(.semibold).monospacedDigit() }.font(.caption).lineLimit(1).minimumScaleFactor(0.7)
            Gauge(part: v / top, color: color)
        }
    }
}

/// The time trained in the week of the picked day, one bar for each day.
private struct WeekOfTraining: View {
    let day: Date
    @Environment(Model.self) private var model
    @Environment(\.tones) private var tones
    var body: some View {
        let start = Calendar.current.dateInterval(of: .weekOfYear, for: day)?.start ?? day, days = (0..<7).compactMap { Calendar.current.date(byAdding: .day, value: $0, to: start) }
        let minutes = days.map { d in model.workouts(on: d).reduce(0.0) { $0 + Double($1.endTs - $1.startTs) / 60 } }, count = days.reduce(0) { $0 + model.workouts(on: $1).count }
        Tile("Trained", "stopwatch.fill") {
            Headline(value: count == 0 ? "–" : minutes.reduce(0, +).hoursAndMinutes, caption: tr("Workouts this week: \(count)"), font: .title3)
            Spacer(minLength: 0)
            VStack(spacing: 4) {
                Bars(values: minutes, color: tones(.health), strong: nil).frame(height: 38)
                HStack(spacing: 5) { ForEach(days, id: \.self) { Text(verbatim: $0.formatted(.inApp.weekday(.narrow))).font(.caption2).foregroundStyle(.secondary).frame(maxWidth: .infinity) } }
            }
            .accessibilityHidden(true)
        }
    }
}
