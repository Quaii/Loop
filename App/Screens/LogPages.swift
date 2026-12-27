import Engine
import PhotosUI
import SwiftUI
import Vault
import VisionKit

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
        let all = points.sorted { $0.0 < $1.0 }.map { FlowChart.Point(at: $0.0, value: $0.1) }
        if all.count > 1, let last = all.last {
            let picked = touched.flatMap { t in all.min { abs($0.at.timeIntervalSince(t)) < abs($1.at.timeIntervalSince(t)) } } ?? last
            Part(title) {
                Card {
                    Headline(value: text(picked.value), caption: picked.at.formatted(.inApp.day().month(.abbreviated).year()), isWide: true)
                    FlowChart(points: all, color: tones(tone), height: 120, ends: (all[0].at.formatted(.inApp.day().month(.abbreviated)), last.at.formatted(.inApp.day().month(.abbreviated))), touched: $touched)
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
    var icon: String?
    @Environment(Model.self) private var model
    var body: some View {
        HStack(spacing: 10) {
            if let icon { Image(systemName: icon).foregroundStyle(Color.soft).frame(width: 24).accessibilityHidden(true) }
            name
            Spacer(minLength: 6)
            Text(verbatim: detail).foregroundStyle(Color.soft).monospacedDigit()
            Button { Task { await model.remove([id]) } } label: { Image(systemName: "trash") }.buttonStyle(.borderless).foregroundStyle(Color.soft).accessibilityLabel("Delete")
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
            if !unit.isEmpty { Text(verbatim: unit).foregroundStyle(Color.soft) }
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
            }
            MainButton("Add", "plus") {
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
    @State private var count = 0

    var body: some View {
        let start = Calendar.current.startOfDay(for: .now), water = Double(model.water(on: .now)), goal = model.wishes.goals.first { $0.kind == .water }?.target
        let days = (0..<7).compactMap { Calendar.current.date(byAdding: .day, value: $0 - 6, to: start) }, body = model.caffeine(at: .now)
        SettingsForm(Text("Drinks"), mood: .sand) {
            VStack(spacing: 10) {
                Tile("Water", "drop.fill", detail: tr("Last 7 days")) {
                    HStack(alignment: .bottom, spacing: 20) {
                        Headline(value: "\((water / 1_000).digits(2)) l", caption: goal.map { tr("of \(($0 / 1_000).digits(1)) l") } ?? tr("today")).layoutPriority(1)
                        Bars(values: days.map { Double(model.water(on: $0)) }, color: tones(.strain), strong: 6).frame(height: 44).accessibilityHidden(true)
                    }
                    HStack(spacing: 8) { ForEach([150, 250, 500], id: \.self) { ml in quick("\(ml) ml") { .water(ml: Double(ml)) } } }.padding(.top, 8)
                }
                Tile("Caffeine", "cup.and.saucer.fill", detail: tr("in your body now")) {
                    Headline(value: "\(body.digits(0)) mg", caption: tr("\(model.caffeineEaten(on: .now)) mg today"), isWide: true)
                    HStack(spacing: 8) { quick(tr("Espresso")) { .caffeine(mg: 65) }; quick(tr("Coffee")) { .caffeine(mg: 95) }; quick(tr("Tea")) { .caffeine(mg: 45) } }.padding(.vertical, 8)
                    FlowChart(points: (0..<49).map { let t = start.addingTimeInterval(Double($0) * 1_800); return .init(at: t, value: model.caffeine(at: t)) }, color: tones(.stress), height: 84,
                              ends: (start.formatted(.inApp.hour()), start.addingTimeInterval(86_400).formatted(.inApp.hour())), margin: 14)
                }
            }
            let rows = model.entries.filter { Calendar.current.isDateInToday($0.date) }.compactMap { e -> (id: UUID, icon: String, name: String, amount: String, at: String)? in
                switch e.content {
                case .water(let ml): (e.id, "drop.fill", tr("Water"), "\(ml.digits(0)) ml", e.at.clockTime); case .caffeine(let mg): (e.id, "cup.and.saucer.fill", tr("Caffeine"), "\(mg.digits(0)) mg", e.at.clockTime); default: nil
                }
            }
            if !rows.isEmpty { SettingsSection("Today") { ForEach(rows, id: \.id) { r in EntryRow(id: r.id, name: Text(verbatim: r.name), detail: "\(r.amount) · \(r.at)", icon: r.icon) } } }
            Note("About half of the caffeine is gone after five hours, but that varies a lot from person to person.")
        }
        .haptic(.success, trigger: count)
    }

    private func quick(_ name: String, _ what: @escaping () -> Entry.Content) -> some View {
        Button { count += 1; Task { await model.put(what()) } } label: { HStack(spacing: 5) { Image(systemName: "plus").font(.caption2.weight(.bold)).foregroundStyle(Color.soft); Text(verbatim: name) }.font(.subheadline.weight(.semibold)).lineLimit(1).minimumScaleFactor(0.6).frame(maxWidth: .infinity).frame(height: 40).background(Color.primary.opacity(0.08), in: .capsule) }.buttonStyle(CardPress())
    }
}

// MARK: Journal

enum Habits {
    /// Nobody should be sent to do these on purpose, or can't.
    static let notToTry: Set<String> = ["alcohol", "lateMeal", "lateCaffeine", "ill", "travel", "stress"]
    static let all: [(id: String, icon: String)] = [("alcohol", "wineglass"), ("lateMeal", "fork.knife"), ("lateCaffeine", "cup.and.saucer"), ("stress", "bolt"), ("screen", "iphone"), ("reading", "book"), ("stretching", "figure.flexibility"), ("meditation", "leaf"), ("magnesium", "pills"), ("sauna", "flame"), ("coldShower", "snowflake"), ("travel", "airplane"), ("ill", "thermometer.medium"), ("ownBed", "bed.double")]
    static func icon(_ id: String) -> String { all.first { $0.id == id }?.icon ?? "circle.dashed" }
    static func name(_ id: String) -> String {
        switch id {
        case "alcohol": tr("Alcohol"); case "lateMeal": tr("Late meal"); case "lateCaffeine": tr("Late caffeine"); case "stress": tr("Stressful day"); case "screen": tr("Screen in bed"); case "reading": tr("Reading in bed"); case "stretching": tr("Stretching")
        case "meditation": tr("Meditation"); case "magnesium": tr("Magnesium"); case "sauna": tr("Sauna"); case "coldShower": tr("Cold shower"); case "travel": tr("Travel"); case "ill": tr("Feeling ill"); case "ownBed": tr("Slept in my own bed")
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
    /// Days on which something about the day itself was said.
    private var written: Set<Date> { Set(model.entries.filter { e in switch e.content { case .mood, .habit, .note: true; default: false } }.map { Calendar.current.startOfDay(for: $0.date) }) }

    var body: some View {
        let habits = model.wishes.habits, open = habits.filter { answer($0) == nil }
        SettingsForm(Text("Journal"), mood: .dusk) {
            HomeCalendar(used: written, selection: $day).padding(.bottom, -18)
            VStack(spacing: 10) {
                Tile("How was your day?", "sun.max.fill") {
                    HStack(spacing: 0) {
                        ForEach(1...5, id: \.self) { m in
                            Button { replace(mood == m ? nil : .mood(m)) { if case .mood = $0 { true } else { false } } } label: { MoodFace(mood: m, isPicked: mood == m).frame(maxWidth: .infinity).contentShape(.rect) }
                                .buttonStyle(CardPress()).accessibilityLabel("Mood \(m) of 5").accessibilityAddTraits(mood == m ? .isSelected : [])
                        }
                    }
                    .padding(.vertical, 6)
                }
                Tile("What happened?", "checklist", detail: "\(habits.count - open.count) / \(habits.count)") {
                    HabitGrid { ForEach(habits, id: \.self) { h in HabitChip(habit: h, said: answer(h)) { let now = answer(h); say(h, now == nil ? true : now == true ? false : nil) } } }.padding(.top, 5)
                    HStack {
                        if !open.isEmpty { Button { Task { for h in open { await model.answer(h, false, on: day) } } } label: { Text(open.count == habits.count ? "None of these" : "No to the rest").frame(minHeight: 40).contentShape(.rect) } }
                        Spacer(minLength: 8)
                        NavigationLink { HabitChoice() } label: { Text("Edit").foregroundStyle(Color.soft).frame(minWidth: 44, minHeight: 40, alignment: .trailing).contentShape(.rect) }
                    }
                    .font(.subheadline.weight(.semibold)).buttonStyle(.plain).padding(.bottom, -8)
                }
                Tile("Note", "text.alignleft") {
                    HStack(alignment: .bottom, spacing: 10) {
                        TextField("Note", text: $note, prompt: Text("Anything else to note?").foregroundStyle(Color.soft), axis: .vertical).lineLimit(1...6).padding(.vertical, 8)
                        let words = note.trimmingCharacters(in: .whitespacesAndNewlines)
                        if !words.isEmpty {
                            Button { note = ""; Task { await model.put(.note(words), at: time) } } label: { Image(systemName: "arrow.up").font(.subheadline.weight(.bold)).foregroundStyle(Color(.systemBackground)).frame(width: 34, height: 34).background(Color.primary, in: .circle) }.buttonStyle(CardPress()).accessibilityLabel("Save the note")
                        }
                    }
                }
            }
            let rows = here.sorted { $0.at < $1.at }.compactMap { e -> (id: UUID, icon: String, name: String, detail: String)? in
                switch e.content {
                case .note(let n): (e.id, "text.alignleft", n, e.at.clockTime)
                case .water(let ml): (e.id, "drop.fill", tr("Water"), "\(ml.digits(0)) ml · \(e.at.clockTime)")
                case .caffeine(let mg): (e.id, "cup.and.saucer.fill", tr("Caffeine"), "\(mg.digits(0)) mg · \(e.at.clockTime)")
                default: nil
                }
            }
            if !rows.isEmpty { SettingsSection("Entries") { ForEach(rows, id: \.id) { r in EntryRow(id: r.id, name: Text(verbatim: r.name), detail: r.detail, icon: r.icon) } } }
            let influences = model.influences()
            if !influences.isEmpty {
                SettingsSection {
                    ForEach(influences) { i in
                        PageLink { HabitPage(habit: i.habit) } label: {
                            HStack(spacing: 12) {
                                Image(systemName: Habits.icon(i.habit)).foregroundStyle(Color.soft).frame(width: 26).accessibilityHidden(true)
                                Text(verbatim: Habits.name(i.habit)); Spacer(minLength: 6)
                                Text(verbatim: (i.points > 0 ? "+" : "−") + abs(i.points).digits(0) + " %").fontWeight(i.isClear ? .semibold : .regular).monospacedDigit()
                            }
                            .opacity(i.isClear ? 1 : 0.55).lineLimit(1).minimumScaleFactor(0.75)
                        }
                    }
                } header: { Text("What affects your recovery") } footer: { Text("The recovery of the next morning, with and without. Faint ones may be chance. It shows what goes together, not what causes it.") }
            }
            SettingsSection { PageRow("Try out a habit", "checklist") { TrialPage() } }
        }
        .haptic(.selection, trigger: mood).haptic(.selection, trigger: open.count)
    }

    private func say(_ habit: String, _ yes: Bool?) { Task { await model.answer(habit, yes, on: day) } }

    /// One answer a day, so a new one takes the place of the old.
    private func replace(_ c: Entry.Content?, _ isSame: (Entry.Content) -> Bool) {
        let old = Set(here.filter { $0.content.map(isSame) ?? false }.map(\.id)), at = time
        Task { if !old.isEmpty { await model.remove(old) }; if let c { await model.put(c, at: at) } }
    }
}

/// A face from sad to happy.
private struct MoodFace: View {
    let mood: Int, isPicked: Bool
    var body: some View {
        let ink = isPicked ? Color(.systemBackground) : Color.primary
        Canvas { c, s in
            let w = s.width
            for x in [0.36, 0.64] { c.fill(Path(ellipseIn: CGRect(x: w * x - w * 0.045, y: w * 0.37, width: w * 0.09, height: w * 0.11)), with: .color(ink)) }
            let bend = CGFloat(mood - 3) * 0.1, y = 0.65 - bend * 0.45
            c.stroke(Path { $0.move(to: .init(x: w * 0.32, y: w * y)); $0.addQuadCurve(to: .init(x: w * 0.68, y: w * y), control: .init(x: w * 0.5, y: w * (y + bend * 1.7))) }, with: .color(ink), style: StrokeStyle(lineWidth: w * 0.06, lineCap: .round))
        }
        .frame(width: 46, height: 46).background(Color.primary.opacity(isPicked ? 1 : 0.08), in: .circle).animation(.quick, value: isPicked)
    }
}

struct HabitGrid<Chips: View>: View {
    @ViewBuilder let chips: Chips
    var body: some View { LazyVGrid(columns: [GridItem(.flexible(), spacing: 8), GridItem(.flexible(), spacing: 8)], spacing: 8) { chips } }
}

/// One question as something to tap: filled for yes, crossed out for no, and open while nothing was said.
struct HabitChip: View {
    let habit: String, said: Bool?
    let act: () -> Void
    var body: some View {
        Button(action: act) {
            HStack(spacing: 8) {
                Image(systemName: said == true ? "checkmark" : said == false ? "xmark" : Habits.icon(habit)).font(.footnote.weight(said == nil ? .medium : .bold)).frame(width: 20).contentTransition(.symbolEffect(.replace))
                Text(verbatim: Habits.name(habit)).font(.subheadline.weight(.medium)).lineLimit(1).minimumScaleFactor(0.65)
                Spacer(minLength: 0)
            }
            .foregroundStyle(said == true ? AnyShapeStyle(Color(.systemBackground)) : said == false ? AnyShapeStyle(Color.soft) : AnyShapeStyle(.primary))
            .padding(.horizontal, 12).frame(height: 42).background(Color.primary.opacity(said == true ? 1 : said == false ? 0.04 : 0.08), in: .rect(cornerRadius: 14)).contentShape(.rect)
        }
        .buttonStyle(CardPress()).animation(.quick, value: said).accessibilityValue(said == nil ? "" : said == true ? tr("Yes") : tr("No"))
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
                    ChoiceRow(isPicked: picked.contains(h)) { change { if picked.contains(h) { $0.habits.removeAll { $0 == h } } else { $0.habits.append(h) } } } label: { HStack(spacing: 12) { Image(systemName: Habits.icon(h)).foregroundStyle(Color.soft).frame(width: 26); Text(verbatim: Habits.name(h)) }.lineLimit(1) }
                }
            }
            SettingsSection {
                TextField("Your own", text: $own, prompt: Text("Your own").foregroundStyle(Color.soft))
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
                    Text(phase(c.phase(today))).font(.subheadline.weight(.medium)).foregroundStyle(Color.soft)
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
    @State private var isScanning = false
    @State private var isPicking = false
    @State private var photo: PhotosPickerItem?
    @State private var isReading = false
    @State private var found: Found?
    @State private var foundNothing = false
    private struct Found: Identifiable { let id = UUID(), values: [BloodValue] }

    var body: some View {
        let all = model.entries.compactMap { e -> (entry: Entry, value: BloodValue)? in if case .blood(let v) = e.content { (e, v) } else { nil } }
        let groups = Dictionary(grouping: all, by: \.value.marker).sorted { Blood.name($0.key) < Blood.name($1.key) }
        SettingsForm(Text("Blood tests"), mood: .clay) {
            if groups.isEmpty { Empty(icon: "testtube.2", title: "No values yet", text: "Enter them from your lab report, with the range it gives.") }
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
            VStack(spacing: 10) {
                MainButton("Add a value", "plus") { isAdding = true }
                Menu {
                    if VNDocumentCameraViewController.isSupported { Button("Take a picture", systemImage: "camera") { isScanning = true } }
                    Button("Choose a photo", systemImage: "photo") { isPicking = true }
                    Button("Choose a file", systemImage: "doc") { Task { if let url = await FilePicker.pick([.pdf, .image]) { await read { LabScan.pages(url) } } } }
                } label: {
                    HStack(spacing: 9) { if isReading { ProgressView() } else { Image(systemName: "doc.text.viewfinder").accessibilityHidden(true) }; Text(isReading ? "Reading" : "Read a lab report") }
                        .font(.headline).lineLimit(1).minimumScaleFactor(0.75).frame(maxWidth: .infinity).frame(height: 54).cardSurface(in: .capsule).contentShape(.capsule)
                }
                .buttonStyle(CardPress()).disabled(isReading)
                Note("The report is read on this iPhone and not kept. You check every value before it is added.")
            }
        }
        .sheet(isPresented: $isAdding) { AddBlood() }
        .sheet(item: $found) { CheckBlood(found: $0.values).environment(model) }
        .fullScreenCover(isPresented: $isScanning) { PaperCamera { pages in isScanning = false; if !pages.isEmpty { Task { await read { pages } } } }.ignoresSafeArea() }
        .photosPicker(isPresented: $isPicking, selection: $photo, matching: .images)
        .onChange(of: photo) { if let p = photo { photo = nil; Task { let data = try? await p.loadTransferable(type: Data.self); await read { data.flatMap(UIImage.init(data:)).flatMap(LabScan.upright).map { [$0] } ?? [] } } } }
        .alert("No values found", isPresented: $foundNothing) { Button("OK") {} } message: { Text("Take the picture straight from above and in good light, or enter the values by hand.") }
    }

    private func read(_ pages: @escaping @Sendable () -> [CGImage]) async {
        isReading = true
        let values = await LabScan.read(await Task.detached(priority: .userInitiated) { pages() }.value)
        isReading = false
        // The camera or the picker has to be gone before the next page can come up.
        try? await Task.sleep(for: .seconds(0.6))
        if values.isEmpty { foundNothing = true } else { found = Found(values: values) }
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
