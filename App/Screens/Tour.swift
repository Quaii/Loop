import SwiftUI

/// What the app shows about itself when it is opened for the first time. It moves by itself, a finger shows how.
enum TourStep: Int, CaseIterable {
    case menu, parts, add, cards

    var title: LocalizedStringKey {
        switch self { case .menu: "Swipe right for the menu"; case .parts: "Swipe from part to part"; case .add: "Swipe up on the bar"; case .cards: "Hold a card to arrange Home" }
    }
    var text: LocalizedStringKey {
        switch self {
        case .menu: "All other pages and the settings are there."
        case .parts: "Today, Overview, Coach and Training lie side by side."
        case .add: "Add drinks, workouts, weight and more from there."
        case .cards: "Move cards, take them away or add new ones."
        }
    }
    /// Where the finger begins and where it ends, in parts of the screen.
    var way: (from: UnitPoint, to: UnitPoint) {
        switch self {
        case .menu: (UnitPoint(x: 0.16, y: 0.44), UnitPoint(x: 0.84, y: 0.44))
        case .parts: (UnitPoint(x: 0.84, y: 0.44), UnitPoint(x: 0.16, y: 0.44))
        case .add: (UnitPoint(x: 0.5, y: 0.93), UnitPoint(x: 0.5, y: 0.6))
        case .cards: (UnitPoint(x: 0.3, y: 0.44), UnitPoint(x: 0.3, y: 0.44))
        }
    }
    var next: TourStep? { TourStep(rawValue: rawValue + 1) }
}

/// The finger and the few words over the app. What is below doesn't react meanwhile.
struct TourView: View {
    static let key = "toured"
    let step: TourStep
    /// How far the finger is on its way, and whether it touches.
    let finger: CGFloat, isTouching: Bool
    let next: () -> Void, skip: () -> Void

    var body: some View {
        ZStack {
            Color.clear.contentShape(.rect).accessibilityHidden(true)
            GeometryReader { s in
                let (a, b) = step.way
                Circle().fill(.white.opacity(0.42)).overlay { Circle().strokeBorder(.white.opacity(0.9), lineWidth: 2) }.shadow(color: .black.opacity(0.35), radius: 10, y: 3)
                    .frame(width: 52, height: 52).scaleEffect(isTouching ? 1 : 1.5).opacity(isTouching ? 1 : 0)
                    .position(x: s.size.width * (a.x + (b.x - a.x) * finger), y: s.size.height * (a.y + (b.y - a.y) * finger))
            }
            .allowsHitTesting(false).accessibilityHidden(true)
            words.padding(.horizontal, 14).padding(.top, 12).padding(.bottom, 84)
                // The panel for adding comes up from below, so the words make room for it.
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: step == .add ? .top : .bottom)
        }
        .accessibilityAddTraits(.isModal)
    }

    private var words: some View {
        VStack(alignment: .leading, spacing: 16) {
            VStack(alignment: .leading, spacing: 4) {
                Text(step.title).font(.title3.weight(.semibold)).accessibilityAddTraits(.isHeader)
                Text(step.text).font(.subheadline).foregroundStyle(Color.soft)
            }
            .lineLimit(1).minimumScaleFactor(0.75).id(step).transition(.opacity)
            HStack(spacing: 0) {
                Button(action: skip) { Text("Skip").font(.subheadline.weight(.medium)).foregroundStyle(Color.soft).frame(minWidth: 56, minHeight: 44, alignment: .leading).contentShape(.rect) }.opacity(step.next == nil ? 0 : 1).disabled(step.next == nil)
                Spacer(minLength: 8)
                IntroProgress(page: step.rawValue, count: TourStep.allCases.count)
                Spacer(minLength: 8)
                Button(action: next) { Text(step.next == nil ? "Done" : "Next").font(.subheadline.weight(.semibold)).onAccent().padding(.horizontal, 20).frame(minWidth: 56).frame(height: 40).background(Color.plain, in: .capsule).contentShape(.capsule) }
            }
            .buttonStyle(CardPress())
        }
        .padding(.horizontal, 20).padding(.top, 18).padding(.bottom, 12)
        .background(.regularMaterial, in: .rect(cornerRadius: 28)).shadow(color: .black.opacity(0.18), radius: 18, y: 6)
    }
}
