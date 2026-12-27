import Engine
import SwiftUI
import Vault

extension Measure {
    /// By the key of the day, for calculations that go over days.
    @MainActor func all(_ model: Model) -> [Date: Double] { model.days.compactMapValues(value) }
}

// MARK: Comparing

struct ComparePage: View {
    @Environment(Model.self) private var model
    @Environment(\.tones) private var tones
    @AppStorage("compareOne") private var one = Measure.sleep
    @AppStorage("compareTwo") private var two = Measure.recovery
    @AppStorage("compareNext") private var isNext = false

    private struct Dot: Identifiable { let id: Date, x: Double, y: Double }
    private var dots: [Dot] {
        let a = one.all(model), b = two.all(model)
        return a.compactMap { d, x in b[isNext ? Calendar.current.date(byAdding: .day, value: 1, to: d) ?? d : d].map { Dot(id: d, x: x, y: $0) } }
    }

    var body: some View {
        let dots = dots, k = Kinship(dots.map { ($0.x, $0.y) })
        SettingsForm(Text("Compare"), mood: .dusk) {
            if one == two, !isNext { pickers; Note("Pick two different values.") }
            else if let k {
                VStack(spacing: 10) {
                    pickers
                    Card {
                        Text(verbatim: words(k)).font(.title3.weight(.semibold)).lineLimit(1).minimumScaleFactor(0.6)
                        Text("\(k.days) days").font(.footnote).foregroundStyle(Color.soft)
                        Thirds(dots: dots.map { ($0.x, $0.y) }, one: one, two: two).padding(.top, 8)
                    }
                    line(one, dots.map { .init(at: $0.id, value: $0.x) })
                    line(two, dots.map { .init(at: $0.id, value: $0.y) })
                }
                Note("Your days in three equal groups by the first value, and the average of the second in each. That two values go together doesn't say that one causes the other.")
            } else { pickers; Note("There are too few days with both values. At least ten are needed.") }
        }
    }

    private var pickers: some View {
        SettingsSection {
            RowPicker("First", selection: $one) { ForEach(Measure.allCases) { Text($0.name).tag($0) } }
            RowPicker("Second", selection: $two) { ForEach(Measure.allCases) { Text($0.name).tag($0) } }
            Toggle("Compare with the next day", isOn: $isNext).switchTint()
        }
    }

    /// The last five weeks of one value. Both stand below each other with the same days at the same places.
    @ViewBuilder private func line(_ m: Measure, _ all: [FlowChart.Point]) -> some View {
        let shown = Array(all.sorted { $0.at < $1.at }.suffix(35))
        if shown.count > 1 {
            Tile(Text(m.name), m.icon, detail: "\(shown[0].at.formatted(.inApp.day().month(.abbreviated))) – \(shown[shown.count - 1].at.formatted(.inApp.day().month(.abbreviated)))") {
                Headline(value: m.text(shown.map(\.value).reduce(0, +) / Double(shown.count)), caption: tr("on average"), isWide: true, font: .title2)
                FlowChart(points: shown.calm(1), color: tones(m.tone), height: 70, margin: 14)
            }
        }
    }

    private func words(_ k: Kinship) -> String {
        switch k.strength {
        case .none: tr("No clear connection")
        case .slight: k.r > 0 ? tr("They rise together a little") : tr("One falls a little as the other rises")
        case .clear: k.r > 0 ? tr("They clearly rise together") : tr("One clearly falls as the other rises")
        }
    }
}

// MARK: Goals

extension Wishes.Goal.Kind {
    var name: LocalizedStringKey { switch self { case .sleep: "Sleep"; case .steps: "Steps"; case .energy: "Energy"; case .workouts: "Workouts a week"; case .water: "Water"; case .protein: "Protein"; case .weight: "Weight" } }
    var icon: String { switch self { case .sleep: "moon.fill"; case .steps: "figure.walk"; case .energy: "flame.fill"; case .workouts: "figure.run"; case .water: "drop.fill"; case .protein: "fork.knife"; case .weight: "scalemass.fill" } }
    var tone: Tone { switch self { case .sleep: .sleep; case .steps: .steps; case .energy, .workouts: .strain; case .water: .health; case .protein: .stress; case .weight: .plain } }
    func text(_ v: Double) -> String {
        switch self {
        case .sleep: (v * 60).hoursAndMinutes; case .steps, .workouts: v.digits(0); case .energy: "\(v.digits(0)) kcal"; case .water: "\((v / 1_000).digits(2)) l"; case .protein: "\(v.digits(0)) g"; case .weight: Mass.text(v)
        }
    }
}

extension Model {
    func reached(_ kind: Wishes.Goal.Kind, on day: Date) -> Double? {
        let r = days[day]
        switch kind {
        case .sleep: return r?.daily.totalSleepMin.map { $0 / 60 }
        case .steps: return r?.daily.steps.map(Double.init)
        case .energy: return r?.daily.activeKcalEst
        case .workouts:
            guard let week = Calendar.current.dateInterval(of: .weekOfYear, for: day) else { return nil }
            return Double(days.filter { week.start <= $0.key && $0.key < week.end }.keys.reduce(0) { $0 + workouts(on: $1).count })
        case .water: return Double(water(on: day))
        case .protein: return nil
        case .weight: return entries.lazy.compactMap { if case .weight(let kg, _) = $0.content { kg } else { nil } }.first
        }
    }
}

struct GoalsPage: View {
    @Environment(Model.self) private var model
    @Environment(\.tones) private var tones

    var body: some View {
        let today = Calendar.current.startOfDay(for: .now), goals = model.wishes.goals.filter { $0.kind != .protein }, open = Wishes.Goal.Kind.offered.filter { k in !goals.contains { $0.kind == k } }
        SettingsForm(Text("Goals"), mood: .sage) {
            if !goals.isEmpty {
                SettingsSection {
                    ForEach(goals) { g in
                        let now = model.reached(g.kind, on: today)
                        VStack(alignment: .leading, spacing: 10) {
                            HStack(spacing: 10) {
                                Image(systemName: g.kind.icon).foregroundStyle(Color.soft).frame(width: 24).accessibilityHidden(true)
                                Text(g.kind.name)
                                Spacer(minLength: 6)
                                Text(verbatim: now.map(g.kind.text) ?? "–").fontWeight(.semibold).monospacedDigit()
                            }
                            // A weight is reached from either side, so a bar would say nothing.
                            if g.kind != .weight { ProgressView(value: min((now ?? 0) / g.target, 1)).tint(tones(g.kind.tone)) }
                            HStack(spacing: 10) {
                                Text("Goal: \(g.kind.text(g.target))").font(.footnote).foregroundStyle(Color.soft).monospacedDigit()
                                Spacer(minLength: 0)
                                Stepper(value: Binding { g.target } set: { v in change { w in if let i = w.goals.firstIndex(where: { $0.kind == g.kind }) { w.goals[i].target = v } } }, in: g.kind.range, step: g.kind.step) { Text(g.kind.name) }.labelsHidden()
                                Button { change { $0.goals.removeAll { $0.kind == g.kind } } } label: { Image(systemName: "trash") }.buttonStyle(.borderless).foregroundStyle(Color.soft).accessibilityLabel("Delete")
                            }
                        }
                        .lineLimit(1).minimumScaleFactor(0.75).padding(.vertical, 3)
                    }
                }
            }
            if !open.isEmpty {
                SettingsSection("Add a goal") {
                    ForEach(open, id: \.self) { k in Button { change { $0.goals.append(.init(k, k == .weight ? (model.person.weightKg * 2).rounded() / 2 : k.usual)) } } label: { HStack(spacing: 12) { Image(systemName: k.icon).foregroundStyle(Color.soft).frame(width: 26); Text(k.name) } }.choiceRow() }
                }
            }
        }
    }
    private func change(_ what: (inout Wishes) -> Void) { var w = model.wishes; what(&w); Task { await model.set(w) } }
}

// MARK: The week

/// What the second value is on average when the first is low, in the middle or high.
private struct Thirds: View {
    let dots: [(Double, Double)], one: Measure, two: Measure
    @Environment(\.tones) private var tones
    var body: some View {
        let sorted = dots.sorted { $0.0 < $1.0 }, n = sorted.count, a = n / 3, b = n * 2 / 3
        let means = [sorted[..<a], sorted[a..<b], sorted[b...]].map { p in p.reduce(0) { $0 + $1.1 } / Double(max(p.count, 1)) }
        let low = one.text(sorted[a].0), high = one.text(sorted[b].0), names = ["< \(low)", "\(low) – \(high)", "> \(high)"], top = means.max() ?? 1, floor = two.floats ? (means.min() ?? 0) * 0.8 : 0
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .bottom, spacing: 10) {
                ForEach(0..<3, id: \.self) { i in
                    VStack(spacing: 7) {
                        Text(verbatim: two.text(means[i])).font(.headline).monospacedDigit()
                        RoundedRectangle(cornerRadius: 10).fill(tones(two.tone).opacity(0.45 + 0.275 * Double(i))).frame(height: max(8, 84 * (means[i] - floor) / max(top - floor, 0.01)))
                        Text(verbatim: names[i]).font(.caption).foregroundStyle(Color.soft).monospacedDigit().environment(\.layoutDirection, .leftToRight)
                    }
                    .lineLimit(1).minimumScaleFactor(0.55).frame(maxWidth: .infinity).accessibilityElement(children: .combine)
                }
            }
            HStack(spacing: 6) { Image(systemName: two.icon); Text(two.name); Spacer(minLength: 8); Image(systemName: one.icon); Text(one.name) }.font(.caption.weight(.medium)).foregroundStyle(Color.soft).lineLimit(1).accessibilityHidden(true)
        }
    }
}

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
        SettingsForm(Text("Report"), mood: .dusk) {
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
                    VStack(spacing: 7) { s.ring(ScoreTrio.mean(s, records), tones: tones, size: 88); Text(s.name).font(.subheadline.weight(.semibold)) }.lineLimit(1).minimumScaleFactor(0.7).frame(maxWidth: .infinity)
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
            if points.count > 2 { FlowChart(points: points, color: tones(measure.tone), height: 50, margin: 14) }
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
                if let c = l.change, let now = l.now { Text(verbatim: text(now) == text(now - c) ? "=" : (c > 0 ? "+" : "−") + text(abs(c))).font(.footnote).foregroundStyle(Color.soft) }
                Text(verbatim: l.now.map(text) ?? "–").fontWeight(.semibold).frame(minWidth: 84, alignment: .trailing)
            }
            .lineLimit(1).minimumScaleFactor(0.75).monospacedDigit().accessibilityElement(children: .combine)
            if isPrinted { Divider() }
        }
    }
}
