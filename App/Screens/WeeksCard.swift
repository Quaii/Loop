import Charts
import Engine
import SwiftUI
import Vault

/// Quiet bars, of which only the day on show, or the one under the finger, stands out.
struct WeeksCard: View {
    let title: LocalizedStringKey?
    /// The end of the scale, where it has one.
    let top: Double?
    /// For values that never come near zero: the scale begins just below the lowest.
    let floats: Bool
    /// Where the lines lie, if not wherever it suits.
    let marks: [Double]?
    let day: Date?
    let color: (Tones, Double) -> Color
    let value: (DayRecord) -> Double?, text: (Double) -> String
    @Environment(Model.self) private var model
    @Environment(\.tones) private var tones
    @State private var touched: Date?

    init(_ title: LocalizedStringKey?, top: Double? = nil, floats: Bool = false, marks: [Double]? = nil, day: Date? = nil, tone: Tone = .plain, color: ((Tones, Double) -> Color)? = nil, value: @escaping (DayRecord) -> Double?, text: @escaping (Double) -> String) {
        self.title = title; self.top = top; self.floats = floats; self.marks = marks; self.day = day; self.color = color ?? { tones, _ in tones(tone) }; self.value = value; self.text = text
    }

    var body: some View {
        // Five weeks that include the day the page is about, also when that is long ago.
        let today = Calendar.current.startOfDay(for: .now), last = min(today, Calendar.current.date(byAdding: .day, value: 17, to: day ?? today) ?? today)
        let first = Calendar.current.date(byAdding: .day, value: -34, to: last) ?? last, end = Calendar.current.date(byAdding: .day, value: 1, to: last) ?? last
        let bars = model.days.filter { $0.key >= first && $0.key < end }.compactMap { day, record in value(record).map { (day: day, value: $0) } }.sorted { $0.day < $1.day }
        let low = bars.map(\.value).min() ?? 0, high = bars.map(\.value).max() ?? 1, room = max((high - low) * 0.25, 0.2)
        let picked = touched.flatMap { t in bars.first { Calendar.current.isDate($0.day, inSameDayAs: t) } }, strong = picked?.day ?? day ?? today
        if !bars.isEmpty {
            Part(title) {
                Card {
                    Headline(value: text(picked?.value ?? bars.map(\.value).reduce(0, +) / Double(bars.count)),
                             caption: picked.map { $0.day.formatted(.inApp.weekday(.abbreviated).day().month(.abbreviated)) } ?? tr("on average"), isWide: true)
                    Chart(bars, id: \.day) { bar in
                        let full = color(tones, bar.value), shade = bar.day == strong ? full : tones.isOn ? full.opacity(0.36) : Color.quiet
                        if floats {
                            // Bars would only be honest from zero on, where nothing could be told apart.
                            LineMark(x: .value("Day", bar.day, unit: .day), y: .value("Value", bar.value)).foregroundStyle(tones.isOn ? full.opacity(0.45) : Color.primary.opacity(0.2)).lineStyle(StrokeStyle(lineWidth: 1.5, lineJoin: .round))
                            PointMark(x: .value("Day", bar.day, unit: .day), y: .value("Value", bar.value)).symbolSize(bar.day == strong ? 60 : 16).foregroundStyle(bar.day == strong ? full : tones.isOn ? full.opacity(0.6) : Color(.systemGray))
                        } else {
                            BarMark(x: .value("Day", bar.day, unit: .day), y: .value("Value", bar.value), width: .ratio(0.55)).cornerRadius(2.5).foregroundStyle(shade)
                        }
                    }
                    .chartXScale(domain: first...end).chartYScale(domain: floats ? low - room...high + room : 0...(top ?? high * 1.1))
                    .chartXAxis { AxisMarks(values: .stride(by: .day, count: 7)) { _ in AxisValueLabel(format: .inApp.day().month(.abbreviated)) } }
                    .chartYAxis { if let marks { AxisMarks(values: marks) { _ in AxisGridLine().foregroundStyle(Color.primary.opacity(0.07)); AxisValueLabel() } } else { AxisMarks(values: .automatic(desiredCount: 3)) { _ in AxisGridLine().foregroundStyle(Color.primary.opacity(0.07)); AxisValueLabel() } } }
                    .chartXSelection(value: $touched).keepsSwipes()
                    .frame(height: 120).padding(.top, 4)
                }
            }
        }
    }
}
