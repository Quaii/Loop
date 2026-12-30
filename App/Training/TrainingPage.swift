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

/// A small glowing flame in the corner of the calendar with what has gone on for longest. A tap makes it large. When it ends it just isn't there.
struct Flame: View {
    @Environment(Model.self) private var model
    @State private var isOpen = false
    /// Where it is on the screen. In a class, so that scrolling doesn't draw it anew.
    @State private var place = Place()
    private final class Place { var frame = CGRect.zero }

    var body: some View {
        let all = [(model.trainedWeeks, 2, tr("Weeks in a row with training")), (model.trainedDays, 3, tr("Training days in a row")), (model.goalStreak, 2, tr("Days in a row with all goals met"))].filter { $0.0 >= $0.1 }
        if let first = all.first {
            Button { show(true) } label: {
                HStack(spacing: 5) {
                    Fire().frame(width: 25, height: 27).onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { place.frame = $0 }.opacity(isOpen ? 0 : 1)
                    Text(verbatim: "\(first.0)").font(.title3.weight(.bold)).monospacedDigit()
                }
                .padding(.horizontal, 8).frame(minWidth: 44, minHeight: 44).contentShape(.rect)
            }
            .buttonStyle(CardPress()).accessibilityElement(children: .ignore).accessibilityLabel(Text(verbatim: first.2)).accessibilityValue(Text(verbatim: "\(first.0)")).accessibilityAddTraits(.isButton)
            .fullScreenCover(isPresented: $isOpen) { FlameScene(streaks: all.map { ($0.0, $0.2) }, from: place.frame) { show(false) }.presentationBackground(.clear) }
            #if DEBUG
            .task { if UserDefaults.standard.bool(forKey: "flame") { for _ in 1...3 { try? await Task.sleep(for: .seconds(3)); show(false); try? await Task.sleep(for: .seconds(1)); show(true) } } }
            #endif
        }
    }

    /// The large flame moves by itself, so iOS must not slide it in from below as well.
    private func show(_ on: Bool) { var t = Transaction(); t.disablesAnimations = true; withTransaction(t) { isOpen = on } }
}

/// What the page about training is made of, in the order it begins with.
enum TrainingCard: String, BoardCard {
    case heart, zones, steps, workouts, load, trained, week, weekZones, fitness, goals, halfYear
    static let board = ".training"
    var name: LocalizedStringKey {
        switch self {
        case .heart: "Heart rate"; case .zones: "Heart rate zones"; case .steps: "Steps"; case .workouts: "Workouts"; case .load: "Training load"; case .trained: "Trained"; case .week: "Your week"
        case .weekZones: "Zones this week"; case .fitness: "Fitness"; case .goals: "Goals"; case .halfYear: "Half a year"
        }
    }
    var icon: String {
        switch self {
        case .heart: "heart.fill"; case .zones: "chart.bar.fill"; case .steps: "figure.walk"; case .workouts: "figure.run"; case .load: "chart.bar.fill"; case .trained: "stopwatch.fill"; case .week: "calendar"
        case .weekZones: "heart.fill"; case .fitness: "lungs.fill"; case .goals: "target"; case .halfYear: "square.grid.3x3.fill"
        }
    }
    var usualSize: CardSize { [.zones, .steps, .load, .trained].contains(self) ? .small : .medium }
}

/// The cards of one day of training.
private struct TrainingCards: BoardCards {
    let day: Date, record: DayRecord?, pulse: [PulsePoint]?, model: Model

    func isSame(as b: TrainingCards) -> Bool { day == b.day && record == b.record && pulse == b.pulse }
    private var cards: DayCards? { record.map { DayCards(day: day, record: $0, isEmpty: false, pulse: pulse ?? [], isLoading: pulse == nil, model: model) } }

    func has(_ card: TrainingCard) -> Bool {
        switch card {
        case .heart: cards?.has(.heart) ?? false
        case .zones: cards?.has(.zones) ?? false
        case .steps: cards?.has(.steps) ?? false
        case .workouts: !model.workouts(on: day).isEmpty || !Calendar.current.isDateInToday(day)
        case .load: model.load != nil
        case .weekZones: WeekZones.has(model, day)
        case .fitness: model.fitness != nil
        case .trained, .week, .goals, .halfYear: true
        }
    }

    func face(_ card: TrainingCard, _ size: CardSize) -> some View { link(card, size) }

    @ViewBuilder func link(_ card: TrainingCard, _ size: CardSize) -> some View {
        if !has(card) { NoValue(name: card.name, icon: card.icon) }
        else {
            switch card {
            case .heart: if let cards { CardLink(card: .heart, cards: cards) }
            case .zones: if let cards { CardLink(card: .zones, cards: cards) }
            case .steps: if let cards { CardLink(card: .steps, cards: cards) }
            case .workouts: WorkoutsOf(day: day)
            case .load: if let load = model.load { NavigationLink { LoadPage() } label: { LoadTile(load: load) }.buttonStyle(CardPress()) }
            case .trained: WeekOfTraining(day: day)
            case .week: YourWeek(day: day)
            case .weekZones: WeekZones(day: day)
            case .fitness: FitnessTile()
            case .goals: GoalsTile(day: day)
            case .halfYear: HalfYear()
            }
        }
    }
}

/// The workouts of the day, with the question about one that was only noticed.
private struct WorkoutsOf: View {
    let day: Date
    @Environment(Model.self) private var model
    var body: some View {
        let workouts = model.workouts(on: day)
        VStack(spacing: 10) {
            ForEach(workouts, id: \.startTs) { w in NavigationLink { WorkoutPage(workout: w) } label: { WorkoutTile(workout: w, isPlain: true) }.buttonStyle(CardPress()) }
            if let r = model.days[day], let w = workouts.first(where: { AskWorkout.isOpen($0, r) }) { AskWorkout(workout: w, record: r).id(w.startTs) }
            if workouts.isEmpty { Text("No workout on this day.").font(.subheadline).foregroundStyle(Color.soft).frame(maxWidth: .infinity).padding(.vertical, 6) }
        }
    }
}

struct TrainingPage: View {
    @Environment(Model.self) private var model
    @State private var day = Calendar.current.startOfDay(for: .now)
    @State private var isStarting = false
    @State private var pulse: [PulsePoint]?

    var body: some View {
        let trained = Set(model.days.keys.filter { !model.workouts(on: $0).isEmpty })
        DayForm(tr("Training"), day: $day, used: Set(model.days.keys).union(trained)) { Flame() } content: {
            // First the day, which fills itself. A workout is only a part of it.
            if model.days[day] == nil { StrainTop(day: day) } else { NavigationLink { ScorePage(score: .strain, day: day) } label: { StrainTop(day: day) }.buttonStyle(CardPress()) }
            VStack(spacing: 10) {
                if Calendar.current.isDateInToday(day) { start }
                Arranged(cards: TrainingCards(day: day, record: model.days[day], pulse: pulse, model: model))
                QuickRow {
                    QuickTile("Strength", "dumbbell.fill", .strain) { StrengthPage() }
                    QuickTile("Fastest", "stopwatch.fill", .health) { FastestPage() }
                    QuickTile("Sports", "figure.run", .stress) { SportCostPage() }
                }
                ArrangeButton(board: TrainingCard.board)
            }
        }
        .task(id: PulseOf(day: day, record: model.days[day])) { pulse = await model.pulse(on: day) }
        .onChange(of: day) { pulse = nil }
        .sheet(isPresented: $isStarting) { StartWorkoutPage().environment(model) }
    }

    private var start: some View {
        let sport = model.training.session?.sport
        return MainButton(sport == nil ? "Start a workout" : "Back to the workout", sport.map(Sports.icon) ?? "play.fill") { if sport == nil { isStarting = true } else { model.training.isPresented = true } }
    }
}

private struct PulseOf: Equatable { let day: Date, record: DayRecord? }

/// What the page begins with: how far the day has come on the way to its goal.
private struct StrainTop: View {
    let day: Date
    @Environment(Model.self) private var model
    var body: some View {
        let record = model.days[day], strain = record.flatMap(Score.strain.value), plan = model.plan(on: day), isToday = Calendar.current.isDateInToday(day)
        CircleTop { BigRing(score: .strain, value: strain, size: 124) } words: {
            Text(verbatim: record == nil && !isToday ? tr("No results for this day.") : Score.word(.strain, strain, isRunning: false)).font(.title2.weight(.semibold))
            if let plan {
                let goal = "\(plan.target.lowerBound.digits(0)) – \(plan.target.upperBound.digits(0))"
                Text(verbatim: plan.kind == .rest ? tr("Rest until you feel well again") : tr("Goal: \(goal)")).font(.subheadline).foregroundStyle(Color.soft).monospacedDigit()
                let standing = plan.standing(strain ?? 0, isToday: isToday)
                if !standing.isEmpty { Text(verbatim: standing).font(.subheadline).foregroundStyle(Color.soft).monospacedDigit() }
            }
        }
    }
}

/// How hard this week is against the last four.
private struct LoadTile: View {
    let load: TrainingLoad
    @Environment(\.tones) private var tones
    var body: some View {
        let top = max(load.week, load.month, 1) * 1.15
        Tile("Training load", "chart.bar.fill") {
            Figure(load.standing.word, font: .title2).lineLimit(1).minimumScaleFactor(0.6)
            // The two lines share the height that the card beside it gives.
            Spacer(minLength: 0)
            CompareLine(name: tr("7 days"), value: load.week, top: top, color: tones(.strain))
            Spacer(minLength: 0)
            CompareLine(name: tr("4 weeks"), value: load.month, top: top, color: Color.primary.opacity(0.35))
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
                HStack(spacing: 5) { ForEach(days, id: \.self) { Text(verbatim: $0.formatted(.inApp.weekday(.narrow))).font(.caption).foregroundStyle(Color.soft).frame(maxWidth: .infinity) } }.padding(.horizontal, Bars.side)
            }
            .bleedsAside(14).environment(\.layoutDirection, .leftToRight).accessibilityHidden(true)
        }
    }
}
