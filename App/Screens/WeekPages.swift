import Engine
import SwiftUI
import Vault

// MARK: The week

/// One page as a PDF, always light.
@MainActor enum Paper {
    static func pdf(_ page: some View, size: CGSize, name: String) -> URL? {
        let url = FileManager.default.temporaryDirectory.appending(path: name + ".pdf")
        var isDone = false
        ImageRenderer(content: page.frame(width: size.width, height: size.height, alignment: .topLeading).background(.white).environment(\.colorScheme, .light).environment(\.locale, AppLanguage.current.locale)).render { size, draw in
            var box = CGRect(origin: .zero, size: size)
            guard let c = CGContext(url as CFURL, mediaBox: &box, nil) else { return }
            c.beginPDFPage(nil); draw(c); c.endPDFPage(); c.closePDF(); isDone = true
        }
        return isDone ? url : nil
    }
}

struct WeekPage: View {
    @Environment(Model.self) private var model
    @Environment(\.tones) private var tones
    /// A calendar month instead of the last seven days.
    @State var isMonth = false
    @State private var back = 0
    @State private var pdf: URL?

    private var today: Date { Calendar.current.startOfDay(for: .now) }
    private var month: DateInterval { let c = Calendar.current; return c.dateInterval(of: .month, for: c.date(byAdding: .month, value: -back, to: c.dateInterval(of: .month, for: today)?.start ?? today) ?? today) ?? DateInterval(start: today, duration: 86_400) }
    /// The last day of it. This month ends today.
    private var end: Date { isMonth ? min(Calendar.current.date(byAdding: .day, value: -1, to: month.end) ?? today, today) : Calendar.current.date(byAdding: .day, value: -7 * back, to: today) ?? today }
    private var length: Int { isMonth ? Calendar.current.component(.day, from: end) : 7 }
    private var lengthBefore: Int { isMonth ? Calendar.current.date(byAdding: .month, value: -1, to: month.start).flatMap { Calendar.current.range(of: .day, in: .month, for: $0)?.count } ?? 30 : 7 }
    private var report: WeekReport {
        let all = Dictionary(model.days.values.map { ($0.day, $0) }, uniquingKeysWith: { $1 })
        let counts = Dictionary(model.days.keys.map { (Model.key($0), model.workouts(on: $0).count) }, uniquingKeysWith: { $1 })
        return WeekReport(all, workouts: { counts[$0] ?? 0 }, ending: Model.key(end), length: length, before: lengthBefore)
    }

    var body: some View {
        let r = report
        SettingsForm(Text("Report")) {
            Picker("Report", selection: $isMonth) { Text("Week").tag(false); Text("Month").tag(true) }.pickerStyle(.segmented).labelsHidden().onChange(of: isMonth) { back = 0 }
            HStack {
                step("chevron.backward", "Earlier") { back += 1 }.disabled(back > 51)
                Spacer(minLength: 0)
                Text(verbatim: name).font(.headline).monospacedDigit().lineLimit(1).minimumScaleFactor(0.7)
                Spacer(minLength: 0)
                step("chevron.forward", "Later") { back -= 1 }.disabled(back == 0)
            }
            let dates = (0..<length).compactMap { Calendar.current.date(byAdding: .day, value: $0 - length + 1, to: end) }, records = dates.compactMap { model.days[$0] }
            HStack(spacing: 0) {
                ForEach(Score.rings) { s in
                    VStack(spacing: 7) { s.ring(Self.mean(s, records), tones: tones, size: 88); Text(s.name).font(.subheadline.weight(.semibold)) }.lineLimit(1).minimumScaleFactor(0.7).frame(maxWidth: .infinity)
                }
            }
            VStack(spacing: 10) {
                CardFlow {
                    WeekTile(measure: .sleep, line: r.sleep, scale: 60, dates: dates).isSmallCard()
                    WeekTile(measure: .variability, line: r.variability, dates: dates).isSmallCard()
                    WeekTile(measure: .resting, line: r.resting, dates: dates).isSmallCard()
                    WeekTile(measure: .stress, line: r.stress, dates: dates).isSmallCard()
                    WeekTile(measure: .steps, line: r.steps, dates: dates).isSmallCard()
                    WorkoutsWeek(line: r.workouts, dates: dates).isSmallCard()
                }
                if isMonth { Note("Averages of the month, and how they changed from the month before.") } else { Note("Averages of seven days, and how they changed from the seven days before.") }
            }
            if let pdf { SettingsSection { ShareLink(item: pdf) { Text("Share as PDF") } } }
        }
        .environment(\.isMonthly, isMonth)
        .task(id: name) { pdf = Self.print(r, name, isMonth: isMonth, file: "Loop \(Model.key(end))") }
    }

    private static func mean(_ s: Score, _ days: [DayRecord]) -> Double? { let v = days.compactMap(s.value); return v.isEmpty ? nil : v.reduce(0, +) / Double(v.count) }
    private func step(_ icon: String, _ name: LocalizedStringKey, _ go: @escaping () -> Void) -> some View { Button(action: go) { Image(systemName: icon).fontWeight(.semibold).frame(width: 44, height: 44).contentShape(.circle) }.buttonStyle(.plain).cardSurface(in: .circle).accessibilityLabel(name) }

    private var name: String { isMonth ? month.start.formatted(.inApp.month(.wide).year()) : Self.span(end) }
    private static func span(_ end: Date) -> String { "\((Calendar.current.date(byAdding: .day, value: -6, to: end) ?? end).formatted(.inApp.day().month(.abbreviated))) – \(end.formatted(.inApp.day().month(.abbreviated).year()))" }

    /// One A4 page.
    private static func print(_ r: WeekReport, _ name: String, isMonth: Bool, file: String) -> URL? {
        let page = VStack(alignment: .leading, spacing: 26) {
            VStack(alignment: .leading, spacing: 4) { Text(isMonth ? "Monthly report" : "Weekly report").font(.system(size: 30, weight: .bold)); Text(verbatim: name).font(.title3).foregroundStyle(Color.soft) }
            VStack(spacing: 14) { WeekLines(report: r, isPrinted: true) }
            Spacer(minLength: 0)
            Text("Made with Loop. These are estimates and not medical results.").font(.footnote).foregroundStyle(Color.soft)
        }
        .padding(48).environment(\.layoutDirection, AppLanguage.current.layoutDirection)
        return Paper.pdf(page, size: CGSize(width: 595, height: 842), name: file)
    }
}

private struct IsMonthly: EnvironmentKey { static let defaultValue = false }
private extension EnvironmentValues { var isMonthly: Bool { get { self[IsMonthly.self] } set { self[IsMonthly.self] = newValue } } }
private func against(_ isMonthly: Bool, _ change: String?) -> String {
    guard let change else { return isMonthly ? tr("as the month before") : tr("as the week before") }
    return isMonthly ? tr("\(change) vs. month before") : tr("\(change) vs. week before")
}

/// One value of the week: its average, the change, and the seven days as a line.
private struct WeekTile: View {
    let measure: Measure, line: WeekReport.Line
    /// How many of the report's units are one of the measure's.
    var scale = 1.0
    let dates: [Date]
    @Environment(\.isMonthly) private var isMonthly
    @Environment(Model.self) private var model
    @Environment(\.tones) private var tones
    var body: some View {
        let points = dates.compactMap { d in model.days[d].flatMap(measure.value).map { FlowChart.Point(at: d, value: $0) } }
        Tile(Text(measure.name), measure.icon) {
            Headline(value: line.now.map { measure.text($0 / scale) } ?? "–", caption: change, font: .title2)
            Spacer(minLength: 0)
            if points.count > 2 { FlowChart(points: points, color: tones(measure.tone), height: 50) }
        }
    }
    private var change: String {
        guard let now = line.now, let c = line.change else { return tr("on average") }
        let text = { (v: Double) in measure.text(v / scale) }
        return against(isMonthly, text(abs(c)) == text(0) ? nil : (c > 0 ? "+" : "−") + text(abs(c)))
    }
}
private struct WorkoutsWeek: View {
    let line: WeekReport.Line, dates: [Date]
    @Environment(\.isMonthly) private var isMonthly
    @Environment(Model.self) private var model
    @Environment(\.tones) private var tones
    var body: some View {
        let minutes = dates.map { d in model.workouts(on: d).reduce(0.0) { $0 + Double($1.endTs - $1.startTs) / 60 } }
        // A month shows its weeks, because thirty bars would be too thin.
        let bars = isMonthly ? stride(from: 0, to: minutes.count, by: 7).map { minutes[$0..<min($0 + 7, minutes.count)].reduce(0, +) } : minutes
        Tile("Workouts", "figure.run") {
            Headline(value: (line.now ?? 0).digits(0), caption: line.change.map { c in against(isMonthly, c == 0 ? nil : (c > 0 ? "+" : "−") + abs(c).digits(0)) } ?? (isMonthly ? tr("so far") : " "), font: .title2)
            Spacer(minLength: 0)
            Bars(values: bars, color: tones(.strain), strong: nil).frame(height: 36).accessibilityHidden(true)
        }
    }
}

/// The printed list.
private struct WeekLines: View {
    let report: WeekReport
    var isPrinted = false

    var body: some View {
        let r = report
        line("Recovery", r.recovery) { "\($0.digits(0)) %" }
        line("Sleep", r.sleep) { $0.hoursAndMinutes }
        line("Strain", r.strain) { $0.digits(1) }
        line("Stress", r.stress) { $0.digits(1) }
        line("HRV", r.variability) { "\($0.digits(0)) ms" }
        line("Resting pulse", r.resting) { "\($0.digits(0)) bpm" }
        line("Steps", r.steps) { $0.digits(0) }
        line("Workouts", r.workouts) { $0.digits(0) }
    }

    private func line(_ name: LocalizedStringKey, _ l: WeekReport.Line, _ text: (Double) -> String) -> some View {
        VStack(spacing: 14) {
            HStack(spacing: 10) {
                Text(name)
                Spacer(minLength: 6)
                if let c = l.change, let now = l.now { Text(verbatim: text(abs(c)) == text(0) ? "=" : (c > 0 ? "+" : "−") + text(abs(c))).font(.footnote).foregroundStyle(Color.soft) }
                Text(verbatim: l.now.map(text) ?? "–").fontWeight(.semibold).frame(minWidth: 84, alignment: .trailing)
            }
            .lineLimit(1).minimumScaleFactor(0.75).monospacedDigit().accessibilityElement(children: .combine)
            if isPrinted { Divider() }
        }
    }
}
