import SwiftUI

/// Everything that can be started or entered. It lies in the frame below the page and is uncovered when the page is pulled up, the way the sidebar is when it is pulled aside.
struct AddPanel: View {
    static let height: CGFloat = 232
    /// How far it is uncovered, from 0 to 1.
    let part: CGFloat
    let close: () -> Void
    @Environment(Model.self) private var model
    private enum Page: String, Identifiable { case workout, log, journal, weight; var id: Self { self } }
    @State private var page: Page?
    @State private var count = 0

    var body: some View {
        let water = model.water(on: .now), coffee = model.caffeineEaten(on: .now), training = model.training.session
        VStack(spacing: 20) {
            HStack(alignment: .top, spacing: 8) {
                item(0) { AddItem(icon: training.map { Sports.icon($0.sport) } ?? "figure.run", name: training == nil ? tr("Workout") : tr("Back to the workout"), tone: .health) { if training == nil { open(.workout) } else { close(); model.training.isPresented = true } } }
                item(1) { AddItem(icon: "drop.fill", name: tr("Water"), amount: water > 0 ? "\(water) ml" : nil, tone: .strain, answers: true) { count += 1; Task { await model.put(.water(ml: 250)) } } }
                item(2) { AddItem(icon: "cup.and.saucer.fill", name: tr("Coffee"), amount: coffee > 0 ? "\(coffee) mg" : nil, tone: .stress, answers: true) { count += 1; Task { await model.put(.caffeine(mg: 95)) } } }
            }
            HStack(alignment: .top, spacing: 8) {
                item(3) { AddItem(icon: "book.closed.fill", name: tr("Journal"), tone: .sleep) { open(.journal) } }
                item(4) { AddItem(icon: "scalemass.fill", name: tr("Weight"), tone: .steps) { open(.weight) } }
                item(5) { AddItem(icon: "text.cursor", name: tr("Text"), tone: .plain) { open(.log) } }
            }
        }
        .padding(.horizontal, 20).padding(.top, 22).frame(height: Self.height, alignment: .top).dynamicTypeSize(...DynamicTypeSize.xxLarge)
        .haptic(.success, trigger: count)
        .sheet(item: $page) { p in
            switch p {
            case .workout: StartWorkoutPage()
            case .log: TypedLog()
            case .journal: closable { JournalPage() }
            case .weight: closable { WeightPage() }
            }
        }
    }

    /// One after the other they rise into their places, and follow the finger while it pulls.
    private func item(_ i: Int, @ViewBuilder _ content: () -> some View) -> some View {
        let own = min(max(part * 1.7 - CGFloat(i) * 0.13, 0), 1)
        return content().opacity(own).scaleEffect(0.7 + 0.3 * own).offset(y: (1 - own) * 34)
    }
    private func open(_ p: Page) { close(); page = p }
    private func closable(@ViewBuilder _ content: () -> some View) -> some View { NavigationStack { content().toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { page = nil } } } } }
}

/// A large round icon with its name.
private struct AddItem: View {
    let icon: String, name: String
    var amount: String?
    let tone: Tone
    /// Enters something right away and says so with a tick. The others open a page.
    var answers = false
    let act: () -> Void
    @Environment(\.tones) private var tones
    @State private var isTicked = false
    @State private var taps = 0

    var body: some View {
        let color = tones(tone)
        Button { act(); if answers { taps += 1; withAnimation(.quick) { isTicked = true } } } label: {
            VStack(spacing: 8) {
                Image(systemName: isTicked ? "checkmark" : icon).font(.system(size: 23, weight: isTicked ? .bold : .medium)).contentTransition(.symbolEffect(.replace))
                    .foregroundStyle(isTicked ? Color(.systemBackground) : color).frame(width: 62, height: 62)
                    .background { Circle().fill(isTicked ? color : Color.primary.opacity(0.07)) }
                Text(verbatim: amount ?? name).font(.footnote.weight(.medium)).lineLimit(1).minimumScaleFactor(0.7).monospacedDigit().contentTransition(.numericText())
            }
            .frame(maxWidth: .infinity).contentShape(.rect)
        }
        .buttonStyle(CardPress()).animation(.quick, value: amount)
        .accessibilityElement(children: .ignore).accessibilityLabel(Text(verbatim: name)).accessibilityValue(Text(verbatim: amount ?? "")).accessibilityAddTraits(.isButton)
        .task(id: taps) { guard taps > 0 else { return }; try? await Task.sleep(for: .seconds(0.9)); if !Task.isCancelled { withAnimation(.quick) { isTicked = false } } }
    }
}
