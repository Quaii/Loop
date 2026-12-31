import Analytics
import Charts
import Engine
import SwiftUI
import Vault

extension Model {
    /// What the person said in the journal, by day.
    var answers: [String: [String: Bool]] {
        var said: [String: [String: Bool]] = [:]
        var amounts: [String: [String: Double]] = [:]
        for e in entries.reversed() {
            switch e.content { case .habit(let h, let yes): said[Self.key(e.date), default: [:]][h] = yes; case .amount(let h, let n): amounts[h, default: [:]][Self.key(e.date)] = n; default: break }
        }
        for (h, days) in amounts { for (day, isMuch) in Influence.sides(days) { said[day, default: [:]][h] = isMuch } }
        return said
    }
    func influences(_ value: (DayRecord) -> Double? = { $0.daily.recovery }) -> [Influence] { Influence.all(answers, recovery: byDay(value)) }
    func byDay(_ value: (DayRecord) -> Double?) -> [String: Double] { Dictionary(days.values.compactMap { r in r.isRunning() ? nil : value(r).map { (r.day, $0) } }, uniquingKeysWith: { $1 }) }

    /// One answer a day, so a new one takes the place of the old. Nil takes it back.
    func answer(_ habit: String, _ yes: Bool?, on day: Date) async {
        let old = Set(entries.filter { e in Calendar.current.isDate(e.date, inSameDayAs: day) && { switch e.content { case .habit(habit, _), .amount(habit, _): true; default: false } }() }.map(\.id))
        if !old.isEmpty { await remove(old) }
        // Answers for an earlier day lie in its evening.
        if let yes { await put(.habit(habit, yes), at: Calendar.current.isDateInToday(day) ? .now : Calendar.current.startOfDay(for: day).addingTimeInterval(21 * 3_600)) }
    }
    /// The same for a question with a number.
    func answer(_ habit: String, amount: Double?, on day: Date) async {
        await answer(habit, nil, on: day)
        if let amount { await put(.amount(habit, amount), at: Calendar.current.isDateInToday(day) ? .now : Calendar.current.startOfDay(for: day).addingTimeInterval(21 * 3_600)) }
    }
    func amount(_ habit: String, on day: Date) -> Double? { entries.lazy.compactMap { e in if case .amount(habit, let n) = e.content, Calendar.current.isDate(e.date, inSameDayAs: day) { n } else { nil } }.first }
    func change(_ what: (inout Wishes) -> Void) { var w = wishes; what(&w); Task { await set(w) } }

    /// Minutes after midnight of the day the night belongs to. Falling asleep before it is negative.
    fileprivate func clock(_ t: Int, _ day: Date) -> Int { Int((Double(t) - day.timeIntervalSince1970) / 60) }
    var bodyClock: BodyClock? {
        let from = Date.now.addingTimeInterval(-28 * 86_400), ill = illDays
        let nights = days.filter { $0.key > from && !ill.contains($0.value.day) && !$0.value.isRunning() }.compactMap { d, r in r.night.map { (day: Vault.day(key: r.day) ?? 0, asleep: clock($0.lowerBound, d), up: clock($0.upperBound, d)) } }.sorted { $0.day < $1.day }
        let free = Set(days.keys.filter(Calendar.current.isDateInWeekend).compactMap { Vault.day(key: Self.key($0)) })
        return BodyClock(nights, isFree: free.contains)
    }
}

private func clockText(_ minutes: Int) -> String {
    let m = ((minutes % 1_440) + 1_440) % 1_440
    return (Calendar.current.date(bySettingHour: m / 60, minute: m % 60, second: 0, of: .now) ?? .now).formatted(.inApp.hour().minute())
}

/// What was different about this night, in a few plain lines.
struct NightNote: View {
    let day: Date, record: DayRecord, pulse: [PulsePoint]
    @Environment(Model.self) private var model
    private struct Line: Identifiable { let icon: String, text: String; var id: String { text } }

    /// Whether anything did. Asked with the model given, because the card isn't on the page yet.
    @MainActor func hasLines(_ model: Model) -> Bool { !lines(model).isEmpty }
    @MainActor private func lines(_ model: Model) -> [Line] {
        guard let night = record.night, !record.isRunning() else { return [] }
        var out: [Line] = []
        if let m = record.daily.totalSleepMin, let usual = model.usual(before: day, { $0.daily.totalSleepMin }), abs(m - usual) >= 30 {
            out.append(Line(icon: "moon.fill", text: m > usual ? tr("\((m - usual).hoursAndMinutes) more sleep than usual") : tr("\((usual - m).hoursAndMinutes) less sleep than usual")))
        }
        if let m = record.afterAlarm, m >= 5 { out.append(Line(icon: "alarm.fill", text: tr("\(Double(m).hoursAndMinutes) awake in bed after the alarm"))) }
        if let c = model.bodyClock {
            let late = model.clock(night.lowerBound, day) - c.asleep
            if abs(late) >= 45 { out.append(Line(icon: "clock.fill", text: late > 0 ? tr("Asleep \(Double(late).hoursAndMinutes) later than usual") : tr("Asleep \(Double(-late).hoursAndMinutes) earlier than usual"))) }
        }
        if let s = Settled(pulse, asleep: night.lowerBound, up: night.upperBound) { out.append(Line(icon: "heart.fill", text: s.minutes < 15 ? tr("Your heart was calm right away") : tr("Your heart settled after \(Double(s.minutes).hoursAndMinutes)"))) }
        let caffeine = model.caffeine(at: night.lowerBound.date)
        if caffeine >= 40 { out.append(Line(icon: "cup.and.saucer.fill", text: tr("\(caffeine.digits(0)) mg of caffeine were left at bedtime"))) }
        let evening = Calendar.current.date(byAdding: .day, value: -1, to: day) ?? day
        if let w = (model.workouts(on: evening) + model.workouts(on: day)).last(where: { $0.endTs < night.lowerBound && night.lowerBound - $0.endTs < 3 * 3_600 }) { out.append(Line(icon: "figure.run", text: tr("\(w.name) ended \((Double(night.lowerBound - w.endTs) / 60).hoursAndMinutes) before sleep"))) }
        for (value, less, more, icon) in [(\DailyMetric.deepMin, tr("Less deep sleep than usual"), tr("More deep sleep than usual"), "arrow.down.to.line"), (\DailyMetric.remMin, tr("Less REM sleep than usual"), tr("More REM sleep than usual"), "eye")] {
            if let v = record.daily[keyPath: value], let usual = model.usual(before: day, { $0.daily[keyPath: value] }), usual > 20, abs(v / usual - 1) > 0.3 { out.append(Line(icon: icon, text: v > usual ? more : less)) }
        }
        return Array(out.prefix(4))
    }

    var body: some View {
        let lines = lines(model)
        if !lines.isEmpty {
            SettingsSection("What stood out") {
                ForEach(lines) { l in HStack(spacing: 12) { Image(systemName: l.icon).foregroundStyle(Color.soft).frame(width: 24).accessibilityHidden(true); Text(verbatim: l.text) }.lineLimit(1).minimumScaleFactor(0.65) }
            }
        }
    }
}

/// After a poor night: what was different the evening before? The answers go into the journal.
struct RoughNight: View {
    let day: Date
    @Environment(Model.self) private var model
    var body: some View {
        let evening = Calendar.current.date(byAdding: .day, value: -1, to: day) ?? day, said = model.answers[Model.key(evening)] ?? [:]
        SettingsSection {
            HabitGrid { ForEach(["alcohol", "lateMeal", "lateCaffeine", "stress", "ill"], id: \.self) { h in HabitChip(habit: h, said: said[h] == true ? true : nil) { Task { await model.answer(h, said[h] == true ? nil : true, on: evening) } } } }
        } header: { Text("Was something different?") } footer: { Text("About the evening before. It goes into your journal, and with time the app sees what costs you sleep.") }
    }
}

/// How a score came about, in points that add up to it.
struct Shares: View {
    let score: Score, day: Date
    @Environment(Model.self) private var model

    @MainActor static func of(_ score: Score, _ day: Date, _ model: Model) -> [Formulas.Share]? {
        // Values that came from WHOOP were not made by these formulas.
        guard let r = model.days[day], r.origin == .band, !r.isRunning(), let rest = r.rest else { return nil }
        let all: [Formulas.Share]?, whole: Double?
        if score == .recovery {
            let ill = model.illDays, before = model.days.values.filter { $0.day < r.day && !ill.contains($0.day) }.sorted { $0.day < $1.day }.compactMap(\.daily.avgHrv)
            all = r.daily.avgHrv.flatMap { model.formulas.recoveryShares(hrv: $0, before: before, performance: rest, consistency: r.consistency) }; whole = r.daily.recovery
        } else {
            all = r.needHours.flatMap { n in r.daily.totalSleepMin.flatMap { a in r.daily.efficiency.map { model.formulas.sleepShares(asleep: a, need: n * 60, consistency: r.consistency, efficiency: $0 <= 1 ? $0 * 100 : $0) } } }; whole = rest
        }
        // Only shown when it really explains the score.
        guard let all, let whole, abs(all.reduce(0) { $0 + $1.points } - whole) < 3 else { return nil }
        return all
    }

    var body: some View {
        if let shares = Self.of(score, day, model) {
            SettingsSection {
                ForEach(shares) { s in
                    HStack { Text(name(s.kind)); if let v = value(s.kind) { Text(verbatim: v).font(.subheadline).foregroundStyle(Color.soft).monospacedDigit() }; Spacer(minLength: 6); Text(verbatim: s.kind == .start ? s.points.digits(0) : abs(s.points) < 0.5 ? "0" : (s.points > 0 ? "+" : "−") + abs(s.points).digits(0)).fontWeight(.semibold).monospacedDigit() }.lineLimit(1).minimumScaleFactor(0.7).accessibilityElement(children: .combine)
                }
            } header: { Text("How it adds up") } footer: { score == .recovery ? Text("It starts with what a usual night gives. Then each line adds or takes points. Heart rate variability is compared with your last week and your last month.") : Text("It starts with the best a night can reach. Then each line takes points away.") }
        }
    }
    /// The value behind the points.
    private func value(_ k: Formulas.Share.Kind) -> String? {
        guard let r = model.days[day] else { return nil }
        switch k {
        case .start: return nil
        case .variability: return r.daily.avgHrv.map { "\($0.digits(0)) ms" }
        case .sleep: return Score.sleep.value(r).map { "\($0.digits(0)) %" }
        case .regularity: return r.consistency.map { "\($0.digits(0)) %" }
        case .duration: return r.daily.totalSleepMin?.hoursAndMinutes
        case .efficiency: return r.daily.efficiency.map { "\(($0 <= 1 ? $0 * 100 : $0).digits(0)) %" }
        }
    }
    private func name(_ k: Formulas.Share.Kind) -> LocalizedStringKey {
        switch k { case .start: score == .recovery ? "A usual night" : "A perfect night"; case .variability: "Heart rate variability"; case .sleep: "Sleep"; case .regularity: "Regularity"; case .duration: "Time asleep"; case .efficiency: "Time awake in bed" }
    }
}

/// How much of the need the person wants to sleep.
struct SleepShare: View {
    @Environment(Model.self) private var model
    var body: some View {
        RowPicker("Aim for", selection: Binding { model.wishes.sleepShare ?? 1 } set: { v in var w = model.wishes; w.sleepShare = v == 1 ? nil : v; Task { await model.set(w) } }) {
            Text("100 % · Fully rested").tag(1.0); Text("85 % · Good enough").tag(0.85); Text("70 % · Getting by").tag(0.7)
        }
    }
}

/// How much sleep the person needs, what is missing, and how that goes away.
struct NeedPage: View {
    @Environment(Model.self) private var model
    @Environment(\.tones) private var tones

    var body: some View {
        let today = Calendar.current.startOfDay(for: .now), f = model.formulas, r = model.days[today], tonight = model.tonight(today)
        let debt = SleepDebt(Array(model.days.values), until: Model.key(today), formulas: f), learned = model.learnedNeed
        let strain = f.need(strain: r?.daily.strain.map(Scale.strain), debt: 0, naps: 0) - f.need(strain: nil, debt: 0, naps: 0)
        SettingsForm(Text("Sleep need")) {
            if let tonight {
                VStack(alignment: .leading, spacing: 2) { Figure((tonight.aimHours * 60).hoursAndMinutes, font: .system(size: 44), unit: .title); Text(tonight.aimHours < tonight.needHours ? "planned for tonight" : "needed tonight").font(.subheadline.weight(.medium)).foregroundStyle(Color.soft) }.padding(.horizontal, 6).padding(.bottom, -8)
            }
            SettingsSection { SleepShare() } footer: { Text("Bedtime, its reminder and waking earlier go by this. Your sleep score still compares with all you need, and part of what is missing is added to the next night.") }
            SettingsSection {
                LabeledContent("Your usual need") { Text(verbatim: f.need(strain: nil, debt: 0, naps: 0).hoursAndMinutes).monospacedDigit() }
                if strain >= 1 { LabeledContent("For today's strain") { Text(verbatim: "+" + strain.hoursAndMinutes).monospacedDigit() } }
                if let debt, debt.carried >= 1 { LabeledContent("For missing sleep") { Text(verbatim: "+" + debt.carried.hoursAndMinutes).monospacedDigit() } }
                if let tonight { LabeledContent("In bed by") { Text(verbatim: tonight.bed.formatted(.inApp.hour().minute())).monospacedDigit() } }
            } footer: { if let debt, debt.carried >= 15, model.wishes.sleepShare ?? 1 == 1 { if debt.nightsToGo > 1 { Text("Go to bed by then and get up at your usual time, and you have caught up. With only your usual sleep it takes about \(debt.nightsToGo) nights.") } else { Text("Go to bed by then and get up at your usual time, and you have caught up.") } } }
            if let debt, debt.nights.count > 2 {
                Part("Why you're short on sleep") {
                    Card {
                        Chart {
                            ForEach(debt.nights) { n in BarMark(x: .value("Day", n.day), y: .value("Hours", -n.missing / 60), width: .ratio(0.6)).cornerRadius(3).foregroundStyle(n.missing > 0 ? tones(.sleep) : Color.quiet) }
                            RuleMark(y: .value("Hours", 0)).foregroundStyle(Color.primary.opacity(0.16)).lineStyle(StrokeStyle(lineWidth: 1))
                        }
                        .chartXAxis(.hidden).chartYAxis(.hidden).frame(height: 140).environment(\.layoutDirection, .leftToRight)
                        Text("Below the line you slept less than you needed.").font(.footnote).foregroundStyle(Color.soft)
                    }
                }
            }
            SettingsSection {
                Toggle("Learn from my nights", isOn: Binding { model.person.learnsNeed == true } set: { on in var p = model.person; p.learnsNeed = on ? true : nil; Task { await model.set(p) } }).switchTint()
                if let learned { LabeledContent("Learned so far") { Text(verbatim: { var g = f; g.need[0] = learned.minutes; return g.need(strain: nil, debt: 0, naps: 0) }().hoursAndMinutes).monospacedDigit() } }
            } footer: { Text(learned == nil ? "It takes 30 nights. The app looks at how long you slept before your best mornings, by heart rate variability and resting pulse. Off is closer to WHOOP." : "The app looks at how long you slept before your best mornings, by heart rate variability and resting pulse. Off is closer to WHOOP.") }
        }
    }
}

/// When the person's body wants to sleep, and how to take it along on a flight.
/// The whole day as a circle with midnight at the top. The usual night is the strong part of it.
private struct ClockDial: View {
    let clock: BodyClock
    @Environment(\.tones) private var tones
    var body: some View {
        let start = Double(clock.asleep) / 1_440, length = Double(clock.up - clock.asleep) / 1_440
        ZStack {
            Circle().stroke(Color.primary.opacity(0.1), lineWidth: 18)
            Circle().trim(from: 0, to: min(max(length, 0.01), 1)).stroke(tones(.sleep), style: StrokeStyle(lineWidth: 18, lineCap: .round)).rotationEffect(.degrees(start * 360 - 90))
            ForEach(0..<24, id: \.self) { h in
                Capsule().fill(Color.primary.opacity(h % 6 == 0 ? 0.5 : 0.18)).frame(width: 2, height: h % 6 == 0 ? 9 : 5).offset(y: -84).rotationEffect(.degrees(Double(h) * 15))
            }
            VStack(spacing: 10) {
                row("Usually asleep", "moon.fill", clock.asleep)
                row("Usually up", "sun.max.fill", clock.up)
            }
        }
        .frame(width: 218, height: 218).padding(9).environment(\.layoutDirection, .leftToRight)
    }
    private func row(_ name: LocalizedStringKey, _ icon: String, _ minutes: Int) -> some View {
        VStack(spacing: 1) {
            HStack(spacing: 6) { Image(systemName: icon).font(.footnote).foregroundStyle(Color.soft).accessibilityHidden(true); Text(verbatim: clockText(minutes)).font(.title2.weight(.semibold)).monospacedDigit() }
            Text(name).font(.caption).foregroundStyle(Color.soft)
        }
        .lineLimit(1).minimumScaleFactor(0.6).frame(width: 136).accessibilityElement(children: .combine)
    }
}

/// Two weeks of nights, each as long and as late as it was. The field behind them is the usual night.
private struct LastNights: View {
    let clock: BodyClock
    @Environment(Model.self) private var model
    @Environment(\.tones) private var tones
    var body: some View {
        let today = Calendar.current.startOfDay(for: .now), dates = (0..<14).compactMap { Calendar.current.date(byAdding: .day, value: $0 - 13, to: today) }
        let nights = dates.map { d in model.days[d]?.night.map { (from: model.clock($0.lowerBound, d), to: model.clock($0.upperBound, d)) } }
        let low = min(nights.compactMap { $0?.from }.min() ?? clock.asleep, clock.asleep) - 20, high = max(nights.compactMap { $0?.to }.max() ?? clock.up, clock.up) + 20
        Tile("Last two weeks", "bed.double.fill") {
            GeometryReader { s in
                let one = s.size.height / Double(max(high - low, 1)), wide = s.size.width / 14
                ZStack(alignment: .topLeading) {
                    Rectangle().fill(Color.primary.opacity(0.05)).frame(width: s.size.width + 28, height: Double(clock.up - clock.asleep) * one).offset(x: -14, y: Double(clock.asleep - low) * one)
                    ForEach(nights.indices, id: \.self) { i in
                        if let n = nights[i] { Capsule().fill(tones(.sleep)).frame(width: 9, height: max(9, Double(n.to - n.from) * one)).offset(x: (Double(i) + 0.5) * wide - 4.5, y: Double(n.from - low) * one) }
                    }
                }
            }
            .frame(height: 132).padding(.top, 6).accessibilityHidden(true)
            HStack(spacing: 0) { ForEach(dates, id: \.self) { Text(verbatim: $0.formatted(.inApp.weekday(.narrow))).frame(maxWidth: .infinity) } }.font(.caption).foregroundStyle(Color.soft).accessibilityHidden(true)
        }
        .environment(\.layoutDirection, .leftToRight)
    }
}

struct ClockPage: View {
    @Environment(Model.self) private var model
    @State private var hours = 0
    @State private var flight = Calendar.current.date(byAdding: .day, value: 4, to: Calendar.current.startOfDay(for: .now)) ?? .now

    var body: some View {
        let clock = model.bodyClock
        SettingsForm(Text("Body clock")) {
            if let clock {
                ClockDial(clock: clock).frame(maxWidth: .infinity).padding(.top, 6)
                VStack(spacing: 10) {
                    LastNights(clock: clock)
                    CardFlow {
                        ValueTile(name: "Middle of your night", icon: "moon.fill", value: clockText(clock.middle), caption: tr("on average"))
                        if let s = clock.shift { ValueTile(name: "Weekends", icon: "calendar", value: abs(s) < 15 ? tr("As usual") : Double(abs(s)).hoursAndMinutes, caption: abs(s) < 15 ? "" : s > 0 ? tr("later") : tr("earlier")) }
                    }
                    if let s = clock.shift, s >= 60 { Note("Your weekends run more than an hour later. To your body that feels like a small flight every week.") } else { Note("From your nights of the last four weeks.") }
                }
                SettingsSection {
                    RowPicker("Time difference", selection: $hours) { ForEach(-12...12, id: \.self) { h in Text(verbatim: h == 0 ? tr("Same time") : "\(h > 0 ? "+" : "−")\(abs(h)) h").tag(h) } }
                    if hours != 0 { DatePicker("Flight", selection: $flight, displayedComponents: .date) }
                } header: { Text("Time difference") } footer: { if hours == 0 { Text("Before a long flight, pick how far the clocks there are ahead. You get a plan that moves your nights bit by bit.") } }
                if hours != 0 {
                    SettingsSection {
                        ForEach(clock.plan(hours: Double(hours))) { s in
                            HStack(spacing: 10) {
                                Text(verbatim: (Calendar.current.date(byAdding: .day, value: s.day, to: flight) ?? flight).formatted(.inApp.weekday(.abbreviated).day().month(.abbreviated)))
                                if s.isThere { Image(systemName: "airplane.arrival").font(.footnote).foregroundStyle(Color.soft).accessibilityLabel("There") }
                                Spacer(minLength: 6)
                                Text(verbatim: "\(clockText(s.asleep)) – \(clockText(s.up))").monospacedDigit().foregroundStyle(Color.soft)
                            }
                            .lineLimit(1).minimumScaleFactor(0.7)
                        }
                    } header: { Text("Sleep times") } footer: { Text(hours > 0 ? "Times after the flight are local. Get light in the late morning there and avoid it early in the morning." : "Times after the flight are local. Get light in the evening there.") }
                }
            } else { Empty(icon: "clock", title: "Not enough nights yet", text: "It takes five nights with the band on.") }
        }
    }
}

/// Being ill or working at night, which the calculations have to know about.
struct PausePage: View {
    @Environment(Model.self) private var model
    var body: some View {
        let today = Model.key(.now), past = (model.wishes.pauses ?? []).filter { $0.last != nil }.reversed()
        SettingsForm(Text("Ill or night shift")) {
            SettingsSection {
                ForEach([Pause.Kind?.none, .ill, .nights], id: \.self) { k in ChoiceRow(isPicked: model.wishes.pause(on: today) == k) { model.change { $0.setPause(k, on: today) } } label: { Text(Self.name(k)) } }
            } footer: { Text("While you are ill, your days don't change what counts as usual, and the plan says rest. With night shifts, irregular times cost no points and messages also come during the day.") }
            if !past.isEmpty {
                SettingsSection("Earlier") { ForEach(Array(past.enumerated()), id: \.offset) { _, p in LabeledContent { Text(verbatim: p.first == p.last ? p.first : "\(p.first) – \(p.last ?? "")").monospacedDigit() } label: { Text(Self.name(p.kind)) }.lineLimit(1).minimumScaleFactor(0.7) } }
            }
        }
    }
    static func name(_ k: Pause.Kind?) -> LocalizedStringKey { switch k { case nil: "Everything as usual"; case .ill: "I'm ill"; case .nights: "I work at night" } }
}

/// What one habit does, on more than the recovery.
struct HabitPage: View {
    let habit: String
    @Environment(Model.self) private var model
    var body: some View {
        let recovery = model.influences().first { $0.habit == habit }
        SettingsForm(Text(verbatim: Habits.name(habit))) {
            SettingsSection {
                row("Recovery", recovery) { $0.digits(0) + " %" }
                row("Time asleep", model.influences { $0.daily.totalSleepMin }.first { $0.habit == habit }) { $0.hoursAndMinutes }
                row("Heart rate variability", model.influences { $0.daily.avgHrv }.first { $0.habit == habit }) { $0.digits(0) + " ms" }
                row("Resting heart rate", model.influences { $0.daily.restingHr.map(Double.init) }.first { $0.habit == habit }) { $0.digits(1) + " bpm" }
                if let deep = model.influences({ $0.daily.deepMin }).first(where: { $0.habit == habit }) { row("Deep sleep", deep) { $0.hoursAndMinutes } }
            } footer: { if let r = recovery, model.wishes.isCounted(habit) { Text("The night after \(r.withIt) days with a lot of it, against \(r.without) days with little or none. Faint values may be chance.") } else if let r = recovery { Text("The night after \(r.withIt) days with it, against \(r.without) days without. Faint values may be chance.") } }
            if !Habits.notToTry.contains(habit), !model.wishes.isCounted(habit) { SettingsSection { PageLink { TrialPage(habit: habit) } label: { Text("Try it out for 16 days") } } footer: { Text("Switching on purpose tells you more than chance does.") } }
        }
    }
    @ViewBuilder private func row(_ name: LocalizedStringKey, _ i: Influence?, _ text: @escaping (Double) -> String) -> some View {
        if let i { HStack { Text(name); Spacer(minLength: 6); Text(verbatim: (i.points > 0 ? "+" : "−") + text(abs(i.points))).fontWeight(.semibold).monospacedDigit() }.opacity(i.isClear ? 1 : 0.5).lineLimit(1).minimumScaleFactor(0.7).accessibilityElement(children: .combine) }
    }
}

/// Trying out one habit: two days with it, two without.
struct TrialPage: View {
    var habit: String?
    @Environment(Model.self) private var model
    @State private var picked = ""

    var body: some View {
        let today = Model.key(.now)
        SettingsForm(Text("Try out a habit")) {
            if let t = model.wishes.trial {
                let said = model.answers, i = Vault.day(key: today).flatMap { d in Vault.day(key: t.first).map { d - $0 } } ?? 0
                SettingsSection {
                    LabeledContent("Habit") { Text(verbatim: Habits.name(t.habit)) }
                    if let isWith = t.isWith(today) {
                        LabeledContent("Today") { Text(isWith ? "With it" : "Without it") }
                        LabeledContent("Day") { Text("\(i + 1) of \(t.days)").monospacedDigit() }
                        ChoiceRow(isPicked: said[today]?[t.habit] == true) { Task { await model.answer(t.habit, true, on: .now) } } label: { Text("I did it today") }
                        ChoiceRow(isPicked: said[today]?[t.habit] == false) { Task { await model.answer(t.habit, false, on: .now) } } label: { Text("I didn't do it today") }
                    }
                } footer: { Text("Only what you really did counts, not the plan.") }
                if let r = t.result(said, values: model.byDay { $0.daily.recovery }) {
                    SettingsSection {
                        LabeledContent("Recovery") { Text(verbatim: "\(r.points > 0 ? "+" : "−")\(abs(r.points).digits(0)) %").fontWeight(.semibold).monospacedDigit() }
                        LabeledContent("Margin of error") { Text(verbatim: "± \(r.range.digits(0)) %").monospacedDigit() }
                    } header: { Text("Result") } footer: { Text(r.isClear ? "This is unlikely to be chance." : "This could still be chance.") }
                } else { Note("A result shows up after four days with it and four without.") }
                SettingsSection { Button(t.isWith(today) == nil ? "New trial" : "End the trial", role: t.isWith(today) == nil ? nil : .destructive) { model.change { $0.trial = nil } } }
            } else {
                SettingsSection {
                    ForEach(Habits.all.map(\.id).filter { !Habits.notToTry.contains($0) } + model.wishes.habits.filter { h in !Habits.all.contains { $0.id == h } && !model.wishes.isCounted(h) }, id: \.self) { h in
                        ChoiceRow(isPicked: picked == h) { picked = h } label: { HStack(spacing: 12) { Image(systemName: Habits.icon(h)).foregroundStyle(Color.soft).frame(width: 26); Text(verbatim: Habits.name(h)) }.lineLimit(1) }
                    }
                } footer: { Text("Two days with it, two without, for 16 days. That way a good week or bad weather doesn't decide the result.") }
                MainButton("Start today", "play.fill") { let h = picked; model.change { $0.trial = Trial(habit: h, first: today); if !$0.habits.contains(h) { $0.habits.append(h) } } }.disabled(picked.isEmpty)
            }
        }
        .onAppear { if picked.isEmpty, let habit { picked = habit } }
    }
}

/// Being on the move against being tense at rest. Both raise the pulse, only one of them is good.
struct Efforts: View {
    let stress: StressDay
    @Environment(\.tones) private var tones
    var body: some View {
        let moving = Double(stress.levels.filter { $0 == StressDay.moving }.count * 10), tense = Double(stress.high), all = max(moving + tense, 1)
        SettingsSection {
            ForEach([(tr("On the move"), moving, tones(.strain)), (tr("Tense at rest"), tense, tones(.stress))], id: \.0) { name, minutes, color in
                HStack(spacing: 10) { Text(verbatim: name).frame(width: 118, alignment: .leading); Gauge(part: minutes / all, color: color); Text(verbatim: minutes.hoursAndMinutes).fontWeight(.semibold).monospacedDigit().frame(width: 72, alignment: .trailing) }.lineLimit(1).minimumScaleFactor(0.7).accessibilityElement(children: .combine)
            }
        } header: { Text("Effort or stress") } footer: { Text("Moving raises the pulse in a good way. A high pulse while you sit still is what this score counts.") }
    }
}
