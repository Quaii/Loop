import Analytics
import Charts
import Engine
import SwiftUI
import Vault

/// Something that happened at a time of the day, for the pulse chart and the timeline.
struct Mark: Identifiable {
    enum Kind { case up, asleep, workout, water, caffeine, note, stress, nap, now }
    let id: String, at: Date, kind: Kind, name: String, detail: String
    var icon: String {
        switch kind { case .up: "sun.max.fill"; case .asleep: "moon.fill"; case .workout: "figure.run"; case .water: "drop.fill"; case .caffeine: "cup.and.saucer.fill"; case .note: "text.alignleft"; case .stress: "bolt.fill"; case .nap: "zzz"; case .now: "clock.fill" }
    }
    /// Water would fill the pulse chart with little signs.
    var isInChart: Bool { [.caffeine, .workout, .nap, .up].contains(kind) }
}

extension Model {
    /// What the calculations go by, with the person's own sleep need where they want that.
    var formulas: Formulas { var f = tuning.formulas; if person.learnsNeed == true, let own = learnedNeed { f.need[0] = own.minutes }; return f }
    var illDays: Set<String> { wishes.illDays(days.values.map(\.day)) }
    var learnedNeed: LearnedNeed? { LearnedNeed(Array(days.values), without: illDays) }
    func pause(on day: Date) -> Pause.Kind? { wishes.pause(on: Self.key(day)) }
    func plan(on day: Date) -> DayPlan? {
        let r = days[day]
        return DayPlan(recovery: r.flatMap(Score.recovery.value), load: load, isIll: pause(on: day) == .ill)
    }

    /// The day in the order it happened.
    func marks(on day: Date) -> [Mark] {
        var out: [Mark] = []
        if let r = days[day] {
            if let n = r.night, !r.isRunning() {
                if Calendar.current.isDate(n.lowerBound.date, inSameDayAs: day) { out.append(Mark(id: "asleep", at: n.lowerBound.date, kind: .asleep, name: tr("Fell asleep"), detail: "")) }
                out.append(Mark(id: "up", at: n.upperBound.date, kind: .up, name: tr("Woke up"), detail: r.daily.totalSleepMin?.hoursAndMinutes ?? ""))
            }
            for n in NightCourse.naps(r) { out.append(Mark(id: "nap\(n.time.lowerBound)", at: n.time.lowerBound.date, kind: .nap, name: tr("Nap"), detail: n.asleep.hoursAndMinutes)) }
            // The most tense half hour, when it really was tense.
            if let s = r.stress, let top = StressBars.bars(s, day: day, step: 3).filter({ ($0.level ?? 0) >= 2 }).max(by: { ($0.level ?? 0) < ($1.level ?? 0) }) { out.append(Mark(id: "stress", at: top.start, kind: .stress, name: tr("Most stress"), detail: top.level?.digits(1) ?? "")) }
        }
        for w in workouts(on: day) { out.append(Mark(id: "w\(w.startTs)", at: w.startTs.date, kind: .workout, name: w.name, detail: (Double(w.endTs - w.startTs) / 60).hoursAndMinutes)) }
        for e in entries where Calendar.current.isDate(e.date, inSameDayAs: day) {
            switch e.content {
            case .water(let ml): out.append(Mark(id: e.id.uuidString, at: e.date, kind: .water, name: tr("Water"), detail: "\(ml.digits(0)) ml"))
            case .caffeine(let mg): out.append(Mark(id: e.id.uuidString, at: e.date, kind: .caffeine, name: tr("Caffeine"), detail: "\(mg.digits(0)) mg"))
            case .note(let n): out.append(Mark(id: e.id.uuidString, at: e.date, kind: .note, name: n, detail: ""))
            default: break
            }
        }
        return out.sorted { $0.at < $1.at }
    }

    /// Why a score is missing. Nil when it is there.
    func reason(_ score: Score, on day: Date) -> String? {
        guard let r = days[day] else { return Calendar.current.isDateInToday(day) ? strap.paired == nil ? tr("No band is connected.") : tr("The band hasn't sent anything from today yet.") : tr("The band has no recording of this day.") }
        guard score.value(r) == nil else { return nil }
        if r.isRunning(), score == .sleep || score == .recovery { return tr("It comes when you have been up for a while.") }
        if r.night == nil, score == .sleep || score == .recovery, Calendar.current.isDateInToday(day), Calendar.current.component(.hour, from: .now) < 11 { return tr("The night isn't over yet.") }
        switch score {
        case .sleep: return tr("No night was found. The band has to be worn while you sleep, and charged.")
        case .recovery:
            if r.daily.totalSleepMin == nil { return tr("Recovery needs a night with the band on.") }
            if r.daily.avgHrv == nil { return tr("There were too few clean heartbeats this night. Wear the band a little tighter.") }
            let left = 4 - days.values.filter { $0.day < r.day && $0.daily.avgHrv != nil }.count
            return left > 0 ? tr("It compares you with yourself. Nights still needed: \(left)") : nil
        case .strain: return tr("There is too little heart rate from this day.")
        case .stress: return tr("It takes about four quiet hours awake to know your calm pulse.")
        }
    }
}

/// What fits the day. In the morning it says how much, later how much is left, and in the evening when to sleep.
struct PlanTile: View {
    let day: Date, record: DayRecord
    @Environment(Model.self) private var model

    var body: some View {
        if let plan = model.plan(on: day) {
            let hour = Calendar.current.component(.hour, from: .now), isToday = Calendar.current.isDateInToday(day), strain = Score.strain.value(record) ?? 0
            Tile(isToday ? "Plan for today" : "Plan of the day", "target", detail: plan.kind.name, blend: .dawn) {
                Text(verbatim: words(plan, strain, hour, isToday)).font(.title2.weight(.semibold)).padding(.top, 6).lineLimit(1).minimumScaleFactor(0.65)
                TargetBar(strain: strain, target: plan.target, color: .white).padding(.top, 14).padding(.bottom, 2)
                if isToday, hour >= 17, let tonight = model.tonight(day) {
                    let left = model.caffeine(at: tonight.bed)
                    Text(verbatim: left >= 25 ? tr("In bed by \(tonight.bed.formatted(.inApp.hour().minute())), with \(left.digits(0)) mg of caffeine left") : tr("In bed by \(tonight.bed.formatted(.inApp.hour().minute()))"))
                        .font(.footnote).foregroundStyle(.secondary).lineLimit(1).minimumScaleFactor(0.7)
                }
            }
        }
    }

    private func words(_ p: DayPlan, _ strain: Double, _ hour: Int, _ isToday: Bool) -> String {
        let range = "\(p.target.lowerBound.digits(0)) – \(p.target.upperBound.digits(0))"
        if p.kind == .rest { return tr("Rest until you feel well again") }
        if !isToday || hour < 11 { return tr("A strain of \(range) fits") }
        if strain > p.target.upperBound { return tr("More than planned, take it slowly now") }
        if strain >= p.target.lowerBound { return tr("You are where you should be") }
        return hour >= 20 ? tr("A quiet day, that is fine too") : tr("\(p.left(strain).digits(1)) to go until \(p.target.lowerBound.digits(0))")
    }
}

extension DayPlan.Kind { var name: String { switch self { case .rest: tr("Rest"); case .easy: tr("Take it easy"); case .steady: tr("Steady"); case .hard: tr("Ready for more") } } }

/// The strain so far on its scale, with the part that fits the day marked.
struct TargetBar: View {
    let strain: Double, target: ClosedRange<Double>
    var color: Color?
    @Environment(\.tones) private var tones
    var body: some View {
        GeometryReader { s in
            let w = s.size.width
            ZStack(alignment: .leading) {
                Capsule().fill(Color.primary.opacity(0.1)).frame(height: 8)
                Capsule().fill(Color.primary.opacity(0.2)).frame(width: w * (target.upperBound - target.lowerBound) / 21, height: 8).offset(x: w * target.lowerBound / 21)
                Capsule().fill(color ?? tones(.strain)).frame(width: strain > 0 ? max(8, w * min(strain / 21, 1)) : 0, height: 8)
            }
            .frame(height: 8)
        }
        .frame(height: 8).environment(\.layoutDirection, .leftToRight).accessibilityHidden(true)
    }
}

/// The plan on the page about strain.
struct PlanCard: View {
    let day: Date
    @Environment(Model.self) private var model
    var body: some View { if let r = model.days[day] { PlanTile(day: day, record: r) } }
}

/// How the energy goes down over the day.
struct EnergyTile: View {
    let day: Date, energy: EnergyDay
    @Environment(\.tones) private var tones
    var body: some View {
        let color = tones(.health)
        Tile("Energy left", "battery.75percent", detail: tr("Estimated")) {
            Figure("\(energy.now.digits(0)) %", font: .title2, unit: .footnote)
            Chart(energy.points) { p in
                AreaMark(x: .value("Time", p.at.date), y: .value("%", p.level)).foregroundStyle(LinearGradient(colors: [color.opacity(0.3), color.opacity(0)], startPoint: .top, endPoint: .bottom))
                LineMark(x: .value("Time", p.at.date), y: .value("%", p.level)).foregroundStyle(color).lineStyle(StrokeStyle(lineWidth: 2, lineCap: .round))
            }
            .chartXScale(domain: day...day.addingTimeInterval(86_400)).chartYScale(domain: 0...100).chartXAxis(.hidden).chartYAxis(.hidden).frame(height: 56).bleeds().accessibilityHidden(true)
        }
    }
}

/// The steps so far, over the line of a usual day.
struct PaceTile: View {
    let pace: StepsPace, day: Date
    @Environment(\.tones) private var tones
    var body: some View {
        let isToday = Calendar.current.isDateInToday(day), c = Calendar.current.dateComponents([.hour, .minute], from: .now), minute = isToday ? (c.hour ?? 0) * 60 + (c.minute ?? 0) : 1_439
        let now = Double(pace.today.last ?? 0), off = now - pace.usual(at: minute), color = tones(.steps)
        Tile("Steps against your usual day", "figure.walk") {
            Headline(value: now.digits(0), caption: abs(off) < 150 ? tr("as usual by now") : off > 0 ? tr("\(off.digits(0)) more than usual by now") : tr("\((-off).digits(0)) fewer than usual by now"), isWide: true, font: .title2)
            Chart {
                ForEach(0..<25, id: \.self) { h in LineMark(x: .value("Hour", h), y: .value("Steps", h == 0 ? 0 : pace.usual[h - 1]), series: .value("Day", "usual")).foregroundStyle(Color.primary.opacity(0.3)).lineStyle(StrokeStyle(lineWidth: 2, lineCap: .round, dash: [1, 5])) }
                ForEach(0...pace.today.count, id: \.self) { h in LineMark(x: .value("Hour", h), y: .value("Steps", h == 0 ? 0 : pace.today[h - 1]), series: .value("Day", "today")).foregroundStyle(color).lineStyle(StrokeStyle(lineWidth: 2.5, lineCap: .round)) }
            }
            .chartXScale(domain: 0...24).chartXAxis(.hidden).chartYAxis(.hidden).frame(height: 64).padding(.top, 2).environment(\.layoutDirection, .leftToRight).accessibilityHidden(true)
        }
    }
}

/// The last things of the day. The page behind it has all of them.
struct TimelineTile: View {
    let marks: [Mark]
    var body: some View { Tile("The day so far", "list.bullet") { VStack(spacing: 9) { ForEach(marks.suffix(4)) { MarkRow(mark: $0) } }.padding(.top, 3) } }
}
struct MarkRow: View {
    let mark: Mark
    var body: some View {
        HStack(spacing: 10) {
            Text(verbatim: mark.at.formatted(.inApp.hour().minute())).foregroundStyle(.secondary).monospacedDigit().frame(width: 62, alignment: .leading)
            Image(systemName: mark.icon).foregroundStyle(.secondary).frame(width: 22).accessibilityHidden(true)
            Text(verbatim: mark.name)
            Spacer(minLength: 6)
            Text(verbatim: mark.detail).foregroundStyle(.secondary).monospacedDigit()
        }
        .font(.subheadline).lineLimit(1).minimumScaleFactor(0.75).accessibilityElement(children: .combine)
    }
}
struct TimeOfDayPage: View {
    let day: Date
    @Environment(Model.self) private var model
    @State private var pulse: [PulsePoint] = []
    var body: some View {
        let marks = model.marks(on: day)
        SettingsForm(Text(verbatim: day.formatted(.inApp.weekday(.wide).day().month(.wide))), mood: .sand) {
            if !pulse.isEmpty { PulseCard(span: day...day.addingTimeInterval(86_400), points: pulse, workouts: model.days[day]?.workouts.map(\.span) ?? [], marks: marks) }
            if marks.isEmpty { Empty(icon: "list.bullet", title: "Nothing yet", text: "Nights, workouts, drinks and notes show up here in the order they happen.") }
            else { SettingsSection { ForEach(marks) { MarkRow(mark: $0) } } }
        }
        .task { pulse = await model.pulse(on: day) }
    }
}

// MARK: Logging

/// One tap each for what is entered most.
struct LogTile: View {
    @Environment(Model.self) private var model
    @State private var isTyping = false
    @State private var done: String?

    var body: some View {
        Tile("Write down", "square.and.pencil", detail: done ?? "") {
            HStack(spacing: 8) {
                chip("drop.fill", "Glass of water") { .water(ml: 250) }
                chip("cup.and.saucer.fill", "Coffee") { .caffeine(mg: 95) }
                ForEach(model.wishes.habits.prefix(2), id: \.self) { h in chip(Habits.icon(h), LocalizedStringKey(Habits.name(h))) { .habit(h, true) } }
                button("text.cursor", "Write it down") { isTyping = true }
            }
            .padding(.top, 3)
        }
        .sheet(isPresented: $isTyping) { TypedLog() }
        .haptic(.success, trigger: done)
    }

    private func chip(_ icon: String, _ name: LocalizedStringKey, _ what: @escaping () -> Entry.Content) -> some View {
        button(icon, name) {
            let c = what()
            Task {
                // An answer counts once a day, a drink each time.
                if case .habit(let h, _) = c { await model.answer(h, true, on: .now) } else { await model.put(c) }
                withAnimation(.fade) { done = Said.name(c) }
                try? await Task.sleep(for: .seconds(2)); withAnimation(.fade) { done = nil }
            }
        }
    }
    private func button(_ icon: String, _ name: LocalizedStringKey, _ act: @escaping () -> Void) -> some View {
        Button(action: act) { Image(systemName: icon).font(.body.weight(.medium)).frame(maxWidth: .infinity).frame(height: 42).background(Color.primary.opacity(0.08), in: .capsule).contentShape(.capsule) }.buttonStyle(CardPress()).accessibilityLabel(name)
    }
}

/// Finds in a sentence what can be entered. It works on this iPhone, without any service.
enum Said {
    private static let words: [(id: String, words: [String])] = [
        ("water", ["water", "wasser", "eau", "agua", "água", "woda", "wody", "вода", "воды", "ماء", "水", "물"]),
        ("coffee", ["coffee", "coffees", "kaffee", "kaffees", "café", "cafés", "cafe", "kawa", "kawy", "kawę", "кофе", "قهوة", "咖啡", "コーヒー", "커피"]),
        ("espresso", ["espresso", "espressos", "эспрессо", "إسبريسو", "浓缩", "エスプレッソ", "에스프레소"]),
        ("tea", ["tea", "teas", "tee", "tees", "thé", "thés", "té", "chá", "herbata", "herbaty", "чай", "чая", "شاي", "茶", "お茶", "차"]),
        ("alcohol", ["alcohol", "beer", "beers", "wine", "wines", "alkohol", "bier", "wein", "alcool", "bière", "vin", "cerveza", "vino", "cerveja", "vinho", "piwo", "wino", "пиво", "вино", "كحول", "啤酒", "酒", "ビール", "ワイン", "맥주", "술"]),
        ("ill", ["ill", "sick", "krank", "malade", "enfermo", "enferma", "doente", "chory", "chora", "болен", "болею", "مريض", "生病", "病気", "아파"]),
        ("weight", ["kg", "kilo", "kilos", "lb", "lbs", "кг", "كغ", "公斤", "キロ", "킬로"]),
        ("mood", ["mood", "stimmung", "humeur", "ánimo", "humor", "nastrój", "настроение", "مزاج", "心情", "気分", "기분"]),
    ]

    static func name(_ c: Entry.Content) -> String {
        switch c {
        case .water(let ml): "\(tr("Water")) \(ml.digits(0)) ml"; case .caffeine(let mg): "\(tr("Caffeine")) \(mg.digits(0)) mg"; case .habit(let h, _): Habits.name(h)
        case .weight(let kg, _): "\(tr("Weight")) \(Mass.text(kg))"; case .mood(let m): tr("Mood \(m) of 5"); case .note(let n): n; default: ""
        }
    }

    /// - Parameter habits: those of the journal, found by their own names.
    static func read(_ text: String, habits: [String]) -> [Entry.Content] {
        let parts = text.components(separatedBy: CharacterSet(charactersIn: ",;\n+،、，")).flatMap { split($0) }
        return parts.flatMap { read(part: $0, habits: habits) }
    }
    /// "and" in the languages of the app.
    private static func split(_ s: String) -> [String] {
        var out = [s]
        for w in [" and ", " und ", " et ", " y ", " e ", " i ", " и ", " و ", " 和 ", " と "] { out = out.flatMap { $0.components(separatedBy: w) } }
        return out.map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
    }

    private static func read(part: String, habits: [String]) -> [Entry.Content] {
        let low = part.lowercased(), all = low.components(separatedBy: CharacterSet.alphanumerics.inverted).filter { !$0.isEmpty }
        // Digits that stick to a unit are a word of their own.
        let tokens = all.flatMap { t -> [String] in let d = t.prefix { $0.isNumber }; return d.isEmpty || d.count == t.count ? [t] : [String(d), String(t.dropFirst(d.count))] }
        func has(_ id: String) -> Bool {
            words.first { $0.id == id }?.words.contains { w in w.unicodeScalars.first.map { $0.value > 0x2E80 } ?? false ? low.contains(w) : tokens.contains(w) } ?? false
        }
        let number = number(low), few = number.map { 1...12 ~= $0 ? Int($0) : 1 } ?? 1
        if has("water") || has("coffee") || has("tea") || has("espresso") {
            if has("water") {
                let ml: Double = number.map { n in tokens.contains("ml") || n >= 50 ? n : tokens.contains(where: { ["l", "liter", "litre", "litres", "liters", "litro", "litros", "litr", "литр", "л"].contains($0) }) ? n * 1_000 : n * 250 } ?? 250
                return 10...4_000 ~= ml ? [.water(ml: ml)] : []
            }
            let one = has("espresso") ? 65.0 : has("coffee") ? 95 : 45
            if let number, tokens.contains("mg") { return 5...1_000 ~= number ? [.caffeine(mg: number)] : [] }
            return Array(repeating: .caffeine(mg: one), count: few)
        }
        if has("weight"), let number {
            let isPounds = tokens.contains("lb") || tokens.contains("lbs"), kg = isPounds ? number / 2.20462 : number
            return 25...350 ~= kg ? [.weight(kg: kg, fat: nil)] : []
        }
        if has("mood"), let number, 1...5 ~= number { return [.mood(Int(number))] }
        if has("alcohol") { return [.habit("alcohol", true)] }
        if has("ill") { return [.habit("ill", true)] }
        if let h = (Habits.all.map(\.id) + habits).first(where: { low.contains(Habits.name($0).lowercased()) }) { return [.habit(h, true)] }
        return part.count > 1 ? [.note(part)] : []
    }

    private static func number(_ s: String) -> Double? {
        guard let r = s.range(of: #"\d+([.,]\d+)?"#, options: .regularExpression) else { return nil }
        return Double(s[r].replacingOccurrences(of: ",", with: "."))
    }
}

/// Written as one would say it. What was understood is shown first and only then saved.
struct TypedLog: View {
    @Environment(Model.self) private var model
    @Environment(\.dismiss) private var dismiss
    @State private var typed = ""
    @FocusState private var isTyping: Bool

    var body: some View {
        // A comma in a number is no comma between two things.
        let clean = typed.replacingOccurrences(of: #"(\d),(\d)"#, with: "$1.$2", options: .regularExpression), found = Said.read(clean, habits: model.wishes.habits)
        NavigationStack {
            SettingsForm(Text("Write it down"), mood: .dusk) {
                SettingsSection { TextField("2 coffees, 500 ml water, sauna", text: $typed, axis: .vertical).lineLimit(1...4).focused($isTyping) } footer: { Text("Drinks, weight, mood and the habits of your journal are recognized. Everything else becomes a note.") }
                if !found.isEmpty {
                    SettingsSection("Understood") { ForEach(found.indices, id: \.self) { i in HStack { Text(verbatim: Said.name(found[i])); Spacer(minLength: 6); if case .note = found[i] { Text("Note").foregroundStyle(.secondary) } }.lineLimit(1) } }
                }
            }
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) { Button("Save") { Task { for c in found { if case .habit(let h, let yes) = c { await model.answer(h, yes, on: .now) } else { await model.put(c) } }; dismiss() } }.disabled(found.isEmpty) }
            }
            .onAppear { isTyping = true }
        }
    }
}
