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

/// A small glowing flame in the corner of the calendar with what has gone on for longest. When it ends it just isn't there.
struct Flame: View {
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
                            .foregroundStyle(LinearGradient(colors: [Color(dark: 0xFFC24A, light: 0xFFB02E), Color(dark: 0xFF6A2B, light: 0xFF5A1F)], startPoint: .top, endPoint: .bottom))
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

    var body: some View {
        let workouts = model.workouts(on: day), load = model.load
        SettingsForm(tr("Training"), small: shown.formatted(.inApp.month(.wide).year()), mood: .sea) { Flame() } content: {
            HomeCalendar(used: Set(model.days.keys.filter { !model.workouts(on: $0).isEmpty }), selection: $day, named: $shown).padding(.bottom, -18)
            VStack(spacing: 10) {
                if let r = model.days[day] { NavigationLink { ScorePage(score: .strain, day: day) } label: { PlanTile(day: day, record: r) }.buttonStyle(CardPress()) }
                ForEach(workouts, id: \.startTs) { w in NavigationLink { WorkoutPage(workout: w) } label: { WorkoutTile(workout: w, isPlain: true) }.buttonStyle(CardPress()) }
                if workouts.isEmpty { Text("No workout on this day.").font(.subheadline).foregroundStyle(.secondary).frame(maxWidth: .infinity).padding(.vertical, 6) }
            }
            SettingsSection {
                if let load {
                    LabeledContent("Training load") { Text(load.standing.name) }
                    LabeledContent("Last 7 days") { Text(verbatim: load.week.digits(1)).monospacedDigit() }
                    LabeledContent("Last 4 weeks") { Text(verbatim: load.month.digits(1)).monospacedDigit() }
                }
                PageLink { FitnessPage() } label: { Text("Fitness") }
                PageLink { GoalsPage() } label: { Text("Goals") }
            }
            WeeksCard("Strain", top: 21, marks: [0, 10, 20], day: day, tone: .strain, value: { Score.strain.value($0) }) { $0.digits(1) }
        }
    }
}

/// All sports, with the ones used last on top.
struct SportChoice: View {
    @Binding var sport: String
    @Environment(Model.self) private var model
    @Environment(\.dismiss) private var dismiss
    @State private var search = ""

    var body: some View {
        let used = model.entries.compactMap { e in if case .workout(let s) = e.content { s.sport } else { nil } }.reduce(into: [String]()) { if !$0.contains($1), $0.count < 4, Sports.isKnown($1) { $0.append($1) } }
        let words = search.trimmingCharacters(in: .whitespaces), all = Sports.all.map(\.id).filter { words.isEmpty || Sports.name($0).localizedCaseInsensitiveContains(words) }
        SettingsForm(Text("Sport"), mood: .sea) {
            if words.isEmpty, !used.isEmpty { SettingsSection { ForEach(used, id: \.self, content: row) } }
            if !all.isEmpty { SettingsSection { ForEach(all, id: \.self, content: row) } }
        }
        .searchable(text: $search, placement: .navigationBarDrawer(displayMode: .always))
    }
    private func row(_ id: String) -> some View {
        ChoiceRow(isPicked: sport == id) { sport = id; dismiss() } label: { HStack(spacing: 12) { Image(systemName: Sports.icon(id)).foregroundStyle(.secondary).frame(width: 28); Text(verbatim: Sports.name(id)) }.lineLimit(1) }
    }
}
