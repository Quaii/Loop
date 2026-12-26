import Engine
import SwiftUI
import Vault

/// How a value was over time in four small cards: this week, this month, and the lowest and highest day.
struct SpanTiles: View {
    var day = Calendar.current.startOfDay(for: .now)
    /// Whether today still changes, so that it can't be the lowest.
    var growsToday = false
    let value: (DayRecord) -> Double?, text: (Double) -> String
    @Environment(Model.self) private var model

    private func values(_ from: Int, _ to: Int) -> [(day: Date, value: Double)] {
        guard let first = Calendar.current.date(byAdding: .day, value: from, to: day), let last = Calendar.current.date(byAdding: .day, value: to, to: day) else { return [] }
        return model.days.filter { $0.key >= first && $0.key <= last && !(growsToday && Calendar.current.isDateInToday($0.key)) }.compactMap { d, r in value(r).map { (d, $0) } }
    }
    private func mean(_ v: [(day: Date, value: Double)]) -> Double? { v.count < 3 ? nil : v.map(\.value).reduce(0, +) / Double(v.count) }
    private func name(_ d: Date) -> String { d.formatted(.inApp.weekday(.abbreviated).day().month(.abbreviated)) }

    var body: some View {
        let month = values(-27, 0), week = mean(values(-6, 0)), before = mean(values(-13, -7)), low = month.min { $0.value < $1.value }, high = month.max { $0.value < $1.value }
        CardFlow {
            if let week { ValueTile(name: "Last 7 days", icon: "calendar", value: text(week), caption: change(week, before)) }
            if let all = mean(month) { ValueTile(name: "Last 4 weeks", icon: "calendar", value: text(all), caption: tr("on average")) }
            if month.count > 2, let low { ValueTile(name: "Lowest", icon: "arrow.down", value: text(low.value), caption: name(low.day)) }
            if month.count > 2, let high { ValueTile(name: "Highest", icon: "arrow.up", value: text(high.value), caption: name(high.day)) }
        }
    }

    private func change(_ now: Double, _ before: Double?) -> String {
        guard let before, before > 0 else { return tr("on average") }
        let part = (now - before) / before * 100
        return abs(part) < 1 ? tr("as the week before") : tr("\((part > 0 ? "+" : "−") + abs(part).digits(0)) % to the week before")
    }
}

/// A name, its number and a line as long as the number is large. Two below each other can be compared.
struct CompareLine: View {
    let name: String, value: Double, top: Double, color: Color
    var body: some View {
        VStack(spacing: 6) {
            HStack(alignment: .firstTextBaseline) { Text(verbatim: name).font(.footnote).foregroundStyle(Color.soft); Spacer(minLength: 4); Text(verbatim: value.digits(1)).font(.subheadline.weight(.semibold)).monospacedDigit() }.lineLimit(1).minimumScaleFactor(0.7)
            Gauge(part: value / max(top, 0.1), color: color)
        }
    }
}
