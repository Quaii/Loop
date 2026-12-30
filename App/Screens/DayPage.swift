import Analytics
import Charts
import Engine
import SwiftUI
import Vault

extension DayRecord {
    /// A day nobody has recorded, so that the page has something to show its shape with.
    static func empty(_ key: String) -> DayRecord {
        DayRecord(day: key, origin: .band, recipe: 0, daily: DailyMetric(day: key, totalSleepMin: nil, efficiency: nil, deepMin: nil, remMin: nil, lightMin: nil, disturbances: nil, restingHr: nil, avgHrv: nil, recovery: nil, strain: nil, exerciseCount: nil))
    }
}

/// One day at a glance: the three scores on top, then the cards the person wants to see. Without a recording the page is the same, only without values.
struct DayPage: View {
    let day: Date, record: DayRecord, isEmpty: Bool, isShown: Bool, stage: DayStage
    @Environment(Model.self) private var model
    @State private var pulse: [PulsePoint]?
    private let editing = HomeEditing.shared
    private struct Words: Equatable { let record: DayRecord, language: AppLanguage }

    var body: some View {
        // Coming into view must not draw it again, so the page below doesn't hear of it.
        DayContent(day: day, record: record, isEmpty: isEmpty, pulse: pulse, limit: isShown ? DayStage.all : stage.cards, stage: stage).equatable()
            .sheet(isPresented: Binding { isShown && editing.isHome && editing.isAdding } set: { editing.isAdding = $0 }) { AddCards(cards: DayCards(day: day, record: record, isEmpty: isEmpty, pulse: pulse ?? [], isLoading: pulse == nil, model: model)).environment(model) }
            .onChange(of: isShown, initial: true) { if isShown { editing.front = day } }
            .task(id: Words(record: record, language: .current)) { pulse = isEmpty ? [] : await model.pulse(on: day); await model.coach.makeLine(model) }
    }
}

private struct DayContent: View, Equatable {
    let day: Date, record: DayRecord, isEmpty: Bool, pulse: [PulsePoint]?
    /// How many cards are there already. A page out of sight gets them one by one.
    let limit: Int, stage: DayStage
    /// Another language changes every word here, though no value.
    private let language = AppLanguage.current
    @Environment(Model.self) private var model
    private let editing = HomeEditing.shared

    init(day: Date, record: DayRecord, isEmpty: Bool, pulse: [PulsePoint]?, limit: Int, stage: DayStage) { self.day = day; self.record = record; self.isEmpty = isEmpty; self.pulse = pulse; self.limit = limit; self.stage = stage }

    nonisolated static func == (a: Self, b: Self) -> Bool { a.day == b.day && a.limit == b.limit && a.isEmpty == b.isEmpty && a.pulse == b.pulse && a.record == b.record && a.language == b.language }

    var body: some View {
        let cards = DayCards(day: day, record: record, isEmpty: isEmpty, pulse: pulse ?? [], isLoading: pulse == nil, model: model)
        VStack(spacing: 10) {
            VStack(spacing: 10) {
                RingRow(sleep: Score.sleep.value(record), recovery: Score.recovery.value(record), strain: Score.strain.value(record), day: day)
                if !isEmpty { Words(day: day, record: record) }
                else if !model.days.isEmpty, !Calendar.current.isDateInToday(day) { Text("No results for this day.").font(.headline).lineLimit(1).minimumScaleFactor(0.7) }
            }
            .padding(.bottom, 12).allowsHitTesting(!editing.isHome)
            CardBoard(cards: cards, limit: limit, stage: stage)
            ArrangeButton(board: HomeCard.board, title: "Edit Today").padding(.top, 4)
        }
    }
}

/// What the cards of one day are made of.
@MainActor struct DayCards {
    let day: Date, record: DayRecord, isEmpty: Bool, pulse: [PulsePoint]
    /// The pulse is still being read. Its card keeps its place meanwhile, or everything below would jump.
    var isLoading = false
    let model: Model

    var energy: EnergyDay? { EnergyDay(record, dayStart: Int(day.timeIntervalSince1970), now: min(Int(Date.now.timeIntervalSince1970), Int(day.timeIntervalSince1970) + 86_400)) }
    var pace: StepsPace? { model.stepsPace(on: day, record) }

    /// What was not measured is left out. The page without any values shows its cards all the same.
    func has(_ card: HomeCard) -> Bool {
        if isEmpty { return ![.oxygen, .workouts, .tonight, .plan, .coach, .battery, .pace, .timeline].contains(card) && (card != .log || Calendar.current.isDateInToday(day)) }
        switch card {
        case .plan: return model.plan(on: day) != nil
        case .coach: return model.coach.line(for: Model.key(day)) != nil
        case .log: return Calendar.current.isDateInToday(day)
        case .battery: return energy != nil
        case .pace: return pace != nil
        case .timeline: return model.marks(on: day).count > 1
        case .sleep: return NightCourse(record) != nil
        case .heart: return !pulse.isEmpty || isLoading && Score.strain.value(record) != nil
        case .week: return true
        case .workouts: return !model.workouts(on: day).isEmpty
        case .tonight: return model.tonight(day) != nil
        default: return SmallCard.value(card, record) != nil
        }
    }
}

/// How a card looks. Without a value for the day only its name stands there, so that it can still be moved.
struct CardFace: View {
    let card: HomeCard, cards: DayCards, size: CardSize
    init(card: HomeCard, cards: DayCards, size: CardSize? = nil) { self.card = card; self.cards = cards; self.size = size ?? card.usualSize }

    var body: some View {
        let day = cards.day, record = cards.record, model = cards.model
        if !cards.has(card), !HomeCard.values.contains(card) { Tile(card.name, card.icon) { Baseline().frame(height: 30) } }
        else {
            switch card {
            case .plan: PlanTile(day: day, record: record, isSmall: size == .small)
            case .coach: CoachLine(day: day)
            case .log: LogTile(isSmall: size == .small)
            case .sleep: SleepTile(night: NightCourse(record), need: record.needHours, size: size)
            case .heart: PulseTile(points: cards.pulse, day: day, marks: model.marks(on: day).filter(\.isInChart), isLoading: cards.isLoading, size: size)
            case .battery: if let e = cards.energy { EnergyTile(day: day, energy: e, size: size) }
            case .pace: if let p = cards.pace { PaceTile(pace: p, day: day, size: size) }
            case .timeline: TimelineTile(marks: model.marks(on: day), size: size)
            case .week: WeekTile(day: day, size: size)
            case .workouts: VStack(spacing: 10) { ForEach(model.workouts(on: day), id: \.startTs) { WorkoutTile(workout: $0, isSmall: size == .small) } }
            case .tonight: if let tonight = model.tonight(day) { TonightTile(tonight: tonight, wake: record.night.map { $0.upperBound.date } ?? day, caffeine: Calendar.current.component(.hour, from: .now) >= 17 ? model.caffeine(at: tonight.bed) : 0, plan: model.plan(on: day), recovery: Score.recovery.value(record), isSmall: size == .small) }
            default: SmallCard(card: card, day: day, record: record, size: size)
            }
        }
    }
}

/// A card with the page behind it.
struct CardLink: View {
    let card: HomeCard, cards: DayCards, size: CardSize
    init(card: HomeCard, cards: DayCards, size: CardSize? = nil) { self.card = card; self.cards = cards; self.size = size ?? card.usualSize }

    var body: some View {
        let face = CardFace(card: card, cards: cards, size: size), day = cards.day
        switch card {
        case .log: face
        case .coach: Button { cards.model.opensCoach = true } label: { face }.buttonStyle(CardPress())
        case .workouts: VStack(spacing: 10) { ForEach(cards.model.workouts(on: day), id: \.startTs) { w in NavigationLink { WorkoutPage(workout: w) } label: { WorkoutTile(workout: w, isSmall: size == .small) }.buttonStyle(CardPress()) } }
        case .timeline: link(face) { TimeOfDayPage(day: day) }
        case .tonight: link(face) { NeedPage() }
        case .sleep, .regularity, .missing: Button { cards.model.openSleep(day) } label: { face }.buttonStyle(CardPress())
        case .battery, .week: link(face) { ScorePage(score: .recovery, day: day) }
        case .stress: link(face) { ScorePage(score: .stress, day: day) }
        default: if let vital = card.vital { link(face) { VitalPage(vital: vital, day: day) } } else { link(face) { ScorePage(score: .strain, day: day) } }
        }
    }
    private func link(_ face: some View, @ViewBuilder _ page: () -> some View) -> some View { NavigationLink(destination: page) { face }.buttonStyle(CardPress()) }
}

/// The day in a sentence, and the first value of the night that isn't as usual.
private struct Words: View {
    let day: Date, record: DayRecord
    @Environment(Model.self) private var model

    var body: some View {
        VStack(spacing: 4) {
            // Always one line in the same size, whatever the day and the language.
            if let sentence { Text(verbatim: sentence).font(.headline).lineLimit(1).minimumScaleFactor(0.8) }
            if let detail { Text(verbatim: detail).font(.subheadline).foregroundStyle(Color.soft).lineLimit(1).minimumScaleFactor(0.7) }
        }
        .multilineTextAlignment(.center).padding(.horizontal, 2).frame(maxWidth: .infinity).accessibilityElement(children: .combine)
    }

    private var sentence: String? {
        let recovery = Score.recovery.value(record).map { v in switch Scale.recovery(v) { case .high: tr("good recovery"); case .medium: tr("okay recovery"); case .low: tr("low recovery") } }
        let sleep = Score.sleep.value(record).map { $0 >= 85 ? tr("enough sleep") : $0 >= 70 ? tr("almost enough sleep") : tr("too little sleep") }
        let both = [recovery, sleep].compactMap { $0 }, locale = AppLanguage.current.locale, code = locale.language.languageCode?.identifier ?? ""
        guard let first = both.first else { return nil }
        return first.prefix(1).uppercased(with: locale) + first.dropFirst() + both.dropFirst().map { (code == "zh" ? "，" : code == "ja" ? "、" : code == "ar" ? "، " : ", ") + $0 }.joined()
    }

    private var detail: String? {
        if model.pause(on: day) == .ill { return tr("Marked as ill, so this day isn't counted as usual") }
        if sentence == nil { return model.reason(.recovery, on: day) }
        let health = HealthSummary(record, day: day, model: model)
        guard health.isKnown else { return nil }
        guard let v = health.outside.first, let now = v.value(record), let range = model.range(v, before: day) else { return tr("All as usual") }
        return "\(v.shortName) · \(now > range.upperBound ? tr("Higher than usual") : tr("Lower than usual"))"
    }
}

private struct SleepTile: View {
    let night: NightCourse?, need: Double?, size: CardSize
    @Environment(\.tones) private var tones

    var body: some View {
        if size == .low { LowTile("Sleep", "moon.fill", night?.asleep.hoursAndMinutes ?? "–") { if let night, !night.pieces.isEmpty { SmallNight(night: night, height: 40) } else { Baseline().frame(height: 30) } } } else { full }
    }

    private var full: some View {
        Tile("Sleep", "moon.fill", detail: size == .small ? "" : night.map { "\($0.start.clockTime) – \($0.end.clockTime)" } ?? "") {
            Headline(value: night?.asleep.hoursAndMinutes ?? "–", caption: size == .small ? "" : need.map { tr("of \(($0 * 60).hoursAndMinutes) needed") } ?? "", isWide: true, font: .title2)
            if size == .small { Spacer(minLength: 0) }
            if let night {
                if !night.pieces.isEmpty { SmallNight(night: night, height: size == .small ? 38 : size == .medium ? 68 : 116).bleedsAside(14).padding(.bottom, size == .large ? 0 : -6) }
                if size == .large, !night.pieces.isEmpty {
                    HStack(spacing: 8) {
                        ForEach(NightCourse.Stage.allCases) { s in
                            VStack(alignment: .leading, spacing: 2) {
                                HStack(spacing: 5) { Circle().fill(s.color(tones)).frame(width: 7, height: 7); Text(verbatim: s.word).foregroundStyle(Color.soft) }.font(.caption)
                                Text(verbatim: night.minutes(s).hoursAndMinutes).font(.footnote.weight(.semibold)).monospacedDigit()
                            }
                            .lineLimit(1).minimumScaleFactor(0.7).frame(maxWidth: .infinity, alignment: .leading)
                        }
                    }
                    .padding(.top, 5)
                }
            } else { Baseline().frame(height: 40) }
        }
    }
}

// MARK: Small cards

/// One value with its name, and its last week drawn right on the card. The largest shows four weeks where the value has a usual range.
private struct SmallCard: View {
    let card: HomeCard, day: Date, record: DayRecord, size: CardSize
    @Environment(Model.self) private var model
    @Environment(\.tones) private var tones

    static func value(_ card: HomeCard, _ r: DayRecord) -> Double? {
        if let vital = card.vital { return r.isRunning() ? nil : vital.value(r) }
        switch card {
        case .regularity: return r.isRunning() ? nil : r.consistency
        case .missing: return r.isRunning() ? nil : r.needHours.flatMap { n in r.daily.totalSleepMin.map { max(0, n * 60 - $0) } }
        case .stress: return r.stress?.average
        case .steps: return r.daily.steps.map(Double.init)
        case .energy: return r.daily.activeKcalEst
        case .zones: return r.zones.flatMap { $0.count == 6 ? Double($0[1...].reduce(0, +)) : nil }.flatMap { $0 >= 1 ? $0 : nil }
        default: return nil
        }
    }

    private func text(_ v: Double) -> String {
        if let vital = card.vital { return vital == .breathing ? "\(vital.text(v)) /min" : vital.text(v) }
        switch card {
        case .regularity: return "\(v.digits(0)) %"
        case .missing, .zones: return v.hoursAndMinutes
        case .stress: return v.digits(1)
        case .energy: return "\(v.digits(0)) kcal"
        default: return v.digits(0)
        }
    }

    private var tone: Tone {
        switch card { case .resting, .zones: .heart; case .regularity, .missing: .sleep; case .stress: .stress; case .steps: .steps; case .energy: .strain; default: .health }
    }

    var body: some View {
        let now = Self.value(card, record), range = card.vital.flatMap { model.range($0, before: day) }, isUsual = now.flatMap { n in card.vital.flatMap { v in range.map { v.isUsual(n, $0) } } } ?? true
        if size == .low {
            LowTile(card.name, card.icon, now.map(text) ?? "–", mark: isUsual ? nil : now.flatMap { n in range.map { n > $0.upperBound } }) { picture(days.map { model.days[$0].flatMap { Self.value(card, $0) } }).frame(height: 36).environment(\.layoutDirection, .leftToRight) }
        } else { full(now, range, isUsual) }
    }
    private var days: [Date] { (0..<7).compactMap { Calendar.current.date(byAdding: .day, value: $0 - 6, to: day) } }

    private func full(_ now: Double?, _ range: ClosedRange<Double>?, _ isUsual: Bool) -> some View {
        Tile(card.name, card.icon) {
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                Figure(now.map(text) ?? "–", font: .title2, unit: .footnote)
                if !isUsual, let now, let range { Image(systemName: now > range.upperBound ? "arrow.up" : "arrow.down").font(.footnote.weight(.bold)).foregroundStyle(.orange).accessibilityLabel(now > range.upperBound ? "Higher than usual" : "Lower than usual") }
                if size != .small, now != nil, let usual = model.usual(before: day, { Self.value(card, $0) }) { Text("usually \(text(usual))").font(.footnote).foregroundStyle(Color.soft).monospacedDigit().lineLimit(1).minimumScaleFactor(0.7) }
            }
            if size == .large, card.vital != nil || card == .regularity { month(range) } else { week }
        }
    }

    @ViewBuilder private func month(_ range: ClosedRange<Double>?) -> some View {
        let points: [FlowChart.Point] = (0..<28).compactMap { i in
            guard let d = Calendar.current.date(byAdding: .day, value: i - 27, to: day), let v = model.days[d].flatMap({ Self.value(card, $0) }) else { return nil }
            return .init(at: d, value: v)
        }
        if points.count > 1 { FlowChart(points: points, color: tones(tone), height: 170, usual: range, ends: (points[0].at.formatted(.inApp.day().month(.abbreviated)), points[points.count - 1].at.formatted(.inApp.day().month(.abbreviated))), margin: 14) }
    }

    @ViewBuilder private var week: some View {
        let dates = days, week = dates.map { model.days[$0].flatMap { Self.value(card, $0) } }
        let isOfTheDay = card == .stress && record.stress != nil || card == .zones && record.zones?.count == 6
        // One value makes no line and no comparison. The card is just lower then.
        if isOfTheDay || week.count(where: { $0 != nil }) != 1 {
            Spacer(minLength: 0)
            picture(week).frame(height: size == .small ? 46 : size == .medium ? 60 : 120).bleedsAside(14).padding(.bottom, size == .large && card != .stress ? 0 : -14).environment(\.layoutDirection, .leftToRight).accessibilityHidden(true)
            if size == .large, card != .stress {
                let names = card == .zones && isOfTheDay ? (1...5).map(String.init) : dates.map { $0.formatted(.inApp.weekday(.narrow)) }
                HStack(spacing: 5) { ForEach(names.indices, id: \.self) { Text(verbatim: names[$0]).frame(maxWidth: .infinity) } }.padding(.horizontal, Bars.side).bleedsAside(14).font(.caption).foregroundStyle(Color.soft).environment(\.layoutDirection, .leftToRight).accessibilityHidden(true)
            }
        }
    }

    /// Only where no names of the days stand below them.
    private var root: CGFloat { [.small, .medium].contains(size) ? 10 : 0 }

    @ViewBuilder private func picture(_ week: [Double?]) -> some View {
        let color = tones(tone)
        if week.allSatisfy({ $0 == nil }) { Baseline() }
        else if card == .stress, let s = record.stress, !StressBars.bars(s, day: day, step: 5).isEmpty { StressBars(day: day, stress: s, step: 5).chartXAxis(.hidden).chartYAxis(.hidden) }
        else if card == .zones, let zones = record.zones, zones.count == 6 { Bars(values: zones[1...].map(Double.init), color: color, strong: nil, root: root) }
        else if card.vital != nil || card == .regularity { WeekLine(values: week, color: color).padding(.bottom, size == .low ? 0 : 14) }
        else { Bars(values: week.map { $0 ?? 0 }, color: color, strong: 6, root: root) }
    }
}

/// Stands where a chart will be.
struct Baseline: View {
    var body: some View { VStack { Spacer(minLength: 0); Capsule().fill(Color.primary.opacity(0.14)).frame(height: 2) } }
}

/// Up to seven nights as a line, right on its card. A single one makes no line.
struct WeekLine: View {
    let values: [Double?], color: Color

    var body: some View {
        GeometryReader { space in
            let known = values.compactMap { $0 }, low = known.min() ?? 0, width = max((known.max() ?? 1) - low, 0.001), line: CGFloat = 2
            let points: [CGPoint] = values.indices.compactMap { (i: Int) -> CGPoint? in
                guard let v = values[i] else { return nil }
                return CGPoint(x: space.size.width * Double(i) / Double(max(values.count - 1, 1)), y: line / 2 + (space.size.height - line) * (1 - (v - low) / width))
            }
            Path { p in
                guard points.count > 1, let first = points.first else { return }
                p.move(to: first)
                for (a, b) in zip(points, points.dropFirst()) { let x = (a.x + b.x) / 2; p.addCurve(to: b, control1: CGPoint(x: x, y: a.y), control2: CGPoint(x: x, y: b.y)) }
            }
            .stroke(LinearGradient(colors: [color.opacity(0.35), color], startPoint: .leading, endPoint: .trailing), style: StrokeStyle(lineWidth: line, lineCap: .round, lineJoin: .round))
        }
    }
}

/// Small bars, right on their card.
struct Bars: View {
    let values: [Double], color: Color, strong: Int?
    /// Where they grow out of the lower edge of the card: this much of each, so that the round corners never hide a low one.
    var root: CGFloat = 0
    @Environment(\.tones) private var tones
    /// From the side of the card to the first bar, and from the last to the other side.
    static let side: CGFloat = 5

    var body: some View {
        let top = max(values.max() ?? 1, 1)
        GeometryReader { space in
            HStack(alignment: .bottom, spacing: 5) {
                ForEach(values.indices, id: \.self) { i in
                    RoundedRectangle(cornerRadius: 3).fill(root > 0 && values[i] <= 0 ? Color.primary.opacity(0.14) : strong == nil || i == strong ? color : tones.isOn ? color.opacity(0.32) : .quiet).frame(height: max(3, root + (space.size.height - root) * values[i] / top))
                }
            }
            .padding(.horizontal, Self.side)
            .frame(height: space.size.height, alignment: .bottom)
        }
    }
}

// MARK: Wide cards

/// The recovery of the last seven days, each with its weekday.
private struct WeekTile: View {
    let day: Date, size: CardSize
    @Environment(\.tones) private var tones
    @Environment(Model.self) private var model

    var body: some View {
        let days = (0..<7).compactMap { Calendar.current.date(byAdding: .day, value: $0 - 6, to: day) }, values = days.map { model.days[$0].flatMap(Score.recovery.value) }, known = values.compactMap { $0 }
        let average = known.isEmpty ? "–" : "\((known.reduce(0, +) / Double(known.count)).digits(0)) %"
        if size == .small {
            Tile("Recovery", "calendar") {
                Headline(value: average, caption: known.isEmpty ? "" : tr("on average"), isWide: true, font: .title2)
                Spacer(minLength: 0)
                small(days, values)
            }
        } else if size == .low { LowTile("Recovery this week", "calendar", average) { small(days, values) } }
        else { full(days, values, known) }
    }

    private func small(_ days: [Date], _ values: [Double?]) -> some View {
        HStack(alignment: .bottom, spacing: 5) { ForEach(days.indices, id: \.self) { i in RoundedRectangle(cornerRadius: 3).fill(values[i].map(tones.recovery) ?? Color.primary.opacity(0.14)).frame(height: max(3, 32 * (values[i] ?? 0) / 100)) } }.frame(height: 32, alignment: .bottom)
    }

    private func full(_ days: [Date], _ values: [Double?], _ known: [Double]) -> some View {
        let bar: CGFloat = size == .large ? 130 : 60
        return Tile("Recovery this week", "calendar", detail: known.isEmpty ? "" : "\((known.reduce(0, +) / Double(known.count)).digits(0)) % \(tr("on average"))") {
            HStack(alignment: .bottom, spacing: 8) {
                ForEach(days.indices, id: \.self) { i in
                    VStack(spacing: 5) {
                        Text(verbatim: values[i]?.digits(0) ?? "–").font(.caption.weight(.semibold)).monospacedDigit().foregroundStyle(values[i] == nil ? .secondary : .primary)
                        RoundedRectangle(cornerRadius: 4).fill(values[i].map(tones.recovery) ?? Color.primary.opacity(0.14)).frame(width: 22, height: max(3, bar * (values[i] ?? 0) / 100))
                        Text(verbatim: days[i].formatted(.inApp.weekday(.narrow))).font(.caption).foregroundStyle(Color.soft)
                    }
                    .frame(maxWidth: .infinity)
                }
            }
            .lineLimit(1).frame(height: bar + 42, alignment: .bottom).padding(.top, 2)
        }
    }
}

/// The pulse from midnight on. What happened stands right on the line, where it happened.
private struct PulseTile: View {
    let points: [PulsePoint], day: Date
    var marks: [Mark] = [], isLoading = false, size = CardSize.medium
    @Environment(\.tones) private var tones

    /// What is worth a sign, with the height of the line there. Two that would touch become one: a workout before getting up, and that before a coffee.
    private func signs(_ span: TimeInterval) -> [(mark: Mark, bpm: Double)] {
        func rank(_ m: Mark) -> Int { switch m.kind { case .workout: 0; case .up: 1; case .nap: 2; default: 3 } }
        var out: [Mark] = []
        for m in marks.sorted(by: { rank($0) < rank($1) }) where out.allSatisfy({ abs($0.at.timeIntervalSince(m.at)) > span * 0.075 }) { out.append(m) }
        return out.compactMap { m in
            // The highest beat around it, so that the sign stands clear of the line.
            let near = points.filter { abs(Double($0.start) - m.at.timeIntervalSince1970) < span * 0.03 }.map(\.bpm).max()
            return near.map { (m, $0) }
        }
    }

    var body: some View {
        let value = points.isEmpty ? "–" : "\((points.map(\.bpm).min() ?? 0).digits(0)) – \((points.map(\.bpm).max() ?? 0).digits(0)) bpm"
        if size == .low { LowTile("Heart rate", "heart.fill", value) { if points.isEmpty { Baseline().frame(height: 30).opacity(isLoading ? 0 : 1) } else { chart.frame(height: 40) } } }
        else {
            Tile("Heart rate", "heart.fill", detail: points.isEmpty || size == .small ? "" : tr("Lowest and highest")) {
                Figure(value, font: .title2, unit: .footnote)
                if size == .small { Spacer(minLength: 0) }
                if isLoading { Color.clear.frame(height: size.chart(84)).bleeds() } else if points.isEmpty { Baseline().frame(height: 40) } else { chart.frame(height: size.chart(84)).bleeds() }
            }
        }
    }

    private var chart: some View {
        let low = points.map(\.bpm).min() ?? 40, high = points.map(\.bpm).max() ?? 180, room = high - low, floor = low - room * 0.35, color = tones(.heart)
        // The line goes from one edge of the card to the other.
        let first = points.first?.start.date ?? day, last = max(points.last?.start.date ?? day, first.addingTimeInterval(1)), span = last.timeIntervalSince(first)
        return Chart {
            ForEach(points) { p in
                AreaMark(x: .value("Time", p.start.date), yStart: .value("None", floor), yEnd: .value("bpm", p.bpm), series: .value("Part", p.stretch))
                    .foregroundStyle(LinearGradient(colors: [color.opacity(0.3), color.opacity(0)], startPoint: .top, endPoint: .bottom))
                LineMark(x: .value("Time", p.start.date), y: .value("bpm", p.bpm), series: .value("Part", p.stretch))
                    .foregroundStyle(color).lineStyle(StrokeStyle(lineWidth: 1.75, lineCap: .round, lineJoin: .round))
            }
            ForEach([.small, .low].contains(size) ? [] : signs(span), id: \.mark.id) { s in
                PointMark(x: .value("Time", s.mark.at), y: .value("bpm", s.bpm)).symbolSize(0)
                    .annotation(position: .top, spacing: 5, overflowResolution: .init(x: .fit(to: .chart), y: .disabled)) { Image(systemName: s.mark.icon).font(.system(size: 11, weight: .medium)).foregroundStyle(Color.soft) }
            }
        }
        .chartXScale(domain: first...last).chartYScale(domain: floor...high + room * 0.3)
        .chartXAxis(.hidden).chartYAxis(.hidden).environment(\.layoutDirection, .leftToRight).accessibilityHidden(true)
    }
}

/// The lowest a card can be: its value at the front, and its picture beside it.
struct LowTile<Picture: View>: View {
    let name: LocalizedStringKey, icon: String, value: String
    /// Set when the value isn't as usual: whether it is higher.
    var mark: Bool?
    @ViewBuilder let picture: Picture
    init(_ name: LocalizedStringKey, _ icon: String, _ value: String, mark: Bool? = nil, @ViewBuilder picture: () -> Picture) { self.name = name; self.icon = icon; self.value = value; self.mark = mark; self.picture = picture() }

    var body: some View {
        HStack(spacing: 14) {
            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 6) { Image(systemName: icon).foregroundStyle(Color.soft).accessibilityHidden(true); Text(name) }.font(.subheadline.weight(.semibold)).minimumScaleFactor(0.7)
                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    Figure(value, font: .title3, unit: .footnote)
                    if let mark { Image(systemName: mark ? "arrow.up" : "arrow.down").font(.footnote.weight(.bold)).foregroundStyle(.orange).accessibilityLabel(mark ? "Higher than usual" : "Lower than usual") }
                }
            }
            .lineLimit(1).frame(maxWidth: .infinity, alignment: .leading)
            // It runs on to the edge at the end of the card.
            picture.frame(maxWidth: .infinity).padding(.trailing, -14).accessibilityHidden(true)
        }
        .padding(.horizontal, 14).padding(.vertical, 12).frame(maxWidth: .infinity, maxHeight: .infinity).clipShape(.rect(cornerRadius: 22)).cardSurface().accessibilityElement(children: .combine)
    }
}

struct WorkoutTile: View {
    let workout: WorkoutRow
    /// On the page about training it is one of many and has no sky of its own.
    var isPlain = false, isSmall = false
    @Environment(\.tones) private var tones

    var body: some View {
        Tile(Text(verbatim: workout.name), "figure.run", detail: isSmall ? "" : "\(workout.startTs.clockTime) – \(workout.endTs.clockTime)", blend: isPlain ? nil : .water) {
            let strain = workout.strain.map(Scale.strain)
            Headline(value: (Double(workout.endTs - workout.startTs) / 60).hoursAndMinutes, caption: strain.map { tr("Strain \($0.digits(1))") } ?? "", isWide: !isSmall, font: .title2)
            if isSmall { Spacer(minLength: 0) }
            if let strain { Gauge(part: strain / 21, color: isPlain ? tones(.strain) : .white, height: 6) }
        }
    }
}

/// The way of the day from getting up to going to bed. The part still ahead is colored.
private struct TonightTile: View {
    let tonight: Tonight, wake: Date, caffeine: Double, plan: DayPlan?, recovery: Double?
    var isSmall = false
    /// Caffeine from eight hours before bed on is mostly gone by then.
    private var lastCoffee: Date { tonight.bed.addingTimeInterval(-8 * 3_600) }
    private enum Hour { case morning, afternoon, evening }
    private func hour(_ now: Date) -> Hour {
        if Calendar.current.component(.hour, from: now) < 11, now < lastCoffee, plan != nil, recovery != nil { return .morning }
        return now < lastCoffee ? .afternoon : .evening
    }

    /// The same card all day. In the morning it says what the day is good for, then until when coffee is fine, and in the evening how long it is until bed.
    var body: some View {
        TimelineView(.everyMinute) { time in
            switch hour(time.date) {
            case .morning: Tile("This morning", "sun.max.fill", detail: isSmall ? "" : tr("Recovery \(Int((recovery ?? 0).rounded())) %"), blend: .dawn) { Headline(value: plan?.kind.name ?? "", caption: "", font: .title2); line }
            case .afternoon: Tile("This afternoon", "cup.and.saucer.fill", detail: isSmall ? "" : tr("Bedtime \(tonight.bed.formatted(.inApp.hour().minute()))"), blend: .dawn) { Headline(value: lastCoffee.formatted(.inApp.hour().minute()), caption: tr("Last coffee by"), isWide: !isSmall, font: .title2); line }
            case .evening: evening(time.date)
            }
        }
    }

    private func evening(_ now: Date) -> some View {
        let left = tonight.bed.timeIntervalSince(now) / 60
        return Tile("Tonight", "bed.double.fill", detail: isSmall ? "" : "\(tr("Sleep")) \((tonight.aimHours * 60).hoursAndMinutes)", blend: .night) {
            Headline(value: tonight.bed.formatted(.inApp.hour().minute()), caption: left >= 1 ? tr("Bedtime in \(left.hoursAndMinutes)") : tr("In bed by"), isWide: !isSmall, font: .title2)
            line
            if caffeine >= 25, !isSmall { Text("About \(caffeine.digits(0)) mg of caffeine left by then").font(.footnote).foregroundStyle(Color.soft).lineLimit(1).minimumScaleFactor(0.75) }
        }
    }

    /// The day from getting up to going to bed.
    @ViewBuilder private var line: some View {
            if isSmall { Spacer(minLength: 0) }
            TimelineView(.everyMinute) { time in
                let all = tonight.bed.timeIntervalSince(wake), part = all > 0 ? min(max(time.date.timeIntervalSince(wake) / all, 0), 1) : 1
                GeometryReader { space in
                    let line = Arc(bow: 16), style = StrokeStyle(lineWidth: 6, lineCap: .round)
                    ZStack {
                        line.stroke(Color.primary.opacity(0.13), style: style)
                        if part < 1 {
                            line.trim(from: part, to: 1).stroke(Color.white.opacity(0.75), style: style)
                        }
                        Circle().fill(.white).frame(width: 14, height: 14).position(line.point(part, in: space.size))
                    }
                }
                .frame(height: 26)
            }
            .padding(.top, 6).padding(.bottom, 2).environment(\.layoutDirection, .leftToRight).accessibilityHidden(true)
    }

    /// A line that rises a little towards its middle.
    private struct Arc: Shape {
        let bow: CGFloat
        private func ends(_ size: CGSize) -> (CGPoint, CGPoint, CGPoint) { (CGPoint(x: 5, y: size.height - 5), CGPoint(x: size.width / 2, y: size.height - 5 - bow * 2), CGPoint(x: size.width - 5, y: size.height - 5)) }
        func path(in rect: CGRect) -> Path { let (a, c, b) = ends(rect.size); return Path { $0.move(to: a); $0.addQuadCurve(to: b, control: c) } }
        func point(_ t: CGFloat, in size: CGSize) -> CGPoint {
            let (a, c, b) = ends(size), u = 1 - t
            return CGPoint(x: u * u * a.x + 2 * u * t * c.x + t * t * b.x, y: u * u * a.y + 2 * u * t * c.y + t * t * b.y)
        }
    }
}

/// A thin bar that shows how far a value is along its scale.
struct Gauge: View {
    let part: Double, color: Color
    var height: CGFloat = 5

    var body: some View {
        Capsule().fill(Color.primary.opacity(0.12)).frame(height: height)
            .overlay { GeometryReader { space in Capsule().fill(color).frame(width: part > 0 ? max(height, space.size.width * min(part, 1)) : 0) } }
            .accessibilityHidden(true)
    }
}

/// Measured values, each beside what is usual for the person. What was not measured is left out.
struct ValueRows: View {
    struct Row {
        let name: LocalizedStringKey, text: (Double) -> String, unit: String, stage: NightCourse.Stage?, value: (DayRecord) -> Double?
        init(_ name: LocalizedStringKey, _ unit: String = "", digits: Int = 0, stage: NightCourse.Stage? = nil, text: ((Double) -> String)? = nil, _ value: @escaping (DayRecord) -> Double?) { self.name = name; self.stage = stage; self.unit = unit; self.text = text ?? { $0.digits(digits) }; self.value = value }
    }
    var title: LocalizedStringKey?
    let day: Date, record: DayRecord, rows: [Row]
    @Environment(Model.self) private var model
    @Environment(\.tones) private var tones

    var body: some View {
        let known = rows.indices.filter { rows[$0].value(record) != nil }
        if !known.isEmpty {
            SettingsSection { ForEach(known, id: \.self) { row(rows[$0]) } } header: { if let title { Text(title) } }
        }
    }

    @ViewBuilder private func row(_ r: Row) -> some View {
        if let now = r.value(record) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                if let stage = r.stage { Circle().fill(stage.color(tones)).frame(width: 8, height: 8).alignmentGuide(.firstTextBaseline) { $0[.bottom] + 2 }.accessibilityHidden(true) }
                Text(r.name)
                Spacer(minLength: 6)
                if let usual = model.usual(before: day, r.value) { Text("usually \(r.text(usual))").font(.footnote).foregroundStyle(Color.soft) }
                Text(verbatim: r.unit.isEmpty ? r.text(now) : "\(r.text(now)) \(r.unit)").fontWeight(.semibold).layoutPriority(1)
            }
            .monospacedDigit().lineLimit(1).minimumScaleFactor(0.75).accessibilityElement(children: .combine)
        }
    }
}

/// The pulse of a day, a night or a workout. A finger on it reads single values. Workouts lie on a grey field.
struct PulseCard: View {
    let span: ClosedRange<Date>, points: [PulsePoint], workouts: [ClosedRange<Date>]
    var marks: [Mark] = []
    @Environment(\.tones) private var tones
    @State private var touched: Date?

    init(span: ClosedRange<Date>, points: [PulsePoint], workouts: [ClosedRange<Date>], marks: [Mark] = []) {
        // A day that still goes on is only as long as it has come.
        let isRunning = span.upperBound.timeIntervalSince(span.lowerBound) > 72_000 && Calendar.current.isDateInToday(span.lowerBound)
        self.span = isRunning ? span.lowerBound...min(span.upperBound, max(points.last?.start.date ?? span.upperBound, span.lowerBound.addingTimeInterval(21_600))) : span
        self.points = points; self.workouts = workouts; self.marks = marks; isDay = span.upperBound.timeIntervalSince(span.lowerBound) > 72_000
    }
    private let isDay: Bool
    private struct Shown: Equatable { let span: ClosedRange<Date>, points: [PulsePoint], workouts: [ClosedRange<Date>], marks: [String], color: Color }
    private var picked: PulsePoint? {
        touched.flatMap { t in points.min { abs(Double($0.start) - t.timeIntervalSince1970) < abs(Double($1.start) - t.timeIntervalSince1970) } }
    }

    /// What was going on at that time: a workout, the night, or whatever happened within a quarter of an hour.
    private func doing(_ at: Date) -> String? {
        if let i = workouts.firstIndex(where: { $0.contains(at) }) { return marks.first { $0.kind == .workout && workouts[i].contains($0.at) }?.name ?? tr("Workout") }
        if let near = marks.filter({ ![.up, .asleep, .now].contains($0.kind) && abs($0.at.timeIntervalSince(at)) <= 900 }).min(by: { abs($0.at.timeIntervalSince(at)) < abs($1.at.timeIntervalSince(at)) }) { return near.name }
        let up = marks.first { $0.kind == .up }?.at, asleep = marks.first { $0.kind == .asleep }?.at
        if let up, at < up, asleep.map({ $0 > up || at >= $0 }) ?? true { return tr("Asleep") }
        return nil
    }

    var body: some View {
        let low = points.map(\.bpm).min() ?? 40, high = points.map(\.bpm).max() ?? 180, picked = picked
        Card {
            Headline(value: picked.map { "\($0.bpm.digits(0)) bpm" } ?? "\(low.digits(0)) – \(high.digits(0)) bpm", caption: picked.map { p in [p.start.clockTime, doing(p.start.date)].compactMap { $0 }.joined(separator: " · ") } ?? "", isWide: true)
            let ground = max(0, low - 10), roof = high + 10, color = tones(.heart), hours: AxisMarkValues = isDay ? .stride(by: .hour, count: 6) : .automatic(desiredCount: 4), format: Date.FormatStyle = isDay ? .inApp.hour() : .inApp.hour().minute()
            Still(Shown(span: span, points: points, workouts: workouts, marks: marks.map(\.id), color: color)) { Chart {
                ForEach(workouts, id: \.lowerBound) { RectangleMark(xStart: .value("Start", $0.lowerBound), xEnd: .value("End", $0.upperBound)).foregroundStyle(Color.primary.opacity(0.08)).cornerRadius(4) }
                ForEach(points) { point in
                    AreaMark(x: .value("Time", point.start.date), yStart: .value("None", max(0, low - 10)), yEnd: .value("bpm", point.bpm), series: .value("Part", point.stretch))
                        .foregroundStyle(LinearGradient(colors: [tones(.heart).opacity(0.28), tones(.heart).opacity(0)], startPoint: .top, endPoint: .bottom)).accessibilityHidden(true)
                    LineMark(x: .value("Time", point.start.date), y: .value("bpm", point.bpm), series: .value("Part", point.stretch))
                        .foregroundStyle(tones(.heart)).lineStyle(StrokeStyle(lineWidth: 1.75, lineCap: .round, lineJoin: .round))
                }
                ForEach(marks.filter { $0.isInChart && span.contains($0.at) }) { m in
                    PointMark(x: .value("Time", m.at), y: .value("bpm", max(0, low - 10) + 5)).symbol { Image(systemName: m.icon).font(.system(size: 12)).foregroundStyle(Color.soft) }.accessibilityLabel(m.name)
                }
            }
            .chartXScale(domain: span).chartYScale(domain: ground...roof).chartXAxis { AxisMarks(values: hours) { _ in AxisValueLabel(format: format) } }.chartYAxis(.hidden) }.equatable()
            .overlay { Chart {
                RuleMark(x: .value("Time", span.lowerBound)).foregroundStyle(.clear)
                if let picked {
                    RuleMark(x: .value("Time", picked.start.date)).foregroundStyle(Color.primary.opacity(0.25)).lineStyle(StrokeStyle(lineWidth: 1))
                    PointMark(x: .value("Time", picked.start.date), y: .value("bpm", picked.bpm)).foregroundStyle(tones(.heart)).symbolSize(60)
                }
            }
            .chartXScale(domain: span).chartYScale(domain: ground...roof)
            // The same axis once more without being seen, so that both have the same room.
            .chartXAxis { AxisMarks(values: hours) { _ in AxisValueLabel(format: format).foregroundStyle(.clear) } }
            .chartYAxis(.hidden).chartXSelection(value: $touched).accessibilityHidden(true) }
            .keepsSwipes()
            .frame(height: 140).bleedsAside()
        }
    }
}

/// The workouts of a day, each opening its own page.
struct WorkoutRows: View {
    let workouts: [WorkoutRow]

    var body: some View {
        SettingsSection("Workouts") {
            ForEach(workouts, id: \.startTs) { workout in
                PageLink { WorkoutPage(workout: workout) } label: {
                    HStack(spacing: 10) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(verbatim: workout.name)
                            Text(verbatim: "\(workout.startTs.clockTime) – \(workout.endTs.clockTime)").font(.footnote).foregroundStyle(Color.soft).monospacedDigit()
                        }
                        Spacer(minLength: 6)
                        if let strain = workout.strain { Text(verbatim: Scale.strain(strain).digits(1)).fontWeight(.semibold).monospacedDigit().accessibilityLabel("Strain \(Scale.strain(strain).digits(1))") }
                    }
                    .lineLimit(1).minimumScaleFactor(0.8)
                }
            }
        }
    }
}

extension Model {
    /// The steps through the day, against a usual one.
    func stepsPace(on day: Date, _ record: DayRecord) -> StepsPace? {
        guard let from = Calendar.current.date(byAdding: .day, value: -28, to: day) else { return nil }
        return StepsPace(record, before: days.filter { from <= $0.key && $0.key < day }.sorted { $0.key < $1.key }.map(\.value), hour: Calendar.current.isDateInToday(day) ? Calendar.current.component(.hour, from: .now) : 23)
    }
}
