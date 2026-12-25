import Charts
import Engine
import SwiftUI
import Vault

/// Weight in what the person's region uses. It is always kept in kilograms.
enum Mass {
    static var isImperial: Bool { Units.isImperial(Units.body) }
    static var unit: String { isImperial ? "lb" : "kg" }
    static func shown(_ kg: Double) -> Double { isImperial ? kg * 2.20462 : kg }
    static func kept(_ v: Double) -> Double { isImperial ? v / 2.20462 : v }
    static func text(_ kg: Double, _ digits: Int = 1) -> String { "\(shown(kg).digits(digits)) \(unit)" }
    /// Whole weights without a decimal.
    static func short(_ kg: Double) -> String { let v = (shown(kg) * 10).rounded() / 10; return text(kg, v == v.rounded() ? 0 : 1) }
}

extension Entry { var date: Date { Date(timeIntervalSince1970: Double(at)) } }

/// Entered values over time.
struct EntryLine: View {
    let title: LocalizedStringKey?, points: [(Date, Double)]
    var tone = Tone.plain
    let text: (Double) -> String
    @Environment(\.tones) private var tones
    @State private var touched: Date?

    var body: some View {
        let all = points.sorted { $0.0 < $1.0 }
        if all.count > 1, let first = all.first?.0, let last = all.last?.0 {
            let low = all.map(\.1).min() ?? 0, high = all.map(\.1).max() ?? 1, room = max((high - low) * 0.25, 0.2)
            let picked = touched.flatMap { t in all.min { abs($0.0.timeIntervalSince(t)) < abs($1.0.timeIntervalSince(t)) } } ?? all[all.count - 1]
            Part(title) {
                Card {
                    Headline(value: text(picked.1), caption: picked.0.formatted(.inApp.day().month(.abbreviated).year()), isWide: true)
                    Chart(all, id: \.0) { p in
                        LineMark(x: .value("Day", p.0), y: .value("Value", p.1)).interpolationMethod(.monotone).lineStyle(StrokeStyle(lineWidth: 2, lineCap: .round))
                        PointMark(x: .value("Day", p.0), y: .value("Value", p.1)).symbolSize(p.0 == picked.0 ? 60 : 14)
                    }
                    .foregroundStyle(tones(tone)).chartXScale(domain: first...last).chartYScale(domain: low - room...high + room)
                    .chartXAxis { AxisMarks(values: .automatic(desiredCount: 4)) { _ in AxisValueLabel(format: .inApp.day().month(.abbreviated)) } }
                    .chartYAxis { AxisMarks(values: .automatic(desiredCount: 3)) { _ in AxisGridLine().foregroundStyle(Color.primary.opacity(0.07)); AxisValueLabel() } }
                    .chartXSelection(value: $touched).frame(height: 130).padding(.top, 4)
                }
            }
        }
    }
}

struct RemoveButton: View {
    let id: UUID
    @Environment(Model.self) private var model
    @Environment(\.dismiss) private var dismiss
    var body: some View { SettingsSection { Button("Delete", role: .destructive) { Task { await model.remove([id]); dismiss() } } } }
}

/// A line of a list that can be deleted again.
struct EntryRow: View {
    let id: UUID, name: Text, detail: String
    @Environment(Model.self) private var model
    var body: some View {
        HStack(spacing: 10) {
            name
            Spacer(minLength: 6)
            Text(verbatim: detail).foregroundStyle(.secondary).monospacedDigit()
            Button { Task { await model.remove([id]) } } label: { Image(systemName: "trash") }.buttonStyle(.borderless).foregroundStyle(.secondary).accessibilityLabel("Delete")
        }
        .lineLimit(1).minimumScaleFactor(0.75)
    }
}

/// A row to type a number into.
struct NumberRow: View {
    let name: LocalizedStringKey, unit: String
    @Binding var value: Double?
    var body: some View {
        HStack(spacing: 8) {
            Text(name)
            TextField(name, value: $value, format: .number, prompt: Text(verbatim: "–")).keyboardType(.decimalPad).multilineTextAlignment(.trailing)
            if !unit.isEmpty { Text(verbatim: unit).foregroundStyle(.secondary) }
        }
        .lineLimit(1)
    }
}

// MARK: Weight

struct WeightPage: View {
    @Environment(Model.self) private var model
    @State private var weight: Double?
    @State private var fat: Double?
    @State private var at = Date.now

    var body: some View {
        let all = model.entries.compactMap { e -> (id: UUID, at: Date, kg: Double, fat: Double?)? in if case .weight(let kg, let fat) = e.content { (e.id, e.date, kg, fat) } else { nil } }
        SettingsForm(Text("Weight"), mood: .sand) {
            SettingsSection {
                NumberRow(name: "Weight", unit: Mass.unit, value: $weight)
                NumberRow(name: "Body fat", unit: "%", value: $fat)
                DatePicker("Time", selection: $at, in: ...Date.now)
                Button("Add") {
                    guard let weight else { return }
                    let kg = Mass.kept(weight), isNewest = all.allSatisfy { $0.at < at }
                    Task {
                        await model.put(.weight(kg: kg, fat: fat), at: at)
                        // The calculations use the weight of the profile.
                        if isNewest, !model.showsSample { var p = model.person; p.weightKg = kg; await model.set(p) }
                        self.weight = nil; fat = nil; at = .now
                    }
                }
                .disabled(!(weight.map { (25...350).contains(Mass.kept($0)) } ?? false) || !(fat.map { (2...70).contains($0) } ?? true))
            }
            EntryLine(title: "Weight", points: all.map { ($0.at, Mass.shown($0.kg)) }, tone: .strain) { "\($0.digits(1)) \(Mass.unit)" }
            EntryLine(title: "Body fat", points: all.compactMap { e in e.fat.map { (e.at, $0) } }, tone: .stress) { "\($0.digits(1)) %" }
            if !all.isEmpty { SettingsSection("Entries") { ForEach(all.prefix(20), id: \.id) { e in EntryRow(id: e.id, name: Text(verbatim: Mass.text(e.kg)), detail: e.at.formatted(.inApp.day().month(.abbreviated))) } } }
        }
    }
}

// MARK: Drinks

extension Model {
    func water(on day: Date) -> Int { sum(day) { if case .water(let ml) = $0 { Double(ml) } else { nil } }.map(Int.init) ?? 0 }
    private func sum(_ day: Date, _ v: (Entry.Content) -> Double?) -> Double? {
        let all = entries.filter { Calendar.current.isDate($0.date, inSameDayAs: day) }.compactMap { $0.content.flatMap(v) }
        return all.isEmpty ? nil : all.reduce(0, +)
    }
    /// How much caffeine is still in the body.
    func caffeine(at: Date) -> Double { Caffeine.left(entries.filter { $0.at > Int(at.timeIntervalSince1970) - 172_800 }.compactMap { e in if case .caffeine(let mg) = e.content { (at: e.at, mg: Double(mg)) } else { nil } }, at: Int(at.timeIntervalSince1970)) }
}

struct DrinksPage: View {
    @Environment(Model.self) private var model
    @Environment(\.tones) private var tones

    var body: some View {
        let today = model.entries.filter { Calendar.current.isDateInToday($0.date) }, water = model.water(on: .now)
        SettingsForm(Text("Drinks"), mood: .sand) {
            SettingsSection {
                LabeledContent("Water") { Text(verbatim: "\((Double(water) / 1_000).digits(2)) l").monospacedDigit() }
                HStack(spacing: 10) { ForEach([150, 250, 500], id: \.self) { ml in quick("\(ml) ml") { .water(ml: Double(ml)) } } }
            }
            SettingsSection {
                LabeledContent("Caffeine in your body") { Text(verbatim: "\(model.caffeine(at: .now).digits(0)) mg").monospacedDigit() }
                HStack(spacing: 10) { quick(tr("Espresso")) { .caffeine(mg: 65) }; quick(tr("Coffee")) { .caffeine(mg: 95) }; quick(tr("Tea")) { .caffeine(mg: 45) } }
                Chart(0..<25, id: \.self) { h in
                    let t = Calendar.current.startOfDay(for: .now).addingTimeInterval(Double(h) * 3_600)
                    AreaMark(x: .value("Time", t), y: .value("mg", model.caffeine(at: t))).foregroundStyle(tones(.stress).opacity(0.35)).interpolationMethod(.monotone)
                    LineMark(x: .value("Time", t), y: .value("mg", model.caffeine(at: t))).foregroundStyle(tones(.stress)).interpolationMethod(.monotone)
                }
                .chartXAxis { AxisMarks(values: .stride(by: .hour, count: 6)) { _ in AxisValueLabel(format: .inApp.hour()) } }.chartYAxis(.hidden).frame(height: 90)
            } footer: { Text("Half of it is gone after about five hours. That differs a lot between people.") }
            let rows = today.compactMap { e -> (UUID, String, String)? in
                switch e.content {
                case .water(let ml): (e.id, tr("Water"), "\(ml.digits(0)) ml"); case .caffeine(let mg): (e.id, tr("Caffeine"), "\(mg.digits(0)) mg"); default: nil
                }
            }
            if !rows.isEmpty { SettingsSection("Today") { ForEach(rows, id: \.0) { EntryRow(id: $0.0, name: Text(verbatim: $0.1), detail: $0.2) } } }
        }
    }

    private func quick(_ name: String, _ what: @escaping () -> Entry.Content) -> some View {
        Button { Task { await model.put(what()) } } label: { Text(verbatim: name).font(.subheadline.weight(.semibold)).lineLimit(1).minimumScaleFactor(0.6).frame(maxWidth: .infinity).frame(height: 38).background(Color.primary.opacity(0.08), in: .capsule) }.buttonStyle(CardPress())
    }
}

// MARK: Journal

enum Habits {
    static let all: [(id: String, icon: String)] = [("alcohol", "wineglass"), ("lateMeal", "fork.knife"), ("lateCaffeine", "cup.and.saucer"), ("stress", "bolt"), ("screen", "iphone"), ("reading", "book"), ("stretching", "figure.flexibility"), ("meditation", "leaf"), ("magnesium", "pills"), ("sauna", "flame"), ("coldShower", "snowflake"), ("travel", "airplane"), ("ill", "thermometer.medium"), ("ownBed", "bed.double")]
    static func icon(_ id: String) -> String { all.first { $0.id == id }?.icon ?? "circle.dashed" }
    static func name(_ id: String) -> String {
        switch id {
        case "alcohol": tr("Alcohol"); case "lateMeal": tr("Late meal"); case "lateCaffeine": tr("Late caffeine"); case "stress": tr("Stressful day"); case "screen": tr("Screen in bed"); case "reading": tr("Reading in bed"); case "stretching": tr("Stretching")
        case "meditation": tr("Meditation"); case "magnesium": tr("Magnesium"); case "sauna": tr("Sauna"); case "coldShower": tr("Cold shower"); case "travel": tr("Travel"); case "ill": tr("Feeling ill"); case "ownBed": tr("Slept in own bed")
        default: id
        }
    }
}

struct JournalPage: View {
    @Environment(Model.self) private var model
    @State private var day = Calendar.current.startOfDay(for: .now)
    @State private var note = ""

    private var here: [Entry] { model.entries.filter { Calendar.current.isDate($0.date, inSameDayAs: day) } }
    private var mood: Int? { here.lazy.compactMap { if case .mood(let m) = $0.content { m } else { nil } }.first }
    private func answer(_ habit: String) -> Bool? { here.lazy.compactMap { if case .habit(habit, let yes) = $0.content { yes } else { nil } }.first }
    /// Entries for an earlier day lie in its evening.
    private var time: Date { Calendar.current.isDateInToday(day) ? .now : day.addingTimeInterval(21 * 3_600) }

    var body: some View {
        SettingsForm(Text("Journal"), mood: .dusk) {
            SettingsSection {
                DatePicker("Day", selection: $day, in: ...Date.now, displayedComponents: .date)
                HStack(spacing: 0) {
                    ForEach(1...5, id: \.self) { m in
                        Button { replace(.mood(m)) { if case .mood = $0 { true } else { false } } } label: {
                            Circle().fill(Color.primary.opacity(mood == m ? 0.85 : 0.1)).frame(width: 40, height: 40)
                                .overlay { Text(verbatim: "\(m)").font(.headline).foregroundStyle(mood == m ? AnyShapeStyle(.background) : AnyShapeStyle(.primary)) }.frame(maxWidth: .infinity)
                        }
                        .buttonStyle(CardPress()).accessibilityLabel("Mood \(m) of 5").accessibilityAddTraits(mood == m ? .isSelected : [])
                    }
                }
            } footer: { Text("How you feel, from 1 for bad to 5 for very good.") }
            SettingsSection {
                ForEach(model.wishes.habits, id: \.self) { h in
                    HStack(spacing: 12) {
                        Image(systemName: Habits.icon(h)).foregroundStyle(.secondary).frame(width: 26).accessibilityHidden(true)
                        Text(verbatim: Habits.name(h)).lineLimit(1).minimumScaleFactor(0.7)
                        Spacer(minLength: 4)
                        Picker(Habits.name(h), selection: Binding { answer(h) } set: { v in replace(v.map { .habit(h, $0) }) { if case .habit(h, _) = $0 { true } else { false } } }) { Text("No").tag(Bool?.some(false)); Text("Yes").tag(Bool?.some(true)) }.pickerStyle(.segmented).labelsHidden().frame(width: 118)
                    }
                }
                PageLink { HabitChoice() } label: { Text("Choose questions") }
                PageLink { TrialPage() } label: { Text("Try out a habit") }
            }
            let influences = model.influences()
            if !influences.isEmpty {
                SettingsSection {
                    ForEach(influences) { i in
                        PageLink { HabitPage(habit: i.habit) } label: { LabeledContent { Text(verbatim: (i.points > 0 ? "+" : "−") + abs(i.points).digits(0) + " %").fontWeight(i.isClear ? .semibold : .regular).monospacedDigit() } label: { Text(verbatim: Habits.name(i.habit)) }.opacity(i.isClear ? 1 : 0.55).lineLimit(1) }
                    }
                } header: { Text("What affects your recovery") } footer: { Text("The recovery of the next morning, with and without. Faint ones may be chance. It shows what goes together, not what causes it.") }
            }
            SettingsSection {
                TextField("Note", text: $note, axis: .vertical).lineLimit(1...6)
                Button("Save the note") { let n = note.trimmingCharacters(in: .whitespacesAndNewlines); note = ""; Task { await model.put(.note(n), at: time) } }.disabled(note.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                ForEach(here.compactMap { e -> (UUID, String, String)? in if case .note(let n) = e.content { (e.id, n, e.at.clockTime) } else { nil } }, id: \.0) { EntryRow(id: $0.0, name: Text(verbatim: $0.1), detail: $0.2) }
            }
        }
        .haptic(.selection, trigger: mood)
    }

    /// One answer a day, so a new one takes the place of the old.
    private func replace(_ c: Entry.Content?, _ isSame: (Entry.Content) -> Bool) {
        let old = Set(here.filter { $0.content.map(isSame) ?? false }.map(\.id)), at = time
        Task { if !old.isEmpty { await model.remove(old) }; if let c { await model.put(c, at: at) } }
    }
}

private struct HabitChoice: View {
    @Environment(Model.self) private var model
    @State private var own = ""

    var body: some View {
        let picked = model.wishes.habits
        SettingsForm(Text("Questions"), mood: .dusk) {
            SettingsSection {
                ForEach(Habits.all.map(\.id) + picked.filter { h in !Habits.all.contains { $0.id == h } }, id: \.self) { h in
                    ChoiceRow(isPicked: picked.contains(h)) { change { if picked.contains(h) { $0.habits.removeAll { $0 == h } } else { $0.habits.append(h) } } } label: { HStack(spacing: 12) { Image(systemName: Habits.icon(h)).foregroundStyle(.secondary).frame(width: 26); Text(verbatim: Habits.name(h)) }.lineLimit(1) }
                }
            }
            SettingsSection {
                TextField("Your own", text: $own)
                Button("Add") { let n = own.trimmingCharacters(in: .whitespaces); own = ""; change { if !$0.habits.contains(n) { $0.habits.append(n) } } }.disabled(own.trimmingCharacters(in: .whitespaces).isEmpty)
            }
        }
    }
    private func change(_ what: (inout Wishes) -> Void) { var w = model.wishes; what(&w); Task { await model.set(w) } }
}

// MARK: Cycle

struct CyclePage: View {
    @Environment(Model.self) private var model
    @State private var day = Calendar.current.startOfDay(for: .now)
    private static let signs = ["cramps", "headache", "tired", "bloated", "tender", "moody"]
    private static func name(_ s: String) -> LocalizedStringKey { switch s { case "cramps": "Cramps"; case "headache": "Headache"; case "tired": "Tired"; case "bloated": "Bloated"; case "tender": "Tender breasts"; default: "Mood swings" } }

    private var here: [Entry] { model.entries.filter { Calendar.current.isDate($0.date, inSameDayAs: day) } }
    private var flow: Int { here.lazy.compactMap { if case .bleeding(let f) = $0.content { f } else { nil } }.first ?? 0 }
    private var cycle: Cycle? { Cycle(bleeding: model.entries.compactMap { e in if case .bleeding = e.content { Model.key(e.date) } else { nil } }) }
    private static func number(_ d: Date) -> Int { Vault.day(key: Model.key(d)) ?? 0 }

    var body: some View {
        let c = cycle, today = Self.number(.now)
        let warmth = Dictionary(model.days.values.compactMap { r in r.isRunning() ? nil : r.daily.skinTempC.flatMap { t in Vault.day(key: r.day).map { ($0, t) } } }, uniquingKeysWith: { $1 })
        let next = CycleWarmth.next(warmth, cycle: c, today: today), rise = CycleWarmth.rises(warmth).last.flatMap { r in today - r < 20 ? r : nil }
        SettingsForm(Text("Cycle"), mood: .clay) {
            if let c, let n = c.day(today) {
                VStack(alignment: .leading, spacing: 4) {
                    Figure(tr("Day \(n)"), font: .system(size: 44), unit: .title)
                    Text(phase(c.phase(today))).font(.subheadline.weight(.medium)).foregroundStyle(Color.primary.opacity(0.7))
                }
                .padding(.horizontal, 6).padding(.bottom, -8)
                SettingsSection {
                    let days = (next?.day ?? c.next) - today
                    LabeledContent("Next period") { Text(verbatim: Calendar.current.date(byAdding: .day, value: days, to: .now)?.formatted(.inApp.day().month(.wide)) ?? "–") }
                    if let rise { LabeledContent("Skin warmer since") { Text(verbatim: Calendar.current.date(byAdding: .day, value: rise - today, to: .now)?.formatted(.inApp.day().month(.wide)) ?? "–") } }
                    LabeledContent("Usual length") { Text("\(c.length) days") }
                    LabeledContent("Usual period") { Text("\(c.period) days") }
                } footer: { Text(next?.fromWarmth == true ? "After ovulation the skin gets a little warmer at night. The next period usually comes two weeks later. Don't use it for birth control." : "Calculated from your last periods. Don't use it for birth control.") }
            }
            SettingsSection {
                DatePicker("Day", selection: $day, in: ...Date.now, displayedComponents: .date)
                RowPicker("Bleeding", selection: Binding { flow } set: { set($0) }) { Text("None").tag(0); Text("Light flow").tag(1); Text("Medium flow").tag(2); Text("Heavy flow").tag(3) }
            }
            SettingsSection("Signs") {
                ForEach(Self.signs, id: \.self) { s in
                    let old = here.first { $0.content == .sign(s) }
                    ChoiceRow(isPicked: old != nil) { Task { if let old { await model.remove([old.id]) } else { await model.put(.sign(s), at: day.addingTimeInterval(43_200)) } } } label: { Text(Self.name(s)) }
                }
            }
        }
    }

    private func set(_ f: Int) {
        let old = Set(here.filter { if case .bleeding = $0.content { true } else { false } }.map(\.id)), at = day.addingTimeInterval(43_200)
        Task { if !old.isEmpty { await model.remove(old) }; if f > 0 { await model.put(.bleeding(f), at: at) } }
    }
    private func phase(_ p: Cycle.Phase?) -> LocalizedStringKey { switch p { case .period: "Period"; case .before: "Before ovulation"; case .fertile: "Fertile days"; case .after: "After ovulation"; case nil: "" } }
}

// MARK: Blood tests

enum Blood {
    static let all: [(id: String, unit: String)] = [("ferritin", "µg/L"), ("hemoglobin", "g/dL"), ("vitaminD", "ng/mL"), ("b12", "pg/mL"), ("folate", "ng/mL"), ("cholesterol", "mg/dL"), ("ldl", "mg/dL"), ("hdl", "mg/dL"), ("triglycerides", "mg/dL"), ("glucose", "mg/dL"), ("hba1c", "%"), ("crp", "mg/L"), ("tsh", "mU/L"), ("creatinine", "mg/dL"), ("alt", "U/L"), ("testosterone", "ng/dL"), ("magnesium", "mmol/L"), ("iron", "µg/dL")]
    static func name(_ id: String) -> String {
        switch id {
        case "ferritin": tr("Ferritin"); case "hemoglobin": tr("Hemoglobin"); case "vitaminD": tr("Vitamin D"); case "b12": tr("Vitamin B12"); case "folate": tr("Folate"); case "cholesterol": tr("Cholesterol"); case "ldl": "LDL"; case "hdl": "HDL"
        case "triglycerides": tr("Triglycerides"); case "glucose": tr("Glucose"); case "hba1c": "HbA1c"; case "crp": "CRP"; case "tsh": "TSH"; case "creatinine": tr("Creatinine"); case "alt": "ALT (GPT)"; case "testosterone": tr("Testosterone"); case "magnesium": tr("Magnesium"); case "iron": tr("Iron"); default: id
        }
    }
}

struct BloodPage: View {
    @Environment(Model.self) private var model
    @State private var isAdding = false

    var body: some View {
        let all = model.entries.compactMap { e -> (entry: Entry, value: BloodValue)? in if case .blood(let v) = e.content { (e, v) } else { nil } }
        let groups = Dictionary(grouping: all, by: \.value.marker).sorted { Blood.name($0.key) < Blood.name($1.key) }
        SettingsForm(Text("Blood tests"), mood: .clay) {
            if groups.isEmpty { Empty(icon: "testtube.2", title: "No values yet", text: "Enter them from the sheet of your lab, with the range it gives.") }
            else {
                SettingsSection {
                    ForEach(groups, id: \.key) { marker, values in
                        PageLink { page(marker) } label: {
                            HStack(spacing: 8) {
                                Text(verbatim: Blood.name(marker))
                                Spacer(minLength: 6)
                                if let arrow = values[0].value.arrow { Image(systemName: arrow).font(.footnote.weight(.bold)).foregroundStyle(.orange).accessibilityLabel("Outside the range") }
                                Text(verbatim: "\(values[0].value.value.formatted()) \(values[0].value.unit)").fontWeight(.semibold).monospacedDigit()
                            }
                            .lineLimit(1).minimumScaleFactor(0.7)
                        }
                    }
                } footer: { Text("The ranges are the ones you entered from your lab. Talk about the results with your doctor.") }
            }
            SettingsSection { Button("Add a value") { isAdding = true } }
        }
        .sheet(isPresented: $isAdding) { AddBlood() }
    }

    private func page(_ marker: String) -> some View { BloodValuePage(marker: marker) }
}

private extension BloodValue { var arrow: String? { if let high, value > high { "arrow.up" } else if let low, value < low { "arrow.down" } else { nil } } }

private struct BloodValuePage: View {
    let marker: String
    @Environment(Model.self) private var model
    var body: some View {
        let all = model.entries.compactMap { e -> (id: UUID, at: Date, v: BloodValue)? in if case .blood(let v) = e.content, v.marker == marker { (e.id, e.date, v) } else { nil } }
        SettingsForm(Text(verbatim: Blood.name(marker)), mood: .clay) {
            if let first = all.first?.v {
                SettingsSection {
                    LabeledContent("Latest") { Text(verbatim: "\(first.value.formatted()) \(first.unit)").monospacedDigit() }
                    if first.low != nil || first.high != nil { LabeledContent("Range of the lab") { Text(verbatim: first.low.map { l in first.high.map { "\(l.formatted()) – \($0.formatted())" } ?? "> \(l.formatted())" } ?? "< \(first.high?.formatted() ?? "")").monospacedDigit() } }
                }
                EntryLine(title: "Over time", points: all.filter { $0.v.unit == first.unit }.map { ($0.at, $0.v.value) }, tone: .heart) { "\($0.formatted()) \(first.unit)" }
                SettingsSection("Entries") { ForEach(all, id: \.id) { e in EntryRow(id: e.id, name: Text(verbatim: "\(e.v.value.formatted()) \(e.v.unit)"), detail: e.at.formatted(.inApp.day().month(.abbreviated).year())) } }
            }
        }
    }
}

private struct AddBlood: View {
    @Environment(Model.self) private var model
    @Environment(\.dismiss) private var dismiss
    @State private var marker = "ferritin"
    @State private var unit = "µg/L"
    @State private var value: Double?
    @State private var low: Double?
    @State private var high: Double?
    @State private var at = Date.now

    var body: some View {
        NavigationStack {
            SettingsForm(Text("Add a value"), mood: .clay) {
                SettingsSection {
                    RowPicker("Value", selection: $marker) { ForEach(Blood.all, id: \.id) { Text(verbatim: Blood.name($0.id)).tag($0.id) } }.onChange(of: marker) { unit = Blood.all.first { $0.id == marker }?.unit ?? "" }
                    NumberRow(name: "Result", unit: "", value: $value)
                    HStack { Text("Unit"); TextField("Unit", text: $unit).multilineTextAlignment(.trailing).textInputAutocapitalization(.never).autocorrectionDisabled() }
                    DatePicker("Day", selection: $at, in: ...Date.now, displayedComponents: .date)
                }
                SettingsSection { NumberRow(name: "From", unit: unit, value: $low); NumberRow(name: "To", unit: unit, value: $high) } header: { Text("Range of the lab") } footer: { Text("It is printed beside the result and differs between labs.") }
            }
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) { Button("Add") { if let value { Task { await model.put(.blood(BloodValue(marker: marker, value: value, unit: unit, low: low, high: high)), at: at); dismiss() } } }.disabled(value == nil || unit.isEmpty) }
            }
        }
    }
}
