import Charts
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
            SettingsSection {
                RowPicker("First", selection: $one) { ForEach(Measure.allCases) { Text($0.name).tag($0) } }
                RowPicker("Second", selection: $two) { ForEach(Measure.allCases) { Text($0.name).tag($0) } }
                Toggle("Second from the next day", isOn: $isNext).switchTint()
            }
            if one == two, !isNext { Note("Pick two different values.") }
            else if let k {
                Card {
                    Text(verbatim: words(k)).font(.title3.weight(.semibold)).lineLimit(1).minimumScaleFactor(0.6)
                    Text("\(k.days) days").font(.footnote).foregroundStyle(.secondary)
                    Chart(dots) { PointMark(x: .value("First", $0.x), y: .value("Second", $0.y)).foregroundStyle(tones(two.tone).opacity(0.65)).symbolSize(36) }
                        .chartXScale(domain: .automatic(includesZero: false)).chartYScale(domain: .automatic(includesZero: false))
                        .chartXAxisLabel { Text(one.name) }.chartYAxisLabel { Text(two.name) }.frame(height: 260).padding(.top, 6)
                }
                Note("Each dot is a day. That two values go together doesn't say that one causes the other.")
            } else { Note("There are too few days with both values. At least ten are needed.") }
        }
    }

    private func words(_ k: Kinship) -> String {
        switch k.strength {
        case .none: tr("No connection to see")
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
                                Image(systemName: g.kind.icon).foregroundStyle(.secondary).frame(width: 24).accessibilityHidden(true)
                                Text(g.kind.name)
                                Spacer(minLength: 6)
                                Text(verbatim: now.map(g.kind.text) ?? "–").fontWeight(.semibold).monospacedDigit()
                            }
                            // A weight is reached from either side, so a bar would say nothing.
                            if g.kind != .weight { ProgressView(value: min((now ?? 0) / g.target, 1)).tint(tones(g.kind.tone)) }
                            HStack(spacing: 10) {
                                Text("Goal: \(g.kind.text(g.target))").font(.footnote).foregroundStyle(.secondary).monospacedDigit()
                                Spacer(minLength: 0)
                                Stepper(value: Binding { g.target } set: { v in change { w in if let i = w.goals.firstIndex(where: { $0.kind == g.kind }) { w.goals[i].target = v } } }, in: g.kind.range, step: g.kind.step) { Text(g.kind.name) }.labelsHidden()
                                Button { change { $0.goals.removeAll { $0.kind == g.kind } } } label: { Image(systemName: "trash") }.buttonStyle(.borderless).foregroundStyle(.secondary).accessibilityLabel("Delete")
                            }
                        }
                        .lineLimit(1).minimumScaleFactor(0.75).padding(.vertical, 3)
                    }
                }
            }
            if !open.isEmpty {
                SettingsSection("Add a goal") {
                    ForEach(open, id: \.self) { k in Button { change { $0.goals.append(.init(k, k == .weight ? (model.person.weightKg * 2).rounded() / 2 : k.usual)) } } label: { HStack(spacing: 12) { Image(systemName: k.icon).foregroundStyle(.secondary).frame(width: 26); Text(k.name) } }.choiceRow() }
                }
            }
        }
    }
    private func change(_ what: (inout Wishes) -> Void) { var w = model.wishes; what(&w); Task { await model.set(w) } }
}

// MARK: The week

struct WeekPage: View {
    @Environment(Model.self) private var model
    @State private var back = 0
    @State private var pdf: URL?

    private var end: Date { Calendar.current.date(byAdding: .day, value: -7 * back, to: Calendar.current.startOfDay(for: .now)) ?? .now }
    private var report: WeekReport {
        let all = Dictionary(model.days.values.map { ($0.day, $0) }, uniquingKeysWith: { $1 })
        let counts = Dictionary(model.days.keys.map { (Model.key($0), model.workouts(on: $0).count) }, uniquingKeysWith: { $1 })
        return WeekReport(all, workouts: { counts[$0] ?? 0 }, ending: Model.key(end))
    }

    var body: some View {
        let r = report
        SettingsForm(Text("Weekly report"), mood: .dusk) {
            HStack {
                step("chevron.backward", "Earlier week") { back += 1 }.disabled(back > 51)
                Spacer(minLength: 0)
                Text(verbatim: Self.span(end)).font(.headline).monospacedDigit().lineLimit(1).minimumScaleFactor(0.7)
                Spacer(minLength: 0)
                step("chevron.forward", "Later week") { back -= 1 }.disabled(back == 0)
            }
            SettingsSection { WeekLines(report: r) } footer: { Text("Averages of seven days, and how they changed from the seven days before.") }
            if let pdf { SettingsSection { ShareLink(item: pdf) { Text("Share as PDF") } } }
        }
        .task(id: back) { pdf = Self.print(r, end) }
    }

    private func step(_ icon: String, _ name: LocalizedStringKey, _ go: @escaping () -> Void) -> some View { Button(action: go) { Image(systemName: icon).fontWeight(.semibold).frame(width: 44, height: 44).contentShape(.circle) }.buttonStyle(.plain).glass(in: .circle, interactive: true).accessibilityLabel(name) }

    private static func span(_ end: Date) -> String { "\((Calendar.current.date(byAdding: .day, value: -6, to: end) ?? end).formatted(.inApp.day().month(.abbreviated))) – \(end.formatted(.inApp.day().month(.abbreviated).year()))" }

    /// One A4 page.
    private static func print(_ r: WeekReport, _ end: Date) -> URL? {
        let page = VStack(alignment: .leading, spacing: 26) {
            VStack(alignment: .leading, spacing: 4) { Text("Weekly report").font(.system(size: 30, weight: .bold)); Text(verbatim: span(end)).font(.title3).foregroundStyle(.secondary) }
            VStack(spacing: 14) { WeekLines(report: r, isPrinted: true) }
            Spacer(minLength: 0)
            Text("Made with Pulse. These are estimates and not medical results.").font(.footnote).foregroundStyle(.secondary)
        }
        .padding(48).frame(width: 595, height: 842, alignment: .topLeading).background(.white).environment(\.colorScheme, .light)
        .environment(\.locale, AppLanguage.current.locale).environment(\.layoutDirection, AppLanguage.current.layoutDirection)
        let url = FileManager.default.temporaryDirectory.appending(path: "Pulse \(Model.key(end)).pdf")
        var isDone = false
        ImageRenderer(content: page).render { size, draw in
            var box = CGRect(origin: .zero, size: size)
            guard let c = CGContext(url as CFURL, mediaBox: &box, nil) else { return }
            c.beginPDFPage(nil); draw(c); c.endPDFPage(); c.closePDF(); isDone = true
        }
        return isDone ? url : nil
    }
}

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
                if let c = l.change, let now = l.now { Text(verbatim: text(now) == text(now - c) ? "=" : (c > 0 ? "+" : "−") + text(abs(c))).font(.footnote).foregroundStyle(.secondary) }
                Text(verbatim: l.now.map(text) ?? "–").fontWeight(.semibold).frame(minWidth: 84, alignment: .trailing)
            }
            .lineLimit(1).minimumScaleFactor(0.75).monospacedDigit().accessibilityElement(children: .combine)
            if isPrinted { Divider() }
        }
    }
}
