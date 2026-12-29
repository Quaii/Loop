import Engine
import SwiftUI
import Vault

/// The part about sleep: how the night was, what to do tonight, and how it went lately.
struct SleepPage: View {
    /// Whether it is in front, with nothing opened on top of it.
    @Binding var isAtRoot: Bool
    @Environment(Model.self) private var model
    @State private var day = Calendar.current.startOfDay(for: .now)

    var body: some View {
        DayForm(tr("Sleep"), day: $day, used: Set(model.days.filter { $0.value.night != nil || $0.value.daily.totalSleepMin != nil }.keys)) {
            SleepDay(day: day)
        }
        // A ring or a card on Home brings its day along.
        .onChange(of: model.visit, initial: true) { if let v = model.visit, v.at.timeIntervalSinceNow > -5 { day = v.day } }
        .onAppear { isAtRoot = true }.onDisappear { isAtRoot = false }
    }
}

/// One night, from the score to the last weeks.
struct SleepDay: View {
    let day: Date
    @Environment(Model.self) private var model
    @State private var pulse: [PulsePoint] = []
    @State private var showsScore = false
    private struct Shown: Equatable { let day: Date, night: Range<Int>? }

    var body: some View {
        Group {
            if let r = model.days[day] { night(r) } else { NoResults(score: .sleep, day: day) }
            if Calendar.current.isDateInToday(day) { TonightRows() }
            if let r = model.days[day] { more(r) }
        }
        .task(id: Shown(day: day, night: model.days[day]?.night)) {
            pulse = []
            if let n = model.days[day].flatMap(NightCourse.init) { pulse = await model.pulse(in: n.start.date...n.end.date) }
        }
    }

    @ViewBuilder private func night(_ r: DayRecord) -> some View {
        ScoreTop(score: .sleep, day: day, record: r)
        if let night = NightCourse(r) {
            NightCard(night: night, need: r.needHours)
            NightNote(day: day, record: r, pulse: pulse)
            if Score.sleep.value(r).map({ $0 < 75 }) ?? false || Score.recovery.value(r).map({ $0 < 40 }) ?? false { RoughNight(day: day) }
        }
    }

    @ViewBuilder private func more(_ r: DayRecord) -> some View {
        CardFlow {
            missing(r)
            tile("Falling asleep", "moon.fill", r, \.hoursAndMinutes) { $0.bed?.fallingAsleep }
            tile("Getting up", "sunrise.fill", r, \.hoursAndMinutes) { $0.bed?.gettingUp }
            tile("Efficiency", "bed.double.fill", r, { $0.digits(0) + " %" }) { $0.daily.efficiency.map { $0 <= 1 ? $0 * 100 : $0 } }
            tile("Regularity", "calendar", r, { $0.digits(0) + " %" }) { $0.consistency }
            tile("Times awake", "eye.fill", r, { $0.digits(0) }) { $0.daily.disturbances.map(Double.init) }
        }
        if let night = NightCourse(r) {
            NapRows(naps: NightCourse.naps(r))
            if !pulse.isEmpty { Part("Heart rate") { PulseCard(span: night.start.date...night.end.date, points: pulse, workouts: []) } }
        }
        let hours: (DayRecord) -> Double? = { $0.daily.totalSleepMin.map { $0 / 60 } }, score: (DayRecord) -> Double? = { Score.sleep.value($0) }
        let hasHours = WeeksCard.hasLine(model, day, hours), hasScore = WeeksCard.hasLine(model, day, score)
        if hasHours || hasScore { Part("Last five weeks") {
            VStack(spacing: 10) {
                if hasHours, hasScore { Picker("Last five weeks", selection: $showsScore) { Text("Time asleep").tag(false); Text("Sleep score").tag(true) }.pickerStyle(.segmented).labelsHidden() }
                if hasScore, showsScore || !hasHours { WeeksCard(nil, day: day, tone: .sleep, value: score) { "\($0.digits(0)) %" } }
                else { WeeksCard(nil, day: day, tone: .sleep, value: hours) { ($0 * 60).hoursAndMinutes } }
            }
        } }
        QuickRow {
            QuickTile("Details", "list.bullet", .stress) { SleepDetails(day: day) }
            QuickTile("Body clock", "clock.fill", .strain) { ClockPage() }
            QuickTile("Habits", "checklist", .health) { TrialPage() }
            QuickTile("Edit", "pencil", .sleep) { EditDay(day: day, record: r, part: .sleep) }
        }
    }

    /// What this night lacked. Today it also says how soon that is made up.
    @ViewBuilder private func missing(_ r: DayRecord) -> some View {
        let lack: (DayRecord) -> Double? = { r in r.isRunning() ? nil : r.needHours.flatMap { n in r.daily.totalSleepMin.map { max(0, n * 60 - $0) } } }
        if let now = lack(r) {
            let nights = now >= 1 && Calendar.current.isDateInToday(day) ? SleepDebt(Array(model.days.values), until: Model.key(day), formulas: model.formulas)?.nightsToGo ?? 0 : 0
            ValueTile(name: "Missing sleep", icon: "zzz", value: now.hoursAndMinutes, caption: nights == 1 ? tr("made up tonight") : nights > 1 ? tr("made up in \(nights) nights") : model.usual(before: day, lack).map { tr("usually \($0.hoursAndMinutes)") } ?? "")
        }
    }
    @ViewBuilder private func tile(_ name: LocalizedStringKey, _ icon: String, _ r: DayRecord, _ text: @escaping (Double) -> String, _ value: @escaping (DayRecord) -> Double?) -> some View {
        if let now = value(r) { ValueTile(name: name, icon: icon, value: text(now), caption: model.usual(before: day, value).map { tr("usually \(text($0))") } ?? "") }
    }
}

/// What matters for the coming night: how much, when to go to bed, and when to get up.
private struct TonightRows: View {
    @Environment(Model.self) private var model
    var body: some View {
        let tonight = model.tonight(Calendar.current.startOfDay(for: .now))
        SettingsSection("Tonight") {
            if let tonight {
                PageLink { NeedPage() } label: { row(tonight.aimHours < tonight.needHours ? "Planned sleep" : "Sleep need", "moon.zzz.fill", (tonight.aimHours * 60).hoursAndMinutes) }
                row("In bed by", "bed.double.fill", tonight.bed.formatted(.inApp.hour().minute()))
            }
            PageLink { AlarmPage() } label: { row("Alarm", "alarm.fill", model.alarm.next().map { $0.formatted(.inApp.hour().minute()) } ?? tr("Off")) }
        }
    }
    private func row(_ name: LocalizedStringKey, _ icon: String, _ value: String) -> some View {
        HStack(spacing: 12) {
            Image(systemName: icon).foregroundStyle(Color.soft).frame(width: 26).accessibilityHidden(true)
            Text(name); Spacer(minLength: 6)
            Text(verbatim: value).fontWeight(.semibold).monospacedDigit()
        }
        .lineLimit(1).minimumScaleFactor(0.75).accessibilityElement(children: .combine)
    }
}

/// What a page begins with: a circle in the middle, as the rings on Home are, and below it what it says.
struct CircleTop<Round: View, Words: View>: View {
    @ViewBuilder let circle: Round
    @ViewBuilder let words: Words
    var body: some View {
        VStack(spacing: 10) {
            circle
            VStack(spacing: 2) { words }.lineLimit(1).minimumScaleFactor(0.7).multilineTextAlignment(.center)
        }
        .frame(maxWidth: .infinity).contentShape(.rect).accessibilityElement(children: .combine)
    }
}

/// The ring of a score with what it says in words.
struct ScoreTop: View {
    let score: Score, day: Date, record: DayRecord
    /// Where nothing else on the page says which day it is.
    var namesDay = false
    @Environment(Model.self) private var model

    var body: some View {
        let value = score.value(record), plan = score == .strain ? model.plan(on: day) : nil
        CircleTop { BigRing(score: score, value: value, size: 124) } words: {
            Text(verbatim: Score.word(score, value, isRunning: score != .stress && record.isRunning())).font(.title2.weight(.semibold))
            if namesDay { DayName(day: day) }
            if let plan, plan.kind != .rest { Text("Goal: \("\(plan.target.lowerBound.digits(0)) – \(plan.target.upperBound.digits(0))")").font(.subheadline).foregroundStyle(Color.soft).monospacedDigit() }
            if let why = model.reason(score, on: day) { Text(verbatim: why).font(.footnote).foregroundStyle(Color.soft).lineLimit(3) }
        }
    }
}

private struct DayName: View {
    let day: Date
    var body: some View { Text(verbatim: Calendar.current.isDateInToday(day) ? tr("Today") : day.formatted(.inApp.weekday(.wide).day().month(.wide))).font(.subheadline).foregroundStyle(Color.soft) }
}

struct NoResults: View {
    let score: Score, day: Date
    var namesDay = false
    var body: some View {
        CircleTop { BigRing(score: score, value: nil, size: 124) } words: {
            Text("No results for this day.").font(.title3.weight(.semibold))
            if namesDay { DayName(day: day) }
        }
    }
}
