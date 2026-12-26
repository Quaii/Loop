import Charts
import Engine
import SwiftUI
import Vault

/// The values that can be looked at over a longer time.
enum Measure: String, CaseIterable, Identifiable {
    case recovery, sleep, strain, stress, variability, resting, steps, energy
    var id: Self { self }
    var name: LocalizedStringKey {
        switch self { case .recovery: "Recovery"; case .sleep: "Sleep"; case .strain: "Strain"; case .stress: "Stress"; case .variability: "HRV"; case .resting: "Resting pulse"; case .steps: "Steps"; case .energy: "Energy" }
    }
    var icon: String {
        switch self {
        case .recovery: "arrow.clockwise.heart.fill"; case .sleep: "moon.fill"; case .strain: "figure.run"; case .stress: "bolt.fill"
        case .variability: "waveform.path.ecg"; case .resting: "heart.fill"; case .steps: "figure.walk"; case .energy: "flame.fill"
        }
    }
    var tone: Tone { switch self { case .recovery, .variability: .health; case .sleep: .sleep; case .strain, .energy: .strain; case .stress: .stress; case .resting: .heart; case .steps: .steps } }
    /// The end of the scale, where it has one.
    var top: Double? { switch self { case .recovery: 100; case .strain: 21; case .stress: 3; default: nil } }
    /// Values that never come near zero. For them a line is more honest than bars.
    var floats: Bool { self == .variability || self == .resting }

    func value(_ r: DayRecord) -> Double? {
        switch self {
        case .recovery: Score.recovery.value(r); case .strain: Score.strain.value(r); case .stress: Score.stress.value(r)
        case .sleep: r.isRunning() ? nil : r.daily.totalSleepMin.map { $0 / 60 }
        case .variability: r.isRunning() ? nil : r.daily.avgHrv
        case .resting: r.isRunning() ? nil : r.daily.restingHr.map(Double.init)
        case .steps: r.daily.steps.map(Double.init)
        case .energy: r.daily.activeKcalEst
        }
    }
    func text(_ v: Double) -> String {
        switch self {
        case .recovery: "\(v.digits(0)) %"; case .sleep: (v * 60).hoursAndMinutes; case .strain, .stress: v.digits(1)
        case .variability: "\(v.digits(0)) ms"; case .resting: "\(v.digits(0)) bpm"; case .steps: v.digits(0); case .energy: "\(v.digits(0)) kcal"
        }
    }
}

/// One value over a longer time in a large chart. Below it are all the others, and a tap brings one of them up.
struct OverviewPage: View {
    private enum Span: Int, CaseIterable {
        case week = 7, month = 30, sixWeeks = 42, half = 182, year = 365, all = 0
        var name: LocalizedStringKey { switch self { case .week: "Week"; case .month: "Month"; case .sixWeeks: "6 weeks"; case .half: "6 months"; case .year: "Year"; case .all: "All days" } }
    }

    private struct Point: Identifiable { let day: Date, value: Double; var id: Date { day } }

    @Environment(Model.self) private var model
    @Environment(\.tones) private var tones
    @AppStorage("overviewSpan") private var span = Span.month
    @AppStorage("overviewMeasure") private var measure = Measure.recovery
    @State private var touched: Date?

    private var today: Date { Calendar.current.startOfDay(for: .now) }
    /// How many days are on show. "All" reaches back to the first one.
    private var length: Int { span == .all ? max(30, (model.days.keys.min().flatMap { Calendar.current.dateComponents([.day], from: $0, to: today).day } ?? 0) + 1) : span.rawValue }
    /// One point is a day, or the average of a week or a month, so that there are never too many.
    private var unit: Calendar.Component { length <= 60 ? .day : length <= 400 ? .weekOfYear : .month }
    private func ago(_ days: Int) -> Date { Calendar.current.date(byAdding: .day, value: -days, to: today) ?? today }

    /// One value a day, or the average of each week when there are too many days.
    private func points(_ m: Measure) -> [Point] {
        let first = ago(length - 1), unit = unit, all = model.days.filter { $0.key >= first }.compactMap { day, r in m.value(r).map { Point(day: day, value: $0) } }
        guard unit != .day else { return all.sorted { $0.day < $1.day } }
        return Dictionary(grouping: all) { Calendar.current.dateInterval(of: unit, for: $0.day)?.start ?? $0.day }.map { Point(day: $0, value: $1.map(\.value).reduce(0, +) / Double($1.count)) }.sorted { $0.day < $1.day }
    }
    private func average(_ m: Measure, from: Date, to: Date) -> Double? {
        let v = model.days.filter { $0.key >= from && $0.key < to }.compactMap { m.value($0.value) }
        return v.count < 3 ? nil : v.reduce(0, +) / Double(v.count)
    }

    var body: some View {
        SettingsForm(tr("Overview"), small: "\(ago(length - 1).formatted(.inApp.day().month(.abbreviated))) – \(today.formatted(.inApp.day().month(.abbreviated)))") {
            Menu {
                Picker("Time", selection: $span) { ForEach(Span.allCases, id: \.self) { Text($0.name).tag($0) } }
            } label: {
                HStack(spacing: 6) { Text(span.name); Image(systemName: "chevron.down").font(.caption2.weight(.bold)) }
                    .font(.footnote.weight(.semibold)).lineLimit(1).padding(.horizontal, 14).frame(height: 34).contentShape(.capsule)
            }
            .buttonStyle(.plain).glass(in: .capsule, interactive: true).fixedSize()
        } content: {
            large
            SettingsSection { ForEach(Measure.allCases.filter { $0 != measure }) { row($0) } }
            best
            SettingsSection {
                PageRow("Timeline", "calendar") { TimelinePage() }
                PageRow("Weekly report", "doc.text") { WeekPage() }
                PageRow("Goals", "target") { GoalsPage() }
                PageRow("Compare", "circle.grid.cross") { ComparePage() }
            }
        }
        .haptic(.selection, trigger: measure).haptic(.selection, trigger: span)
    }

    // MARK: The large chart

    private var large: some View {
        let points = points(measure), picked = touched.flatMap { t in points.first { Calendar.current.isDate($0.day, equalTo: t, toGranularity: unit) } }
        let mean = points.isEmpty ? nil : points.map(\.value).reduce(0, +) / Double(points.count)
        return VStack(alignment: .leading, spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 7) { Image(systemName: measure.icon).foregroundStyle(.secondary).accessibilityHidden(true); Text(measure.name) }.font(.headline)
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    Figure((picked?.value ?? mean).map(measure.text) ?? "–", font: .system(size: 40), unit: .title3)
                    Text(verbatim: picked.map { unit == .month ? $0.day.formatted(.inApp.month(.abbreviated).year()) : $0.day.formatted(.inApp.day().month(.abbreviated)) } ?? tr("on average")).font(.subheadline).foregroundStyle(.secondary)
                    Spacer(minLength: 0)
                    if picked == nil, span != .all, let mean, let before = average(measure, from: ago(length * 2 - 1), to: ago(length - 1)) { change(mean, before) }
                }
            }
            .lineLimit(1).minimumScaleFactor(0.7).accessibilityElement(children: .combine)
            chart(points, picked: picked)
        }
        .padding(16).cardSurface()
    }

    /// Against the same time before. Whether more is better depends on the value, so it has no color.
    private func change(_ now: Double, _ before: Double) -> some View {
        let part = before == 0 ? 0 : (now - before) / before * 100
        return HStack(spacing: 4) {
            Image(systemName: abs(part) < 0.5 ? "equal" : part > 0 ? "arrow.up" : "arrow.down").font(.caption.weight(.bold))
            Text(verbatim: "\(abs(part).digits(0)) %").monospacedDigit()
        }
        .font(.subheadline.weight(.semibold)).foregroundStyle(.secondary)
        .accessibilityLabel(Text("Compared to before") + Text(verbatim: ", \(part.digits(0)) %"))
    }

    /// Where the values go, in the color of how good they are. The dots are the single days, the line follows them calmly.
    private func chart(_ points: [Point], picked: Point?) -> some View {
        let low = points.map(\.value).min() ?? 0, high = points.map(\.value).max() ?? 1, room = max((high - low) * 0.25, 0.2), color = tones(measure.tone), end = Calendar.current.date(byAdding: .day, value: 1, to: today) ?? today
        let scale = measure == .recovery ? 0...104 : max(low - room, 0)...high + room, line = calm(points), last = picked ?? line.last
        let shades: [Gradient.Stop] = measure == .recovery && tones.isOn ? [.init(color: Tones.bad, location: 0.2), .init(color: Tones.medium, location: 0.48), .init(color: Tones.good, location: 0.72)] : [.init(color: color.opacity(0.55), location: 0), .init(color: color, location: 0.8)]
        func shade(_ v: Double) -> Color { measure == .recovery ? tones.recovery(v) : color }
        return Chart {
            ForEach(line) { p in
                AreaMark(x: .value("Day", p.day, unit: unit), yStart: .value("Value", scale.lowerBound), yEnd: .value("Value", p.value)).interpolationMethod(.monotone)
                    .foregroundStyle(LinearGradient(stops: shades.map { .init(color: $0.color.opacity(0.3 * $0.location), location: $0.location) }, startPoint: .bottom, endPoint: .top)).alignsMarkStylesWithPlotArea()
            }
            if points.count > 9 {
                ForEach(points) { p in PointMark(x: .value("Day", p.day, unit: unit), y: .value("Value", p.value)).symbolSize(16).foregroundStyle(shade(p.value).opacity(0.4)) }
            }
            ForEach(line) { p in
                LineMark(x: .value("Day", p.day, unit: unit), y: .value("Value", p.value)).interpolationMethod(.monotone).lineStyle(StrokeStyle(lineWidth: 3.5, lineCap: .round, lineJoin: .round))
                    .foregroundStyle(LinearGradient(stops: shades, startPoint: .bottom, endPoint: .top)).alignsMarkStylesWithPlotArea()
            }
            if let picked { RuleMark(x: .value("Day", picked.day, unit: unit)).foregroundStyle(Color.primary.opacity(0.18)).lineStyle(StrokeStyle(lineWidth: 1.5, lineCap: .round)) }
            if let last {
                PointMark(x: .value("Day", last.day, unit: unit), y: .value("Value", last.value)).symbol {
                    Circle().fill(shade(last.value)).frame(width: 15, height: 15).overlay { Circle().fill(.white).padding(4) }.shadow(color: shade(last.value).opacity(0.7), radius: 6)
                }
            }
        }
        .chartXScale(domain: (unit == .day ? ago(length - 1) : Calendar.current.dateInterval(of: unit, for: ago(length - 1))?.start ?? ago(length - 1))...end).chartYScale(domain: scale)
        .chartXAxis {
            switch span {
            case .week: AxisMarks(values: .stride(by: .day)) { _ in AxisValueLabel(format: .inApp.weekday(.narrow), centered: true) }
            case .month, .sixWeeks: AxisMarks(values: .stride(by: .day, count: span == .month ? 7 : 14)) { _ in AxisValueLabel(format: .inApp.day().month(.abbreviated)) }
            case .half: AxisMarks(values: .stride(by: .month)) { _ in AxisValueLabel(format: .inApp.month(.abbreviated)) }
            case .year: AxisMarks(values: .stride(by: .month, count: 2)) { _ in AxisValueLabel(format: .inApp.month(.abbreviated)) }
            case .all: AxisMarks(values: .automatic(desiredCount: 4)) { _ in AxisValueLabel(format: length > 700 ? .inApp.year() : length > 120 ? .inApp.month(.abbreviated) : .inApp.day().month(.abbreviated)) }
            }
        }
        .chartYAxis(.hidden).chartXSelection(value: $touched).keepsSwipes()
        .frame(height: 190).animation(.fade, value: measure).animation(.fade, value: span)
    }

    /// Each point as the average of the two before and after it, so that the line shows where things go. A few points stay as they are.
    private func calm(_ all: [Point]) -> [Point] {
        guard all.count > 9 else { return all }
        return all.indices.map { i in
            let near = all[max(0, i - 2)...min(all.count - 1, i + 2)]
            return Point(day: all[i].day, value: near.map(\.value).reduce(0, +) / Double(near.count))
        }
    }

    // MARK: The others

    /// At most eight averages, so that the small line shows where it goes and not every day.
    private static func calm(_ v: [Double]) -> [Double] {
        guard v.count > 8 else { return v }
        return (0..<8).map { i in let part = v[(i * v.count / 8)..<((i + 1) * v.count / 8)]; return part.reduce(0, +) / Double(part.count) }
    }

    private func row(_ m: Measure) -> some View {
        let points = points(m), mean = points.isEmpty ? nil : points.map(\.value).reduce(0, +) / Double(points.count)
        return Button { touched = nil; withAnimation(.fade) { measure = m } } label: {
            HStack(spacing: 12) {
                Image(systemName: m.icon).foregroundStyle(.secondary).frame(width: 24).accessibilityHidden(true)
                Text(m.name)
                Spacer(minLength: 8)
                WeekLine(values: Self.calm(points.map(\.value)), color: tones(m.tone), end: tones(m.tone)).frame(width: 64, height: 22).environment(\.layoutDirection, .leftToRight).accessibilityHidden(true)
                Text(verbatim: mean.map(m.text) ?? "–").fontWeight(.semibold).monospacedDigit().frame(width: 84, alignment: .trailing)
            }
            .lineLimit(1).minimumScaleFactor(0.7).contentShape(.rect).accessibilityElement(children: .combine)
        }
        .choiceRow()
    }

    /// The days that stand out, each opening its page.
    @ViewBuilder private var best: some View {
        let days = model.days.filter { $0.key >= ago(length - 1) }
        let all: [(LocalizedStringKey, Score, Measure)] = [("Best recovery", .recovery, .recovery), ("Longest sleep", .sleep, .sleep), ("Highest strain", .strain, .strain)]
        let found = all.compactMap { name, score, m in days.compactMap { d, r in m.value(r).map { (d, $0) } }.max { $0.1 < $1.1 }.map { (name: name, score: score, measure: m, day: $0.0, value: $0.1) } }
        if !found.isEmpty {
            SettingsSection("Highlights") {
                ForEach(found, id: \.measure) { f in
                    PageLink { ScorePage(score: f.score, day: f.day) } label: {
                        HStack(spacing: 8) {
                            Text(f.name)
                            Spacer(minLength: 6)
                            Text(verbatim: f.day.formatted(.inApp.day().month(.abbreviated))).font(.footnote).foregroundStyle(.secondary)
                            Text(verbatim: f.measure.text(f.value)).fontWeight(.semibold).monospacedDigit()
                        }
                        .lineLimit(1).minimumScaleFactor(0.75)
                    }
                }
            }
        }
    }
}
