import Charts
import Engine
import Link
import SwiftUI
import Vault

extension Model {
    /// The fitness of the last weeks. Nil until enough days are known.
    var fitness: Fitness? { fitness(on: .now) }
    func fitness(on day: Date) -> Fitness? { Fitness(days.values.filter { !$0.isRunning() }.sorted { $0.day < $1.day }, on: Self.key(day), person: person) }
    var load: TrainingLoad? { TrainingLoad(Dictionary(days.values.compactMap { r in r.daily.strain.map { (r.day, $0) } }, uniquingKeysWith: { $1 }), on: Self.key(.now)) }
}

/// A soft shape that never quite settles, like colored light that is strongest at its edge and clears towards the middle, with fine dust drifting outwards in it. The calmer the shape, the younger the body.
/// It stands still when the person asked for less motion. As long as the age isn't known it is an empty circle.
struct AgeOrb: View {
    let age: Double?, own: Double
    /// How wide the shape itself is. Its glow goes beyond that.
    var size: CGFloat = 204
    @Environment(\.accessibilityReduceMotion) private var isStill
    @Environment(\.isColorful) private var isColorful
    @Environment(\.colorScheme) private var scheme
    @State private var isSeen = true

    private var isLarge: Bool { size > 160 }
    /// From the top of the shape to its bottom.
    private var light: (top: Color, bottom: Color) {
        guard isColorful else { return (Color(white: 0.85), Color(white: 0.55)) }
        let off = (age ?? own) - own
        return off < -0.5 ? (Color(dark: 0x9BF0C8, light: 0x5CC79A), Color(dark: 0x3FB6C9, light: 0x3E9FC4)) : off <= 0.5 ? (Color(dark: 0x8FD6F2, light: 0x58AEDC), Color(dark: 0x6F86E8, light: 0x6A7FD8)) : (Color(dark: 0xFFD08A, light: 0xEFA64C), Color(dark: 0xF0805E, light: 0xDE6B4E))
    }

    var body: some View {
        ZStack {
            if age == nil { Circle().fill(Color.primary.opacity(0.08)) } else {
                TimelineView(.animation(minimumInterval: 1 / 60, paused: isStill || !isSeen)) { time in
                    let t = isStill ? 4 : time.date.timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy: 100_000)
                    // Larger than its place, so that the glow isn't cut off.
                    Canvas { c, s in draw(&c, s, t) }.frame(width: size * 1.8, height: size * 1.8)
                }
                .frame(width: size, height: size)
            }
            VStack(spacing: 0) {
                Text(verbatim: age?.digits(1) ?? "–").font(.system(size: size * (isLarge ? 0.27 : 0.28), weight: .semibold)).monospacedDigit().contentTransition(.numericText())
                if isLarge { Text("Body age").font(.subheadline.weight(.medium)).foregroundStyle(Color.soft) }
            }
            .lineLimit(1)
        }
        .frame(width: size, height: size).accessibilityElement(children: .combine)
        .onAppear { isSeen = true }.onDisappear { isSeen = false }
    }

    private func draw(_ c: inout GraphicsContext, _ s: CGSize, _ t: Double) {
        let middle = CGPoint(x: s.width / 2, y: s.height / 2), r = size * 0.5, light = light, isDark = scheme == .dark
        // Older than the calendar makes it a little more restless.
        let unrest = 0.014 + 0.016 * min(max(((age ?? own) - own) / 8 + 0.4, 0), 1)
        let shape = Self.shape(middle, r * 0.97, unrest, t), box = CGRect(x: middle.x - r, y: middle.y - r, width: 2 * r, height: 2 * r)
        let wash = GraphicsContext.Shading.linearGradient(Gradient(colors: [light.top, light.bottom]), startPoint: CGPoint(x: box.midX, y: box.minY), endPoint: CGPoint(x: box.midX, y: box.maxY))
        c.drawLayer { g in g.opacity = (isDark ? 0.3 : 0.4) + 0.06 * sin(t * 0.6); g.addFilter(.blur(radius: r * 0.22)); g.stroke(shape, with: wash, lineWidth: r * 0.24) }
        // No outline and nothing dark in it: the page shows through, and the edge melts into the glow. The clear middle wanders, so the light does too.
        let clear = CGPoint(x: middle.x + cos(t * 0.31) * r * 0.08, y: middle.y + sin(t * 0.23) * r * 0.08)
        let fade = Gradient(stops: (0...10).map { i in let x = Double(i) / 10; return .init(color: .black.opacity(1 - 0.08 - 0.8 * pow(x, 2.6)), location: x) })
        c.drawLayer { o in
            o.addFilter(.blur(radius: r * 0.03))
            o.drawLayer { g in
                g.fill(shape, with: wash)
                g.blendMode = .destinationOut
                g.fill(Path(box.insetBy(dx: -r * 0.3, dy: -r * 0.3)), with: .radialGradient(fade, center: clear, startRadius: 0, endRadius: r * 1.04))
            }
        }
        c.drawLayer { g in
            g.clip(to: shape)
            for i in 0..<(isLarge ? 110 : 54) {
                let n = Double(i), way = (t * (0.035 + 0.02 * Self.chance(n)) + Self.chance(n + 0.5)).truncatingRemainder(dividingBy: 1), a = n * 2.39996 + t * 0.06
                let far = r * (0.3 + 0.75 * way), d = size * (0.004 + 0.004 * Self.chance(n + 0.25))
                g.fill(Path(ellipseIn: CGRect(x: middle.x + cos(a) * far - d, y: middle.y + sin(a) * far - d, width: 2 * d, height: 2 * d)), with: .color((isDark ? Color.white : light.bottom).opacity(0.45 * sin(.pi * way))))
            }
        }
    }

    /// A number from 0 to 1 that is always the same for a speck.
    private static func chance(_ n: Double) -> Double { let v = sin(n * 12.9898) * 43_758.5453; return v - v.rounded(.down) }

    /// A circle that two slow waves run around, each at its own pace, so that it never repeats.
    private static func shape(_ m: CGPoint, _ r: CGFloat, _ unrest: Double, _ t: Double) -> Path {
        Path { p in
            for i in 0..<120 {
                let a = Double(i) / 120 * 2 * .pi, wave = sin(2 * a + t * 0.42) + 0.7 * sin(3 * a - t * 0.56 + 1.3), far = r * (1 + unrest * wave)
                let q = CGPoint(x: m.x + cos(a) * far, y: m.y + sin(a) * far)
                if i == 0 { p.move(to: q) } else { p.addLine(to: q) }
            }
            p.closeSubpath()
        }
    }
}

struct BodyAgePage: View {
    @Environment(Model.self) private var model

    var body: some View {
        let f = model.fitness, own = model.person.age()
        SettingsForm(Text("Body age")) {
            if let f, let age = f.age {
                VStack(spacing: 14) {
                    AgeOrb(age: age, own: own)
                    Text(verbatim: Self.words(age - own)).font(.title3.weight(.semibold)).lineLimit(1).minimumScaleFactor(0.7)
                }
                .frame(maxWidth: .infinity).padding(.top, 12)
                AgingTile()
                SettingsSection {
                    ForEach(f.parts) { p in
                        HStack(spacing: 12) {
                            Image(systemName: p.kind.icon).foregroundStyle(Color.soft).frame(width: 24).accessibilityHidden(true)
                            Text(p.kind.name)
                            Spacer(minLength: 6)
                            Text(verbatim: signed(p.years)).fontWeight(.semibold).monospacedDigit()
                        }
                        .lineLimit(1).minimumScaleFactor(0.75).accessibilityElement(children: .combine)
                    }
                } header: { Text("What it is made of") } footer: { Text("In years. Minus makes you younger. Calculated from the last four weeks with findings from large studies. It is an estimate and not a medical result.") }
            } else { Empty(icon: "hourglass", title: "Not enough days yet", text: "Wear the band for about two weeks, also at night.") }
        }
    }

    private func signed(_ y: Double) -> String { abs(y) < 0.05 ? "0" : (y > 0 ? "+" : "−") + abs(y).digits(1) }
    static func words(_ d: Double) -> String { abs(d) < 0.5 ? tr("Same as your age") : d < 0 ? tr("\(abs(d).digits(1)) years younger") : tr("\(d.digits(1)) years older") }
}

/// How fast the body ages right now, with the age of the last months.
private struct AgingTile: View {
    @Environment(Model.self) private var model
    @Environment(\.tones) private var tones
    @State private var pace: Double?
    @State private var ages: [FlowChart.Point] = []
    @State private var isKnown = false

    var body: some View {
        VStack(spacing: 10) {
            if isKnown {
                Tile("Pace of aging", "gauge.with.needle") {
                    Headline(value: pace.map { $0.digits(1) + "×" } ?? "–", caption: pace.map { $0 < 0 ? tr("getting younger") : $0 < 0.9 ? tr("slower than the calendar") : $0 <= 1.1 ? tr("as fast as the calendar") : tr("faster than the calendar") } ?? tr("After about two months"), isWide: true)
                    if ages.count > 3 { FlowChart(points: ages, color: tones(.health), height: 96, ends: (ages[0].at.formatted(.inApp.day().month(.abbreviated)), ages[ages.count - 1].at.formatted(.inApp.day().month(.abbreviated))), least: 3) }
                }
                Note("1.0 is one year in a year. It asks where half a year like your last four weeks would lead, compared with your last six months. The line is your body age.")
            }
        }
        .task {
            let all = model.days.values.filter { !$0.isRunning() }.sorted { $0.day < $1.day }, today = Calendar.current.startOfDay(for: .now), person = model.person
            let found = await Task.detached(priority: .userInitiated) { () -> (Double?, [FlowChart.Point]) in
                (Fitness.pace(all, on: Model.key(today), person: person), (0..<18).reversed().compactMap { w in
                    guard let d = Calendar.current.date(byAdding: .day, value: -7 * w, to: today), let a = Fitness(all, on: Model.key(d), person: person)?.age else { return nil }
                    return .init(at: d, value: a)
                })
            }.value
            withAnimation(.fade) { (pace, ages) = found; isKnown = true }
        }
    }
}

extension Fitness.Part.Kind {
    var name: LocalizedStringKey { switch self { case .resting: "Resting pulse"; case .oxygen: "VO₂max"; case .sleep: "Sleep"; case .regularity: "Regularity"; case .variability: "HRV"; case .steps: "Steps" } }
    var icon: String { switch self { case .resting: "heart.fill"; case .oxygen: "wind"; case .sleep: "moon.fill"; case .regularity: "clock.fill"; case .variability: "waveform.path.ecg"; case .steps: "figure.walk" } }
}

/// What a page shows while there is nothing on it.
struct Empty: View {
    let icon: String, title: LocalizedStringKey, text: LocalizedStringKey
    var body: some View {
        VStack(spacing: 10) {
            Image(systemName: icon).font(.system(size: 34)).foregroundStyle(Color.soft).accessibilityHidden(true)
            Text(title).font(.title3.weight(.semibold)).lineLimit(1).minimumScaleFactor(0.7)
            Text(text).font(.subheadline).foregroundStyle(Color.soft).multilineTextAlignment(.center)
        }
        .frame(maxWidth: .infinity).padding(.top, 60).padding(.horizontal, 20).accessibilityElement(children: .combine)
    }
}

/// How hard the last week was for the body, against what it is used to.
struct LoadPage: View {
    @Environment(Model.self) private var model
    @Environment(\.tones) private var tones
    var body: some View {
        SettingsForm(Text("Training load")) {
            if let load = model.load {
                let top = max(load.week, load.month, 1) * 1.15
                VStack(spacing: 10) {
                    Tile("Training load", "chart.bar.fill") {
                        Text(load.standing.name).font(.title.weight(.semibold)).lineLimit(1).minimumScaleFactor(0.6)
                        RangeBar(place: (load.ratio - 0.4) / 1.4, usual: (0.8 - 0.4) / 1.4...(1.3 - 0.4) / 1.4, color: tones(.strain)).padding(.vertical, 4)
                        HStack(spacing: 20) {
                            CompareLine(name: tr("7 days"), value: load.week, top: top, color: tones(.strain))
                            CompareLine(name: tr("4 weeks"), value: load.month, top: top, color: Color.primary.opacity(0.35))
                        }
                    }
                    Note("Your average daily strain this week against the last four weeks. Large jumps are what the body copes with least.")
                }
                WeeksCard("Strain", tone: .strain, value: { Score.strain.value($0) }) { $0.digits(1) }
            } else { Empty(icon: "chart.bar.fill", title: "Not enough days yet", text: "Wear the band for about two weeks, also at night.") }
        }
    }
}

struct FitnessPage: View {
    @Environment(Model.self) private var model
    @Environment(\.tones) private var tones
    /// The VO₂max at the end of each of the last weeks.
    @State private var oxygen: [FlowChart.Point] = []

    var body: some View {
        let f = model.fitness
        SettingsForm(Text("Fitness")) {
            if f == nil { Empty(icon: "figure.run", title: "Not enough days yet", text: "Wear the band for about two weeks, also at night.") }
            if let f {
                VStack(spacing: 10) {
                    Tile("VO₂max", "lungs.fill") {
                        Headline(value: f.oxygen.digits(1), caption: tr("usually \(f.usualOxygen.digits(1))") + " · " + tr("at your age"), isWide: true)
                        if oxygen.count > 2 {
                            FlowChart(points: oxygen, color: tones(.health), height: 96, ends: (oxygen[0].at.formatted(.inApp.day().month(.abbreviated)), oxygen[oxygen.count - 1].at.formatted(.inApp.day().month(.abbreviated))), least: 5)
                        }
                    }
                    if f.isMeasured { Note("Estimated from your resting heart rate, activity, age and waist, in ml per kg and minute.") } else { Note("Estimated from your resting heart rate, activity and age, in ml per kg and minute. With your waist in the profile it gets better.") }
                }
            }
        }
        .task {
            let all = model.days.values.filter { !$0.isRunning() }.sorted { $0.day < $1.day }, today = Calendar.current.startOfDay(for: .now)
            oxygen = (0..<12).reversed().compactMap { w in
                guard let d = Calendar.current.date(byAdding: .day, value: -7 * w, to: today), let f = Fitness(all, on: Model.key(d), person: model.person) else { return nil }
                return .init(at: d, value: f.oxygen)
            }
        }
    }
}

/// A line with the usual part marked, and a dot where the value is now. All places go from 0 to 1.
struct RangeBar: View {
    let place: Double, usual: ClosedRange<Double>, color: Color
    var body: some View {
        GeometryReader { s in
            let w = s.size.width
            ZStack(alignment: .leading) {
                Capsule().fill(Color.primary.opacity(0.08)).frame(height: 8)
                Capsule().fill(color.opacity(0.35)).frame(width: w * (usual.upperBound - usual.lowerBound), height: 8).offset(x: w * usual.lowerBound)
                Circle().fill(color).frame(width: 16, height: 16).offset(x: (w - 16) * min(max(place, 0), 1))
            }
        }
        .frame(height: 16).accessibilityHidden(true)
    }
}

extension TrainingLoad.Standing {
    var word: String { switch self { case .less: tr("Less than usual"); case .usual: tr("As usual"); case .more: tr("More than usual"); case .muchMore: tr("Much more than usual") } }
    var name: LocalizedStringKey { switch self { case .less: "Less than usual"; case .usual: "As usual"; case .more: "More than usual"; case .muchMore: "Much more than usual" } }
}

// MARK: Measuring

/// One minute of calm, and then the heart rate variability of that minute.
struct VariabilityPage: View {
    @Environment(Model.self) private var model
    @State private var beats: [Double] = []
    @State private var began: Date?
    @State private var result: (ms: Double, bpm: Double)?
    @State private var hasFailed = false
    private static let length = 60.0

    private var earlier: [(id: UUID, at: Date, ms: Double)] { model.entries.compactMap { e in if case .variability(let ms, _) = e.content { (e.id, Date(timeIntervalSince1970: Double(e.at)), ms) } else { nil } } }

    var body: some View {
        let strap = model.strap
        SettingsForm(Text("Measure HRV")) {
            TimelineView(.periodic(from: .now, by: 0.5)) { time in
                let gone = began.map { min(time.date.timeIntervalSince($0), Self.length) } ?? 0
                ZStack {
                    Circle().stroke(Color.primary.opacity(0.12), lineWidth: 14)
                    Circle().trim(from: 0, to: result != nil ? 1 : gone / Self.length).stroke(Color.primary.opacity(0.8), style: StrokeStyle(lineWidth: 14, lineCap: .round)).rotationEffect(.degrees(-90)).animation(.linear(duration: 0.5), value: gone)
                    VStack(spacing: 2) {
                        if let result { Figure("\(result.ms.digits(0)) ms", font: .system(size: 46), unit: .title3); Text(verbatim: "\(result.bpm.digits(0)) bpm").foregroundStyle(Color.soft) }
                        else if began != nil { Figure(Int(Self.length - gone).formatted(), font: .system(size: 46)); Text(verbatim: strap.beat.map { "\($0) bpm" } ?? "–").foregroundStyle(Color.soft) }
                        else { Image(systemName: "waveform.path.ecg").font(.system(size: 44)).foregroundStyle(Color.soft) }
                    }
                    .monospacedDigit()
                }
                .frame(width: 190, height: 190)
                .onChange(of: gone >= Self.length) { if gone >= Self.length { finish() } }
            }
            .frame(maxWidth: .infinity).padding(.top, 16)
            VStack(spacing: 12) {
                if began != nil { MainButton("Stop", "stop.fill") { stop() } }
                else { MainButton(result == nil ? "Start" : "Measure again", "play.fill") { start() }.disabled(strap.state != .connected) }
                if hasFailed { Note("Too few clean beats. Keep your arm still and wear the band a little tighter.") }
                else if strap.state != .connected { Note("The band has to be connected for this.") }
                else { Note("Sit still and breathe calmly for one minute. It is best at the same time each day.") }
            }
            EntryLine(title: "Earlier", points: earlier.map { ($0.at, $0.ms) }, tone: .health) { "\($0.digits(0)) ms" }
        }
        .onDisappear(perform: stop)
    }

    private func start() {
        beats = []; result = nil; hasFailed = false; began = .now
        model.strap.beats = { beats += $0 }
        model.strap.setLive(true)
        UIApplication.shared.isIdleTimerDisabled = true
    }
    private func stop() {
        guard began != nil else { return }
        began = nil; model.strap.beats = { _ in }; model.strap.setLive(false); UIApplication.shared.isIdleTimerDisabled = false
    }
    private func finish() {
        guard began != nil else { return }
        stop()
        if let r = Measurement.variability(beats) { result = r; Task { await model.put(.variability(ms: r.ms, bpm: r.bpm)) } } else { hasFailed = true }
    }
}

struct HeartTracePage: View {
    /// Only the MG can record one. Those that are there stay reachable with any band.
    static func isThere(_ model: Model) -> Bool {
        model.strap.paired?.model?.uppercased().contains("MG") == true || model.entries.contains { if case .heart = $0.content { true } else { false } }
    }
    @Environment(Model.self) private var model
    @AppStorage("wearsLeft") private var isLeft = true

    private var earlier: [(id: UUID, at: Date, trace: HeartTrace)] { model.entries.compactMap { e in if case .heart(let t) = e.content { (e.id, Date(timeIntervalSince1970: Double(e.at)), t) } else { nil } } }

    var body: some View {
        let strap = model.strap, trace = strap.trace, isBusy = trace.map { !$0.isOver } ?? false
        let canRecord = strap.state == .connected && (model.showsSample || strap.paired?.model?.uppercased().contains("MG") == true)
        SettingsForm(Text("ECG")) {
            if let trace {
                switch trace {
                case .preparing: SettingsSection { HStack(spacing: 10) { ProgressView(); Text("One moment") } }
                case .waiting: SettingsSection { HStack(spacing: 10) { ProgressView(); Text("Hold the clasp with two fingers") } }
                case .running(let percent, let pulse, let samples): VStack(spacing: 14) { TraceLine(samples: Array(samples.suffix(400)), height: 150); ProgressView(value: Double(percent), total: 100); Text(verbatim: "\(pulse) bpm").foregroundStyle(Color.soft).monospacedDigit() }
                case .done(let result, let pulse, let samples): TraceCard(trace: HeartTrace(result: result, pulse: pulse, samples: samples), at: .now)
                case .failed(let why): SettingsSection { Text(words(why)) }
                }
            }
            if !isBusy { SettingsSection { RowPicker("Band on", selection: $isLeft) { Text("Left wrist").tag(true); Text("Right wrist").tag(false) } } }
            VStack(spacing: 12) {
                if isBusy { MainButton("Stop", "stop.fill") { strap.stopTrace() } }
                else { MainButton("Record", "waveform.path.ecg") { strap.startTrace(leftWrist: isLeft) }.disabled(!canRecord) }
                if canRecord || isBusy { Note("Experimental. The result is what the band itself says. This is not a medical device: with chest pain or if you feel unwell, call for help.") }
                else { Note("Only the WHOOP MG can record an ECG, and it has to be connected.") }
            }
            if !earlier.isEmpty {
                SettingsSection("Earlier") {
                    ForEach(earlier, id: \.id) { e in
                        PageLink { SettingsForm(Text("ECG")) { TraceCard(trace: e.trace, at: e.at); RemoveButton(id: e.id) } } label: {
                            LabeledContent { Text(verbatim: e.at.formatted(.inApp.day().month(.abbreviated).hour().minute())) } label: { Text(TraceCard.name(e.trace.result)) }.lineLimit(1).minimumScaleFactor(0.75)
                        }
                    }
                }
            }
        }
        .onChange(of: trace) { if case .done(let result, let pulse, let samples) = strap.trace { Task { await model.put(.heart(HeartTrace(result: result, pulse: pulse, samples: samples))) } } }
        .onDisappear { if strap.trace.map({ !$0.isOver }) ?? false { strap.stopTrace() }; strap.forgetTrace() }
    }

    private func words(_ f: Trace.Failure) -> LocalizedStringKey {
        switch f {
        case .refused: "The band refused the recording."; case .noTouch: "No finger was on the clasp."; case .letGo: "The finger left the clasp too early."
        case .unreadable: "The recording can't be read. Try again and keep still."; case .lost: "The connection was lost."; case .stopped: "Stopped"
        }
    }
}

private struct TraceCard: View {
    let trace: HeartTrace, at: Date
    @State private var pdf: URL?
    static func name(_ result: String) -> LocalizedStringKey {
        switch result {
        case "sinusRhythm": "Sinus rhythm"; case "lowHeartRate": "Low heart rate"; case "possibleAfib": "Possible atrial fibrillation"; case "afibHighHeartRate": "Possible atrial fibrillation, high heart rate"
        case "highHeartRate": "High heart rate"; case "highHeartRateNoAfib": "High heart rate, no atrial fibrillation"; case "inconclusive": "Inconclusive"; default: "Unreadable"
        }
    }
    var body: some View {
        Card {
            Text(Self.name(trace.result)).font(.title3.weight(.semibold)).lineLimit(1).minimumScaleFactor(0.6)
            Text(verbatim: "\(trace.pulse) bpm, \(at.formatted(.inApp.day().month(.abbreviated).hour().minute()))").font(.footnote).foregroundStyle(Color.soft).monospacedDigit()
            // The whole recording in rows of ten seconds, as on paper.
            ForEach(Array(stride(from: 0, to: trace.samples.count, by: trace.rate * 10)), id: \.self) { i in TraceLine(samples: Array(trace.samples[i..<min(i + trace.rate * 10, trace.samples.count)]), full: trace.rate * 10, height: 84) }
        }
        SettingsSection { if let pdf { ShareLink(item: pdf) { Text("Share as PDF") } } else { Text("Share as PDF").foregroundStyle(Color.soft) } }
            .task { pdf = TracePaper.file(trace, at) }
    }
}

/// The recording on a sheet of A4 lying on its side, at the usual 25 mm for each second.
private struct TracePaper: View {
    let trace: HeartTrace, at: Date
    private static let mm = 72 / 25.4, size = CGSize(width: 842, height: 595)

    @MainActor static func file(_ trace: HeartTrace, _ at: Date) -> URL? {
        Paper.pdf(TracePaper(trace: trace, at: at), size: size, name: "ECG \(Model.key(at)) \(at.formatted(.verbatim("\(hour: .twoDigits(clock: .twentyFourHour, hourCycle: .zeroBased))\(minute: .twoDigits)", timeZone: .current, calendar: .current)))")
    }

    var body: some View {
        let row = trace.rate * 10, low = trace.samples.min() ?? 0, high = max(trace.samples.max() ?? 1, low + 1), starts = Array(stride(from: 0, to: trace.samples.count, by: max(row, 1)).prefix(4)), tall = 30 * Self.mm
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .firstTextBaseline, spacing: 14) {
                Text("ECG").font(.system(size: 22, weight: .bold))
                Text(TraceCard.name(trace.result)).font(.system(size: 15, weight: .semibold))
                Spacer(minLength: 0)
                Text(verbatim: "\(trace.pulse) bpm   \(at.formatted(.inApp.day().month(.wide).year().hour().minute()))").font(.system(size: 13)).monospacedDigit()
            }
            .lineLimit(1)
            ForEach(starts, id: \.self) { i in
                Canvas { c, s in
                    var thin = Path(), thick = Path()
                    for n in 0...250 { let x = Double(n) * Self.mm; if n % 5 == 0 { thick.move(to: .init(x: x, y: 0)); thick.addLine(to: .init(x: x, y: s.height)) } else { thin.move(to: .init(x: x, y: 0)); thin.addLine(to: .init(x: x, y: s.height)) } }
                    for n in 0...30 { let y = Double(n) * Self.mm; if n % 5 == 0 { thick.move(to: .init(x: 0, y: y)); thick.addLine(to: .init(x: s.width, y: y)) } else { thin.move(to: .init(x: 0, y: y)); thin.addLine(to: .init(x: s.width, y: y)) } }
                    c.stroke(thin, with: .color(red: 1, green: 0.86, blue: 0.86), lineWidth: 0.3); c.stroke(thick, with: .color(red: 0.97, green: 0.68, blue: 0.68), lineWidth: 0.5)
                    let part = trace.samples[i..<min(i + row, trace.samples.count)]
                    c.stroke(Path { p in for (n, v) in part.enumerated() { let q = CGPoint(x: Double(n) / Double(trace.rate) * 25 * Self.mm, y: s.height * (0.92 - 0.84 * Double(v - low) / Double(high - low))); if n == 0 { p.move(to: q) } else { p.addLine(to: q) } } }, with: .color(.black), style: StrokeStyle(lineWidth: 0.8, lineJoin: .round))
                }
                .frame(width: 250 * Self.mm, height: tall)
            }
            Text("25 mm for each second. The height has no scale. Recorded by a band and not by a medical device; the result is what the band itself says.").font(.system(size: 10)).foregroundStyle(.gray)
            Spacer(minLength: 0)
        }
        .foregroundStyle(.black).padding(.horizontal, (842 - 250 * Self.mm) / 2).padding(.vertical, 40).environment(\.layoutDirection, .leftToRight)
    }
}

private struct TraceLine: View {
    let samples: [Int]
    var full = 400, height: CGFloat = 90
    @Environment(\.tones) private var tones
    var body: some View {
        Canvas { c, s in
            for x in stride(from: 0, through: s.width, by: s.width / 20) { c.stroke(Path { $0.move(to: .init(x: x, y: 0)); $0.addLine(to: .init(x: x, y: s.height)) }, with: .color(.primary.opacity(0.06)), lineWidth: 1) }
            guard let low = samples.min(), let high = samples.max(), high > low else { return }
            let line = Path { p in for (i, v) in samples.enumerated() { let at = CGPoint(x: s.width * Double(i) / Double(max(full - 1, 1)), y: s.height * (0.94 - 0.88 * Double(v - low) / Double(high - low))); if i == 0 { p.move(to: at) } else { p.addLine(to: at) } } }
            c.stroke(line, with: .color(tones(.heart)), style: StrokeStyle(lineWidth: 1.4, lineJoin: .round))
        }
        .frame(height: height).environment(\.layoutDirection, .leftToRight).accessibilityHidden(true)
    }
}

#if DEBUG
/// A made-up recording, to look at the card and its PDF.
struct TraceTried: View {
    private static let trace = HeartTrace(result: "sinus", pulse: 72, samples: (0..<3_000).map { i in
        let t = (Double(i) / 100).truncatingRemainder(dividingBy: 60.0 / 72)
        func bump(_ at: Double, _ wide: Double, _ high: Double) -> Double { high * exp(-pow((t - at) / wide, 2)) }
        return Int(bump(0.12, 0.025, 120) + bump(0.235, 0.01, -110) + bump(0.26, 0.012, 1_000) + bump(0.29, 0.012, -220) + bump(0.5, 0.045, 240) + 12 * sin(Double(i) / 40))
    })
    var body: some View { SettingsForm(Text("ECG")) { TraceCard(trace: Self.trace, at: .now) } }
}
#endif
