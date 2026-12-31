import Engine
import SwiftUI
import Vault

extension Vital {
    var name: LocalizedStringKey {
        switch self { case .variability: "Heart rate variability"; case .resting: "Resting heart rate"; case .breathing: "Breaths per minute"; case .oxygen: "Blood oxygen"; case .warmth: "Skin temperature" }
    }
    var shortName: String {
        switch self { case .variability: tr("HRV"); case .resting: tr("Resting"); case .breathing: tr("Breathing"); case .oxygen: tr("Oxygen"); case .warmth: tr("Skin") }
    }
    var icon: String {
        switch self { case .variability: "waveform.path.ecg"; case .resting: "heart.fill"; case .breathing: "lungs.fill"; case .oxygen: "drop.fill"; case .warmth: "thermometer.medium" }
    }
    var unit: String {
        switch self { case .variability: "ms"; case .resting: "bpm"; case .breathing: "/min"; case .oxygen: "%"; case .warmth: Units.isImperial(Units.warmth) ? "°F" : "°C" }
    }
    /// Skin temperature is kept in degrees Celsius and shown the way the person's region does.
    func text(_ v: Double, unit: Bool = true) -> String {
        switch self {
        case .variability: unit ? "\(v.digits(0)) ms" : v.digits(0)
        case .resting: unit ? "\(v.digits(0)) bpm" : v.digits(0)
        case .breathing: v.digits(1)
        case .oxygen: unit ? "\(v.digits(0)) %" : v.digits(0)
        case .warmth:
            Units.isImperial(Units.warmth) ? (v * 1.8 + 32).digits(1) + (unit ? " °F" : "") : v.digits(1) + (unit ? " °C" : "")
        }
    }
}

/// How many values of a night are where they usually are.
struct HealthSummary {
    let measured: Int, compared: Int, outside: [Vital]
    /// Only when every value has a usual range can all of them be as usual.
    var isKnown: Bool { measured > 0 && compared == measured }

    @MainActor init(_ r: DayRecord, day: Date, model: Model) {
        let all = r.isRunning() ? [] : Vital.allCases.filter { !$0.isTrial(r) && $0.value(r) != nil }
        let ranges = all.compactMap { v in model.range(v, before: day).map { (v, $0) } }
        measured = all.count; compared = ranges.count
        outside = ranges.filter { v, range in !v.isUsual(v.value(r)!, range) }.map(\.0)
    }
}

extension Vital {
    var fullName: String {
        switch self { case .variability: tr("Heart rate variability"); case .resting: tr("Resting heart rate"); case .breathing: tr("Breaths per minute"); case .oxygen: tr("Blood oxygen"); case .warmth: tr("Skin temperature") }
    }
    /// By the numbers as they are shown: 45 isn't outside of 45 to 51 because the limit is really 45.4.
    func isUsual(_ v: Double, _ range: ClosedRange<Double>) -> Bool { range.contains(v) || [range.lowerBound, range.upperBound].contains { text($0) == text(v) } }
    /// How far a value is from the average, with its sign. Empty when nothing of it is left after rounding.
    func off(_ v: Double, _ range: ClosedRange<Double>) -> String {
        let d = (v - (range.lowerBound + range.upperBound) / 2) * (self == .warmth && Units.isImperial(Units.warmth) ? 1.8 : 1), places = self == .breathing || self == .warmth ? 1 : 0
        let text = abs(d).digits(places)
        return text == 0.0.digits(places) ? "" : (d > 0 ? "+" : "−") + text
    }
}

private extension Model {
    /// For how many nights in a row, up to this one, a value has been off to the same side.
    func nightsOff(_ v: Vital, until day: Date) -> Int {
        func side(_ d: Date) -> Int {
            guard let r = days[d], !r.isRunning(), let now = v.value(r), let range = range(v, before: d), !v.isUsual(now, range) else { return 0 }
            return now > range.upperBound ? 1 : -1
        }
        let first = side(day)
        guard first != 0 else { return 0 }
        return 1 + (1..<14).prefix { i in Calendar.current.date(byAdding: .day, value: -i, to: day).map(side) == first }.count
    }

    /// The nights of the four weeks up to a day.
    func fourWeeks(until day: Date) -> [DayRecord] {
        let from = Calendar.current.date(byAdding: .day, value: -27, to: day) ?? day
        return days.filter { from <= $0.key && $0.key <= day && !$0.value.isRunning() }.sorted { $0.key < $1.key }.map(\.value)
    }
}

/// What the page about the body is made of. The values of the night have the names of the vitals.
enum BodyCard: String, BoardCard {
    case variability, resting, breathing, oxygen, warmth, stress, weeks
    static let board = ".body"
    var vital: Vital? { switch self { case .variability: .variability; case .resting: .resting; case .breathing: .breathing; case .oxygen: .oxygen; case .warmth: .warmth; default: nil } }
    init?(_ v: Vital) { guard let c = Self.allCases.first(where: { $0.vital == v }) else { return nil }; self = c }
    var name: LocalizedStringKey { vital?.name ?? (self == .stress ? "Stress" : "Last 4 weeks") }
    var icon: String { vital?.icon ?? (self == .stress ? "bolt.fill" : "chart.line.uptrend.xyaxis") }
    var usualSize: CardSize { vital == nil ? .medium : .small }
}

/// The cards of one night. What isn't as usual stands first, until the person has an order of their own.
private struct BodyCards: BoardCards {
    let day: Date, picked: Date?, record: DayRecord?, outside: [Vital], model: Model

    func isSame(as b: BodyCards) -> Bool { day == b.day && picked == b.picked && record == b.record && outside == b.outside }
    var natural: [BodyCard] { let first = outside.compactMap { BodyCard($0) }; return first + BodyCard.allCases.filter { !first.contains($0) } }

    func has(_ card: BodyCard) -> Bool {
        // Not every band sends blood oxygen, so it is only there on nights that have it.
        if let v = card.vital { return v != .oxygen || record.flatMap(v.value) != nil }
        return card == .stress ? StressOf.day(model, picked) != nil : Weeks.has(model, day)
    }
    func face(_ card: BodyCard, _ size: CardSize) -> some View { link(card, size) }

    @ViewBuilder func link(_ card: BodyCard, _ size: CardSize) -> some View {
        if !has(card) { NoValue(name: card.name, icon: card.icon) }
        else if let v = card.vital {
            let now = record.flatMap(v.value), tile = VitalTile(vital: v, now: now, range: record.map(v.isTrial) == true ? nil : model.range(v, before: day), isTrial: record.map(v.isTrial) == true)
            if now == nil { tile } else { NavigationLink { VitalPage(vital: v, day: day) } label: { tile }.buttonStyle(CardPress()) }
        } else if card == .stress { StressOf(picked: picked) } else { Weeks(day: day) }
    }
}

/// The part about the body: whether the values of a night are as usual, the stress of the day, and where things go over weeks.
struct BodyPage: View {
    @Environment(Model.self) private var model
    /// Until a day is picked it is the latest night, and a new one takes its place.
    @State private var picked: Date?

    var body: some View {
        let nights = Set(model.days.filter { !$0.value.isRunning() && $0.value.daily.restingHr != nil }.keys)
        let latest = nights.max() ?? Calendar.current.startOfDay(for: .now), day = picked ?? latest
        let r = model.days[day].flatMap { n in n.isRunning() || Vital.allCases.allSatisfy { v in v.value(n) == nil } ? nil : n }, summary = r.map { HealthSummary($0, day: day, model: model) }
        let words = words(summary, day)
        DayForm(tr("Body"), day: Binding { day } set: { picked = $0 == latest ? nil : $0 }, used: nights) {
            NavigationLink { BodyAgePage() } label: { AgeTop(day: day) }.buttonStyle(CardPress())
            VStack(alignment: .leading, spacing: 3) {
                Text(verbatim: words.large).font(.title2.weight(.semibold))
                if !words.small.isEmpty { Text(verbatim: words.small).font(.subheadline).foregroundStyle(Color.soft) }
            }
            .lineLimit(1).minimumScaleFactor(0.6).padding(.horizontal, 6).padding(.bottom, -18).accessibilityElement(children: .combine)
            VStack(spacing: 10) {
                Arranged(cards: BodyCards(day: day, picked: picked, record: r, outside: summary?.outside ?? [], model: model))
                QuickRow {
                    QuickTile("Measure HRV", "waveform.path.ecg", .health) { VariabilityPage() }
                    if hasTrace { QuickTile("ECG", "bolt.heart.fill", .heart) { HeartTracePage() } }
                    if model.wishes.tracksCycle { QuickTile("Cycle", "circle.dotted.circle", .heart) { CyclePage() } }
                    QuickTile("More", "ellipsis", .plain) { BodyMore() }
                }
                ArrangeButton(board: BodyCard.board)
            }
        }
    }

    /// Only the MG can record one. Those that are there stay reachable with any band.
    private var hasTrace: Bool {
        model.strap.paired?.model?.uppercased().contains("MG") == true || model.entries.contains { if case .heart = $0.content { true } else { false } }
    }

    /// One value off for one night happens to everyone about once a week, just by chance. It is named, but nothing is made of it.
    private func words(_ s: HealthSummary?, _ day: Date) -> (large: String, small: String) {
        guard let s, let r = model.days[day] else { return (Calendar.current.isDateInToday(day) || model.days.isEmpty ? tr("No night yet") : tr("No results for this day."), "") }
        if s.outside.count > 1 { return (tr("\(s.outside.count) values are unusual"), s.outside.map(\.shortName).formatted(.list(type: .and).locale(AppLanguage.current.locale))) }
        if picked == nil, let c = model.slowChange { return (tr("A slow change this week"), tr("\(c.shortNames), against the weeks before")) }
        if let v = s.outside.first, let now = v.value(r), let range = model.range(v, before: day) {
            let nights = model.nightsOff(v, until: day), isUp = now > range.upperBound
            return (isUp ? tr("\(v.fullName): a bit higher") : tr("\(v.fullName): a bit lower"), nights > 1 ? tr("\(nights) nights in a row") : tr("A single night like this is nothing special."))
        }
        if s.compared == 0 { return (tr("Getting to know you"), tr("Your usual range is known after five nights")) }
        return s.isKnown ? (tr("All as usual"), "") : (tr("As usual so far"), tr("\(s.compared) of \(s.measured) values can be compared"))
    }
}

/// The stress of the day with the time at each level. Without a picked day it is today's, or yesterday's as long as today has none.
private struct StressOf: View {
    let picked: Date?
    @Environment(Model.self) private var model
    @Environment(\.tones) private var tones
    /// The day whose stress is shown.
    @MainActor static func day(_ model: Model, _ picked: Date?) -> Date? {
        let today = Calendar.current.startOfDay(for: .now), yesterday = Calendar.current.date(byAdding: .day, value: -1, to: today) ?? today
        let day = picked ?? (model.days[today]?.stress != nil ? today : yesterday)
        return model.days[day]?.stress == nil ? nil : day
    }
    var body: some View {
        let today = Calendar.current.startOfDay(for: .now), yesterday = Calendar.current.date(byAdding: .day, value: -1, to: today) ?? today
        if let day = Self.day(model, picked), let s = model.days[day]?.stress {
            NavigationLink { ScorePage(score: .stress, day: day) } label: {
                Tile("Stress", "bolt.fill", detail: day == today ? tr("Today") : day == yesterday ? tr("Yesterday") : day.formatted(.inApp.day().month(.abbreviated))) {
                    Headline(value: s.average.digits(1), caption: tr("on average"), isWide: true, font: .title2)
                    StressBars(day: day, stress: s, step: 3).chartXAxis(.hidden).chartYAxis(.hidden).frame(height: 56).environment(\.layoutDirection, .leftToRight).accessibilityHidden(true)
                    HStack(spacing: 10) { part(tr("Low"), s.low, 0.4); part(tr("Medium"), s.medium, 0.7); part(tr("High"), s.high, 1) }.padding(.top, 6)
                }
            }
            .buttonStyle(CardPress())
        }
    }
    private func part(_ name: String, _ minutes: Int, _ strength: Double) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack(spacing: 5) { Circle().fill(tones(.stress).opacity(strength)).frame(width: 7, height: 7); Text(verbatim: name).foregroundStyle(Color.soft) }.font(.footnote)
            Text(verbatim: Double(minutes).hoursAndMinutes).font(.subheadline.weight(.semibold)).monospacedDigit()
        }
        .lineLimit(1).minimumScaleFactor(0.7).frame(maxWidth: .infinity, alignment: .leading).accessibilityElement(children: .combine)
    }
}

/// Where each value has gone in the four weeks up to the day.
private struct Weeks: View {
    let day: Date
    @Environment(Model.self) private var model
    @Environment(\.tones) private var tones
    @MainActor static func has(_ model: Model, _ day: Date) -> Bool { let nights = model.fourWeeks(until: day); return Vital.allCases.contains { $0.trend(nights) != nil } }
    var body: some View {
        let nights = model.fourWeeks(until: day), all = Vital.allCases.compactMap { v in v.trend(nights).map { (vital: v, trend: $0) } }
        if !all.isEmpty {
            Tile("Last 4 weeks", "chart.line.uptrend.xyaxis") {
                VStack(spacing: 4) {
                    ForEach(all, id: \.vital) { v, t in
                        NavigationLink { VitalPage(vital: v, day: day) } label: {
                            HStack(spacing: 12) {
                                VStack(alignment: .leading, spacing: 1) {
                                    Text(v.name).font(.subheadline.weight(.medium))
                                    HStack(spacing: 5) {
                                        Image(systemName: t.way > 0 ? "arrow.up.right" : t.way < 0 ? "arrow.down.right" : "arrow.right").fontWeight(.semibold).accessibilityLabel(t.way > 0 ? Text("Rising") : t.way < 0 ? Text("Falling") : Text("Steady"))
                                        Text(verbatim: t.way == 0 ? v.text(t.to) : "\u{2066}\(v.text(t.from, unit: false)) → \(v.text(t.to))\u{2069}").monospacedDigit()
                                    }
                                    .font(.footnote).foregroundStyle(Color.soft)
                                }
                                .lineLimit(1).minimumScaleFactor(0.7)
                                Spacer(minLength: 0)
                                let color = tones(v == .resting ? .heart : .health)
                                WeekLine(values: t.line, color: color).frame(width: 104, height: 28).environment(\.layoutDirection, .leftToRight).accessibilityHidden(true)
                            }
                            .frame(minHeight: 46).contentShape(.rect)
                        }
                        .buttonStyle(CardPress()).accessibilityElement(children: .combine)
                    }
                }
                .padding(.top, 2)
            }
        }
    }
}

/// What has to be entered by hand, and what not everybody needs.
struct BodyMore: View {
    @Environment(Model.self) private var model
    var body: some View {
        SettingsForm(Text("More")) {
            VStack(spacing: 10) {
                NavigationLink { WeightPage() } label: { WeightTile() }.buttonStyle(CardPress())
                QuickRow {
                    if !model.wishes.tracksCycle, model.person.sex != "male" { QuickTile("Cycle", "circle.dotted.circle", .heart) { CyclePage() } }
                    QuickTile("Ill or night shift", "bed.double.fill", .sleep) { PausePage() }
                }
            }
        }
    }
}

/// What the page begins with: the body age of the weeks up to the day.
private struct AgeTop: View {
    let day: Date
    @Environment(Model.self) private var model
    var body: some View {
        let own = model.person.age(on: day), age = model.fitness(on: day)?.age
        CircleTop { AgeOrb(age: age, own: own, size: 132) } words: {
            Text("Body age").font(.subheadline.weight(.medium)).foregroundStyle(Color.soft)
            Text(verbatim: age.map { BodyAgePage.words($0 - own) } ?? tr("After about two weeks")).font(.title3.weight(.semibold))
        }
        .animation(.move, value: age)
    }
}

private struct WeightTile: View {
    @Environment(Model.self) private var model
    var body: some View {
        let last = model.entries.compactMap { e -> (at: Date, kg: Double)? in if case .weight(let kg, _) = e.content { (e.date, kg) } else { nil } }.max { $0.at < $1.at }
        Tile("Weight", "scalemass.fill") { Headline(value: last.map { Mass.text($0.kg) } ?? "–", caption: last.map { $0.at.formatted(.inApp.day().month(.abbreviated)) } ?? tr("Not entered yet"), isWide: true, font: .title2) }
    }
}

/// A row with a quiet icon that opens a page.
struct PageRow<Page: View>: View {
    let name: LocalizedStringKey, icon: String, page: () -> Page
    init(_ name: LocalizedStringKey, _ icon: String, @ViewBuilder page: @escaping () -> Page) { self.name = name; self.icon = icon; self.page = page }
    var body: some View { PageLink(destination: page) { HStack(spacing: 12) { Image(systemName: icon).foregroundStyle(Color.soft).frame(width: 26).accessibilityHidden(true); Text(name) }.lineLimit(1) } }
}

/// One value of the night: how it is, how it was in the last weeks, and what goes together with it.
struct VitalPage: View {
    let vital: Vital, day: Date
    @Environment(Model.self) private var model
    @State private var pulse: [PulsePoint] = []

    var body: some View {
        let now = model.days[day].flatMap { $0.isRunning() ? nil : vital.value($0) }, isTrial = model.days[day].map(vital.isTrial) == true, range = isTrial ? nil : model.range(vital, before: day), tone: Tone = vital == .resting ? .heart : .health
        SettingsForm(Text(vital.name)) {
            VStack(alignment: .leading, spacing: 4) {
                Figure(now.map { vital.text($0) } ?? "–", font: .system(size: 44), unit: .title3)
                Text(verbatim: day.formatted(.inApp.weekday(.wide).day().month(.wide))).font(.subheadline.weight(.medium)).foregroundStyle(Color.soft)
            }
            .padding(.horizontal, 6).padding(.bottom, -14).accessibilityElement(children: .combine)
            VStack(spacing: 10) {
                if let now { SettingsSection { VitalRow(vital: vital, now: now, range: range, record: model.days[day], isAlone: true) } }
                WeeksCard(nil, day: day, tone: tone, usual: range, value: { $0.isRunning() ? nil : vital.value($0) }) { vital.text($0) }
                SpanTiles(day: day, value: { $0.isRunning() ? nil : vital.value($0) }) { vital.text($0) }
            }
            if [.resting, .variability].contains(vital), !pulse.isEmpty, let night = model.days[day].flatMap(NightCourse.init) { Part("Heart rate that night") { PulseCard(span: night.start.date...night.end.date, points: pulse, workouts: []) } }
            let goes = (isTrial ? [] : model.influences { vital.value($0) }).filter(\.isClear).prefix(4)
            if !goes.isEmpty {
                SettingsSection {
                    ForEach(Array(goes)) { i in
                        PageLink { HabitPage(habit: i.habit) } label: {
                            HStack(spacing: 12) {
                                Image(systemName: Habits.icon(i.habit)).foregroundStyle(Color.soft).frame(width: 26).accessibilityHidden(true)
                                Text(verbatim: Habits.name(i.habit)); Spacer(minLength: 6)
                                Text(verbatim: (i.points > 0 ? "+" : "−") + abs(i.points).digits(1)).fontWeight(.semibold).monospacedDigit()
                            }
                            .lineLimit(1).minimumScaleFactor(0.75)
                        }
                    }
                } header: { Text("Linked habits") } footer: { Text("From your journal: how this value differs the night after. It shows what goes together, not what causes it.") }
            }
            SettingsSection { Text(vital.meaning).font(.subheadline).foregroundStyle(Color.soft).fixedSize(horizontal: false, vertical: true) } header: { Text("What it says") } footer: { if isTrial { Text("Your band works this out itself on some nights. How exact it is isn't known, so it counts in no score and no message.") } else { Text("Measured while you sleep. The marked part is where about 19 of 20 nights lay in the last four weeks. The small number is how far you are from your average. This is not a medical check.") } }
        }
        .task(id: day) { if [.resting, .variability].contains(vital), let n = model.days[day].flatMap(NightCourse.init) { pulse = await model.pulse(in: n.start.date...n.end.date) } }
    }
}

extension Vital {
    var meaning: LocalizedStringKey {
        switch self {
        case .variability: "The time between two heartbeats is never quite the same. The more it varies at night, the better your body has recovered. Only compare it with yourself, because it differs a lot between people."
        case .resting: "How slowly your heart beats while you sleep. It falls over months as you get fitter. A night well above your usual range often follows alcohol, a late meal, hard training or the start of an illness."
        case .breathing: "How often you breathe in a minute while you sleep. It hardly changes from night to night, so a clear rise can be an early sign of an illness."
        case .oxygen: "How much oxygen your blood carries while you sleep. Most people are between 95 and 100 %. Single low values are often only a loose band."
        case .warmth: "How warm your skin is at night. It rises with a warm bedroom, a fever, or in the second half of the cycle."
        }
    }
}

/// A value of the night as a card like those on Home, with the place it has in its usual range.
private struct VitalTile: View {
    let vital: Vital, now: Double?, range: ClosedRange<Double>?
    /// The band's own number, which nobody has confirmed.
    var isTrial = false
    private var name: LocalizedStringKey { switch vital { case .variability: "HRV"; case .resting: "Resting pulse"; case .breathing: "Breathing rate"; case .oxygen: "Blood oxygen"; case .warmth: "Skin temperature" } }

    var body: some View {
        let known = now.flatMap { n in range.map { (n, $0) } }, isUsual = known.map { vital.isUsual($0, $1) } ?? true
        Tile(name, vital.icon) {
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                Figure(now.map { vital.text($0) } ?? "–", font: .title2, unit: .footnote)
                if !isUsual, let (n, r) = known { Image(systemName: n > r.upperBound ? "arrow.up" : "arrow.down").font(.footnote.weight(.bold)).foregroundStyle(.orange).accessibilityLabel(n > r.upperBound ? "Higher than usual" : "Lower than usual") }
                Spacer(minLength: 0)
                if let (n, r) = known { Text(verbatim: vital.off(n, r)).font(.footnote).foregroundStyle(Color.soft).monospacedDigit() }
            }
            .lineLimit(1)
            Spacer(minLength: 0)
            if let (n, r) = known { UsualBar(vital: vital, range: r, now: n) } else if isTrial { Text("Experimental").font(.footnote).foregroundStyle(Color.soft).frame(height: 14) } else { Capsule().fill(Color.primary.opacity(0.08)).frame(height: 8).padding(.vertical, 3) }
        }
    }
}

private struct VitalRow: View {
    let vital: Vital, now: Double?, range: ClosedRange<Double>?
    /// The night it belongs to. It says why a value is missing and where it came from.
    var record: DayRecord?
    /// On the page of the value its name and number are above already.
    var isAlone = false

    private var word: String {
        guard let now else { return record == nil ? "" : record?.origin == .band ? tr("Too few clean readings that night") : tr("Not part of the import") }
        if let record, vital.isTrial(record) { return tr("Experimental") }
        guard let range else { return tr("Your usual range is known after five nights") }
        return vital.isUsual(now, range) ? tr("As usual") : now > range.upperBound ? tr("Higher than usual") : tr("Lower than usual")
    }
    private var extras: String {
        guard let now else { return "" }
        return [range.map { vital.off(now, $0) } ?? "", record.map { $0.origin == .band ? "" : tr("Imported") } ?? ""].filter { !$0.isEmpty }.map { " · " + $0 }.joined()
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 9) {
            if !isAlone {
                HStack(alignment: .firstTextBaseline) {
                    Image(systemName: vital.icon).foregroundStyle(Color.soft).frame(width: 24, alignment: .leading).accessibilityHidden(true)
                    Text(vital.name)
                    Spacer(minLength: 6)
                    Text(verbatim: now.map { vital.text($0) } ?? "–").fontWeight(.semibold).monospacedDigit()
                }
                .lineLimit(1).minimumScaleFactor(0.75)
            }
            if let range, let now { UsualBar(vital: vital, range: range, now: now) }
            HStack(spacing: 6) {
                if let range, let now, !vital.isUsual(now, range) { Image(systemName: now > range.upperBound ? "arrow.up" : "arrow.down").foregroundStyle(.orange).fontWeight(.bold).accessibilityHidden(true) }
                Text(verbatim: word + extras).monospacedDigit()
                Spacer(minLength: 6)
                if let range, now != nil { Text(verbatim: "\(vital.text(range.lowerBound, unit: false)) – \(vital.text(range.upperBound, unit: false))").monospacedDigit() }
            }
            .font(.footnote).foregroundStyle(Color.soft).lineLimit(1).minimumScaleFactor(0.75)
        }
        .padding(.vertical, 3).accessibilityElement(children: .combine)
    }

}

/// The usual range fills the middle half. The dot is last night.
private struct UsualBar: View {
    let vital: Vital, range: ClosedRange<Double>, now: Double
    @Environment(\.tones) private var tones
    var body: some View {
        let width = range.upperBound - range.lowerBound, place = min(max((now - range.lowerBound) / width / 2 + 0.25, 0.02), 0.98)
        return GeometryReader { space in
            Capsule().fill(Color.primary.opacity(0.08)).frame(height: 8)
                .overlay { Capsule().fill(tones.isOn ? tones(.health).opacity(0.4) : Color.primary.opacity(0.2)).frame(width: space.size.width / 2) }
                .overlay(alignment: .leading) {
                    Circle().fill(vital.isUsual(now, range) ? tones(.health) : .orange).frame(width: 14, height: 14)
                        .offset(x: space.size.width * place - 7)
                }
                .frame(height: 14)
        }
        .frame(height: 14).environment(\.layoutDirection, .leftToRight).accessibilityHidden(true)
    }
}
