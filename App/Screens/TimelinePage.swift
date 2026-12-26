import Engine
import SwiftUI
import Vault

/// Every month there is, the newest first, with what it was like on average.
struct TimelinePage: View {
    @Environment(Model.self) private var model

    var body: some View {
        let months = Dictionary(grouping: model.days.keys) { Calendar.current.dateInterval(of: .month, for: $0)?.start ?? $0 }
        let years = Dictionary(grouping: months.keys) { Calendar.current.component(.year, from: $0) }.sorted { $0.key > $1.key }
        SettingsForm(Text("Timeline")) {
            if years.isEmpty { Empty(icon: "calendar", title: "No days yet", text: "Your first day shows up here once the band has sent it.") }
            ForEach(years, id: \.key) { year, all in
                Part {
                    SectionTitle { Text(verbatim: String(year)) }
                    LazyVStack(spacing: 10) {
                        ForEach(all.sorted(by: >), id: \.self) { m in NavigationLink { MonthPage(month: m) } label: { MonthCard(month: m, days: months[m] ?? []) }.buttonStyle(CardPress()) }
                    }
                }
            }
            if !years.isEmpty { Note("Averages of sleep, recovery and strain. The line is your recovery.") }
        }
    }
}

/// A month at a glance: its three averages, and how recovery went from the first day to the last.
private struct MonthCard: View {
    let month: Date, days: [Date]
    @Environment(Model.self) private var model
    @Environment(\.tones) private var tones
    var body: some View {
        let points = days.sorted().compactMap { d in model.days[d].flatMap { Score.recovery.value($0) }.map { FlowChart.Point(at: d, value: $0) } }
        Card {
            HStack(spacing: 4) {
                Text(verbatim: month.formatted(.inApp.month(.wide))).font(.headline).frame(maxWidth: .infinity, alignment: .leading)
                ScoreTrio(days: days.compactMap { model.days[$0] })
                CardChevron()
            }
            .lineLimit(1).minimumScaleFactor(0.7)
            if points.count > 3 { FlowChart(points: points.calm(1), color: tones(.health), height: 66) }
        }
    }
}

/// The days of one month.
struct MonthPage: View {
    let month: Date
    @Environment(Model.self) private var model

    var body: some View {
        let days = model.days.filter { Calendar.current.isDate($0.key, equalTo: month, toGranularity: .month) }.sorted { $0.key > $1.key }
        SettingsForm(Text(verbatim: month.formatted(.inApp.month(.wide).year()))) {
            HStack(spacing: 0) {
                ForEach(Score.rings) { s in
                    VStack(spacing: 7) { s.ring(ScoreTrio.mean(s, days.map(\.value)), tones: tones, size: 88); Text(s.name).font(.subheadline.weight(.semibold)) }.lineLimit(1).minimumScaleFactor(0.7).frame(maxWidth: .infinity)
                }
            }
            .padding(.top, 8)
            SettingsSection {
                ForEach(days, id: \.key) { d, r in
                    PageLink { ScorePage(score: .recovery, day: d) } label: {
                        HStack(spacing: 4) {
                            Text(verbatim: d.formatted(.inApp.weekday(.abbreviated).day())).frame(maxWidth: .infinity, alignment: .leading)
                            ScoreTrio(days: [r])
                        }
                        .lineLimit(1).minimumScaleFactor(0.7)
                    }
                }
            }
        }
    }
    @Environment(\.tones) private var tones
}

/// Sleep, recovery and strain as three numbers, each with a dot in its color.
struct ScoreTrio: View {
    let days: [DayRecord]
    @Environment(\.tones) private var tones

    static func mean(_ s: Score, _ days: [DayRecord]) -> Double? { let v = days.compactMap(s.value); return v.isEmpty ? nil : v.reduce(0, +) / Double(v.count) }

    var body: some View {
        ForEach(Score.rings) { s in
            let v = Self.mean(s, days)
            HStack(spacing: 5) {
                Circle().fill(v == nil ? Color.primary.opacity(0.15) : s.ring(v, tones: tones).color).frame(width: 7, height: 7)
                Text(verbatim: s.text(v)).monospacedDigit().foregroundStyle(v == nil ? .secondary : .primary)
            }
            .font(.subheadline.weight(.medium)).fixedSize().frame(width: 62, alignment: .leading).accessibilityElement(children: .combine).accessibilityLabel(Text(s.name) + Text(verbatim: " " + s.text(v)))
        }
    }
}
