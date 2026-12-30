import Analytics
import Engine
import SwiftUI
import Vault

struct StartWorkoutPage: View {
    @Environment(Model.self) private var model
    @Environment(\.dismiss) private var dismiss
    @AppStorage("lastSport") private var sport = "running"
    @State private var showsAll = false
    @State private var plan: UUID?
    /// Stay in their places while the page is open.
    @State private var usual: [String] = []
    @AppStorage("recordsRoute") private var route = true
    @AppStorage(RestTimer.key) private var rest = 90
    @AppStorage(RestTimer.zoneKey) private var zones = false
    @AppStorage("screenStaysOn") private var staysOn = true
    @State private var intervals = UserDefaults.standard.data(forKey: "intervals").flatMap { try? JSONDecoder().decode(Intervals.self, from: $0) } ?? Intervals()

    var body: some View {
        NavigationStack {
            SettingsForm(Text("Start a workout")) {
                SportGrid {
                    // A sport picked from the whole list takes the first place, so that it can be seen.
                    let usual = usual.contains(sport) ? usual : [sport] + usual.dropLast()
                    ForEach(usual, id: \.self) { id in SportTile(icon: Sports.icon(id), name: Sports.name(id), isPicked: sport == id) { withAnimation(.quick) { sport = id } } }
                    SportTile(icon: "square.grid.2x2.fill", name: tr("All sports"), isPicked: false) { showsAll = true }
                }
                if sport == "strength" { PlanRows(picked: $plan) }
                if Sports.isOutside(sport) { SettingsSection { Toggle("Record the route", isOn: $route).switchTint() } footer: { if route { Text("The route stays on this iPhone. Only the piece of map around it is loaded from Apple.") } } }
                SettingsSection {
                    Toggle("Intervals", isOn: $intervals.isOn).switchTint()
                    if intervals.isOn {
                        Stepper(value: $intervals.work, in: 5...1_800, step: 5) { row("Work", intervals.work) }
                        Stepper(value: $intervals.rest, in: 0...1_800, step: 5) { row("Rest", intervals.rest) }
                        Stepper(value: $intervals.rounds, in: 1...99) { HStack { Text("Rounds"); Spacer(); Text(verbatim: "\(intervals.rounds)").foregroundStyle(Color.soft).monospacedDigit() } }
                    }
                } footer: { if intervals.isOn { Text("The band vibrates for work and for rest. How is set on the band's page under Vibrations.") } }
                SettingsSection {
                    if sport == "strength" { RowPicker("Rest after a set", selection: $rest) { ForEach([0, 60, 90, 120, 180, 240, -1], id: \.self) { Text(verbatim: RestTimer.name($0)).tag($0) } } }
                    Toggle("Vibrate when the zone changes", isOn: $zones).switchTint()
                    Toggle("Screen stays on", isOn: $staysOn).switchTint()
                } footer: { if sport == "strength", rest == RestTimer.byPulse { Text("The band vibrates when your pulse is halfway back to rest, after five minutes at the latest.") } else if zones { Text("Differently for a higher and a lower zone. How is set on the band's page under Vibrations.") } }
                if model.strap.state != .connected { Note("Without a connected band there is no heart rate now. If you wear it, it sends the workout later.") }
                if let t = Training.trouble { Note("\(t)") }
            }
            .haptic(.selection, trigger: sport)
            .onAppear { if usual.isEmpty { usual = model.usualSports(7) } }
            .navigationDestination(isPresented: $showsAll) { SportChoice(sport: $sport) }
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } } }
            .bottomBar {
                MainButton("Start", Sports.icon(sport)) { UserDefaults.standard.set(try? JSONEncoder().encode(intervals), forKey: "intervals"); dismiss(); model.startWorkout(sport, route: route && Sports.isOutside(sport), intervals: intervals, plan: sport == "strength" ? model.wishes.plans?.first { $0.id == plan } : nil) }
                    .padding(.horizontal, 20).padding(.bottom, 8)
            }
        }
    }
    private func row(_ name: LocalizedStringKey, _ s: Int) -> some View { HStack { Text(name); Spacer(); Text(verbatim: String(format: "%d:%02d", s / 60, s % 60)).foregroundStyle(Color.soft).monospacedDigit() } }
}

struct LiveWorkoutPage: View {
    @Environment(Model.self) private var model
    @Environment(\.tones) private var tones
    @State private var isEnding = false
    @AppStorage("screenStaysOn") private var staysOn = true
    @State private var isAddingSet = false

    var body: some View {
        let t = model.training, live = t.live, sport = t.session?.sport ?? "", zone = live?.pulse.map { live?.zone($0) ?? 0 } ?? 0
        NavigationStack {
            ScrollView {
                VStack(spacing: 22) {
                    VStack(spacing: 2) {
                        Text(verbatim: Self.clock(t.seconds)).font(.system(size: 62, weight: .semibold, design: .rounded)).monospacedDigit().contentTransition(.numericText()).opacity(t.pausedAt == nil ? 1 : 0.45)
                        Text(verbatim: t.pausedAt == nil ? Sports.name(sport) : tr("Paused")).font(.headline).foregroundStyle(Color.soft)
                    }
                    .padding(.top, 10)
                    if t.intervals.isOn { intervals(t.intervals.phase(t.seconds)) }
                    if let end = t.restUntil { rest(t, end) }
                    VStack(spacing: 14) {
                        HStack(alignment: .firstTextBaseline, spacing: 8) {
                            Image(systemName: "heart.fill").foregroundStyle(tones(.heart)).accessibilityHidden(true)
                            Figure(live?.pulse.map { "\($0) bpm" } ?? "–", font: .system(size: 48), unit: .title3)
                        }
                        HStack(spacing: 5) { ForEach(1...5, id: \.self) { z in Capsule().fill(z <= zone ? tones(.heart) : Color.primary.opacity(0.12)).frame(height: 9) } }.environment(\.layoutDirection, .leftToRight).accessibilityHidden(true)
                        Text(zone == 0 ? tr("Below the zones") : tr("Zone \(zone)")).font(.subheadline.weight(.medium)).foregroundStyle(Color.soft)
                    }
                    .padding(18).cardSurface()
                    LazyVGrid(columns: [GridItem(.flexible(), spacing: 10), GridItem(.flexible(), spacing: 10)], spacing: 10) {
                        tile("Strain", t.strain.map { $0.digits(1) }); tile("Energy", live?.kcal.map { "\($0.digits(0)) kcal" })
                        if t.isLocating { tile("Distance", Model.distance(t.meters)); tile(Sports.fast.contains(sport) ? "Speed" : "Pace", Model.tempo(sport, t.seconds, t.meters)) } else { tile("Average", live?.average.map { "\($0) bpm" }); tile("Laps", "\(t.session?.laps.count ?? 0)") }
                    }
                    if t.isLocating || t.points.count > 1 { LiveMap(points: t.points) }
                    if sport == "strength" { strength(t) }
                }
                .lineLimit(1).padding(.horizontal, 16).padding(.bottom, 24)
            }
            .scenicPage { Color.clear.frame(height: 0) }.toolbarBackground(.hidden, for: .navigationBar).cardRows()
            .toolbar { ToolbarItem(placement: .topBarLeading) { Button { t.isPresented = false } label: { Image(systemName: "chevron.down") }.accessibilityLabel("Close") } }
            .bottomBar {
                // Always within reach, and never under the round buttons.
                VStack(spacing: 14) {
                    if sport == "strength" { MainButton("Add a set", "plus") { isAddingSet = true }.padding(.horizontal, 16) }
                    HStack(spacing: 28) {
                        round("flag.fill", "Lap") { t.lap() }.disabled(t.pausedAt != nil)
                        round(t.pausedAt == nil ? "pause.fill" : "play.fill", t.pausedAt == nil ? "Pause" : "Go on", 76) { t.pause() }
                        round("stop.fill", "End") { isEnding = true }
                    }
                }
                .padding(.bottom, 10)
                .confirmationDialog("End the workout?", isPresented: $isEnding, titleVisibility: .visible) {
                    Button("End and save") { Task { await model.endWorkout() } }
                    Button("Discard", role: .destructive) { t.close() }
                }
            }
        }
        .sheet(isPresented: $isAddingSet) { AddSet() }
        .onAppear { UIApplication.shared.isIdleTimerDisabled = staysOn }.onDisappear { UIApplication.shared.isIdleTimerDisabled = false }
        .haptic(.impact, trigger: t.session?.laps.count).haptic(.impact, trigger: t.pausedAt)
    }

    static func clock(_ s: Int) -> String { s >= 3_600 ? String(format: "%d:%02d:%02d", s / 3_600, s / 60 % 60, s % 60) : String(format: "%d:%02d", s / 60, s % 60) }
    private func round(_ icon: String, _ name: LocalizedStringKey, _ size: CGFloat = 60, _ act: @escaping () -> Void) -> some View { Button(action: act) { Image(systemName: icon).font(.title2).frame(width: size, height: size).contentShape(.circle) }.buttonStyle(.plain).cardSurface(in: .circle).accessibilityLabel(name) }
    private func tile(_ name: LocalizedStringKey, _ value: String?) -> some View { VStack(alignment: .leading, spacing: 4) { Text(name).font(.subheadline.weight(.semibold)).foregroundStyle(Color.soft); Figure(value ?? "–") }.padding(14).frame(maxWidth: .infinity, alignment: .leading).cardSurface().accessibilityElement(children: .combine) }

    @ViewBuilder private func intervals(_ p: Intervals.Phase) -> some View {
        let words: (LocalizedStringKey, String) = switch p { case .work(let n, let left): ("Work", "\(Self.clock(left)) · \(n)"); case .rest(let n, let left): ("Rest", "\(Self.clock(left)) · \(n)"); case .over: ("Intervals done", "") }
        HStack { Text(words.0); Spacer(); Text(verbatim: words.1).monospacedDigit() }.font(.title2.weight(.semibold)).padding(18).cardSurface()
    }

    private func rest(_ t: Training, _ end: Date) -> some View {
        HStack(spacing: 10) {
            VStack(alignment: .leading, spacing: 2) {
                Text("Rest").font(.subheadline.weight(.semibold)).foregroundStyle(Color.soft)
                if let p = t.restPulse { Figure("\(tr("until")) \(p) bpm", font: .title2, unit: .subheadline) } else { Text(timerInterval: min(.now, end)...end, countsDown: true).font(.title2.weight(.semibold)).monospacedDigit() }
            }
            Spacer(minLength: 0)
            Button { t.restLonger() } label: { Text(verbatim: "+15 s").font(.subheadline.weight(.semibold)).padding(.horizontal, 14).frame(height: 40).background(Color.primary.opacity(0.1), in: .capsule) }.buttonStyle(CardPress())
            Button { t.endRest() } label: { Image(systemName: "forward.end.fill").frame(width: 48, height: 40).background(Color.primary.opacity(0.1), in: .capsule) }.buttonStyle(CardPress()).accessibilityLabel("Skip the rest")
        }
        .padding(16).cardSurface()
    }

    @ViewBuilder private func strength(_ t: Training) -> some View {
        PlanLeft()
        SettingsSection {
            ForEach(Array(t.sets.enumerated()), id: \.offset) { i, s in
                HStack(spacing: 10) { Text(verbatim: Lifts.name(s.exercise)); Spacer(minLength: 6); Text(verbatim: "\(s.reps) × \(Mass.short(s.kg))").foregroundStyle(Color.soft).monospacedDigit(); Button { t.removeSet(i) } label: { Image(systemName: "trash") }.buttonStyle(.borderless).foregroundStyle(Color.soft).accessibilityLabel("Delete") }.minimumScaleFactor(0.75)
            }
        }
    }
}

private struct AddSet: View {
    @Environment(Model.self) private var model
    @Environment(\.dismiss) private var dismiss
    @State private var exercise = "squat"
    @State private var own = ""
    @State private var reps = 8
    @State private var weight: Double? = 0
    @State private var isReady = false

    /// The last set of an exercise, today or before.
    private func last(_ e: String) -> LiftSet? { model.training.sets.last { $0.exercise == e } ?? model.entries.lazy.compactMap { if case .workout(let s) = $0.content { s.sets.last { $0.exercise == e } } else { nil } }.first }

    /// All sets of an exercise in the last workout that had it.
    private var before: [LiftSet] { model.entries.lazy.compactMap { if case .workout(let s) = $0.content { s.sets.filter { $0.exercise == exercise } } else { nil } }.first { !$0.isEmpty } ?? [] }

    var body: some View {
        let done = model.training.sets.filter { $0.exercise == exercise }.count
        let names = Lifts.all + Set(model.entries.flatMap { e -> [String] in if case .workout(let s) = e.content { s.sets.map(\.exercise) } else { [] } }).subtracting(Lifts.all).sorted()
        NavigationStack {
            SettingsForm(Text("Add a set")) {
                SettingsSection {
                    RowPicker("Exercise", selection: $exercise) { ForEach(names, id: \.self) { Text(verbatim: Lifts.name($0)).tag($0) }; Text("Your own").tag("") }
                    if exercise.isEmpty { TextField("Name", text: $own) }
                    Stepper(value: $reps, in: 1...200) { HStack { Text("Repetitions"); Spacer(); Text(verbatim: "\(reps)").foregroundStyle(Color.soft).monospacedDigit() } }
                    NumberRow(name: "Weight", unit: Mass.unit, value: $weight)
                }
                if !before.isEmpty {
                    SettingsSection("Last time") {
                        ForEach(Array(before.enumerated()), id: \.offset) { i, s in
                            Button { reps = s.reps; weight = (Mass.shown(s.kg) * 10).rounded() / 10 } label: { HStack { Text("Set \(i + 1)"); Spacer(minLength: 6); Text(verbatim: "\(s.reps) × \(Mass.short(s.kg))").fontWeight(i == done ? .semibold : .regular).monospacedDigit() }.lineLimit(1) }.choiceRow()
                        }
                    }
                }
            }
            .onChange(of: exercise) { fill() }
            .onAppear { if !isReady { isReady = true; if let l = model.training.sets.last { exercise = l.exercise }; fill() } }
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) { Button("Add") { let name = exercise.isEmpty ? own.trimmingCharacters(in: .whitespaces) : exercise; model.training.add(LiftSet(exercise: name, reps: reps, kg: Mass.kept(weight ?? 0))); dismiss() }.disabled(exercise.isEmpty && own.trimmingCharacters(in: .whitespaces).isEmpty) }
            }
        }
    }
    private func fill() { if let l = last(exercise) { reps = l.reps; weight = (Mass.shown(l.kg) * 10).rounded() / 10 } }
}

/// What was entered or recorded beside the pulse: the way, the sets, the laps.
struct SessionParts: View {
    let session: Session
    @Environment(Model.self) private var model

    var body: some View {
        if let r = session.route.flatMap(Route.init(packed:)), r.points.count > 1 {
            RouteMap(route: r)
            Hills(route: r)
            let splits = r.splits(every: Units.isImperial(Units.distance) ? 1_609.344 : 1_000)
            if !splits.isEmpty { SettingsSection("Splits") { ForEach(Array(splits.enumerated()), id: \.offset) { i, s in LabeledContent { Text(verbatim: LiveWorkoutPage.clock(s)).monospacedDigit() } label: { Text(verbatim: "\(i + 1)").monospacedDigit() } } } }
        }
        if !session.sets.isEmpty {
            SettingsSection {
                // The sets of one exercise belong together, in the order they were done.
                ForEach(session.sets.map(\.exercise).reduce(into: [String]()) { if !$0.contains($1) { $0.append($1) } }, id: \.self) { e in
                    VStack(alignment: .leading, spacing: 4) {
                        Text(verbatim: Lifts.name(e)).fontWeight(.medium).lineLimit(1)
                        Text(verbatim: session.sets.filter { $0.exercise == e }.map { "\($0.reps) × \(Mass.short($0.kg))" }.joined(separator: "  ·  ")).font(.subheadline).foregroundStyle(Color.soft).monospacedDigit()
                    }
                    .accessibilityElement(children: .combine)
                }
                LabeledContent("Total weight lifted") { Text(verbatim: Mass.text(session.volume, 0)).monospacedDigit() }
            } header: { Text("Sets") }
            let best = Dictionary(grouping: session.sets.filter { $0.kg > 0 }, by: \.exercise).compactMapValues { $0.map(\.best).max() }.sorted { $0.key < $1.key }
            if !best.isEmpty { SettingsSection { ForEach(best, id: \.key) { b in LabeledContent { Text(verbatim: Mass.text(b.value, 0)).monospacedDigit() } label: { Text(verbatim: Lifts.name(b.key)) }.lineLimit(1) } } header: { Text("One-rep max") } footer: { Text("Estimated from your sets.") } }
        }
        if !session.sets.isEmpty { KeepPlan(sets: session.sets) }
        if !session.laps.isEmpty { SettingsSection("Laps") { ForEach(Array(session.laps.enumerated()), id: \.offset) { i, at in LabeledContent { Text(verbatim: LiveWorkoutPage.clock(at - (i > 0 ? session.laps[i - 1] : 0))).monospacedDigit() } label: { Text(verbatim: "\(i + 1)").monospacedDigit() } } } }
    }
}

extension Model {
    func startWorkout(_ sport: String, route: Bool = false, intervals: Intervals = Intervals(), plan: LiftPlan? = nil) {
        let today = Calendar.current.startOfDay(for: .now), pulse = days.filter { $0.key > today.addingTimeInterval(-15 * 86_400) }.compactMap { $0.value.daily.restingHr }
        strap.setLive(true)
        training.start(sport, route: route, intervals: intervals, plan: plan, person: person, resting: pulse.isEmpty ? 60 : Double(pulse.reduce(0, +)) / Double(pulse.count), highest: person.maxHeartRate, strap: strap)
        training.bests = sport == Lifting.sport ? Lifting.bests(allSessions, until: Int(Date.now.timeIntervalSince1970)) : [:]
    }

    func endWorkout() async { if let s = training.finish() { await save(s) } }

    func sessions(on day: Date) -> [Session] { entries.compactMap { e in if case .workout(let s) = e.content, Calendar.current.isDate(e.date, inSameDayAs: day) { s } else { nil } } }

    /// What the band found, and what was recorded in the app and isn't among it.
    func workouts(on day: Date) -> [WorkoutRow] {
        let found = days[day]?.workouts ?? []
        let own = sessions(on: day).filter { s in !found.contains { $0.startTs < s.end && s.start < $0.endTs } }.map { s in
            WorkoutRow(startTs: s.start, endTs: s.end, sport: s.sport, source: "app", durationS: Double(s.seconds), energyKcal: s.kcal, avgHr: s.pulse, maxHr: s.highest, strain: s.sport == Lifting.sport ? Lifting.strain(s.strain.map { $0 / 21 * 100 }, adding: load(of: s)) : s.strain.map { $0 / 21 * 100 }, distanceM: s.meters, zonesJSON: nil, notes: nil, steps: nil)
        }
        return (found + own).sorted { $0.startTs < $1.startTs }
    }
    var allSessions: [Session] { entries.compactMap { e in if case .workout(let s) = e.content { s } else { nil } } }
    private func load(of s: Session) -> Double { Lifting.load(seconds: s.seconds, sets: s.sets, bests: Lifting.bests(allSessions, until: s.end)) }
    /// What the pulse alone gave a strength workout, 0 to 100. Nil for every other one.
    func pulseStrain(of w: WorkoutRow) -> Double? {
        if w.source == "app" { return w.sport == Lifting.sport ? session(of: w).map { ($0.strain ?? 0) / 21 * 100 } : nil }
        return days[Calendar.current.startOfDay(for: w.startTs.date)]?.pulseStrain?[w.startTs]
    }
    func session(of w: WorkoutRow) -> Session? { sessions(on: Calendar.current.startOfDay(for: w.startTs.date)).max { Self.shared($0, w) < Self.shared($1, w) }.flatMap { Self.shared($0, w) > 0 ? $0 : nil } }
    private static func shared(_ s: Session, _ w: WorkoutRow) -> Int { min(s.end, w.endTs) - max(s.start, w.startTs) }
}
