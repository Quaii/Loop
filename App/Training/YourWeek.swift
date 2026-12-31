import Analytics
import Engine
import SwiftUI
import Vault

extension WeekGoal {
    @MainActor var name: String {
        switch kind {
        case .sleep: tr("Sleep a night"); case .strain: tr("Strain a day"); case .strength: tr("Strength time")
        case .steps: tr("Steps a day"); case .water: tr("Water a day"); case .workouts: tr("Workouts a week"); case .weight: tr("Weight")
        case .habit: habit.map { HabitBook.betterWithout.contains($0) ? tr("Without: \(Habits.name($0))") : Habits.name($0) } ?? tr("Habit")
        }
    }
    @MainActor var icon: String { switch kind { case .sleep: "moon.fill"; case .strain: "bolt.fill"; case .strength: "dumbbell.fill"; case .steps: "figure.walk"; case .water: "drop.fill"; case .workouts: "figure.run"; case .weight: "scalemass.fill"; case .habit: habit.map(Habits.icon) ?? "checklist" } }
    var tone: Tone { switch kind { case .sleep: .sleep; case .strain: .strain; case .strength: .heart; case .steps: .steps; case .workouts: .strain; case .water, .habit: .health; case .weight: .plain } }
    func text(_ v: Double) -> String { switch kind { case .sleep: (v * 60).hoursAndMinutes; case .strain: v.digits(1); case .strength: v.hoursAndMinutes; case .water: "\((v / 1_000).digits(2)) l"; case .weight: Mass.text(v); case .steps, .workouts, .habit: v.digits(0) } }
    /// With its unit, where the number alone wouldn't say it.
    @MainActor func words(_ v: Double) -> String { kind == .habit ? tr("\(Int(v)) of 7 days") : text(v) }
}

extension Model {
    private func number(_ d: Date) -> Int { let t = Int(d.timeIntervalSince1970) + 43_200; return Vault.day(t + Health.offset(t)) }

    /// The days a goal is judged by, back to a month before `day`.
    func course(_ kind: WeekGoal.Kind, _ habit: String? = nil, until day: Date) -> WeekGoal.Course {
        let c = Calendar.current, last = c.dateInterval(of: .weekOfYear, for: day).flatMap { c.date(byAdding: .day, value: 6, to: $0.start) } ?? day
        let shown = (0..<45).compactMap { c.date(byAdding: .day, value: -$0, to: last) }
        switch kind {
        case .sleep: return .init(shown.compactMap { d in days[d].flatMap { r in r.isRunning() ? nil : r.daily.totalSleepMin.map { (number(d), $0 / 60) } } }, uniquingKeysWith: { a, _ in a })
        case .strain: return .init(shown.compactMap { d in days[d]?.daily.strain.map { (number(d), Scale.strain($0)) } }, uniquingKeysWith: { a, _ in a })
        case .strength: return .init(shown.compactMap { d in let m = strengthMinutes(on: d); return m > 0 ? (number(d), m) : nil }, uniquingKeysWith: { a, _ in a })
        case .steps: return .init(shown.compactMap { d in days[d]?.daily.steps.map { (number(d), Double($0)) } }, uniquingKeysWith: { a, _ in a })
        case .workouts: return .init(shown.compactMap { d in let n = workouts(on: d).count; return n > 0 ? (number(d), Double(n)) : nil }, uniquingKeysWith: { a, _ in a })
        case .water:
            let first = shown.last ?? day
            return entries.reduce(into: [:]) { out, e in if case .water(let ml) = e.content, e.date >= first { out[number(c.startOfDay(for: e.date)), default: 0] += Double(ml) } }
        case .weight:
            // Entered now and then, so the last one before the end of the week counts however old it is.
            let end = c.date(byAdding: .day, value: 1, to: last) ?? last
            let all = entries.compactMap { e -> (at: Date, kg: Double)? in if case .weight(let kg, _) = e.content, e.date < end { (e.date, kg) } else { nil } }
            return all.max { $0.at < $1.at }.map { [number(c.startOfDay(for: $0.at)): $0.kg] } ?? [:]
        case .habit:
            guard let habit, let first = shown.last else { return [:] }
            let without = HabitBook.betterWithout.contains(habit)
            // The entries come newest first, and the newest answer counts.
            return entries.reduce(into: [:]) { out, e in
                let said: Bool? = switch e.content { case .habit(habit, let yes): yes; case .amount(habit, let n): n > 0; default: nil }
                guard let yes = said, e.date >= first else { return }
                let n = number(c.startOfDay(for: e.date)); if out[n] == nil { out[n] = yes != without ? 1 : 0 }
            }
        }
    }
    func week(of day: Date) -> Range<Int> { let start = number(Calendar.current.dateInterval(of: .weekOfYear, for: day)?.start ?? day); return start..<start + 7 }
    var todayNumber: Int { number(Calendar.current.startOfDay(for: .now)) }

    func strengthMinutes(on day: Date) -> Double { StrengthTime.minutes(workouts(on: day).map { (sport: $0.sport, seconds: $0.durationS ?? Double($0.endTs - $0.startTs)) }) }
    /// The strength time of each of the last weeks, oldest first.
    func strengthWeeks(_ count: Int) -> [FlowChart.Point] {
        let c = Calendar.current
        guard let start = c.dateInterval(of: .weekOfYear, for: .now)?.start else { return [] }
        return (0..<count).reversed().compactMap { back in
            c.date(byAdding: .weekOfYear, value: -back, to: start).map { w in .init(at: w, value: (0..<7).reduce(0) { sum, n in sum + (c.date(byAdding: .day, value: n, to: w).map(strengthMinutes) ?? 0) }) }
        }
    }
}

/// The goals of the week the picked day is in. One that wasn't reached is only less full, never red.
struct YourWeek: View {
    let day: Date
    @Environment(Model.self) private var model
    @Environment(\.tones) private var tones

    var body: some View {
        let goals = model.wishes.week ?? [], week = model.week(of: day), today = model.todayNumber
        let now = goals.map { g in g.reached(model.course(g.kind, g.habit, until: day), week: week, today: today) }, judged = goals.indices.filter { goals[$0].kind != .weight }, met = judged.count { (now[$0] ?? 0) >= goals[$0].target - 1e-6 }
        NavigationLink { WeekPlanPage() } label: {
            Tile("Your week", "calendar", detail: judged.isEmpty ? "" : "\(met) / \(judged.count)") {
                if goals.isEmpty { Text("Set goals for your week").font(.headline).lineLimit(1).minimumScaleFactor(0.7) }
                else { VStack(spacing: 11) { ForEach(goals.indices, id: \.self) { row(goals[$0], now[$0]) } }.padding(.top, 5) }
            }
        }
        .buttonStyle(CardPress())
    }

    private func row(_ g: WeekGoal, _ now: Double?) -> some View {
        VStack(spacing: 6) {
            HStack(spacing: 6) {
                Text(verbatim: g.name); Spacer(minLength: 6)
                Text(verbatim: now.map(g.text) ?? "–").fontWeight(.semibold)
                Text(verbatim: "/ " + g.text(g.target)).foregroundStyle(Color.soft)
            }
            .font(.subheadline).monospacedDigit().lineLimit(1).minimumScaleFactor(0.65)
            // A weight is reached from either side, so a bar would say nothing.
            if g.kind != .weight { Gauge(part: (now ?? 0) / g.target, color: tones(g.tone)) }
        }
        .accessibilityElement(children: .combine)
    }
}

struct WeekPlanPage: View {
    @Environment(Model.self) private var model
    @Environment(\.tones) private var tones

    var body: some View {
        let goals = model.wishes.week ?? [], today = model.todayNumber, week = model.week(of: .now)
        SettingsForm(Text("Your week")) {
            if !goals.isEmpty {
                SettingsSection {
                    ForEach(goals) { g in
                        let course = model.course(g.kind, g.habit, until: .now), now = g.reached(course, week: week, today: today), usual = WeekGoal.lately(g.kind, course, today: today)
                        VStack(alignment: .leading, spacing: 10) {
                            HStack(spacing: 10) {
                                Image(systemName: g.icon).foregroundStyle(Color.soft).frame(width: 24).accessibilityHidden(true)
                                Text(verbatim: g.name); Spacer(minLength: 6)
                                Text(verbatim: now.map(g.text) ?? "–").fontWeight(.semibold).monospacedDigit()
                            }
                            if g.kind != .weight { Gauge(part: (now ?? 0) / g.target, color: tones(g.tone)) }
                            HStack(spacing: 10) {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text("Goal: \(g.words(g.target))")
                                    if let usual { Text("usually \(g.text(usual))") }
                                }
                                .font(.footnote).foregroundStyle(Color.soft).monospacedDigit()
                                Spacer(minLength: 0)
                                Stepper(value: Binding { g.target } set: { v in change { w in if let i = w.firstIndex(where: { $0.id == g.id }) { w[i].target = v } } }, in: g.kind.range, step: g.kind.step) { Text(verbatim: g.name) }.labelsHidden()
                                Button { change { $0.removeAll { $0.id == g.id } } } label: { Image(systemName: "trash") }.buttonStyle(.borderless).foregroundStyle(Color.soft).accessibilityLabel("Delete")
                            }
                        }
                        .lineLimit(1).minimumScaleFactor(0.75).padding(.vertical, 3)
                    }
                } footer: { Text("What is meant for a day is an average of the week, the others add up. A new week begins empty.") }
            }
            if goals.count < WeekGoal.most {
                let open = WeekGoal.Kind.allCases.filter { k in k != .habit && !goals.contains { $0.kind == k } }
                let habits = (model.wishes.habits + ["reading", "stretching", "meditation", "walkOutside"]).reduce(into: [String]()) { out, h in if !out.contains(h), !HabitBook.happens.contains(h), !goals.contains(where: { $0.habit == h }) { out.append(h) } }
                if goals.isEmpty { SettingsSection { ForEach(open, id: \.self) { offer($0) } } footer: { Text("The targets come from your last 30 days. You can change them.") } }
                else if !open.isEmpty { SettingsSection("Add a goal") { ForEach(open, id: \.self) { offer($0) } } }
                if !habits.isEmpty { SettingsSection("Habits from your journal") { ForEach(habits, id: \.self) { offer(.habit, $0) } } }
            }
        }
        .haptic(.selection, trigger: goals.count)
    }

    private func offer(_ kind: WeekGoal.Kind, _ habit: String? = nil) -> some View {
        let course = model.course(kind, habit, until: .now)
        let g = WeekGoal(kind, kind == .weight && course.isEmpty ? (model.person.weightKg * 2).rounded() / 2 : WeekGoal.suggested(kind, course, today: model.todayNumber), habit: habit)
        return Button {
            change { if $0.count < WeekGoal.most { $0.append(g) } }
        } label: {
            HStack(spacing: 12) {
                Image(systemName: g.icon).foregroundStyle(Color.soft).frame(width: 26).accessibilityHidden(true)
                Text(verbatim: g.name); Spacer(minLength: 6)
                Text(verbatim: g.words(g.target)).foregroundStyle(Color.soft).monospacedDigit()
            }
            .lineLimit(1).minimumScaleFactor(0.7)
        }
        .choiceRow()
    }

    private func change(_ what: (inout [WeekGoal]) -> Void) {
        var week = model.wishes.week ?? []; what(&week)
        // A habit can only be counted when the journal asks about it.
        model.change { w in w.week = week.isEmpty ? nil : week; for h in week.compactMap(\.habit) where !w.habits.contains(h) { w.habits.append(h) } }
    }
}

/// Strength training week by week.
struct StrengthTimeTile: View {
    let weeks: [FlowChart.Point]
    @Environment(Model.self) private var model
    @Environment(\.tones) private var tones
    var body: some View {
        let usual = WeekGoal.lately(.strength, model.course(.strength, until: .now), today: model.todayNumber) ?? 0
        Tile("Strength time", "stopwatch.fill", detail: tr("This week")) {
            Headline(value: (weeks.last?.value ?? 0).hoursAndMinutes, caption: tr("usually \(usual.hoursAndMinutes)"), isWide: true, font: .title2)
            FlowChart(points: weeks, color: tones(.heart), height: 80, least: 30)
        }
    }
}
