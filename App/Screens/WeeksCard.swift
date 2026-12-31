import Engine
import SwiftUI
import Vault

/// The last five weeks as one line. A finger on it reads single days.
struct WeeksCard: View {
    let title: LocalizedStringKey?, day: Date?, tone: Tone
    /// Shows what is usual behind the line.
    let usual: ClosedRange<Double>?
    /// Rings the nights that are at least this far below what was usual.
    let odd: Double?
    let value: (DayRecord) -> Double?, text: (Double) -> String
    @Environment(Model.self) private var model
    @Environment(\.tones) private var tones
    @State private var touched: Date?

    init(_ title: LocalizedStringKey?, day: Date? = nil, tone: Tone = .plain, usual: ClosedRange<Double>? = nil, odd: Double? = nil, value: @escaping (DayRecord) -> Double?, text: @escaping (Double) -> String) {
        self.title = title; self.day = day; self.tone = tone; self.usual = usual; self.odd = odd; self.value = value; self.text = text
    }

    /// One value makes no line. Whoever puts a name or a choice above the card asks first.
    static func hasLine(_ model: Model, _ day: Date?, _ value: @escaping (DayRecord) -> Double?) -> Bool {
        let span = span(day)
        return model.days.lazy.filter { span.contains($0.key) && value($0.value) != nil }.prefix(2).count > 1
    }
    /// Five weeks that include the day the page is about, also when that is long ago.
    private static func span(_ day: Date?) -> ClosedRange<Date> {
        let today = Calendar.current.startOfDay(for: .now), last = min(today, Calendar.current.date(byAdding: .day, value: 17, to: day ?? today) ?? today)
        return (Calendar.current.date(byAdding: .day, value: -34, to: last) ?? last)...last
    }

    var body: some View {
        let span = Self.span(day)
        let all = model.days.filter { span.contains($0.key) }.compactMap { day, record in value(record).map { FlowChart.Point(at: day, value: $0) } }.sorted { $0.at < $1.at }
        let picked = touched.flatMap { t in all.min { abs($0.at.timeIntervalSince(t)) < abs($1.at.timeIntervalSince(t)) } }
        let ringed = odd.map { model.oddNights(in: span, least: $0, value) } ?? [:]
        if all.count > 1 {
            Part(title) {
                Card {
                    Headline(value: text(picked?.value ?? all.map(\.value).reduce(0, +) / Double(all.count)),
                             caption: picked.map { p in ([p.at.formatted(.inApp.weekday(.abbreviated).day().month(.abbreviated))] + [ringed[p.at] ?? nil].compactMap { $0 }).joined(separator: " · ") } ?? tr("on average"), isWide: true)
                    // An unusual night keeps its own value, or it would disappear among its neighbors.
                    FlowChart(points: zip(all, all.calm(1)).map { ringed[$0.at] != nil ? $0 : $1 }, color: tones(tone), height: 112, usual: usual, ends: (all[0].at.formatted(.inApp.day().month(.abbreviated)), all[all.count - 1].at.formatted(.inApp.day().month(.abbreviated))), touched: $touched, ringed: Set(ringed.keys))
                    if !ringed.isEmpty { Text("Rings are unusual nights. Touch one to see what went with it.").font(.footnote).foregroundStyle(Color.soft).lineLimit(1).minimumScaleFactor(0.6) }
                }
            }
        }
    }
}
