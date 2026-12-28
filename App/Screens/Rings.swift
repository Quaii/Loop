import Engine
import SwiftUI
import Vault

/// A score as a ring that fills up. Its number stands inside.
struct Ring: View {
    /// From 0 to 1. Nil while there is no value.
    let part: Double?, value: String, color: Color
    var unit = "", size: CGFloat = 88

    /// Large rings get a finer line.
    private var width: CGFloat { size > 120 ? size * 0.055 : size * 0.07 }

    var body: some View {
        ZStack {
            Circle().stroke(Color.primary.opacity(0.1), lineWidth: width)
            if let part, part > 0.002 { Circle().trim(from: 0, to: min(max(part, 0.01), 1)).stroke(AngularGradient(stops: [.init(color: color.opacity(0.55), location: 0), .init(color: color, location: min(max(part, 0.02), 1) * 0.9), .init(color: color, location: 0.97), .init(color: color.opacity(0.55), location: 0.985)], center: .center), style: StrokeStyle(lineWidth: width, lineCap: .round)).rotationEffect(.degrees(-90)).shadow(color: color.opacity(0.32), radius: size * 0.055) }
            HStack(alignment: .firstTextBaseline, spacing: 1) {
                Text(value).font(.system(size: size * 0.29, weight: .bold)).monospacedDigit()
                if !unit.isEmpty { Text(unit).font(.system(size: size * 0.15, weight: .semibold)).foregroundStyle(Color.soft) }
            }
            .lineLimit(1).minimumScaleFactor(0.6).padding(size * 0.13)
        }
        .frame(width: size, height: size).padding(size * 0.035)
        .animation(.move, value: part)
    }
}

/// The scores of a day. Three of them are the rings on Home, in the order a day has them.
enum Score: Identifiable {
    case sleep, recovery, strain, stress
    static let rings = [sleep, recovery, strain]
    var id: Self { self }
    var name: LocalizedStringKey { switch self { case .sleep: "Sleep"; case .recovery: "Recovery"; case .strain: "Strain"; case .stress: "Stress" } }

    func ring(_ value: Double?, tones: Tones, size: CGFloat = 88) -> Ring {
        guard let value else { return Ring(part: nil, value: "–", color: .clear, size: size) }
        switch self {
        case .sleep: return Ring(part: value / 100, value: value.digits(0), color: tones(.sleep), unit: "%", size: size)
        case .recovery: return Ring(part: value / 100, value: value.digits(0), color: tones.recovery(value), unit: "%", size: size)
        case .strain: return Ring(part: value / 21, value: value.digits(1), color: tones(.strain), size: size)
        case .stress: return Ring(part: value / 3, value: value.digits(1), color: tones(.stress), size: size)
        }
    }

    /// What lies behind a page about this score.
    func mood(_ value: Double?) -> Mood {
        switch self {
        case .sleep: .dusk
        case .strain: .sea
        case .stress: .sand
        case .recovery: switch value.map(Scale.recovery) { case .high?: .sage; case .medium?: .sand; case .low?: .clay; case nil: .dusk }
        }
    }

    /// The number as it is shown, without its unit.
    func text(_ value: Double?) -> String { value.map { [.sleep, .recovery].contains(self) ? "\($0.digits(0)) %" : $0.digits(1) } ?? "–" }

    static func word(_ s: Score, _ value: Double?, isRunning: Bool = false) -> String {
        guard let value else { return isRunning ? tr("When the night is over") : s == .recovery ? tr("After four nights") : s == .sleep ? tr("No night yet") : s == .stress ? tr("After four hours") : tr("No heart rate yet") }
        switch s {
        case .sleep: return value >= 85 ? tr("Slept enough") : value >= 70 ? tr("Almost enough") : tr("Too little")
        case .recovery: switch Scale.recovery(value) { case .high: return tr("Well recovered"); case .medium: return tr("Partly recovered"); case .low: return tr("Take it easy") }
        case .strain: return value < 10 ? tr("Light day") : value < 14 ? tr("Moderate day") : value < 18 ? tr("Hard day") : tr("All out")
        // As the number is shown, so that a 1.0 is never called low.
        case .stress: let value = (value * 10).rounded() / 10; return value < 1 ? tr("Low") : value < 2 ? tr("Medium") : tr("High")
        }
    }

    /// Strain is on WHOOP's scale up to 21. Scores of a night that still goes on are left out.
    func value(_ r: DayRecord) -> Double? {
        switch self { case .sleep: r.isRunning() ? nil : r.rest; case .recovery: r.isRunning() ? nil : r.daily.recovery; case .strain: r.daily.strain.map(Scale.strain); case .stress: r.stress?.average }
    }
}

extension Double {
    func digits(_ n: Int) -> String { formatted(.number.precision(.fractionLength(n)).locale(AppLanguage.current.locale)) }
}

/// The ring a page is about. The line gets stronger towards its end, where a white dot marks the value.
struct BigRing: View {
    let score: Score, value: Double?
    var size: CGFloat = 164, name: Text?
    /// The part of the ring to reach, from 0 to 1.
    var goal: ClosedRange<Double>?
    @Environment(\.tones) private var tones

    var body: some View {
        let ring = score.ring(value, tones: tones), width = size * 0.085, part = min(max(ring.part ?? 0, 0), 1)
        ZStack {
            Circle().stroke(Color.primary.opacity(0.12), lineWidth: width)
            if let goal { Circle().trim(from: goal.lowerBound, to: min(goal.upperBound, 1)).stroke(Color.primary.opacity(0.2), lineWidth: width).rotationEffect(.degrees(-90)) }
            if part > 0.002 {
                Circle().trim(from: 0, to: part)
                    .stroke(AngularGradient(colors: [ring.color.opacity(0.45), ring.color], center: .center, startAngle: .zero, endAngle: .degrees(360 * part)), style: StrokeStyle(lineWidth: width, lineCap: .butt))
                    .rotationEffect(.degrees(-90))
                // The round start of the line, as faint as the line is there.
                Circle().trim(from: 0.5, to: 1).fill(ring.color.opacity(0.45)).rotationEffect(.degrees(-90)).frame(width: width, height: width).offset(y: -size / 2)
                Circle().fill(ring.color).frame(width: width, height: width).overlay { Circle().fill(.white).padding(width * 0.2) }
                    .shadow(color: ring.color.opacity(0.7), radius: 7).offset(y: -size / 2).rotationEffect(.degrees(360 * part))
            }
            VStack(spacing: 0) {
                Figure(score.text(value), font: .system(size: size * 0.29), unit: .system(size: size * 0.13))
                if let name { name.font(.subheadline.weight(.medium)).foregroundStyle(Color.soft).lineLimit(1).minimumScaleFactor(0.7) }
            }
            .padding(.horizontal, size * 0.14)
        }
        .frame(width: size, height: size).padding(width / 2).animation(.move, value: part)
    }
}

/// The three scores beside each other. On Home each opens its page; in the introduction they are only an example.
struct RingRow: View {
    let sleep: Double?, recovery: Double?, strain: Double?
    var day: Date?
    private let model = Model.shared
    @Environment(\.tones) private var tones

    init(sleep: Double?, recovery: Double?, strain: Double?, day: Date? = nil) { self.sleep = sleep; self.recovery = recovery; self.strain = strain; self.day = day }

    var body: some View {
        HStack(alignment: .top, spacing: 0) {
            ForEach(Score.rings) { score in
                if let day, score == .sleep { Button { model.opensSleep = day } label: { ring(score) }.buttonStyle(CardPress()) }
                else if let day { NavigationLink { ScorePage(score: score, day: day) } label: { ring(score) }.buttonStyle(CardPress()) } else { ring(score) }
            }
        }
        .padding(.vertical, 2)
    }

    private func ring(_ score: Score) -> some View {
        let value = score == .sleep ? sleep : score == .recovery ? recovery : strain
        return VStack(spacing: 2) {
            score.ring(value, tones: tones, size: 88).padding(.bottom, 5)
            Text(score.name).font(.subheadline.weight(.semibold))
        }
        .lineLimit(1).minimumScaleFactor(0.65).padding(.horizontal, 3).frame(maxWidth: .infinity).contentShape(.rect).accessibilityElement(children: .combine)
    }
}
