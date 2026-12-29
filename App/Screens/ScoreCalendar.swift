import Engine
import SwiftUI
import Vault

/// One month in squares, colored by a score. A tap opens the day.
struct ScoreCalendar: View {
    @Environment(Model.self) private var model
    @Environment(\.tones) private var tones
    @AppStorage("scoreCalendar") private var score = Score.recovery
    @State private var month = Calendar.current.dateInterval(of: .month, for: .now)?.start ?? .now
    @State private var opened: Date?
    private var c: Calendar { .current }

    var body: some View {
        let first = model.days.keys.min().flatMap { c.dateInterval(of: .month, for: $0)?.start } ?? month, now = c.dateInterval(of: .month, for: .now)?.start ?? month
        let count = c.range(of: .day, in: .month, for: month)?.count ?? 30, lead = (c.component(.weekday, from: month) - c.firstWeekday + 7) % 7
        let days = (0..<count).compactMap { c.date(byAdding: .day, value: $0, to: month) }, values = days.compactMap { model.days[$0].flatMap(score.value) }
        SettingsForm(Text("Calendar")) {
            Picker("Score", selection: $score) { ForEach([Score.recovery, .sleep, .strain], id: \.self) { Text($0.name).tag($0) } }.pickerStyle(.segmented).labelsHidden()
            VStack(spacing: 14) {
                HStack {
                    step("chevron.left", -1, "Earlier").disabled(month <= first)
                    Spacer(); Text(verbatim: month.formatted(.inApp.month(.wide).year())).font(.headline); Spacer()
                    step("chevron.right", 1, "Later").disabled(month >= now)
                }
                LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 6), count: 7), spacing: 6) {
                    ForEach(0..<7, id: \.self) { i in Text(verbatim: c.veryShortStandaloneWeekdaySymbols[(i + c.firstWeekday - 1) % 7]).font(.caption2.weight(.medium)).foregroundStyle(Color.soft).accessibilityHidden(true) }
                    ForEach(0..<lead, id: \.self) { i in Color.clear.aspectRatio(1, contentMode: .fit).id("lead \(i)") }
                    ForEach(days, id: \.self) { square($0) }
                }
                .id(month).transition(.opacity)
            }
            .padding(14).cardSurface()
            if !values.isEmpty {
                let mean = values.reduce(0, +) / Double(values.count)
                Tile("On average", "equal.circle.fill", detail: tr("\(values.count) days")) { Headline(value: score == .strain ? mean.digits(1) : "\(mean.digits(0)) %", caption: Score.word(score, mean, isRunning: false), isWide: true, font: .title2) }
            }
        }
        .haptic(.selection, trigger: month)
        .navigationDestination(item: $opened) { ScorePage(score: score, day: $0) }
    }

    private func square(_ d: Date) -> some View {
        let v = model.days[d].flatMap(score.value), isToday = c.isDateInToday(d)
        return Button { opened = d } label: {
            RoundedRectangle(cornerRadius: 10).fill(v.map(color) ?? Color.primary.opacity(0.07)).aspectRatio(1, contentMode: .fit)
                .overlay { Text(verbatim: d.formatted(.inApp.day()).filter(\.isNumber)).font(.footnote.weight(.semibold)).monospacedDigit().foregroundStyle(v == nil ? AnyShapeStyle(Color.soft) : AnyShapeStyle(.primary)) }
                .overlay { if isToday { RoundedRectangle(cornerRadius: 10).strokeBorder(Color.primary, lineWidth: 1.5) } }
        }
        .buttonStyle(CardPress()).disabled(v == nil)
        .accessibilityLabel(Text(verbatim: d.formatted(.inApp.day().month(.wide)))).accessibilityValue(Text(verbatim: v.map { score == .strain ? $0.digits(1) : "\($0.digits(0)) %" } ?? "–"))
    }
    /// Recovery in its three colors. The others grow stronger with the value.
    private func color(_ v: Double) -> Color {
        switch score {
        case .recovery: tones.recovery(v).opacity(0.62)
        case .strain: tones(.strain).opacity(0.15 + 0.7 * min(v / 21, 1))
        default: tones(.sleep).opacity(0.15 + 0.7 * min(max(v - 40, 0) / 60, 1))
        }
    }
    private func step(_ icon: String, _ by: Int, _ name: LocalizedStringKey) -> some View {
        Button { if let m = c.date(byAdding: .month, value: by, to: month) { withAnimation(.fade) { month = m } } } label: { Image(systemName: icon).font(.subheadline.weight(.semibold)).frame(width: 44, height: 36).contentShape(.rect) }.buttonStyle(CardPress()).accessibilityLabel(name)
    }
}
