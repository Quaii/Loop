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

/// The morning message as iOS shows it.
struct NoticePreview: View {
    var body: some View {
        HStack(spacing: 11) {
            SolidIcon(name: "waveform.path.ecg", size: 40)
            VStack(alignment: .leading, spacing: 1) {
                HStack { Text("Recovery \(72) %").font(.subheadline.weight(.semibold)); Spacer(minLength: 4); Text("now").font(.caption).foregroundStyle(.secondary) }
                Text("You slept \((460.0).hoursAndMinutes).").font(.subheadline)
            }
            .lineLimit(1)
        }
        .padding(.horizontal, 14).padding(.vertical, 12).glass(in: .rect(cornerRadius: 24)).accessibilityHidden(true)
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

/// What the three circles mean.
struct ScoreGuide: View {
    @Environment(\.tones) private var tones
    private static let all: [(score: Score, value: Double, text: LocalizedStringKey)] = [
        (.sleep, 88, "How much of the sleep you needed you got, and how regular and sound it was."),
        (.recovery, 72, "How rested your body is. It compares your heart at night with what is usual for you."),
        (.strain, 11.4, "How hard your heart worked today, from 0 to 21. The last points are the hardest."),
    ]

    var body: some View {
        VStack(spacing: 10) {
            ForEach(Self.all, id: \.score) { item in
                HStack(spacing: 16) {
                    item.score.ring(item.value, tones: tones, size: 76)
                    VStack(alignment: .leading, spacing: 3) {
                        Text(item.score.name).font(.headline).lineLimit(1)
                        Text(item.text).font(.subheadline).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                    }
                    Spacer(minLength: 0)
                }
                .padding(14).cardSurface().accessibilityElement(children: .combine)
            }
        }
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
                            focus.examples.dropFirst().reduce(Text(focus.examples[0].name)) { $0 + Text(verbatim: ", ") + Text($1.name) }.font(.footnote).foregroundStyle(.secondary)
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
        let shown = chosen.reduce(Focus.always) { $0.union($1.cards) }
        for card in HomeCard.allCases { hidden.set(card, hidden: !chosen.isEmpty && !shown.contains(card)) }
    }
}
