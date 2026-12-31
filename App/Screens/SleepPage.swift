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
            SleepDay(day: day, canArrange: true)
        }
        // A ring or a card on Home brings its day along.
        .onChange(of: model.visit, initial: true) { if let v = model.visit, v.at.timeIntervalSinceNow > -5 { day = v.day } }
        .onAppear { isAtRoot = true }.onDisappear { isAtRoot = false }
    }
}

/// What the page about sleep is made of, in the order it begins with.
enum SleepCard: String, BoardCard {
    case night, stood, rough, tonight, missing, falling, gettingUp, efficiency, regularity, awake, naps, pulse, alike, weeks
    static let board = ".sleep"
    var name: LocalizedStringKey {
        switch self {
        case .night: "Sleep"; case .stood: "What stood out"; case .rough: "Was something different?"; case .tonight: "Tonight"; case .missing: "Missing sleep"; case .falling: "Falling asleep"; case .gettingUp: "Getting up"
        case .efficiency: "Efficiency"; case .regularity: "Regularity"; case .awake: "Times awake"; case .naps: "Naps"; case .pulse: "Heart rate"; case .alike: "Nights like this one"; case .weeks: "Last five weeks"
        }
    }
    var icon: String {
        switch self {
        case .night: "moon.fill"; case .stood: "text.magnifyingglass"; case .rough: "questionmark.circle.fill"; case .tonight: "bed.double.fill"; case .missing: "zzz"; case .falling: "moon.fill"; case .gettingUp: "sunrise.fill"
        case .efficiency: "bed.double.fill"; case .regularity: "calendar"; case .awake: "eye.fill"; case .naps: "zzz"; case .pulse: "heart.fill"; case .alike: "square.on.square"; case .weeks: "chart.line.uptrend.xyaxis"
        }
    }
    var usualSize: CardSize { [.missing, .falling, .gettingUp, .efficiency, .regularity, .awake].contains(self) ? .small : .medium }
    var readsFinger: Bool { [.night, .pulse, .weeks].contains(self) }
    var hasHeading: Bool { [.stood, .rough, .tonight, .naps, .pulse, .alike, .weeks].contains(self) }
}

/// One night, from the score to the last weeks.
struct SleepDay: View {
    let day: Date
    var canArrange = false
    @Environment(Model.self) private var model
    @State private var pulse: [PulsePoint] = []
    private struct Shown: Equatable { let day: Date, night: Range<Int>? }

    var body: some View {
        Group {
            if let r = model.days[day] { ScoreTop(score: .sleep, day: day, record: r) } else { NoResults(score: .sleep, day: day) }
            VStack(spacing: 10) {
                Arranged(cards: SleepCards(day: day, record: model.days[day], pulse: pulse, model: model, canBegin: canArrange))
                if let r = model.days[day] {
                    QuickRow {
                        QuickTile("Details", "list.bullet", .stress) { SleepDetails(day: day) }
                        QuickTile("Body clock", "clock.fill", .strain) { ClockPage() }
                        QuickTile("Habits", "checklist", .health) { TrialPage() }
                        QuickTile("Edit", "pencil", .sleep) { EditDay(day: day, record: r, part: .sleep) }
                    }
                }
                if canArrange { ArrangeButton(board: SleepCard.board) }
            }
        }
        .task(id: Shown(day: day, night: model.days[day]?.night)) {
            pulse = []
            await model.lookForMissing(day)
            if let n = model.days[day].flatMap(NightCourse.init) { pulse = await model.pulse(in: n.start.date...n.end.date) }
        }
    }
}

/// The cards of one night.
private struct SleepCards: BoardCards {
    let day: Date, record: DayRecord?, pulse: [PulsePoint], model: Model, canBegin: Bool

    func isSame(as b: SleepCards) -> Bool { day == b.day && record == b.record && pulse == b.pulse && canBegin == b.canBegin }
    private var night: NightCourse? { record.flatMap(NightCourse.init) }
    private static let hours: (DayRecord) -> Double? = { $0.daily.totalSleepMin.map { $0 / 60 } }
    private static let score: (DayRecord) -> Double? = { Score.sleep.value($0) }
    private static let lack: (DayRecord) -> Double? = { r in r.isRunning() ? nil : r.needHours.flatMap { n in r.daily.totalSleepMin.map { max(0, n * 60 - $0) } } }

    /// The value of a small card, how it is written and what else it needs.
    private func value(_ c: SleepCard) -> (of: (DayRecord) -> Double?, text: (Double) -> String)? {
        switch c {
        case .missing: (Self.lack, \.hoursAndMinutes)
        case .falling: ({ $0.bed?.fallingAsleep }, \.hoursAndMinutes)
        case .gettingUp: ({ $0.bed?.gettingUp }, \.hoursAndMinutes)
        case .efficiency: ({ $0.daily.efficiency.map { $0 <= 1 ? $0 * 100 : $0 } }, { $0.digits(0) + " %" })
        case .regularity: ({ $0.consistency }, { $0.digits(0) + " %" })
        case .awake: ({ $0.daily.disturbances.map(Double.init) }, { $0.digits(0) })
        default: nil
        }
    }

    func has(_ card: SleepCard) -> Bool {
        if card == .tonight { return Calendar.current.isDateInToday(day) }
        guard let r = record else { return false }
        if let v = value(card) { return v.of(r) != nil }
        switch card {
        case .night: return night != nil
        case .stood: return night != nil && NightNote(day: day, record: r, pulse: pulse).hasLines(model)
        case .rough: return night != nil && (Score.sleep.value(r).map { $0 < 75 } ?? false || Score.recovery.value(r).map { $0 < 40 } ?? false)
        case .naps: return night != nil && !NightCourse.naps(r).isEmpty
        case .pulse: return night != nil && !pulse.isEmpty
        case .alike: return night != nil && model.alike(r) != nil
        case .weeks: return WeeksCard.hasLine(model, day, Self.hours) || WeeksCard.hasLine(model, day, Self.score)
        default: return false
        }
    }

    func face(_ card: SleepCard, _ size: CardSize) -> some View { link(card, size) }

    @ViewBuilder func link(_ card: SleepCard, _ size: CardSize) -> some View {
        if !has(card) { NoValue(name: card.name, icon: card.icon) }
        else if card == .tonight { TonightRows() }
        else if let r = record {
            if let v = value(card), let now = v.of(r) { ValueTile(name: card.name, icon: card.icon, value: v.text(now), caption: caption(card, now, v.of, v.text)) }
            else {
                switch card {
                case .night: if let night { NightCard(night: night, need: r.needHours) }
                case .stood: NightNote(day: day, record: r, pulse: pulse)
                case .rough: RoughNight(day: day)
                case .naps: NapRows(naps: NightCourse.naps(r))
                case .pulse: if let night { Part("Heart rate") { PulseCard(span: night.start.date...night.end.date, points: pulse, workouts: []) } }
                case .alike: if let a = model.alike(r) { AlikeCard(alike: a) }
                default: WeeksOfSleep(day: day, hours: Self.hours, score: Self.score)
                }
            }
        }
    }

    /// What is usual. Under the missing sleep of today it says how soon that is made up.
    private func caption(_ card: SleepCard, _ now: Double, _ of: @escaping (DayRecord) -> Double?, _ text: (Double) -> String) -> String {
        if card == .missing, now >= 1, Calendar.current.isDateInToday(day) {
            let nights = SleepDebt(Array(model.days.values), until: Model.key(day), formulas: model.formulas)?.nightsToGo ?? 0
            if nights > 0 { return nights == 1 ? tr("made up tonight") : tr("made up in \(nights) nights") }
        }
        return model.usual(before: day, of).map { tr("usually \(text($0))") } ?? ""
    }
}

/// The last weeks as hours or as the score.
private struct WeeksOfSleep: View {
    let day: Date, hours: (DayRecord) -> Double?, score: (DayRecord) -> Double?
    @Environment(Model.self) private var model
    @State private var showsScore = false
    var body: some View {
        let hasHours = WeeksCard.hasLine(model, day, hours), hasScore = WeeksCard.hasLine(model, day, score)
        Part("Last five weeks") {
            VStack(spacing: 10) {
                if hasHours, hasScore { Picker("Last five weeks", selection: $showsScore) { Text("Time asleep").tag(false); Text("Sleep score").tag(true) }.pickerStyle(.segmented).labelsHidden() }
                if hasScore, showsScore || !hasHours { WeeksCard(nil, day: day, tone: .sleep, odd: 12, value: score) { "\($0.digits(0)) %" } }
                else { WeeksCard(nil, day: day, tone: .sleep, odd: 1, value: hours) { ($0 * 60).hoursAndMinutes } }
            }
        }
    }
}

/// A card that has nothing for this day. Only its name stands there, so that it can still be moved.
struct NoValue: View {
    let name: LocalizedStringKey, icon: String
    var body: some View { Tile(name, icon) { Baseline().frame(height: 30) } }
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
    @Environment(Model.self) private var model
    var body: some View {
        CircleTop { BigRing(score: score, value: nil, size: 124) } words: {
            Text(verbatim: model.emptyDay(day)).font(.title3.weight(.semibold))
            if namesDay { DayName(day: day) }
            if model.whyMissing(day) != nil, let why = model.reason(score, on: day) { Text(verbatim: why).font(.footnote).foregroundStyle(Color.soft).lineLimit(3) }
        }
        .task(id: day) { await model.lookForMissing(day) }
    }
}
