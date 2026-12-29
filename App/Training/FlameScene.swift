import SwiftUI

/// The flame of the training page, large and in the middle. It flies there from its corner, the page behind it goes dark, and below it stand the streak and a few words for the day.
struct FlameScene: View {
    let streaks: [(count: Int, words: String)]
    /// Where the small flame is on the screen.
    let from: CGRect
    let close: () -> Void
    @Environment(\.accessibilityReduceMotion) private var isStill
    @Environment(\.layoutDirection) private var direction
    @State private var isShown = false
    @State private var isClosing = false

    private static let size = CGSize(width: 196, height: 212)

    var body: some View {
        GeometryReader { g in
            let page = g.frame(in: .global), middle = CGPoint(x: g.size.width / 2, y: g.size.height * 0.36)
            let corner = CGPoint(x: from.midX - page.minX, y: from.midY - page.minY), flies = !isStill && from.width > 0
            ZStack(alignment: .top) {
                Color.black.opacity(isShown ? 0.94 : 0)
                RadialGradient(colors: [Color(.sRGB, red: 1, green: 0.42, blue: 0.14).opacity(0.34), .clear], center: .center, startRadius: 0, endRadius: 230)
                    .frame(width: 460, height: 460).position(middle).opacity(isShown ? 1 : 0)
                Sparks().frame(width: 230, height: 330).position(x: middle.x, y: middle.y - 60).opacity(isShown ? 1 : 0)
                Fire().frame(width: Self.size.width, height: Self.size.height)
                    .scaleEffect(isShown || !flies ? 1 : from.width / Self.size.width).position(isShown || !flies ? middle : corner)
                    .opacity(isShown || flies ? 1 : 0)
                words.padding(.horizontal, 32).frame(maxWidth: .infinity).padding(.top, middle.y + Self.size.height / 2 + 18)
                    .environment(\.layoutDirection, direction)
                    .opacity(isShown ? 1 : 0).offset(y: isShown || isStill ? 0 : 22)
                    .animation(isClosing ? .easeOut(duration: 0.16) : .smooth(duration: 0.5).delay(0.2), value: isShown)
            }
            // Places on the screen count from the left in every language.
            .environment(\.layoutDirection, .leftToRight)
        }
        .ignoresSafeArea().contentShape(.rect).onTapGesture(perform: leave)
        .environment(\.isInFront, true)
        .accessibilityElement(children: .combine).accessibilityAddTraits([.isButton, .isModal]).accessibilityAction(.escape, leave)
        .haptic(.impact, trigger: isShown)
        .onAppear {
            withAnimation(isStill ? .easeOut(duration: 0.25) : .spring(duration: 0.65, bounce: 0.22)) { isShown = true }
        }
    }

    private var words: some View {
        VStack(spacing: 0) {
            if let first = streaks.first {
                Text(verbatim: "\(first.count)").font(.system(size: 76, weight: .bold, design: .rounded)).monospacedDigit()
                Text(verbatim: first.words).font(.title3.weight(.semibold)).lineLimit(1).minimumScaleFactor(0.6)
            }
            Text(verbatim: Self.quote()).font(.body).foregroundStyle(.white.opacity(0.72)).multilineTextAlignment(.center).lineLimit(3).frame(maxWidth: 290).padding(.top, 22)
            if streaks.count > 1 {
                VStack(spacing: 8) { ForEach(streaks.dropFirst(), id: \.words) { s in HStack(spacing: 10) { Text(verbatim: s.words); Text(verbatim: "\(s.count)").fontWeight(.bold).monospacedDigit() } } }
                    .font(.footnote).lineLimit(1).minimumScaleFactor(0.7).foregroundStyle(.white.opacity(0.5)).padding(.top, 34)
            }
        }
        .foregroundStyle(.white)
    }

    private func leave() {
        guard !isClosing else { return }
        isClosing = true
        withAnimation(isStill ? .easeOut(duration: 0.2) : .smooth(duration: 0.38)) { isShown = false } completion: { close() }
    }

    /// Another one each day, the same all day long. They are the app's own words, so nobody is quoted wrongly.
    private static func quote(_ now: Date = .now) -> String {
        let all = [tr("Small steps count, as long as you keep taking them."), tr("You don't have to be fast. You only have to come back."), tr("Strong is what you become on ordinary days."), tr("Today's effort is tomorrow's ease."),
                   tr("Rest is part of the work, not a break from it."), tr("The hardest part is putting on your shoes."), tr("Nobody sees the start. Everybody sees the result."), tr("Be proud of how far you have come."),
                   tr("Start once more than you stop. That is enough."), tr("Keep the fire small and steady, and it burns for a long time.")]
        return all[(Calendar.current.ordinality(of: .day, in: .era, for: now) ?? 0) % all.count]
    }
}

/// Sparks that rise from the large flame and go out above it.
private struct Sparks: View {
    @Environment(\.accessibilityReduceMotion) private var isStill
    var body: some View {
        if !isStill {
            TimelineView(.animation(minimumInterval: 1 / 60)) { t in
                let time = t.date.timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy: 10_000)
                Canvas { c, size in
                    for n in 0..<9 {
                        let seed = Double(n) * 0.618, way = (time * (0.2 + Double(n % 3) * 0.05) + seed).truncatingRemainder(dividingBy: 1)
                        let start = 0.22 + (seed * 7).truncatingRemainder(dividingBy: 1) * 0.56, r = (2 + Double(n % 3)) * (1 - way * 0.6)
                        let x = size.width * (start + sin(time * 1.4 + Double(n) * 2) * 0.05 * way), y = size.height * (0.72 - way * 0.68)
                        c.fill(Path(ellipseIn: CGRect(x: x - r, y: y - r, width: r * 2, height: r * 2)), with: .color(Color(.sRGB, red: 1, green: 0.7, blue: 0.22).opacity(sin(way * .pi) * 0.9)))
                    }
                }
            }
            .allowsHitTesting(false).accessibilityHidden(true)
        }
    }
}
