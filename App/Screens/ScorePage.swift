import Analytics
import Charts
import Engine
import SwiftUI
import Vault

/// One score of a day: the ring, what it is made of, and the last weeks.
struct ScorePage: View {
    let score: Score
    @State private var day: Date
    @Environment(Model.self) private var model
    init(score: Score, day: Date) { self.score = score; _day = State(initialValue: day) }
    @State private var pulse: [PulsePoint] = []
    @State private var showsScore = false

    var body: some View {
        SettingsForm(Text(score.name), mood: score.mood(model.days[day].flatMap(score.value))) {
            if score == .sleep { HomeCalendar(used: Set(model.days.keys), selection: $day).padding(.bottom, -18) }
            if let r = model.days[day] {
                top(r)
                switch score {
                case .sleep: sleep(r)
                case .recovery: recovery(r)
                case .strain: strain(r)
                case .stress: stress(r)
                }
            } else {
                VStack(spacing: 16) {
                    BigRing(score: score, value: nil, size: 172)
                    VStack(spacing: 4) {
                        Text("No results for this day.").font(.title3.weight(.semibold))
                        Text(day.formatted(.inApp.weekday(.wide).day().month(.wide))).font(.subheadline).foregroundStyle(Color.soft)
                    }
                }
                .lineLimit(1).frame(maxWidth: .infinity).padding(.top, 8)
            }
        }
        .toolbar {
            if [.sleep, .strain].contains(score), let r = model.days[day] { ToolbarItem(placement: .topBarTrailing) { NavigationLink("Edit") { EditDay(day: day, record: r, part: score) } } }
        }
        .task(id: Shown(day: day, night: model.days[day]?.night)) {
            pulse = []
            if score == .strain { pulse = await model.pulse(on: day) }
            if score == .sleep, let n = model.days[day].flatMap(NightCourse.init) { pulse = await model.pulse(in: n.start.date...n.end.date) }
        }
    }

    private struct Shown: Equatable { let day: Date, night: Range<Int>? }

    private func top(_ r: DayRecord) -> some View {
        let value = score.value(r)
        return VStack(spacing: 16) {
            BigRing(score: score, value: value, size: 172)
            VStack(spacing: 4) {
                Text(Score.word(score, value, isRunning: score != .stress && r.isRunning())).font(.title3.weight(.semibold))
                Text(day.formatted(.inApp.weekday(.wide).day().month(.wide))).font(.subheadline).foregroundStyle(Color.soft)
                if let why = model.reason(score, on: day) { Text(verbatim: why).font(.footnote).foregroundStyle(Color.soft).lineLimit(3).multilineTextAlignment(.center).padding(.top, 4) }
            }
        }
        .lineLimit(1).frame(maxWidth: .infinity).padding(.top, 8).accessibilityElement(children: .combine)
    }

    // MARK: Sleep

    @ViewBuilder private func sleep(_ r: DayRecord) -> some View {
        VStack(spacing: 10) {
            if let night = NightCourse(r) { NightCard(night: night, need: r.needHours) }
            QuickRow {
                QuickTile("Sleep need", "moon.zzz.fill", .sleep) { NeedPage() }
                QuickTile("Body clock", "clock.fill", .strain) { ClockPage() }
                QuickTile("Habits", "checklist", .health) { TrialPage() }
                QuickTile("Details", "list.bullet", .stress) { SleepDetails(day: day) }
            }
            CardFlow {
                tile("Missing sleep", "zzz", r, \.hoursAndMinutes) { r in r.isRunning() ? nil : r.needHours.flatMap { n in r.daily.totalSleepMin.map { max(0, n * 60 - $0) } } }
                tile("Efficiency", "bed.double.fill", r, { $0.digits(0) + " %" }) { $0.daily.efficiency.map { $0 <= 1 ? $0 * 100 : $0 } }
                tile("Regularity", "calendar", r, { $0.digits(0) + " %" }) { $0.consistency }
                tile("Times awake", "eye.fill", r, { $0.digits(0) }) { $0.daily.disturbances.map(Double.init) }
            }
        }
        if let night = NightCourse(r) {
            NightNote(day: day, record: r, pulse: pulse)
            if Score.sleep.value(r).map({ $0 < 75 }) ?? false || Score.recovery.value(r).map({ $0 < 40 }) ?? false { RoughNight(day: day) }
            NapRows(naps: NightCourse.naps(r))
            if !pulse.isEmpty { Part("Heart rate") { PulseCard(span: night.start.date...night.end.date, points: pulse, workouts: []) } }
        }
        Part("Last five weeks") {
            VStack(spacing: 10) {
                Picker("Last five weeks", selection: $showsScore) { Text("Time asleep").tag(false); Text("Sleep score").tag(true) }.pickerStyle(.segmented).labelsHidden()
                if showsScore { WeeksCard(nil, day: day, tone: .sleep, value: { Score.sleep.value($0) }) { "\($0.digits(0)) %" } }
                else { WeeksCard(nil, day: day, tone: .sleep, value: { $0.daily.totalSleepMin.map { $0 / 60 } }) { ($0 * 60).hoursAndMinutes } }
            }
        }
    }

    @ViewBuilder private func tile(_ name: LocalizedStringKey, _ icon: String, _ r: DayRecord, _ text: @escaping (Double) -> String, _ value: @escaping (DayRecord) -> Double?) -> some View {
        if let now = value(r) { ValueTile(name: name, icon: icon, value: text(now), caption: model.usual(before: day, value).map { tr("usually \(text($0))") } ?? "") }
    }

    // MARK: Recovery

    @ViewBuilder private func recovery(_ r: DayRecord) -> some View {
        Shares(score: .recovery, day: day)
        ValueRows(day: day, record: r, rows: [
            .init("Heart rate variability", "ms") { $0.daily.avgHrv },
            .init("Resting heart rate", "bpm") { $0.daily.restingHr.map(Double.init) },
            .init("Breaths per minute", digits: 1) { $0.daily.respRateBpm },
            .init("Sleep score", "%") { Score.sleep.value($0) },
        ])
        WeeksCard("Last five weeks", day: day, tone: .health, value: { Score.recovery.value($0) }) { "\($0.digits(0)) %" }
        WeeksCard("Heart rate variability", day: day, tone: .health, value: { $0.daily.avgHrv }) { "\($0.digits(0)) ms" }
        WeeksCard("Resting heart rate", day: day, tone: .heart, value: { $0.daily.restingHr.map(Double.init) }) { "\($0.digits(0)) bpm" }
        Note("Recovery compares last night with what is usual for you. High heart rate variability, a low resting heart rate and good sleep raise it.")
    }

    // MARK: Strain

    @ViewBuilder private func strain(_ r: DayRecord) -> some View {
        PlanCard(day: day)
        ValueRows(day: day, record: r, rows: [.init("Steps") { $0.daily.steps.map(Double.init) }, .init("Energy", "kcal") { $0.daily.activeKcalEst }])
        if !pulse.isEmpty { Part("Heart rate") { PulseCard(span: day...(Calendar.current.date(byAdding: .day, value: 1, to: day) ?? day), points: pulse, workouts: r.workouts.map(\.span), marks: model.marks(on: day)) } }
        let workouts = model.workouts(on: day)
        if !workouts.isEmpty { WorkoutRows(workouts: workouts) }
        if let zones = r.zones, zones.count == 6, zones[1...].contains(where: { $0 > 0 }) { ShareRows(title: "Heart rate zones", tone: .heart, rows: ShareRows.zones(zones.map(Double.init))) }
        WeeksCard("Last five weeks", day: day, tone: .strain, value: { Score.strain.value($0) }) { $0.digits(1) }
        Note("Strain adds up how high your heart rate was, and for how long. It goes up to 21, and every further point is harder to reach.")
    }

    // MARK: Stress

    @ViewBuilder private func stress(_ r: DayRecord) -> some View {
        if let s = r.stress {
            StressCard(day: day, stress: s)
            ShareRows(title: "Time awake", tone: .stress, rows: [.init(name: tr("High"), minutes: Double(s.high)), .init(name: tr("Medium"), minutes: Double(s.medium)), .init(name: tr("Low"), minutes: Double(s.low))])
            Efforts(stress: s)
            WeeksCard("Last five weeks", day: day, tone: .stress, value: { Score.stress.value($0) }) { $0.digits(1) }
        }
        Note("Stress shows how far your heart rate is above your own calm level, from 0 to 3. Times when you move are left out, because then a high heart rate is normal. It is an estimate.")
    }
}

/// Each stage against what is usual, and how the score came about.
private struct SleepDetails: View {
    let day: Date
    @Environment(Model.self) private var model
    var body: some View {
        SettingsForm(Text("Details"), mood: .dusk) {
            if let r = model.days[day] {
                ValueRows(title: "Stages", day: day, record: r, rows: [
                    .init("Awake", stage: .wake, text: \.hoursAndMinutes) { NightCourse($0).flatMap { $0.pieces.isEmpty ? nil : $0.minutes(.wake) } },
                    .init("REM", stage: .rem, text: \.hoursAndMinutes) { $0.daily.remMin },
                    .init("Light", stage: .light, text: \.hoursAndMinutes) { $0.daily.lightMin },
                    .init("Deep", stage: .deep, text: \.hoursAndMinutes) { $0.daily.deepMin },
                ])
                Shares(score: .sleep, day: day)
            }
            Note("The score compares how long you slept with what you needed. It also counts how regular and how sound your nights are.")
        }
    }
}

/// Sleep during the day.
private struct NapRows: View {
    let naps: [(time: Range<Int>, asleep: Double)]
    var body: some View {
        if !naps.isEmpty {
            SettingsSection("Naps") {
                ForEach(naps, id: \.time) { nap in LabeledContent { Text(verbatim: nap.asleep.hoursAndMinutes).monospacedDigit() } label: { Text(verbatim: "\(nap.time.lowerBound.clockTime) – \(nap.time.upperBound.clockTime)").monospacedDigit() } }
            }
        }
    }
}

/// A short explanation below the cards.
struct Note: View {
    let text: LocalizedStringKey
    init(_ text: LocalizedStringKey) { self.text = text }
    var body: some View { Text(text).font(.footnote).foregroundStyle(Color.soft).fixedSize(horizontal: false, vertical: true).frame(maxWidth: .infinity, alignment: .leading).padding(.horizontal, 6).padding(.top, 4) }
}

/// One workout: its numbers, its heart rate and its zones.
struct WorkoutPage: View {
    let workout: WorkoutRow
    @Environment(Model.self) private var model
    @State private var pulse: [PulsePoint] = []

    var body: some View {
        SettingsForm(Text(verbatim: workout.name), mood: .sea) {
            if let strain = workout.strain {
                VStack(spacing: 16) {
                    BigRing(score: .strain, value: Scale.strain(strain), size: 172, name: Text("Strain"))
                    Text(verbatim: "\(workout.span.lowerBound.formatted(.inApp.weekday(.wide).day().month(.wide))), \(workout.startTs.clockTime) – \(workout.endTs.clockTime)").font(.subheadline).foregroundStyle(Color.soft).monospacedDigit().lineLimit(1).minimumScaleFactor(0.7)
                }
                .frame(maxWidth: .infinity).padding(.top, 8).accessibilityElement(children: .combine)
            }
            let session = model.session(of: workout), route = session?.route.flatMap(Route.init(packed:)).flatMap { $0.points.count > 1 ? $0 : nil }
            if let session, let route {
                HStack(spacing: 10) {
                    figure("Distance", Model.distance(route.meters)); figure("Duration", LiveWorkoutPage.clock(session.seconds)); figure("Pace", Model.pace(session.seconds, route.meters))
                }
            }
            if let session { SessionParts(session: session) }
            SettingsSection {
                if route == nil { row("Duration", (Double(workout.endTs - workout.startTs) / 60).hoursAndMinutes) }
                row("Climb", route.map { "\($0.climb.digits(0)) m" })
                row("Average heart rate", workout.avgHr.map { "\($0) bpm" })
                row("Highest heart rate", workout.maxHr.map { "\($0) bpm" })
                row("Energy", workout.energyKcal.map { "\($0.digits(0)) kcal" })
            }
            if !pulse.isEmpty { Part("Heart rate") { PulseCard(span: workout.span, points: pulse, workouts: []) } }
            if zones.contains(where: { $0 > 0 }) { ShareRows(title: "Heart rate zones", tone: .heart, rows: ShareRows.zones(zones)) }
            if let n = after { NightAfterRows(after: n) }
        }
        .task { pulse = await model.pulse(in: workout.span) }
    }

    @ViewBuilder private func figure(_ name: LocalizedStringKey, _ value: String?) -> some View {
        if let value {
            VStack(spacing: 3) { Text(verbatim: value).font(.title3.weight(.semibold)).monospacedDigit(); Text(name).font(.footnote).foregroundStyle(Color.soft) }
                .lineLimit(1).minimumScaleFactor(0.75).padding(.horizontal, 8).padding(.vertical, 13).frame(maxWidth: .infinity).cardSurface().accessibilityElement(children: .combine)
        }
    }

    private var after: NightAfter? {
        let begin = workout.startTs.date, ill = model.illDays
        return NightAfter(workoutOn: Model.key(begin), hour: Calendar.current.component(.hour, from: begin), in: model.days.values.filter { !ill.contains($0.day) })
    }

    /// Minutes in each zone.
    private var zones: [Double] {
        let shares = workout.zonesJSON.flatMap { try? JSONDecoder().decode([String: Double].self, from: Data($0.utf8)) } ?? [:]
        return (0...5).map { (shares["\($0)"] ?? 0) / 100 * Double(workout.endTs - workout.startTs) / 60 }
    }

    @ViewBuilder private func row(_ name: LocalizedStringKey, _ value: String?) -> some View {
        if let value {
            HStack { Text(name); Spacer(minLength: 6); Text(verbatim: value).fontWeight(.semibold).monospacedDigit() }
                .lineLimit(1).minimumScaleFactor(0.8).accessibilityElement(children: .combine)
        }
    }
}

/// How the body did in the night after a workout.
private struct NightAfterRows: View {
    let after: NightAfter

    var body: some View {
        SettingsSection {
            ForEach(after.rows) { r in
                HStack(spacing: 8) {
                    Text(verbatim: name(r.value))
                    Spacer(minLength: 6)
                    Text(verbatim: r.place == .usual ? tr("as usual") : r.place == .higher ? tr("Higher than usual") : tr("Lower than usual")).font(.footnote).foregroundStyle(Color.soft)
                    Text(verbatim: text(r.value, r.now)).fontWeight(.semibold).monospacedDigit().layoutPriority(1)
                }
                .lineLimit(1).minimumScaleFactor(0.75).accessibilityElement(children: .combine)
            }
        } header: { Text("The night after") } footer: {
            if let p = after.patterns.first {
                Text("On average after hard days, compared with easy ones: \(name(p.value)) \((p.difference > 0 ? "+" : "−") + text(p.value, abs(p.difference)))")
            } else { Text("Compared with your 30 nights before. A single night can have many reasons.") }
        }
    }
    private func name(_ v: NightAfter.Value) -> String { switch v { case .variability: tr("HRV"); case .resting: tr("Resting heart rate"); case .asleep: tr("Sleep") } }
    private func text(_ v: NightAfter.Value, _ x: Double) -> String { switch v { case .variability: "\(x.digits(0)) ms"; case .resting: "\(x.digits(0)) bpm"; case .asleep: x.hoursAndMinutes } }
}

extension WorkoutRow {
    var name: String { Sports.name(sport) }
    var span: ClosedRange<Date> { Date(timeIntervalSince1970: Double(startTs))...Date(timeIntervalSince1970: Double(max(endTs, startTs + 1))) }
}
