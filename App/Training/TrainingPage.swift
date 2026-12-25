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

/// A small flame with what has gone on for a while. Nothing is lost loudly when it ends: it just isn't there.
struct Flames: View {
    @Environment(Model.self) private var model
    var body: some View {
        let all = [(model.trainedDays, 3, tr("Trained, days in a row")), (model.trainedWeeks, 2, tr("Trained, weeks in a row")), (model.goalStreak, 2, tr("All goals, days in a row"))].filter { $0.0 >= $0.1 }
        if !all.isEmpty {
            SettingsSection {
                ForEach(all, id: \.2) { n, _, words in
                    HStack(spacing: 12) {
                        Image(systemName: "flame.fill").foregroundStyle(Color(dark: 0xE8A06A, light: 0xD9834A)).frame(width: 24).accessibilityHidden(true)
                        Text(verbatim: words); Spacer(minLength: 6); Text(verbatim: "\(n)").font(.headline).monospacedDigit()
                    }
                    .lineLimit(1).minimumScaleFactor(0.7).accessibilityElement(children: .combine)
                }
            }
        }
    }
}

struct TrainingPage: View {
    @Environment(Model.self) private var model
    @State private var day = Calendar.current.startOfDay(for: .now)
    @State private var isStarting = false

    var body: some View {
        let workouts = model.workouts(on: day), load = model.load
        SettingsForm(Text("Training"), mood: .sea) {
            HomeCalendar(used: Set(model.days.keys.filter { !model.workouts(on: $0).isEmpty }), selection: $day).padding(.bottom, -18)
            VStack(spacing: 10) {
                if let r = model.days[day] { NavigationLink { ScorePage(score: .strain, day: day) } label: { PlanTile(day: day, record: r) }.buttonStyle(CardPress()) }
                ForEach(workouts, id: \.startTs) { w in NavigationLink { WorkoutPage(workout: w) } label: { WorkoutTile(workout: w) }.buttonStyle(CardPress()) }
                if workouts.isEmpty { Text("No workout on this day.").font(.subheadline).foregroundStyle(.secondary).frame(maxWidth: .infinity).padding(.vertical, 6) }
            }
            Flames()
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
        .toolbar { ToolbarItem(placement: .topBarTrailing) { Button { if model.training.session == nil { isStarting = true } else { model.training.isPresented = true } } label: { Image(systemName: model.training.session == nil ? "plus" : "figure.run") }.accessibilityLabel("Start a workout") } }
        .sheet(isPresented: $isStarting) { StartWorkoutPage() }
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
