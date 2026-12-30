import Engine
import SwiftUI
import Vault

extension Model {
    var ownSessions: [Session] { entries.compactMap { if case .workout(let s) = $0.content { s } else { nil } } }
}

/// The estimated most for one repetition of each exercise, workout after workout.
struct StrengthPage: View {
    @Environment(Model.self) private var model
    @Environment(\.tones) private var tones

    var body: some View {
        let all = LiftCourse.all(model.ownSessions), weeks = model.strengthWeeks(12), hasTime = weeks.contains { $0.value > 0 }
        SettingsForm(Text("Strength")) {
            if hasTime { StrengthTimeTile(weeks: weeks) }
            if all.isEmpty, hasTime { Note("Add your sets with their weight in a strength workout, and your lifts appear here too.") }
            else if all.isEmpty { Empty(icon: "dumbbell.fill", title: "No sets yet", text: "Start a strength workout and add your sets with their weight.") }
            else {
                VStack(spacing: 10) { ForEach(all) { card($0) } }
                Note("The most you could lift once, estimated from weight and repetitions. The best set of each workout counts.")
            }
        }
    }

    private func card(_ l: LiftCourse) -> some View {
        let last = l.points[l.points.count - 1], before = l.points.count > 1 ? l.points[0] : nil, change = before.map { last.best - $0.best } ?? 0
        return Tile(Text(verbatim: Lifts.name(l.exercise)), "dumbbell.fill", detail: last.at.date.formatted(.inApp.day().month(.abbreviated))) {
            Headline(value: Mass.text(last.best, 0), caption: before == nil ? tr("first time") : abs(change) < 0.5 ? tr("same as at the start") : (change > 0 ? "+" : "−") + Mass.text(abs(change), 0) + " " + tr("since the start"), isWide: true, font: .title2)
            if l.points.count > 2 { FlowChart(points: l.points.map { .init(at: $0.at.date, value: $0.best) }, color: tones(.strain), height: 70, margin: 14, least: 5) }
        }
    }
}

/// The best time over each distance, anywhere within a recorded route.
struct FastestPage: View {
    @Environment(Model.self) private var model
    @State private var found: [(sport: String, times: [FastestTime])]?

    var body: some View {
        SettingsForm(Text("Fastest distances")) {
            if let found {
                if found.isEmpty { Empty(icon: "stopwatch.fill", title: "No route yet", text: "Record a route of at least one kilometer.") }
                ForEach(found, id: \.sport) { sport, times in
                    SettingsSection {
                        ForEach(times) { t in
                            HStack(spacing: 8) {
                                Text(verbatim: Self.name(t.meters))
                                Spacer(minLength: 6)
                                Text(verbatim: t.at.date.formatted(.inApp.day().month(.abbreviated).year())).font(.footnote).foregroundStyle(Color.soft)
                                Text(verbatim: LiveWorkoutPage.clock(t.seconds)).fontWeight(.semibold).monospacedDigit().frame(minWidth: 72, alignment: .trailing)
                            }
                            .lineLimit(1).minimumScaleFactor(0.75).accessibilityElement(children: .combine)
                        }
                    } header: { Text(verbatim: Sports.name(sport)) }
                }
            }
        }
        .task(id: model.entries.count) {
            let all = Dictionary(grouping: model.ownSessions.filter { $0.route != nil }, by: \.sport)
            // Unpacking many routes takes a moment.
            let times = await Task.detached(priority: .userInitiated) { all.mapValues(FastestTime.all) }.value
            found = times.filter { !$0.value.isEmpty }.map { (sport: $0.key, times: $0.value) }.sorted { (all[$0.sport]?.count ?? 0, $1.sport) > (all[$1.sport]?.count ?? 0, $0.sport) }
        }
    }
    static func name(_ m: Double) -> String { switch m { case 21_097.5: tr("Half marathon"); case 42_195: tr("Marathon"); default: "\((m / 1_000).digits(0)) km" } }
}

/// The strain each sport brings, and how the morning after it is.
struct SportCostPage: View {
    @Environment(Model.self) private var model
    @Environment(\.tones) private var tones

    var body: some View {
        let ill = model.illDays, days = model.days.filter { !ill.contains($0.value.day) }
        let workouts = Dictionary(days.keys.map { (Model.key($0), model.workouts(on: $0)) }, uniquingKeysWith: { $1 }), recovery = Dictionary(days.compactMap { d, r in Score.recovery.value(r).map { (Model.key(d), $0) } }, uniquingKeysWith: { $1 })
        let all = SportCost.all(workouts, recovery: recovery)
        SettingsForm(Text("What sports cost you")) {
            if all.isEmpty { Empty(icon: "figure.run", title: "Not enough workouts yet", text: "A sport appears here after three workouts.") }
            else {
                VStack(spacing: 10) {
                    ForEach(all) { c in
                        Tile(Text(verbatim: Sports.name(c.sport)), Sports.icon(c.sport), detail: tr("\(c.times) times") + " · " + c.minutes.hoursAndMinutes) {
                            Headline(value: c.strain.digits(1), caption: tr("strain on average"), isWide: true, font: .title2)
                            Gauge(part: c.strain / 21, color: tones(.strain)).padding(.vertical, 4)
                            Text(verbatim: morning(c.morning)).font(.subheadline).foregroundStyle(Color.soft).lineLimit(1).minimumScaleFactor(0.7)
                        }
                    }
                }
                Note("The morning after is compared with mornings after days without a workout. Days with two different sports are left out of that.")
            }
        }
    }
    private func morning(_ m: Double?) -> String {
        guard let m else { return tr("Too few mornings to compare") }
        return abs(m) < 2 ? tr("Recovery the morning after as usual") : m < 0 ? tr("Recovery the morning after \(abs(m).digits(0)) points lower") : tr("Recovery the morning after \(m.digits(0)) points higher")
    }
}

/// Keeps the sets of a workout to do them again.
struct KeepPlan: View {
    let sets: [LiftSet]
    @Environment(Model.self) private var model
    @State private var isNaming = false
    @State private var name = ""

    var body: some View {
        if model.wishes.plans?.contains(where: { $0.sets == sets }) != true {
            MainButton("Save to do it again", "square.and.arrow.down") { name = ""; isNaming = true }
                .alert("Name of the workout", isPresented: $isNaming) {
                    TextField("Name", text: $name)
                    Button("Save") {
                        let n = name.trimmingCharacters(in: .whitespaces); var w = model.wishes
                        w.plans = (w.plans ?? []) + [LiftPlan(name: n.isEmpty ? tr("Strength") : n, sets: sets)]
                        Task { await model.set(w) }
                    }
                    Button("Cancel", role: .cancel) {}
                }
        }
    }
}

/// The saved strength workouts, to pick one before the start.
struct PlanRows: View {
    @Binding var picked: UUID?
    @Environment(Model.self) private var model

    var body: some View {
        let plans = model.wishes.plans ?? []
        if !plans.isEmpty {
            SettingsSection("Saved workouts") {
                ForEach(plans) { p in
                    HStack(spacing: 10) {
                        Button { withAnimation(.quick) { picked = picked == p.id ? nil : p.id } } label: {
                            HStack(spacing: 10) {
                                Image(systemName: picked == p.id ? "checkmark.circle.fill" : "circle").foregroundStyle(picked == p.id ? AnyShapeStyle(.primary) : AnyShapeStyle(Color.soft)).accessibilityHidden(true)
                                Text(verbatim: p.name)
                                Spacer(minLength: 6)
                                Text("\(p.sets.count) sets").foregroundStyle(Color.soft).monospacedDigit()
                            }
                            .lineLimit(1).contentShape(.rect)
                        }
                        .buttonStyle(.plain).accessibilityAddTraits(picked == p.id ? .isSelected : [])
                        Menu { Button("Remove", systemImage: "trash", role: .destructive) { var w = model.wishes; w.plans?.removeAll { $0.id == p.id }; if picked == p.id { picked = nil }; Undo.shared.offer { model.change { if $0.plans?.contains(where: { $0.id == p.id }) != true { $0.plans = ($0.plans ?? []) + [p] } } }; Task { await model.set(w) } } } label: {
                            Image(systemName: "ellipsis").foregroundStyle(Color.soft).frame(width: 36, height: 32).contentShape(.rect)
                        }
                        .accessibilityLabel("More")
                    }
                }
            }
        }
    }
}

/// The sets of the picked workout that are still open. A tap adds one as it stands.
struct PlanLeft: View {
    @Environment(Model.self) private var model
    var body: some View {
        let t = model.training
        if let plan = t.plan {
            let left = plan.left(after: t.sets)
            SettingsSection {
                if left.isEmpty { HStack(spacing: 10) { Image(systemName: "checkmark").foregroundStyle(Color.soft); Text("All sets done") } }
                ForEach(Array(left.prefix(4).enumerated()), id: \.offset) { i, s in
                    Button { withAnimation(.quick) { t.add(s) } } label: {
                        HStack(spacing: 10) {
                            Text(verbatim: Lifts.name(s.exercise)); Spacer(minLength: 6)
                            Text(verbatim: "\(s.reps) × \(Mass.short(s.kg))").foregroundStyle(Color.soft).monospacedDigit()
                            Image(systemName: "checkmark.circle").font(.title3)
                        }
                        .fontWeight(i == 0 ? .semibold : .regular).lineLimit(1).contentShape(.rect)
                    }
                    .buttonStyle(.plain)
                }
            } header: { Text(verbatim: plan.name) } footer: { if left.count > 4 { Text("\(left.count - 4) more sets") } }
        }
    }
}
