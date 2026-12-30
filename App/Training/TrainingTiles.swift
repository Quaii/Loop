import Engine
import SwiftUI
import Vault
import Analytics

/// The minutes in each zone in the week of the picked day.
struct WeekZones: View {
    let day: Date
    @Environment(Model.self) private var model
    @Environment(\.tones) private var tones
    /// The minutes in each of the five zones during the week of the day.
    @MainActor private static func minutes(_ model: Model, _ day: Date) -> [Double] {
        let week = Calendar.current.dateInterval(of: .weekOfYear, for: day), all = model.days.filter { week?.contains($0.key) == true && $0.key != week?.end }.compactMap(\.value.zones).filter { $0.count == 6 }
        return (1...5).map { z in all.reduce(0.0) { $0 + Double($1[z]) } }
    }
    @MainActor static func has(_ model: Model, _ day: Date) -> Bool { minutes(model, day).contains { $0 > 0 } }
    var body: some View {
        let minutes = Self.minutes(model, day), top = max(minutes.max() ?? 0, 1)
        if minutes.contains(where: { $0 > 0 }) {
            NavigationLink { ZonesPage() } label: {
                Tile("Heart rate zones", "heart.fill", detail: tr("This week")) {
                    VStack(spacing: 9) {
                        ForEach((0..<5).reversed(), id: \.self) { i in
                            HStack(spacing: 10) {
                                Text("Zone \(i + 1)").foregroundStyle(Color.soft).frame(width: 64, alignment: .leading)
                                Gauge(part: minutes[i] / top, color: tones(.heart).opacity(tones.isOn ? 0.4 + 0.15 * Double(i) : 1), height: 6)
                                Text(verbatim: minutes[i].hoursAndMinutes).fontWeight(.semibold).monospacedDigit().frame(width: 72, alignment: .trailing)
                            }
                            .font(.subheadline).lineLimit(1).minimumScaleFactor(0.7)
                        }
                    }
                    .padding(.top, 5)
                }
            }
            .buttonStyle(CardPress())
        }
    }
}

struct FitnessTile: View {
    @Environment(Model.self) private var model
    var body: some View {
        if let f = model.fitness {
            NavigationLink { FitnessPage() } label: {
                Tile("Fitness", "lungs.fill", detail: "VO₂max") { Headline(value: f.oxygen.digits(1), caption: tr("usually \(f.usualOxygen.digits(1))") + " · " + tr("at your age"), isWide: true, font: .title2) }
            }
            .buttonStyle(CardPress())
        }
    }
}

/// How far the goals of the day are. A weight isn't reached in a day, so it is only on the page itself.
struct GoalsTile: View {
    let day: Date
    @Environment(Model.self) private var model
    @Environment(\.tones) private var tones
    var body: some View {
        let goals = model.wishes.goals.filter { $0.kind != .protein && $0.kind != .weight }, now = goals.map { model.reached($0.kind, on: day) ?? 0 }
        NavigationLink { GoalsPage() } label: {
            Tile("Goals", "target", detail: goals.isEmpty ? "" : "\(goals.indices.count { now[$0] >= goals[$0].target }) / \(goals.count)") {
                if goals.isEmpty { Text("Set yourself a goal").font(.headline).lineLimit(1).minimumScaleFactor(0.7) }
                else {
                    VStack(spacing: 11) {
                        ForEach(goals.indices, id: \.self) { i in
                            let g = goals[i]
                            VStack(spacing: 6) {
                                HStack(spacing: 6) {
                                    Text(g.kind.name); Spacer(minLength: 6)
                                    Text(verbatim: g.kind.text(now[i])).fontWeight(.semibold)
                                    Text(verbatim: "/ " + g.kind.text(g.target)).foregroundStyle(Color.soft)
                                }
                                .font(.subheadline).monospacedDigit().lineLimit(1).minimumScaleFactor(0.65)
                                Gauge(part: now[i] / max(g.target, 1), color: tones(g.kind.tone))
                            }
                        }
                    }
                    .padding(.top, 5)
                }
            }
        }
        .buttonStyle(CardPress())
    }
}

/// Half a year with a small square for each day. The longer the training, the brighter it is. A tap picks a day, and from there it goes to the workout.
struct HalfYear: View {
    @Environment(Model.self) private var model
    @Environment(\.tones) private var tones
    @State private var minutes: [Double] = []
    @State private var picked: Int?
    private static let weeks = 26, gap: CGFloat = 3

    private var first: Date {
        let c = Calendar.current, week = c.dateInterval(of: .weekOfYear, for: .now)?.start ?? c.startOfDay(for: .now)
        return c.date(byAdding: .weekOfYear, value: 1 - Self.weeks, to: week) ?? week
    }
    private func date(_ i: Int) -> Date { Calendar.current.date(byAdding: .day, value: i, to: first) ?? first }

    var body: some View {
        let workout = picked.flatMap { model.workouts(on: date($0)).max { $0.endTs - $0.startTs < $1.endTs - $1.startTs } }
        Tile("Half a year", "square.grid.3x3.fill") {
            HStack(spacing: 6) {
                if let picked, minutes.indices.contains(picked) { Headline(value: minutes[picked] > 0 ? minutes[picked].hoursAndMinutes : "–", caption: date(picked).formatted(.inApp.weekday(.abbreviated).day().month(.abbreviated)), isWide: true, font: .title2) }
                else { Headline(value: minutes.count { $0 > 0 }.formatted(), caption: tr("days with training"), isWide: true, font: .title2) }
                if let workout {
                    NavigationLink { WorkoutPage(workout: workout) } label: { HStack(spacing: 5) { Text(verbatim: workout.name).font(.subheadline.weight(.semibold)); CardChevron() }.lineLimit(1).frame(minHeight: 34).contentShape(.rect) }.buttonStyle(CardPress())
                }
            }
            .frame(height: 34)
            GeometryReader { s in
                let step = (s.size.width + Self.gap) / CGFloat(Self.weeks), side = step - Self.gap
                Canvas { c, _ in
                    for i in minutes.indices {
                        let r = CGRect(x: CGFloat(i / 7) * step, y: CGFloat(i % 7) * step, width: side, height: side), p = Path(roundedRect: r, cornerRadius: side * 0.28), m = minutes[i]
                        c.fill(p, with: .color(m <= 0 ? Color.primary.opacity(0.09) : tones(.strain).opacity(m < 30 ? 0.4 : m < 60 ? 0.7 : 1)))
                        if i == picked { c.stroke(Path(roundedRect: r.insetBy(dx: -1, dy: -1), cornerRadius: side * 0.32), with: .color(.primary), lineWidth: 1.5) }
                    }
                }
                .contentShape(.rect)
                .onTapGesture { at in
                    let i = min(max(Int(at.x / step), 0), Self.weeks - 1) * 7 + min(max(Int(at.y / step), 0), 6)
                    withAnimation(.quick) { picked = minutes.indices.contains(i) && i != picked ? i : nil }
                }
            }
            .aspectRatio(CGFloat(Self.weeks) / 7, contentMode: .fit).padding(.top, 2).environment(\.layoutDirection, .leftToRight)
            .accessibilityElement().accessibilityLabel("Half a year").accessibilityValue(Text("\(minutes.count { $0 > 0 }) days with training"))
        }
        .haptic(.selection, trigger: picked)
        // Asking for the days as well makes it count anew once more of them are there.
        .task(id: "\(model.days.count) \(model.daysStamp) \(model.entries.count)") {
            let last = Calendar.current.dateComponents([.day], from: first, to: .now).day ?? 0
            minutes = (0...max(last, 0)).map { i in model.workouts(on: date(i)).reduce(0) { $0 + Double($1.endTs - $1.startTs) / 60 } }
        }
    }
}

/// The band found something that looks like a workout, and nobody has said what it was. Only in the part about training, and only for a week.
struct AskWorkout: View {
    let workout: WorkoutRow, record: DayRecord
    @Environment(Model.self) private var model
    @State private var picksMore = false
    @State private var sport = ""

    static func isOpen(_ w: WorkoutRow, _ r: DayRecord) -> Bool { r.origin == .band && w.source == "band" && w.sport.isEmpty && Date.now.timeIntervalSince(w.endTs.date) < 7 * 86_400 }

    var body: some View {
        let time = workout.startTs..<max(workout.startTs + 1, workout.endTs)
        HStack(spacing: 10) {
            Text("Was this a workout?").font(.subheadline.weight(.medium)).lineLimit(1).minimumScaleFactor(0.7)
            Spacer(minLength: 4)
            Button { Task { await model.delete(workout, from: record) } } label: { pill("No") }.buttonStyle(CardPress())
            Menu {
                ForEach(model.usualSports(6), id: \.self) { s in Button(Sports.name(s), systemImage: Sports.icon(s)) { name(s, time) } }
                Button("More", systemImage: "ellipsis") { picksMore = true }
            } label: { pill("Yes") }.fixedSize()
        }
        .padding(.leading, 16).padding(.trailing, 10).frame(minHeight: 56).cardSurface()
        .disabled(model.isCalculating).opacity(model.isCalculating ? 0.6 : 1)
        .sheet(isPresented: $picksMore) { NavigationStack { SportChoice(sport: $sport) }.environment(model) }
        .onChange(of: sport) { if !sport.isEmpty { name(sport, time) } }
    }
    private func pill(_ t: LocalizedStringKey) -> some View { Text(t).font(.subheadline.weight(.semibold)).padding(.horizontal, 16).frame(height: 36).background(Color.primary.opacity(0.1), in: .capsule).contentShape(.capsule) }
    private func name(_ s: String, _ time: Range<Int>) { change { c in c.names.removeAll { $0.time.overlaps(time) }; c.names.append(.init(time: time, name: s)) } }
    private func change(_ what: @escaping (inout Correction) -> Void) { Task { await model.correct(record, what) } }
}

/// The ups and downs of a route from its start to its end.
struct Hills: View {
    let route: Route
    @Environment(\.tones) private var tones
    @State private var touched: Date?

    /// The chart works with times, so a meter is a second here.
    private var points: [FlowChart.Point] {
        var way = 0.0, all: [(Double, Double)] = []
        for (i, p) in route.points.enumerated() { if i > 0 { way += Route.meters(route.points[i - 1], p) }; all.append((way, p.alt)) }
        guard way > 0 else { return [] }
        // At most a hundred places, each the average of its part, because the receiver's height trembles.
        return Dictionary(grouping: all) { min(Int($0.0 / way * 100), 99) }.sorted { $0.key < $1.key }.map { k, v in .init(at: Date(timeIntervalSince1970: (Double(k) + 0.5) / 100 * way), value: v.reduce(0) { $0 + $1.1 } / Double(v.count)) }
    }
    private func height(_ m: Double) -> String { Units.isImperial(Units.distance) ? "\((m * 3.28084).digits(0)) ft" : "\(m.digits(0)) m" }

    var body: some View {
        let points = points
        if route.climb >= 10, points.count > 5, let last = points.last {
            let picked = touched.flatMap { t in points.min { abs($0.at.timeIntervalSince(t)) < abs($1.at.timeIntervalSince(t)) } }
            Tile("Elevation", "mountain.2.fill") {
                Headline(value: picked.map { height($0.value) } ?? height(route.climb), caption: picked.map { Model.distance($0.at.timeIntervalSince1970) } ?? tr("of climb"), isWide: true, font: .title2)
                FlowChart(points: points, color: tones(.steps), height: 96, ends: (Model.distance(0), Model.distance(max(route.meters, last.at.timeIntervalSince1970))), margin: 14, touched: $touched, least: 30)
            }
        }
    }
}
