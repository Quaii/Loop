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
                let asleep = (r.bed?.asleep ?? n.lowerBound).date
                if Calendar.current.isDate(asleep, inSameDayAs: day) { out.append(Mark(id: "asleep", at: asleep, kind: .asleep, name: tr("Fell asleep"), detail: "")) }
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
        if days[day] == nil, let why = whyMissing(day), strap.paired != nil {
            switch why {
            case .onItsWay: return tr("If you wore the band, everything is still on it and comes with the next sync.")
            case .notWorn: return tr("The band was off your wrist for most of this time.")
            case .flat: return tr("The band records nothing while its battery is empty.")
            }
        }
        guard let r = days[day] else { return Calendar.current.isDateInToday(day) ? strap.paired == nil ? tr("No band is connected.") : tr("The band hasn't sent anything from today yet.") : tr("The band has no recording of this day.") }
        guard score.value(r) == nil else { return nil }
        if r.isRunning(), score == .sleep || score == .recovery { return tr("It comes when you have been up for a while.") }
        if r.night == nil, score == .sleep || score == .recovery, Calendar.current.isDateInToday(day), Calendar.current.component(.hour, from: .now) < 11 { return tr("The night isn't over yet.") }
        switch score {
        case .sleep, .recovery:
            if r.night == nil, let why = whyMissing(day, night: true) {
                switch why {
                case .onItsWay: return tr("The night hasn't arrived from the band yet. It comes with the next sync.")
                case .notWorn: return tr("The band was off your wrist for most of this night.")
                case .flat: return tr("The band's battery was empty this night.")
                }
            }
            if score == .recovery { return whyNoRecovery(r) }
            return tr("No night was found. The band has to be worn while you sleep, and charged.")
        case .strain: return tr("There is too little heart rate from this day.")
        case .stress: return tr("It takes about four quiet hours awake to know your calm pulse.")
        }
    }

    private func whyNoRecovery(_ r: DayRecord) -> String? {
        if r.daily.totalSleepMin == nil { return tr("Recovery needs a night with the band on.") }
        if r.daily.avgHrv == nil { return tr("There were too few clean heartbeats this night. Wear the band a little tighter.") }
        let left = 4 - days.values.filter { $0.day < r.day && $0.daily.avgHrv != nil }.count
        return left > 0 ? tr("It compares you with yourself. Nights still needed: \(left)") : nil
    }
}

/// The strain so far against what fits the recovery of the day.
struct PlanTile: View {
    let day: Date, record: DayRecord
    var isSmall = false
    @Environment(Model.self) private var model

    var body: some View {
        if let plan = model.plan(on: day) {
            let isToday = Calendar.current.isDateInToday(day), strain = Score.strain.value(record) ?? 0
            Tile("Strain goal", "target", detail: isSmall ? "" : plan.standing(strain, isToday: isToday)) {
                if plan.kind == .rest { Text("Rest until you feel well again").font(.headline).lineLimit(1).minimumScaleFactor(0.65) }
                else {
                    Headline(value: strain.digits(1), caption: isSmall ? plan.standing(strain, isToday: isToday) : tr("of \("\(plan.target.lowerBound.digits(0)) – \(plan.target.upperBound.digits(0))") recommended"), isWide: !isSmall, font: .title2)
                    if isSmall { Spacer(minLength: 0) }
                    TargetBar(strain: strain, target: plan.target).padding(.top, 5).padding(.bottom, 3)
                }
            }
        }
    }
}

extension DayPlan {
    func standing(_ strain: Double, isToday: Bool) -> String {
        if kind == .rest { return "" }
        if strain > target.upperBound { return tr("Above the goal") }
        if strain >= target.lowerBound { return tr("Reached") }
        return isToday ? tr("\(left(strain).digits(1)) to go") : tr("Below the goal")
    }
    /// Where the goal lies on a ring that goes up to 21.
    var part: ClosedRange<Double>? { kind == .rest ? nil : target.lowerBound / 21...target.upperBound / 21 }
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
/// How the energy goes down over the day.
struct EnergyTile: View {
    let day: Date, energy: EnergyDay
    var size = CardSize.medium
    @Environment(\.tones) private var tones
    var body: some View {
        if size == .low { LowTile("Energy left", "battery.75percent", "\(energy.now.digits(0)) %") { chart.frame(height: 40) } } else { full }
    }
    private var chart: some View {
        let color = tones(.health)
        return Chart(energy.points) { p in
                AreaMark(x: .value("Time", p.at.date), y: .value("%", p.level)).foregroundStyle(LinearGradient(colors: [color.opacity(0.3), color.opacity(0)], startPoint: .top, endPoint: .bottom))
                LineMark(x: .value("Time", p.at.date), y: .value("%", p.level)).foregroundStyle(color).lineStyle(StrokeStyle(lineWidth: 2, lineCap: .round))
            }
            // From getting up to now, over the whole card.
            .chartXScale(domain: (energy.points.first?.at.date ?? day)...max(energy.points.last?.at.date ?? day, (energy.points.first?.at.date ?? day) + 1)).chartYScale(domain: 0...105).chartXAxis(.hidden).chartYAxis(.hidden).environment(\.layoutDirection, .leftToRight).accessibilityHidden(true)
    }
    private var full: some View {
        Tile("Energy left", "battery.75percent", detail: size == .small ? "" : tr("Estimated")) {
            Figure("\(energy.now.digits(0)) %", font: .title2, unit: .footnote)
            if size == .small { Spacer(minLength: 0) }
            chart.frame(height: size.chart(64) - 14)
        }
    }
}

/// The steps so far, over the line of a usual day.
struct PaceTile: View {
    let pace: StepsPace, day: Date
    var size = CardSize.medium
    @Environment(\.tones) private var tones
    var body: some View {
        let isToday = Calendar.current.isDateInToday(day), c = Calendar.current.dateComponents([.hour, .minute], from: .now), minute = isToday ? (c.hour ?? 0) * 60 + (c.minute ?? 0) : 1_439
        let now = Double(pace.today.last ?? 0), off = now - pace.usual(at: minute)
        if size == .low { LowTile("Steps", "figure.walk", now.digits(0)) { chart.frame(height: 40) } } else {
        Tile(size == .small ? "Steps" : "Steps compared to usual", "figure.walk") {
            Headline(value: now.digits(0), caption: size == .small ? "" : abs(off) < 150 ? tr("as usual by now") : off > 0 ? tr("\(off.digits(0)) more than usual by now") : tr("\((-off).digits(0)) fewer than usual by now"), isWide: true, font: .title2)
            if size == .small { Spacer(minLength: 0) }
            chart.frame(height: size.chart(76) - 14)
        }
        }
    }

    private var chart: some View {
        let now = Double(pace.today.last ?? 0), color = tones(.steps), top = max(Double(pace.usual.last ?? 0), now, 1), floor = -top * 0.25
        return Chart {
                ForEach(0..<25, id: \.self) { h in
                    LineMark(x: .value("Hour", h), y: .value("Steps", h == 0 ? 0 : pace.usual[h - 1]), series: .value("Day", "usual")).interpolationMethod(.monotone).foregroundStyle(Color.primary.opacity(0.22)).lineStyle(StrokeStyle(lineWidth: 1.75, lineCap: .round))
                }
                ForEach(0...pace.today.count, id: \.self) { h in
                    let steps = h == 0 ? 0 : pace.today[h - 1]
                    AreaMark(x: .value("Hour", h), yStart: .value("None", floor), yEnd: .value("Steps", Double(steps)), series: .value("Day", "today")).interpolationMethod(.monotone).foregroundStyle(LinearGradient(colors: [color.opacity(0.3), color.opacity(0)], startPoint: .top, endPoint: .bottom))
                    LineMark(x: .value("Hour", h), y: .value("Steps", steps), series: .value("Day", "today")).interpolationMethod(.monotone).foregroundStyle(color).lineStyle(StrokeStyle(lineWidth: 2, lineCap: .round))
                }
            }
            .chartXScale(domain: 0...24).chartYScale(domain: floor...top * 1.06).chartXAxis(.hidden).chartYAxis(.hidden).environment(\.layoutDirection, .leftToRight).accessibilityHidden(true)
    }
}

/// The last things of the day. The page behind it has all of them.
struct TimelineTile: View {
    let marks: [Mark]
    var size = CardSize.medium
    var body: some View {
        Tile("The day so far", "list.bullet") {
            if size == .small {
                VStack(spacing: 6) {
                    ForEach(marks.suffix(3)) { m in
                        HStack(spacing: 6) {
                            Image(systemName: m.icon).foregroundStyle(Color.soft).frame(width: 18).accessibilityHidden(true)
                            Text(verbatim: m.name)
                            Spacer(minLength: 4)
                            Text(verbatim: m.at.formatted(.inApp.hour().minute())).foregroundStyle(Color.soft).monospacedDigit().layoutPriority(1)
                        }
                        .font(.subheadline).lineLimit(1).minimumScaleFactor(0.85)
                    }
                }
                .padding(.top, 3)
            } else { VStack(spacing: 9) { ForEach(marks.suffix(size == .large ? 9 : 4)) { MarkRow(mark: $0) } }.padding(.top, 3) }
        }
    }
}
struct MarkRow: View {
    let mark: Mark
    var body: some View {
        HStack(spacing: 10) {
            Text(verbatim: mark.at.formatted(.inApp.hour().minute())).foregroundStyle(Color.soft).monospacedDigit().frame(width: 62, alignment: .leading)
            Image(systemName: mark.icon).foregroundStyle(Color.soft).frame(width: 22).accessibilityHidden(true)
            Text(verbatim: mark.name)
            Spacer(minLength: 6)
            Text(verbatim: mark.detail).foregroundStyle(Color.soft).monospacedDigit()
        }
        .font(.body).lineLimit(1).minimumScaleFactor(0.8).accessibilityElement(children: .combine)
    }
}
struct TimeOfDayPage: View {
    let day: Date
    @Environment(Model.self) private var model
    @State private var pulse: [PulsePoint] = []
    var body: some View {
        let marks = model.marks(on: day)
        SettingsForm(Text(verbatim: day.formatted(.inApp.weekday(.wide).day().month(.wide)))) {
            if !pulse.isEmpty { PulseCard(span: day...day.addingTimeInterval(86_400), points: pulse, workouts: model.days[day]?.workouts.map(\.span) ?? [], marks: marks) }
            if marks.isEmpty { Empty(icon: "list.bullet", title: "Nothing yet", text: "Nights, workouts, drinks and notes show up here in the order they happen.") }
            else { SettingsSection { ForEach(marks) { MarkRow(mark: $0) } } }
        }
        .task { pulse = await model.pulse(on: day) }
    }
}

// MARK: Logging

/// One tap each for what is entered most. What was entered today stays visible right there, and the journal is one tap away.
struct LogTile: View {
    var isSmall = false
    @Environment(Model.self) private var model
    @State private var isTyping = false
    /// Counts the entries, so that the finger feels each.
    @State private var count = 0
    @State private var last: Logged?

    var body: some View {
        let today = Date.now
        VStack(alignment: .leading, spacing: 12) {
            NavigationLink { JournalPage() } label: {
                HStack(spacing: 6) {
                    Image(systemName: "square.and.pencil").foregroundStyle(Color.soft).accessibilityHidden(true)
                    Text("Quick log")
                    Spacer(minLength: 8)
                    if !isSmall { Text("Journal").fontWeight(.regular).foregroundStyle(Color.soft) }
                    Image(systemName: "chevron.forward").font(.caption2.weight(.bold)).foregroundStyle(.tertiary).accessibilityHidden(true)
                }
                .font(.subheadline.weight(.semibold)).contentShape(.rect)
            }
            .buttonStyle(SureTap())
            HStack(alignment: .top, spacing: 8) {
                LogChip(icon: "drop.fill", name: tr("Water"), amount: nil) { log(.water(ml: 250), "250 ml") }
                LogChip(icon: "cup.and.saucer.fill", name: tr("Coffee"), amount: nil) { log(.caffeine(mg: 95), "95 mg") }
                if !isSmall { ForEach(model.wishes.habits.filter { !model.wishes.isCounted($0) }.prefix(2), id: \.self) { h in
                    let isOn = model.hasHabit(h, on: today)
                    // An answer counts once a day. A second tap takes it back.
                    LogChip(icon: Habits.icon(h), name: Habits.name(h), amount: isOn ? tr("Yes") : nil) { count += 1; Task { await model.answer(h, isOn ? nil : true, on: .now) } }
                }
                LogChip(icon: "text.cursor", name: tr("Text"), amount: nil, answers: false) { isTyping = true } }
            }
            if !isSmall { VStack(spacing: 4) { Divider().opacity(0.6); LogLine(last: $last) }.padding(.bottom, -8) }
        }
        .lineLimit(1).minimumScaleFactor(0.7).padding(14).frame(maxHeight: .infinity, alignment: .top).cardSurface()
        .sheet(isPresented: $isTyping) { TypedLog() }
        .haptic(.success, trigger: count)
    }

    private func log(_ what: Entry.Content, _ amount: String) {
        let entry = Entry(what, at: Int(Date.now.timeIntervalSince1970))
        count += 1; withAnimation(.quick) { last = Logged(id: entry.id, amount: amount) }
        Task { await model.put([entry]) }
    }
}

/// What was just entered, so that it can be taken back.
struct Logged: Equatable { let id: UUID, amount: String }

/// What was drunk today, on one line. A tap shows every drink. Right after an entry the line offers to take it back.
struct LogLine: View {
    @Binding var last: Logged?
    @Environment(Model.self) private var model
    @State private var isOpen = false

    var body: some View {
        let water = model.water(on: .now), coffee = model.caffeineEaten(on: .now)
        HStack(spacing: 6) {
            if let last {
                Text(verbatim: "+ " + last.amount).monospacedDigit().foregroundStyle(Color.soft)
                Spacer(minLength: 8)
                Button { Task { await model.remove([last.id]) }; withAnimation(.quick) { self.last = nil } } label: { Text("Undo").fontWeight(.semibold).frame(minWidth: 44, minHeight: 34, alignment: .trailing).contentShape(.rect) }
            } else {
                Button { isOpen = true } label: {
                    HStack(spacing: 14) {
                        if water + coffee == 0 { Text("Drinks today") }
                        if water > 0 { HStack(spacing: 5) { Image(systemName: "drop.fill").imageScale(.small); Text(verbatim: "\(water) ml") } }
                        if coffee > 0 { HStack(spacing: 5) { Image(systemName: "cup.and.saucer.fill").imageScale(.small); Text(verbatim: "\(coffee) mg") } }
                        Spacer(minLength: 0)
                        Image(systemName: "chevron.forward").font(.caption2.weight(.bold)).foregroundStyle(.tertiary)
                    }
                    .foregroundStyle(Color.soft).monospacedDigit().frame(minHeight: 34).contentShape(.rect)
                }
                .accessibilityHint("Drinks")
            }
        }
        .font(.subheadline.weight(.medium)).lineLimit(1).buttonStyle(SureTap())
        .task(id: last) { guard last != nil else { return }; try? await Task.sleep(for: .seconds(5)); if !Task.isCancelled { withAnimation(.quick) { last = nil } } }
        .sheet(isPresented: $isOpen) { NavigationStack { DrinksPage().toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { isOpen = false } } } }.environment(model) }
    }
}

extension Model {
    func caffeineEaten(on day: Date) -> Int { entries.filter { Calendar.current.isDate($0.date, inSameDayAs: day) }.reduce(0) { if case .caffeine(let mg) = $1.content { $0 + Int(mg) } else { $0 } } }
    func hasHabit(_ h: String, on day: Date) -> Bool { entries.contains { e in Calendar.current.isDate(e.date, inSameDayAs: day) && { if case .habit(h, true) = e.content { true } else { false } }() } }
}

/// A round button. Each tap shows a tick for a moment, and below stands what it comes to.
struct LogChip: View {
    let icon: String, name: String, amount: String?
    /// Whether a tap enters something right away.
    var answers = true
    let act: () -> Void
    @State private var isTicked = false
    @State private var taps = 0

    var body: some View {
        let isOn = amount != nil
        Button {
            act()
            guard answers else { return }
            taps += 1; withAnimation(.quick) { isTicked = true }
        } label: {
            VStack(spacing: 6) {
                Image(systemName: isTicked ? "checkmark" : icon).font(.body.weight(isTicked ? .bold : .medium)).contentTransition(.symbolEffect(.replace))
                    .foregroundStyle(isTicked ? AnyShapeStyle(Color(.systemBackground)) : AnyShapeStyle(.primary))
                    .frame(width: 46, height: 46)
                    .background { Circle().fill(Color.primary.opacity(isTicked ? 1 : 0.08)) }
                    .background { if taps > 0 { Ripple().id(taps) } }
                Text(verbatim: amount ?? name).font(.caption2.weight(isOn ? .semibold : .medium)).foregroundStyle(isOn ? Color.primary : Color.soft).monospacedDigit().contentTransition(.numericText())
            }
            .frame(maxWidth: .infinity).contentShape(.rect)
        }
        .buttonStyle(CardPress()).animation(.quick, value: amount)
        .accessibilityElement(children: .ignore).accessibilityLabel(Text(verbatim: name)).accessibilityValue(Text(verbatim: amount ?? "")).accessibilityAddTraits(.isButton)
        .task(id: taps) { guard taps > 0 else { return }; try? await Task.sleep(for: .seconds(0.9)); if !Task.isCancelled { withAnimation(.quick) { isTicked = false } } }
    }

    /// A ring that leaves the button once.
    private struct Ripple: View {
        @State private var isOut = false
        var body: some View { Circle().stroke(Color.primary, lineWidth: 1.5).scaleEffect(isOut ? 1.5 : 1).opacity(isOut ? 0 : 0.35).onAppear { withAnimation(.easeOut(duration: 0.55)) { isOut = true } } }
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
            SettingsForm(Text("Write it down")) {
                SettingsSection { TextField("2 coffees, 500 ml water, sauna", text: $typed, axis: .vertical).lineLimit(1...4).focused($isTyping) } footer: { Text("Drinks, weight, mood and the habits of your journal are recognized. Everything else becomes a note.") }
                if !found.isEmpty {
                    SettingsSection("Understood") { ForEach(found.indices, id: \.self) { i in HStack { Text(verbatim: Said.name(found[i])); Spacer(minLength: 6); if case .note = found[i] { Text("Note").foregroundStyle(Color.soft) } }.lineLimit(1) } }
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
