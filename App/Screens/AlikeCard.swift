import Engine
import SwiftUI
import Vault
import Analytics

/// The past nights most like this one, and the days after them.
struct AlikeCard: View {
    let alike: AlikeNights
    var body: some View {
        SettingsSection {
            VStack(spacing: 12) {
                row(Text("Night"), Text("Strain"), Text("Stress"), Text("Next recovery")).font(.footnote).foregroundStyle(Color.soft)
                ForEach(alike.nights) { n in
                    if let day = Model.date(n.day) {
                        NavigationLink { ScorePage(score: .sleep, day: day) } label: {
                            row(Text(verbatim: day.formatted(.inApp.weekday(.abbreviated).day().month(.abbreviated))), figure(n.strain, 1), figure(n.stress, 1), figure(n.next, 0, " %")).contentShape(.rect)
                        }
                        .buttonStyle(.plain)
                    }
                }
                Divider()
                row(Text("On average"), figure(alike.average(\.strain), 1), figure(alike.average(\.stress), 1), figure(alike.average(\.next), 0, " %")).fontWeight(.semibold)
            }
            .monospacedDigit().padding(.vertical, 4)
        } header: { Text("Nights like this one") } footer: { Text("The three most alike, by length, stages, heart and bedtime, and how the days after them went.") }
    }
    private func figure(_ v: Double?, _ places: Int, _ unit: String = "") -> Text { Text(verbatim: v.map { $0.digits(places) + unit } ?? "–") }
    private func row(_ a: Text, _ b: Text, _ c: Text, _ d: Text) -> some View {
        HStack(spacing: 8) { a.frame(maxWidth: .infinity, alignment: .leading); b.frame(width: 58, alignment: .trailing); c.frame(width: 58, alignment: .trailing); d.frame(width: 92, alignment: .trailing) }
            .lineLimit(1).minimumScaleFactor(0.65).accessibilityElement(children: .combine)
    }
}

extension Model {
    func alike(_ r: DayRecord) -> AlikeNights? { r.isRunning() ? nil : AlikeNights(r, in: Array(days.values), ill: illDays) }

    /// Nights clearly below what was usual, each with what most likely went with it.
    func oddNights(in span: ClosedRange<Date>, least: Double, _ value: @escaping (DayRecord) -> Double?) -> [Date: String?] {
        let from = span.lowerBound.addingTimeInterval(-29 * 86_400), ill = illDays
        let near = days.filter { $0.key >= from && $0.key <= span.upperBound && !$0.value.isRunning() }
        let odd = OddNights.find(Array(near.values), least: least, value)
        guard !odd.isEmpty else { return [:] }
        let said = answers, known = influences()
        return Dictionary(uniqueKeysWithValues: near.filter { span.contains($0.key) && odd.contains($0.value.day) }.map { day, r in
            // Their own answer first, then what was measured.
            (day, ill.contains(r.day) ? Habits.name("ill") : OddNights.cause(r.day, answers: said, influences: known).map(Habits.name) ?? measured(day, r))
        })
    }

    private func measured(_ day: Date, _ r: DayRecord) -> String? {
        guard let night = r.night else { return nil }
        let evening = Calendar.current.date(byAdding: .day, value: -1, to: day) ?? day
        if (workouts(on: evening) + workouts(on: day)).contains(where: { $0.endTs < night.lowerBound && night.lowerBound - $0.endTs < 3 * 3_600 }) { return Habits.name("lateWorkout") }
        if caffeine(at: night.lowerBound.date) >= 40 { return Habits.name("lateCaffeine") }
        if let c = bodyClock, Int((Double(night.lowerBound) - day.timeIntervalSince1970) / 60) - c.asleep >= 75 { return tr("Late to bed") }
        return nil
    }

    var slowChange: SlowChange? { days.keys.max().flatMap { SlowChange(until: Self.key($0), Array(days.values), ill: illDays, cycle: cycle) } }

    /// How the pulse fell after a workout, and what is usual after the last hard ones before it.
    func pulseDrop(_ w: WorkoutRow) async -> (now: PulseDrop, usual: [Double?])? {
        guard let health = shownHealth else { return nil }
        let rest = usual(before: Calendar.current.startOfDay(for: w.startTs.date)) { $0.daily.restingHr.map(Double.init) } ?? 60, top = person.maxHeartRate ?? 208 - 0.7 * person.age()
        let hard = rest + 0.5 * (top - rest)
        guard let now = await health.pulseDrop(end: w.endTs, hard: hard) else { return nil }
        var past: [PulseDrop] = []
        let earlier = days.values.flatMap(\.workouts).filter { $0.endTs < w.startTs && Double($0.maxHr ?? 0) >= hard }.sorted { $0.endTs > $1.endTs }.prefix(12)
        for e in earlier where past.count < 6 { if Task.isCancelled { return nil }; if let d = await health.pulseDrop(end: e.endTs, hard: hard) { past.append(d) } }
        func mean(_ of: (PulseDrop) -> Double?) -> Double? { let v = past.compactMap(of); return v.count < 3 ? nil : v.reduce(0, +) / Double(v.count) }
        return (now, [mean { $0.one }, mean { $0.two }, mean { $0.five }])
    }
}

/// How fast the heart calmed down after the end of a hard workout.
struct PulseDropRows: View {
    let now: PulseDrop, usual: [Double?]
    var body: some View {
        SettingsSection {
            row(1, now.one, usual[0]); row(2, now.two, usual[1]); row(5, now.five, usual[2])
        } header: { Text("How your heart calmed down") } footer: { Text("It fell from \(now.from.digits(0)) bpm. The faster it falls, the fitter you usually are. It is only shown after workouts that end hard.") }
    }
    @ViewBuilder private func row(_ minutes: Int, _ drop: Double?, _ usual: Double?) -> some View {
        if let drop {
            HStack(spacing: 8) {
                Text("After \(minutes) min"); Spacer(minLength: 6)
                if let usual { Text(verbatim: tr("usually \("−" + usual.digits(0))")).font(.footnote).foregroundStyle(Color.soft) }
                Text(verbatim: "−\(max(0, drop).digits(0)) bpm").fontWeight(.semibold).layoutPriority(1)
            }
            .monospacedDigit().lineLimit(1).minimumScaleFactor(0.75).accessibilityElement(children: .combine)
        }
    }
}
