import Charts
import Engine
import SwiftUI
import Vault

extension NightCourse.Stage {
    var name: LocalizedStringKey { switch self { case .wake: "Awake"; case .rem: "REM"; case .light: "Light"; case .deep: "Deep" } }
    var word: String { switch self { case .wake: tr("Awake"); case .rem: tr("REM"); case .light: tr("Light"); case .deep: tr("Deep") } }
    /// How far up its row lies. Awake is on top, deep sleep at the bottom.
    var row: Double { switch self { case .wake: 3; case .rem: 2; case .light: 1; case .deep: 0 } }
    /// Each stage has its color. Without colors the sleep that restores stands out.
    func color(_ tones: Tones) -> Color {
        guard tones.isOn else { switch self { case .deep, .rem: return tones(.plain); case .light: return .quiet; case .wake: return .middle } }
        switch self { case .wake: return tones(.awake); case .rem: return tones(.rem); case .light: return tones(.light); case .deep: return tones(.deep) }
    }
}

extension Double {
    /// Minutes as hours and minutes, for example 7 h 40 min.
    var hoursAndMinutes: String {
        Duration.seconds((self).rounded() * 60).formatted(.units(allowed: [.hours, .minutes], width: .narrow).locale(AppLanguage.current.locale))
    }
}

extension Date {
    /// The moment behind a date that was shown or picked, see `Int.date`.
    var recorded: Int { Health.moment(self) }
}

extension Int {
    /// As the clock on the wall showed it then, also after a trip into another time zone.
    var date: Date { Health.shown(self) }
    /// The true moment, for what doesn't show it: other apps and anything that counts on from it.
    var moment: Date { Date(timeIntervalSince1970: Double(self)) }
    var clockTime: String { date.formatted(.inApp.hour().minute()) }
}

/// The steps of a night: one row for each stage, joined by thin lines, so the eye can follow from cycle to cycle.
private struct Steps: ChartContent {
    let pieces: [NightCourse.Piece], tones: Tones, corner: CGFloat, picked: Int?

    var body: some ChartContent {
        ForEach(Array(zip(pieces, pieces.dropFirst())), id: \.1.start) { a, b in
            RuleMark(x: .value("Time", b.start.date), yStart: .value("Start", a.stage.row + 0.5), yEnd: .value("End", b.stage.row + 0.5))
                .foregroundStyle(Color.quiet).lineStyle(StrokeStyle(lineWidth: 1))
        }
        ForEach(pieces, id: \.start) { p in
            RectangleMark(xStart: .value("Start", p.start.date), xEnd: .value("End", p.end.date), yStart: .value("Start", p.stage.row + 0.14), yEnd: .value("End", p.stage.row + 0.86))
                .cornerRadius(corner).foregroundStyle(p.stage.color(tones)).opacity(picked == nil || picked == p.start ? 1 : 0.4)
        }
    }
}

/// The night on Home, small and without words.
struct SmallNight: View {
    let night: NightCourse
    var height: CGFloat = 64
    @Environment(\.tones) private var tones

    var body: some View {
        Chart { Steps(pieces: night.calm(under: 3), tones: tones, corner: 3.5, picked: nil) }
            .chartXScale(domain: night.start.date...night.end.date).chartYScale(domain: 0...4).chartXAxis(.hidden).chartYAxis(.hidden)
            .frame(height: height).accessibilityHidden(true)
    }
}

/// The night in full. A finger on it tells the time and the stage.
struct NightCard: View {
    let night: NightCourse, need: Double?
    @Environment(\.tones) private var tones
    @State private var touched: Date?

    private struct Shown: Equatable { let pieces: [NightCourse.Piece], picked: Int?, isColorful: Bool }

    /// 0, 2, 4 and so on by the clock.
    private var evenHours: [Date] {
        let c = Calendar.current, first = c.dateInterval(of: .hour, for: night.start.date)?.end ?? night.start.date
        return (0..<24).compactMap { c.date(byAdding: .hour, value: $0, to: first) }.filter { $0 < night.end.date.addingTimeInterval(-900) && c.component(.hour, from: $0) % 2 == 0 }
    }

    var body: some View {
        let shown = night.calm(under: 3), picked = touched.flatMap { t in shown.first { $0.start.date <= t && t < $0.end.date } }
        Card {
            if let picked, let touched { Headline(value: picked.stage.word, caption: "\(Int(touched.timeIntervalSince1970).clockTime)   \((Double(picked.end - picked.start) / 60).hoursAndMinutes)", isWide: true) }
            else { Headline(value: night.asleep.hoursAndMinutes, caption: need.map { tr("of \(($0 * 60).hoursAndMinutes) needed") } ?? "", isWide: true) }
            if !shown.isEmpty {
                Still(Shown(pieces: shown, picked: picked?.start, isColorful: tones.isOn)) { Chart { Steps(pieces: shown, tones: tones, corner: 4, picked: picked?.start) }
                    .chartXScale(domain: night.start.date...night.end.date).chartYScale(domain: 0...4)
                    .chartXAxis { AxisMarks(values: evenHours) { _ in AxisValueLabel(format: .inApp.hour()) } }.chartYAxis(.hidden) }.equatable()
                .overlay { Chart {
                    RuleMark(x: .value("Time", night.start.date)).foregroundStyle(.clear)
                    if let touched, picked != nil { RuleMark(x: .value("Time", touched)).foregroundStyle(Color.primary.opacity(0.5)).lineStyle(StrokeStyle(lineWidth: 1)) }
                }
                .chartXScale(domain: night.start.date...night.end.date).chartYScale(domain: 0...4)
                .chartXAxis { AxisMarks(values: evenHours) { _ in AxisValueLabel(format: .inApp.hour()).foregroundStyle(.clear) } }
                .chartYAxis(.hidden)
                .chartXSelection(value: $touched) }
                .keepsSwipes()
                .frame(height: 116).padding(.top, 2).environment(\.layoutDirection, .leftToRight)
                .accessibilityElement(children: .ignore).accessibilityLabel("Sleep")
                .accessibilityValue(Text(verbatim: NightCourse.Stage.allCases.map { "\($0.word) \(night.minutes($0).hoursAndMinutes)" }.formatted(.list(type: .and).locale(AppLanguage.current.locale))))
                // What the colors mean, with how long each lasted.
                HStack(spacing: 4) {
                    ForEach(NightCourse.Stage.allCases.sorted { $0.row > $1.row }, id: \.self) { s in
                        VStack(alignment: .leading, spacing: 2) {
                            HStack(spacing: 5) { Circle().fill(s.color(tones)).frame(width: 7, height: 7); Text(s.name).foregroundStyle(Color.soft) }.font(.footnote)
                            Text(verbatim: night.minutes(s).hoursAndMinutes).font(.footnote.weight(.semibold)).monospacedDigit()
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                    }
                }
                .lineLimit(1).minimumScaleFactor(0.85).accessibilityHidden(true)
                Text("The lower the line, the deeper you slept.").font(.footnote).foregroundStyle(Color.soft).lineLimit(1).minimumScaleFactor(0.75)
            }
        }
    }
}
