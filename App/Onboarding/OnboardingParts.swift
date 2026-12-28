import Engine
import SwiftUI

/// Where the person is in the introduction. The current page has a longer mark.
struct IntroProgress: View {
    let page: Int, count: Int

    var body: some View {
        HStack(spacing: 5) {
            ForEach(0..<count, id: \.self) { index in
                Capsule().fill(index <= page ? AnyShapeStyle(.tint) : AnyShapeStyle(Color.primary.opacity(0.18))).frame(width: index == page ? 22 : 6, height: 6)
            }
        }
        .animation(.move, value: page)
        .accessibilityElement().accessibilityLabel("Step \(page + 1) of \(count)")
    }
}

/// Lets something float in after a moment.
private struct FloatIn: ViewModifier {
    let delay: Double
    @State private var isHere = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func body(content: Content) -> some View {
        content.opacity(isHere ? 1 : 0).offset(y: isHere || reduceMotion ? 0 : 28).scaleEffect(isHere || reduceMotion ? 1 : 0.94)
            .onAppear { withAnimation(.move.delay(delay)) { isHere = true } }
    }
}

extension View {
    func floatsIn(after delay: Double) -> some View { modifier(FloatIn(delay: delay)) }
}

/// Soft waves that leave the band, quick while the app looks for it and calm once it is there.
struct BandWaves: View {
    let isSearching: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        TimelineView(.animation(paused: reduceMotion)) { time in
            let now = time.date.timeIntervalSinceReferenceDate
            ZStack {
                ForEach(0..<4) { index in
                    let part = ((reduceMotion ? 0 : now / (isSearching ? 3.2 : 7)) + Double(index) / 4).truncatingRemainder(dividingBy: 1)
                    Circle().stroke(.tint, lineWidth: 10 * (1 - part) + 1).blur(radius: 3 + part * 7).scaleEffect(0.4 + part * 0.85).opacity(sin(part * .pi) * (isSearching ? 0.4 : 0.2))
                }
            }
        }
        .accessibilityHidden(true)
    }
}

/// A number and what to do.
struct NumberedRow: View {
    let number: Int, text: LocalizedStringKey

    var body: some View {
        HStack(spacing: 14) {
            Text(number, format: .number.locale(AppLanguage.current.locale)).font(.subheadline.weight(.semibold)).foregroundStyle(Color(.systemBackground)).frame(width: 26, height: 26).background(Color.plain, in: .circle)
            Text(text).lineLimit(1).minimumScaleFactor(0.7)
        }
        .accessibilityElement(children: .combine)
    }
}

/// What someone wants from the band. It decides which cards Home starts with.
enum Focus: String, CaseIterable, Identifiable {
    case sleep, training, calm, health
    static let key = "focus"
    /// These three are there for everyone.
    static let always: Set<HomeCard> = [.sleep, .heart, .week]
    var id: Self { self }
    var name: LocalizedStringKey { switch self { case .sleep: "Sleep better"; case .training: "Get fitter"; case .calm: "Less stress"; case .health: "Watch my health" } }
    var icon: String { switch self { case .sleep: "moon.fill"; case .training: "figure.run"; case .calm: "bolt.fill"; case .health: "heart.fill" } }
    var tone: Tone { switch self { case .sleep: .sleep; case .training: .strain; case .calm: .stress; case .health: .heart } }
    /// The cards that stand for it best, in a few words.
    var examples: [HomeCard] { switch self { case .sleep: [.regularity, .missing, .tonight]; case .training: [.workouts, .steps, .energy]; case .calm: [.stress, .variability, .breathing]; case .health: [.resting, .warmth, .oxygen] } }
    var cards: Set<HomeCard> {
        switch self {
        case .sleep: [.regularity, .missing, .tonight]
        case .training: [.steps, .energy, .zones, .workouts, .resting]
        case .calm: [.stress, .variability, .breathing]
        case .health: [.variability, .resting, .breathing, .warmth, .oxygen]
        }
    }
}

struct FocusPicker: View {
    @Environment(\.tones) private var tones
    @AppStorage(Focus.key) private var picked = ""
    @AppStorage(HiddenCards.key) private var hidden = HiddenCards()

    var body: some View {
        let chosen = Set(picked.split(separator: ",").compactMap { Focus(rawValue: String($0)) })
        VStack(spacing: 10) {
            ForEach(Focus.allCases) { focus in
                let isPicked = chosen.contains(focus)
                Button { withAnimation(.fade) { take(chosen.symmetricDifference([focus])) } } label: {
                    HStack(spacing: 16) {
                        Image(systemName: focus.icon).font(.system(size: 24)).foregroundStyle(tones(focus.tone)).frame(width: 34).accessibilityHidden(true)
                        VStack(alignment: .leading, spacing: 3) {
                            Text(focus.name).font(.headline)
                            (Text(focus.examples[0].name) + Text(verbatim: ", ") + Text(focus.examples[1].name)).font(.subheadline).foregroundStyle(Color.soft)
                        }
                        .lineLimit(1).minimumScaleFactor(0.7)
                        Spacer(minLength: 0)
                        Image(systemName: isPicked ? "checkmark.circle.fill" : "circle").font(.title2).foregroundStyle(isPicked ? AnyShapeStyle(.primary) : AnyShapeStyle(.quaternary)).accessibilityHidden(true)
                    }
                    .padding(.horizontal, 18).frame(minHeight: 82).cardSurface()
                }
                .buttonStyle(CardPress()).accessibilityElement(children: .combine).accessibilityAddTraits(isPicked ? .isSelected : [])
            }
        }
        .haptic(.selection, trigger: picked)
    }

    private func take(_ chosen: Set<Focus>) {
        picked = Focus.allCases.filter(chosen.contains).map(\.rawValue).joined(separator: ",")
        if chosen.isEmpty { hidden = .standard; return }
        let shown = chosen.reduce(Focus.always) { $0.union($1.cards) }
        for card in HomeCard.allCases { hidden.set(card, hidden: !shown.contains(card)) }
    }
}
