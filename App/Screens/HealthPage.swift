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
    let measured: Int, outside: [Vital], isKnown: Bool

    @MainActor init(_ r: DayRecord, day: Date, model: Model) {
        let all = r.isRunning() ? [] : Vital.allCases.filter { $0.value(r) != nil }
        let ranges = all.compactMap { v in model.range(v, before: day).map { (v, $0) } }
        measured = all.count; isKnown = !ranges.isEmpty
        outside = ranges.filter { v, range in !range.contains(v.value(r)!) }.map(\.0)
    }
}

/// The part about the body: whether last night's values are as usual, the stress of today, and what changes slowly.
struct BodyPage: View {
    @Environment(Model.self) private var model

    var body: some View {
        // The latest day with values of a night that is over.
        let day = model.days.filter { !$0.value.isRunning() && $0.value.daily.restingHr != nil }.keys.max() ?? Calendar.current.startOfDay(for: .now)
        let r = model.days[day].flatMap { $0.isRunning() ? nil : $0 }, summary = r.map { HealthSummary($0, day: day, model: model) }
        let known = Vital.allCases.filter { v in r.map { v.value($0) != nil } ?? (v != .oxygen) }, outside = summary?.outside ?? []
        SettingsForm(tr("Body"), small: day.formatted(.inApp.weekday(.wide).day().month(.wide)), mood: .sage) {
            Text(verbatim: words(summary)).font(.title2.weight(.semibold)).lineLimit(1).minimumScaleFactor(0.6).padding(.horizontal, 6).padding(.top, 4).padding(.bottom, -14)
            SettingsSection {
                ForEach(known.filter(outside.contains) + known.filter { !outside.contains($0) }) { v in
                    let now = r.flatMap(v.value)
                    if now == nil { VitalRow(vital: v, now: nil, range: nil) } else { PageLink { VitalPage(vital: v, day: day) } label: { VitalRow(vital: v, now: now, range: model.range(v, before: day)) } }
                }
            } footer: { Text("Measured while you sleep. The marked part is where your values lay on about 19 of 20 nights in the last four weeks. This is not a medical check.") }
            CardFlow {
                StressNow()
                NavigationLink { BodyAgePage() } label: { AgeTile() }.buttonStyle(CardPress()).isSmallCard()
                NavigationLink { WeightPage() } label: { WeightTile() }.buttonStyle(CardPress()).isSmallCard()
            }
            HabitRows()
            Part("Measure") {
                QuickRow {
                    QuickTile("HRV", "waveform.path.ecg", .health) { VariabilityPage() }
                    QuickTile("ECG", "bolt.heart.fill", .heart) { HeartTracePage() }
                    QuickTile("Blood tests", "testtube.2", .stress) { BloodPage() }
                }
            }
            SettingsSection {
                if model.wishes.tracksCycle || model.person.sex != "male" { PageRow("Cycle", "circle.dotted.circle") { CyclePage() } }
                PageRow("Ill or night shift", "bed.double") { PausePage() }
            }
        }
    }

    private func words(_ s: HealthSummary?) -> String {
        guard let s else { return tr("No night yet") }
        guard s.isKnown else { return tr("Last night") }
        return s.outside.isEmpty ? tr("All as usual") : s.outside.count == 1 ? tr("One value is unusual") : tr("\(s.outside.count) values are unusual")
    }
}

/// The stress of today so far, or of the last day that has one.
private struct StressNow: View {
    @Environment(Model.self) private var model
    var body: some View {
        let today = Calendar.current.startOfDay(for: .now), day = model.days[today]?.stress != nil ? today : Calendar.current.date(byAdding: .day, value: -1, to: today) ?? today
        if let s = model.days[day]?.stress {
            NavigationLink { ScorePage(score: .stress, day: day) } label: {
                Tile("Stress", "bolt.fill", detail: day == today ? tr("Today") : tr("Yesterday")) {
                    Headline(value: s.average.digits(1), caption: tr("on average"), isWide: true, font: .title2)
                    StressBars(day: day, stress: s, step: 3).chartXAxis(.hidden).chartYAxis(.hidden).frame(height: 56).accessibilityHidden(true)
                }
            }
            .buttonStyle(CardPress())
        }
    }
}

private struct AgeTile: View {
    @Environment(Model.self) private var model
    var body: some View {
        let own = model.person.age(), age = model.fitness?.age
        Tile("Body age", "hourglass") { Headline(value: age.map { $0.digits(1) } ?? "–", caption: age.map { BodyAgePage.words($0 - own) } ?? tr("After about two weeks"), font: .title2) }
    }
}

private struct WeightTile: View {
    @Environment(Model.self) private var model
    var body: some View {
        let last = model.entries.compactMap { e -> (at: Date, kg: Double)? in if case .weight(let kg, _) = e.content { (e.date, kg) } else { nil } }.max { $0.at < $1.at }
        Tile("Weight", "scalemass.fill") { Headline(value: last.map { Mass.text($0.kg) } ?? "–", caption: last.map { $0.at.formatted(.inApp.day().month(.abbreviated)) } ?? tr("Not entered yet"), font: .title2) }
    }
}

/// What the journal says about the person's recovery. Only there once something is clear.
private struct HabitRows: View {
    @Environment(Model.self) private var model
    var body: some View {
        let clear = model.influences().filter(\.isClear).prefix(4)
        if !clear.isEmpty {
            SettingsSection {
                ForEach(Array(clear)) { i in
                    PageLink { HabitPage(habit: i.habit) } label: {
                        HStack(spacing: 12) {
                            Image(systemName: Habits.icon(i.habit)).foregroundStyle(Color.soft).frame(width: 26).accessibilityHidden(true)
                            Text(verbatim: Habits.name(i.habit)); Spacer(minLength: 6)
                            Text(verbatim: "\(i.points > 0 ? "+" : "−")\(abs(i.points).digits(0)) %").fontWeight(.semibold).monospacedDigit()
                        }
                        .lineLimit(1).minimumScaleFactor(0.75)
                    }
                }
            } header: { Text("Habits and your recovery") } footer: { Text("From your journal: how recovery differs the night after. It shows what goes together, not what causes it.") }
        }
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
        let now = model.days[day].flatMap { $0.isRunning() ? nil : vital.value($0) }, range = model.range(vital, before: day), tone: Tone = vital == .resting ? .heart : .health
        SettingsForm(Text(vital.name), mood: .sage) {
            VStack(alignment: .leading, spacing: 4) {
                Figure(now.map { vital.text($0) } ?? "–", font: .system(size: 44), unit: .title3)
                Text(verbatim: day.formatted(.inApp.weekday(.wide).day().month(.wide))).font(.subheadline.weight(.medium)).foregroundStyle(Color.soft)
            }
            .padding(.horizontal, 6).padding(.bottom, -14).accessibilityElement(children: .combine)
            VStack(spacing: 10) {
                if let now { SettingsSection { VitalRow(vital: vital, now: now, range: range, isAlone: true) } }
                WeeksCard(nil, day: day, tone: tone, usual: range, value: { $0.isRunning() ? nil : vital.value($0) }) { vital.text($0) }
                SpanTiles(day: day, value: { $0.isRunning() ? nil : vital.value($0) }) { vital.text($0) }
            }
            if [.resting, .variability].contains(vital), !pulse.isEmpty, let night = model.days[day].flatMap(NightCourse.init) { Part("Heart rate that night") { PulseCard(span: night.start.date...night.end.date, points: pulse, workouts: []) } }
            let goes = model.influences { vital.value($0) }.filter(\.isClear).prefix(4)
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
            SettingsSection("What it says") { Text(vital.meaning).font(.subheadline).foregroundStyle(Color.soft).fixedSize(horizontal: false, vertical: true) }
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

private struct VitalRow: View {
    let vital: Vital, now: Double?, range: ClosedRange<Double>?
    /// On the page of the value its name and number are above already.
    var isAlone = false
    @Environment(\.tones) private var tones

    private var word: String {
        guard let range, let now else { return tr("Your usual range is known after five nights") }
        return range.contains(now) ? tr("As usual") : now > range.upperBound ? tr("Higher than usual") : tr("Lower than usual")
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
            if let range, let now { bar(range, now) }
            HStack(spacing: 6) {
                if let range, let now, !range.contains(now) { Image(systemName: now > range.upperBound ? "arrow.up" : "arrow.down").foregroundStyle(.orange).fontWeight(.bold).accessibilityHidden(true) }
                Text(word)
                Spacer(minLength: 6)
                if let range { Text(verbatim: "\(vital.text(range.lowerBound, unit: false)) – \(vital.text(range.upperBound, unit: false))").monospacedDigit() }
            }
            .font(.footnote).foregroundStyle(Color.soft).lineLimit(1).minimumScaleFactor(0.75)
        }
        .padding(.vertical, 3).accessibilityElement(children: .combine)
    }

    /// The usual range fills the middle half. The dot is last night.
    private func bar(_ range: ClosedRange<Double>, _ now: Double) -> some View {
        let width = range.upperBound - range.lowerBound, place = min(max((now - range.lowerBound) / width / 2 + 0.25, 0.02), 0.98)
        return GeometryReader { space in
            Capsule().fill(Color.primary.opacity(0.08)).frame(height: 8)
                .overlay { Capsule().fill(tones.isOn ? tones(.health).opacity(0.4) : Color.primary.opacity(0.2)).frame(width: space.size.width / 2) }
                .overlay(alignment: .leading) {
                    Circle().fill(range.contains(now) ? tones(.health) : .orange).frame(width: 14, height: 14)
                        .offset(x: space.size.width * place - 7)
                }
                .frame(height: 14)
        }
        .frame(height: 14).environment(\.layoutDirection, .leftToRight).accessibilityHidden(true)
    }
}
