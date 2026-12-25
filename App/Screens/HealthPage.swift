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

/// Last night in one line, and then every value on the range it usually lies in. Unusual ones come first.
struct HealthPage: View {
    let day: Date
    @Environment(Model.self) private var model

    var body: some View {
        let r = model.days[day].flatMap { $0.isRunning() ? nil : $0 }, summary = r.map { HealthSummary($0, day: day, model: model) }
        let known = Vital.allCases.filter { v in r.map { v.value($0) != nil } ?? (v != .oxygen) }, outside = summary?.outside ?? []
        SettingsForm(Text("Health")) {
            VStack(alignment: .leading, spacing: 4) {
                Text(verbatim: words(summary)).font(.title.bold()).minimumScaleFactor(0.6)
                if r != nil { Text(verbatim: day.formatted(.inApp.weekday(.wide).day().month(.wide))).font(.subheadline.weight(.medium)).foregroundStyle(Color.primary.opacity(0.7)) }
            }
            .lineLimit(1).padding(.horizontal, 6).padding(.top, 4).padding(.bottom, -8).accessibilityElement(children: .combine)
            SettingsSection {
                ForEach(known.filter(outside.contains) + known.filter { !outside.contains($0) }) { v in
                    let now = r.flatMap(v.value)
                    if now == nil { VitalRow(vital: v, now: nil, range: nil) } else { PageLink { VitalPage(vital: v, day: day) } label: { VitalRow(vital: v, now: now, range: model.range(v, before: day)) } }
                }
            } footer: { Text("Measured while you sleep. The marked part is where your values lay on about 19 of 20 nights in the last four weeks. This is not a medical check.") }
            SettingsSection("Body") {
                PageRow("Body age", "hourglass") { BodyAgePage() }
                PageRow("Fitness", "figure.run") { FitnessPage() }
                PageRow("Measure HRV", "waveform.path.ecg") { VariabilityPage() }
                PageRow("ECG", "bolt.heart") { HeartTracePage() }
            }
            SettingsSection("Sleep") {
                PageRow("Sleep need", "moon.zzz") { NeedPage() }
                PageRow("Body clock", "clock") { ClockPage() }
            }
            SettingsSection("Log") {
                PageRow("Journal", "book.closed") { JournalPage() }
                if model.wishes.tracksCycle || model.person.sex != "male" { PageRow("Cycle", "circle.dotted.circle") { CyclePage() } }
                PageRow("Weight", "scalemass") { WeightPage() }
                PageRow("Drinks", "drop") { DrinksPage() }
                PageRow("Ill or night shift", "bed.double") { PausePage() }
                PageRow("Blood tests", "testtube.2") { BloodPage() }
            }
        }
    }

    private func words(_ s: HealthSummary?) -> String {
        guard let s else { return tr("No night yet") }
        guard s.isKnown else { return tr("Last night") }
        return s.outside.isEmpty ? tr("All as usual") : s.outside.count == 1 ? tr("One value is unusual") : tr("\(s.outside.count) values are unusual")
    }
}

/// A row with a quiet icon that opens a page.
struct PageRow<Page: View>: View {
    let name: LocalizedStringKey, icon: String, page: () -> Page
    init(_ name: LocalizedStringKey, _ icon: String, @ViewBuilder page: @escaping () -> Page) { self.name = name; self.icon = icon; self.page = page }
    var body: some View { PageLink(destination: page) { HStack(spacing: 12) { Image(systemName: icon).foregroundStyle(.secondary).frame(width: 26).accessibilityHidden(true); Text(name) }.lineLimit(1) } }
}

/// One value of the night: how it is, and how it was in the last weeks.
struct VitalPage: View {
    let vital: Vital, day: Date
    @Environment(Model.self) private var model

    var body: some View {
        let now = model.days[day].flatMap { $0.isRunning() ? nil : vital.value($0) }
        SettingsForm(Text(vital.name), mood: .sage) {
            VStack(alignment: .leading, spacing: 4) {
                Figure(now.map { vital.text($0) } ?? "–", font: .system(size: 44), unit: .title3)
                Text(verbatim: day.formatted(.inApp.weekday(.wide).day().month(.wide))).font(.subheadline.weight(.medium)).foregroundStyle(Color.primary.opacity(0.7))
            }
            .padding(.horizontal, 6).padding(.bottom, -8).accessibilityElement(children: .combine)
            if let now { SettingsSection { VitalRow(vital: vital, now: now, range: model.range(vital, before: day), isAlone: true) } }
            WeeksCard("Last five weeks", floats: true, day: day, tone: vital == .resting ? .heart : .health, value: { $0.isRunning() ? nil : vital.value($0) }) { vital.text($0) }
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
                    Image(systemName: vital.icon).foregroundStyle(.secondary).frame(width: 24, alignment: .leading).accessibilityHidden(true)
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
            .font(.footnote).foregroundStyle(.secondary).lineLimit(1).minimumScaleFactor(0.75)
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
