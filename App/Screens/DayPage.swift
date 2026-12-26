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
    let day: Date, record: DayRecord, isEmpty: Bool
    @Environment(Model.self) private var model
    @AppStorage(HiddenCards.key) private var hidden = HiddenCards()
    @AppStorage(CardOrder.key) private var order = CardOrder()
    @State private var pulse: [PulsePoint] = []

    var body: some View {
        VStack(spacing: 10) {
            VStack(spacing: 10) {
                RingRow(sleep: Score.sleep.value(record), recovery: Score.recovery.value(record), strain: Score.strain.value(record), day: day)
                if !isEmpty { Words(day: day, record: record) }
                else if !model.days.isEmpty, !Calendar.current.isDateInToday(day) { Text("No results for this day.").font(.headline).lineLimit(1).minimumScaleFactor(0.7) }
            }
            .padding(.bottom, 12)
            ForEach(groups, id: \.first) { cards in if let first = cards.first { if HomeCard.small.contains(first) { SmallCards(cards: cards, day: day, record: record) } else { wide(first) } } }
            NavigationLink { CardsPage() } label: { Text("Choose cards").font(.subheadline.weight(.medium)).foregroundStyle(.secondary).padding(.horizontal, 16).frame(height: 44).contentShape(.rect) }
                .buttonStyle(.plain).padding(.top, 4)
        }
        .task(id: record) { pulse = isEmpty ? [] : await model.pulse(on: day); await model.coach.makeLine(model) }
    }

    /// The cards in the person's order. Small ones that follow each other are one group.
    private var groups: [[HomeCard]] {
        order.all.filter(shows).reduce(into: []) { out, card in
            if HomeCard.small.contains(card), let last = out.last?.last, HomeCard.small.contains(last) { out[out.count - 1].append(card) } else { out.append([card]) }
        }
    }

    @ViewBuilder private func wide(_ card: HomeCard) -> some View {
        switch card {
        case .plan: page(.strain) { PlanTile(day: day, record: record) }
        case .coach: CoachLine(day: day)
        case .log: LogTile()
        case .sleep: page(.sleep) { SleepTile(night: NightCourse(record), need: record.needHours) }
        case .heart: page(.strain) { PulseTile(points: pulse, day: day, marks: model.marks(on: day).filter(\.isInChart)) }
        case .battery: if let e = energy { page(.recovery) { EnergyTile(day: day, energy: e) } }
        case .pace: if let p = pace { page(.strain) { PaceTile(pace: p, day: day) } }
        case .timeline: NavigationLink { TimeOfDayPage(day: day) } label: { TimelineTile(marks: model.marks(on: day)) }.buttonStyle(CardPress())
        case .week: page(.recovery) { WeekTile(day: day) }
        case .workouts: ForEach(model.workouts(on: day), id: \.startTs) { w in NavigationLink { WorkoutPage(workout: w) } label: { WorkoutTile(workout: w) }.buttonStyle(CardPress()) }
        case .tonight: if let tonight = model.tonight(day) { NavigationLink { NeedPage() } label: { TonightTile(tonight: tonight, wake: record.night.map { $0.upperBound.date } ?? day) }.buttonStyle(CardPress()) }
        default: EmptyView()
        }
    }

    private var energy: EnergyDay? { EnergyDay(record, dayStart: Int(day.timeIntervalSince1970), now: min(Int(Date.now.timeIntervalSince1970), Int(day.timeIntervalSince1970) + 86_400)) }
    private var pace: StepsPace? {
        guard let from = Calendar.current.date(byAdding: .day, value: -28, to: day) else { return nil }
        return StepsPace(record, before: model.days.filter { from <= $0.key && $0.key < day }.sorted { $0.key < $1.key }.map(\.value), hour: Calendar.current.isDateInToday(day) ? Calendar.current.component(.hour, from: .now) : 23)
    }

    /// What was not measured is left out. The page without any values shows its cards all the same.
    private func shows(_ card: HomeCard) -> Bool {
        guard !hidden.contains(card) else { return false }
        if isEmpty { return ![.oxygen, .workouts, .tonight, .plan, .coach, .battery, .pace, .timeline].contains(card) && (card != .log || Calendar.current.isDateInToday(day)) }
        switch card {
        case .plan: return model.plan(on: day) != nil
        case .coach: return model.coach.line(for: Model.key(day)) != nil
        case .log: return Calendar.current.isDateInToday(day)
        case .battery: return energy != nil
        case .pace: return pace != nil
        case .timeline: return model.marks(on: day).count > 1
        case .sleep: return NightCourse(record) != nil
        case .heart: return !pulse.isEmpty
        case .week, .workouts: return true
        case .tonight: return model.tonight(day) != nil
        default: return SmallCard.value(card, record) != nil
        }
    }

    private func page(_ score: Score, @ViewBuilder _ tile: () -> some View) -> some View {
        NavigationLink { ScorePage(score: score, day: day) } label: { tile() }.buttonStyle(CardPress())
    }
}

/// The day in a sentence, and the first value of the night that isn't as usual.
private struct Words: View {
    let day: Date, record: DayRecord
    @Environment(Model.self) private var model

    var body: some View {
        VStack(spacing: 4) {
            if let sentence {
                ViewThatFits(in: .horizontal) {
                    Text(verbatim: sentence).font(.headline).lineLimit(1)
                    Text(verbatim: sentence).font(.subheadline.weight(.semibold)).lineLimit(1)
                    // Too long for one line: one sentence on each.
                    Text(verbatim: sentence.replacingOccurrences(of: ". ", with: ".\n")).font(.headline).lineLimit(2).minimumScaleFactor(0.7)
                }
            }
            if let detail { Text(verbatim: detail).font(.subheadline).foregroundStyle(Color.primary.opacity(0.65)).lineLimit(1).minimumScaleFactor(0.7) }
        }
        .multilineTextAlignment(.center).padding(.horizontal, 2).frame(maxWidth: .infinity).accessibilityElement(children: .combine)
    }

    private var sentence: String? {
        let recovery = Score.recovery.value(record).map { v in switch Scale.recovery(v) { case .high: tr("Your recovery is good."); case .medium: tr("Your recovery is okay."); case .low: tr("Your recovery is low.") } }
        let sleep = Score.sleep.value(record).map { $0 >= 85 ? tr("You slept enough.") : $0 >= 70 ? tr("You almost slept enough.") : tr("You slept too little.") }
        let both = [recovery, sleep].compactMap { $0 }, code = AppLanguage.current.locale.language.languageCode?.identifier ?? ""
        return both.isEmpty ? nil : both.joined(separator: ["zh", "ja"].contains(code) ? "" : " ")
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
    let night: NightCourse?, need: Double?

    var body: some View {
        Tile("Sleep", "moon.fill", detail: night.map { "\($0.start.clockTime) – \($0.end.clockTime)" } ?? "") {
            Headline(value: night?.asleep.hoursAndMinutes ?? "–", caption: need.map { tr("of \(($0 * 60).hoursAndMinutes) needed") } ?? "", isWide: true, font: .title2)
            if let night { if !night.pieces.isEmpty { SmallNight(night: night) } } else { Baseline().frame(height: 40) }
        }
    }
}

// MARK: Small cards

/// Two beside each other. When one is left over, it takes the whole width.
private struct SmallCards: View {
    let cards: [HomeCard], day: Date, record: DayRecord
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        let isLarge = typeSize.isAccessibilitySize, rows = stride(from: 0, to: cards.count, by: isLarge ? 1 : 2).map { Array(cards[$0..<min($0 + (isLarge ? 1 : 2), cards.count)]) }
        ForEach(rows, id: \.first) { row in
            HStack(spacing: 10) { ForEach(row) { card in NavigationLink { page(card) } label: { SmallCard(card: card, day: day, record: record) }.buttonStyle(CardPress()) } }.fixedSize(horizontal: false, vertical: true)
        }
    }

    @ViewBuilder private func page(_ card: HomeCard) -> some View {
        if let vital = card.vital { VitalPage(vital: vital, day: day) }
        else { ScorePage(score: [.regularity, .missing].contains(card) ? .sleep : card == .stress ? .stress : .strain, day: day) }
    }
}

/// One value with its name, and its last week drawn right on the card.
private struct SmallCard: View {
    let card: HomeCard, day: Date, record: DayRecord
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
        let now = Self.value(card, record), range = card.vital.flatMap { model.range($0, before: day) }, isUsual = now.map { range?.contains($0) ?? true } ?? true
        Tile(card.name, card.icon) {
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                Figure(now.map(text) ?? "–", font: .title2, unit: .footnote)
                if !isUsual, let now, let range { Image(systemName: now > range.upperBound ? "arrow.up" : "arrow.down").font(.footnote.weight(.bold)).foregroundStyle(.orange).accessibilityLabel(now > range.upperBound ? "Higher than usual" : "Lower than usual") }
            }
            Spacer(minLength: 0)
            picture(isUsual: isUsual).frame(height: 32).environment(\.layoutDirection, .leftToRight).accessibilityHidden(true)
        }
    }

    @ViewBuilder private func picture(isUsual: Bool) -> some View {
        let color = tones(tone), week = (0..<7).map { i in Calendar.current.date(byAdding: .day, value: i - 6, to: day).flatMap { model.days[$0] }.flatMap { Self.value(card, $0) } }
        if week.allSatisfy({ $0 == nil }) { Baseline() }
        else if card == .stress, let s = record.stress, !StressBars.bars(s, day: day, step: 5).isEmpty { StressBars(day: day, stress: s, step: 5).chartXAxis(.hidden).chartYAxis(.hidden) }
        else if card == .zones, let zones = record.zones, zones.count == 6 { Bars(values: zones[1...].map(Double.init), color: color, strong: nil) }
        else if card.vital != nil || card == .regularity { WeekLine(values: week, color: color, end: isUsual ? color : .orange) }
        else { Bars(values: week.map { $0 ?? 0 }, color: color, strong: 6) }
    }
}

/// Stands where a chart will be.
struct Baseline: View {
    var body: some View { VStack { Spacer(minLength: 0); Capsule().fill(Color.primary.opacity(0.14)).frame(height: 2) } }
}

/// Up to seven nights as a line, right on its card. The dot is the last one.
struct WeekLine: View {
    let values: [Double?], color: Color, end: Color

    var body: some View {
        GeometryReader { space in
            let known = values.compactMap { $0 }, low = known.min() ?? 0, width = max((known.max() ?? 1) - low, 0.001), dot: CGFloat = 8
            let points: [CGPoint] = values.indices.compactMap { (i: Int) -> CGPoint? in
                guard let v = values[i] else { return nil }
                let y = known.count < 2 ? 0.5 : 1 - (v - low) / width
                return CGPoint(x: dot / 2 + (space.size.width - dot) * Double(i) / Double(max(values.count - 1, 1)), y: dot / 2 + (space.size.height - dot) * y)
            }
            Path { p in
                guard let first = points.first else { return }
                p.move(to: first)
                for (a, b) in zip(points, points.dropFirst()) { let x = (a.x + b.x) / 2; p.addCurve(to: b, control1: CGPoint(x: x, y: a.y), control2: CGPoint(x: x, y: b.y)) }
            }
            .stroke(LinearGradient(colors: [color.opacity(0.35), color], startPoint: .leading, endPoint: .trailing), style: StrokeStyle(lineWidth: 2, lineCap: .round, lineJoin: .round))
            if values.last ?? nil != nil, let last = points.last { Circle().fill(end).frame(width: dot, height: dot).position(last) }
        }
    }
}

/// Small bars, right on their card.
private struct Bars: View {
    let values: [Double], color: Color, strong: Int?
    @Environment(\.tones) private var tones

    var body: some View {
        let top = max(values.max() ?? 1, 1)
        GeometryReader { space in
            HStack(alignment: .bottom, spacing: 5) {
                ForEach(values.indices, id: \.self) { i in
                    RoundedRectangle(cornerRadius: 3).fill(strong == nil || i == strong ? color : tones.isOn ? color.opacity(0.32) : .quiet).frame(height: max(3, space.size.height * values[i] / top))
                }
            }
            .frame(height: space.size.height, alignment: .bottom)
        }
    }
}

// MARK: Wide cards

/// The recovery of the last seven days, each with its weekday.
private struct WeekTile: View {
    let day: Date
    @Environment(\.tones) private var tones
    @Environment(Model.self) private var model

    var body: some View {
        let days = (0..<7).compactMap { Calendar.current.date(byAdding: .day, value: $0 - 6, to: day) }, values = days.map { model.days[$0].flatMap(Score.recovery.value) }, known = values.compactMap { $0 }
        Tile("Recovery this week", "calendar", detail: known.isEmpty ? "" : "\((known.reduce(0, +) / Double(known.count)).digits(0)) % \(tr("on average"))") {
            HStack(alignment: .bottom, spacing: 8) {
                ForEach(days.indices, id: \.self) { i in
                    VStack(spacing: 5) {
                        Text(verbatim: values[i]?.digits(0) ?? "–").font(.caption.weight(.semibold)).monospacedDigit().foregroundStyle(values[i] == nil ? .secondary : .primary)
                        RoundedRectangle(cornerRadius: 4).fill(values[i].map(tones.recovery) ?? Color.primary.opacity(0.14)).frame(width: 22, height: max(3, 60 * (values[i] ?? 0) / 100))
                        Text(verbatim: days[i].formatted(.inApp.weekday(.narrow))).font(.caption).foregroundStyle(.secondary)
                    }
                    .frame(maxWidth: .infinity)
                }
            }
            .lineLimit(1).frame(height: 102, alignment: .bottom).padding(.top, 2)
        }
    }
}

private struct PulseTile: View {
    let points: [PulsePoint], day: Date
    var marks: [Mark] = []
    @Environment(\.tones) private var tones

    var body: some View {
        let low = points.map(\.bpm).min() ?? 40, high = points.map(\.bpm).max() ?? 180, floor = low - (high - low) * 0.35, color = tones(.heart)
        Tile("Heart rate", "heart.fill", detail: points.isEmpty ? "" : tr("Lowest and highest")) {
            Figure(points.isEmpty ? "–" : "\(low.digits(0)) – \(high.digits(0)) bpm", font: .title2, unit: .footnote)
            if points.isEmpty { Baseline().frame(height: 40) } else {
                Chart {
                    ForEach(points) { p in
                        AreaMark(x: .value("Time", p.start.date), yStart: .value("None", floor), yEnd: .value("bpm", p.bpm), series: .value("Part", p.stretch))
                            .foregroundStyle(LinearGradient(colors: [color.opacity(0.3), color.opacity(0)], startPoint: .top, endPoint: .bottom))
                        LineMark(x: .value("Time", p.start.date), y: .value("bpm", p.bpm), series: .value("Part", p.stretch))
                            .foregroundStyle(color).lineStyle(StrokeStyle(lineWidth: 1.75, lineCap: .round, lineJoin: .round))
                    }
                    if let last = points.last, Calendar.current.isDateInToday(day) { PointMark(x: .value("Time", last.start.date), y: .value("bpm", last.bpm)).symbolSize(60).foregroundStyle(color) }
                    ForEach(marks) { m in
                        PointMark(x: .value("Time", m.at), y: .value("bpm", floor + (high - low) * 0.1)).symbol { Image(systemName: m.icon).font(.system(size: 11)).foregroundStyle(.secondary) }
                    }
                }
                .chartXScale(domain: day...day.addingTimeInterval(86_400)).chartYScale(domain: floor...high + (high - low) * 0.12)
                .chartXAxis(.hidden).chartYAxis(.hidden).frame(height: 70).bleeds().accessibilityHidden(true)
            }
        }
    }
}

struct WorkoutTile: View {
    let workout: WorkoutRow
    /// On the page about training it is one of many and has no sky of its own.
    var isPlain = false
    @Environment(\.tones) private var tones

    var body: some View {
        Tile(Text(verbatim: workout.name), "figure.run", detail: "\(workout.startTs.clockTime) – \(workout.endTs.clockTime)", blend: isPlain ? nil : .water) {
            let strain = workout.strain.map(Scale.strain)
            Headline(value: (Double(workout.endTs - workout.startTs) / 60).hoursAndMinutes, caption: strain.map { tr("Strain \($0.digits(1))") } ?? "", isWide: true, font: .title2)
            if let strain { Gauge(part: strain / 21, color: isPlain ? tones(.strain) : .white, height: 6) }
        }
    }
}

/// The way of the day from getting up to going to bed. The part still ahead is colored.
private struct TonightTile: View {
    let tonight: Tonight, wake: Date

    var body: some View {
        Tile("Tonight", "bed.double.fill", detail: "\(tr("Sleep")) \((tonight.needHours * 60).hoursAndMinutes)", blend: .night) {
            Headline(value: tonight.bed.formatted(.inApp.hour().minute()), caption: tr("In bed by"), isWide: true, font: .title2)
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
                if let usual = model.usual(before: day, r.value) { Text("usually \(r.text(usual))").font(.footnote).foregroundStyle(.secondary) }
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

    private var isDay: Bool { span.upperBound.timeIntervalSince(span.lowerBound) > 72_000 }
    private var picked: PulsePoint? {
        touched.flatMap { t in points.min { abs(Double($0.start) - t.timeIntervalSince1970) < abs(Double($1.start) - t.timeIntervalSince1970) } }
    }

    var body: some View {
        let low = points.map(\.bpm).min() ?? 40, high = points.map(\.bpm).max() ?? 180, picked = picked
        Card {
            Headline(value: picked.map { "\($0.bpm.digits(0)) bpm" } ?? "\(low.digits(0)) – \(high.digits(0)) bpm", caption: picked?.start.clockTime ?? "", isWide: true)
            Chart {
                ForEach(workouts, id: \.lowerBound) { RectangleMark(xStart: .value("Start", $0.lowerBound), xEnd: .value("End", $0.upperBound)).foregroundStyle(Color.primary.opacity(0.08)).cornerRadius(4) }
                ForEach(points) { point in
                    AreaMark(x: .value("Time", point.start.date), yStart: .value("None", max(0, low - 10)), yEnd: .value("bpm", point.bpm), series: .value("Part", point.stretch))
                        .foregroundStyle(LinearGradient(colors: [tones(.heart).opacity(0.28), tones(.heart).opacity(0)], startPoint: .top, endPoint: .bottom)).accessibilityHidden(true)
                    LineMark(x: .value("Time", point.start.date), y: .value("bpm", point.bpm), series: .value("Part", point.stretch))
                        .foregroundStyle(tones(.heart)).lineStyle(StrokeStyle(lineWidth: 1.75, lineCap: .round, lineJoin: .round))
                }
                ForEach(marks.filter { $0.isInChart && span.contains($0.at) }) { m in
                    PointMark(x: .value("Time", m.at), y: .value("bpm", max(0, low - 10) + 5)).symbol { Image(systemName: m.icon).font(.system(size: 12)).foregroundStyle(.secondary) }.accessibilityLabel(m.name)
                }
                if let picked {
                    RuleMark(x: .value("Time", picked.start.date)).foregroundStyle(Color.primary.opacity(0.25)).lineStyle(StrokeStyle(lineWidth: 1))
                    PointMark(x: .value("Time", picked.start.date), y: .value("bpm", picked.bpm)).foregroundStyle(tones(.heart)).symbolSize(60)
                }
            }
            .chartXScale(domain: span).chartYScale(domain: max(0, low - 10)...high + 10)
            .chartXAxis { AxisMarks(values: isDay ? .stride(by: .hour, count: 6) : .automatic(desiredCount: 4)) { _ in AxisGridLine().foregroundStyle(Color.primary.opacity(0.07)); AxisValueLabel(format: isDay ? .inApp.hour() : .inApp.hour().minute()) } }
            .chartYAxis { AxisMarks(values: .automatic(desiredCount: 3)) { _ in AxisGridLine().foregroundStyle(Color.primary.opacity(0.07)); AxisValueLabel() } }
            .chartXSelection(value: $touched)
            .frame(height: 150).padding(.top, 4)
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
                            Text(verbatim: "\(workout.startTs.clockTime) – \(workout.endTs.clockTime)").font(.footnote).foregroundStyle(.secondary).monospacedDigit()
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
