import Charts
import Engine
import SwiftUI
import Vault

/// The stress of a day as thin bars, like the sound of a recording. Only high stress stands out; times on the move are dots.
struct StressBars: View {
    struct Bar: Identifiable { let id: Int, start: Date, end: Date, level: Double? }
    let day: Date, stress: StressDay
    /// How many pieces of ten minutes make one bar.
    var step = 2, picked: Int?
    @Environment(\.tones) private var tones

    static func bars(_ s: StressDay, day: Date, step: Int) -> [Bar] {
        stride(from: 0, to: s.levels.count, by: step).compactMap { i in
            let part = s.levels[i..<min(i + step, s.levels.count)].filter { $0 != StressDay.unknown }, known = part.filter { $0 >= 0 }
            guard !part.isEmpty else { return nil }
            return Bar(id: i, start: day.addingTimeInterval(Double(i) * 600), end: day.addingTimeInterval(Double(i + step) * 600), level: known.isEmpty ? nil : Double(known.reduce(0, +)) / Double(known.count) / 10)
        }
    }

    /// The whole day, or as much of today as there is. Shortly after midnight at least six hours, or a single bar would fill the card.
    static func span(_ bars: [Bar], day: Date) -> ClosedRange<Date> {
        let end = day.addingTimeInterval(86_400)
        guard Calendar.current.isDateInToday(day), let last = bars.last?.end else { return day...end }
        return day...min(max(last, day.addingTimeInterval(21_600)), end)
    }

    var body: some View {
        let bars = Self.bars(stress, day: day, step: step)
        Chart(bars) { b in
            let width = b.end.timeIntervalSince(b.start)
            RectangleMark(xStart: .value("Start", b.start.addingTimeInterval(width * 0.2)), xEnd: .value("End", b.end.addingTimeInterval(width * -0.2)),
                          yStart: .value("None", 0), yEnd: .value("Stress", max(0.12, b.level ?? 0)))
                .cornerRadius(step > 3 ? 2 : 1.5)
                .foregroundStyle(color(b.level)).opacity(picked == nil || picked == b.id ? 1 : 0.4)
        }
        .chartXScale(domain: Self.span(bars, day: day)).chartYScale(domain: 0...3)
    }

    private func color(_ level: Double?) -> Color {
        guard let level else { return .quiet.opacity(0.5) }
        if tones.isOn { return tones(.stress).opacity(level >= 2 ? 1 : level >= 1 ? 0.72 : 0.36) }
        return level >= 2 ? tones(.plain) : level >= 1 ? .middle : .quiet
    }
}

struct StressCard: View {
    let day: Date, stress: StressDay
    @State private var touched: Date?

    var body: some View {
        let bars = StressBars.bars(stress, day: day, step: 2), picked = touched.flatMap { t in bars.first { $0.start <= t && t < $0.end } }
        if !bars.isEmpty {
            Card {
                Headline(value: picked.map { $0.level?.digits(1) ?? tr("Moving") } ?? stress.average.digits(1), caption: picked.map { $0.start.formatted(.inApp.hour().minute()) } ?? tr("on average"), isWide: true)
                StressBars(day: day, stress: stress, picked: picked?.id)
                    .chartXAxis { AxisMarks(values: .stride(by: .hour, count: 6)) { _ in AxisValueLabel(format: .inApp.hour()) } }
                    .chartYAxis(.hidden)
                    .chartXSelection(value: $touched).keepsSwipes()
                    .frame(height: 130).bleedsAside().padding(.top, 4).environment(\.layoutDirection, .leftToRight)
            }
        }
    }
}

/// How long something lasted at each level, the highest on top.
struct ShareRows: View {
    struct Row { let name: String, minutes: Double }
    let title: LocalizedStringKey, tone: Tone, rows: [Row]
    @Environment(\.tones) private var tones
    @ScaledMetric(relativeTo: .body) private var nameWidth: CGFloat = 76
    @ScaledMetric(relativeTo: .body) private var timeWidth: CGFloat = 72

    var body: some View {
        let all = max(rows.map(\.minutes).reduce(0, +), 1)
        SettingsSection(title) {
            ForEach(rows.indices, id: \.self) { i in
                HStack(spacing: 10) {
                    Text(verbatim: rows[i].name).frame(width: nameWidth, alignment: .leading)
                    Gauge(part: rows[i].minutes / all, color: tones(tone).opacity(tones.isOn ? 1 - 0.6 * Double(i) / Double(max(rows.count - 1, 1)) : 1))
                    Text(verbatim: rows[i].minutes.hoursAndMinutes).fontWeight(.semibold).monospacedDigit().frame(width: timeWidth, alignment: .trailing)
                }
                .lineLimit(1).minimumScaleFactor(0.7).accessibilityElement(children: .combine)
            }
        }
    }

    static func zones(_ minutes: [Double]) -> [Row] { (1...5).reversed().map { Row(name: tr("Zone \($0)"), minutes: minutes[$0]) } }
}
