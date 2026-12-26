import Engine
import SwiftUI
import Vault

/// Whether Home is being arranged, the way the Home Screen of an iPhone is. Meanwhile no swipe changes the page.
@MainActor @Observable final class HomeEditing {
    static let shared = HomeEditing()
    var isOn = false
    /// The card a finger is carrying.
    var carried: HomeCard?
    var isAdding = false
    @ObservationIgnored fileprivate var movedAt = Date.distantPast

    func begin() { guard !isOn else { return }; withAnimation(.move) { isOn = true } }
    func end() { withAnimation(.move) { isOn = false; carried = nil } }
}

/// A card while Home is arranged: it trembles, can be carried anywhere, and has a minus in its corner.
struct EditableCard<Face: View>: View {
    let card: HomeCard
    @ViewBuilder let face: Face
    @AppStorage(HiddenCards.key) private var hidden = HiddenCards()
    @AppStorage(CardOrder.key) private var order = CardOrder()
    @Environment(\.accessibilityReduceMotion) private var isStill
    private let editing = HomeEditing.shared

    var body: some View {
        let isSmall = HomeCard.small.contains(card), turn = isStill ? 0 : isSmall ? 0.8 : 0.35
        face.allowsHitTesting(false).opacity(editing.carried == card ? 0.35 : 1).contentShape(.rect(cornerRadius: 22)).contentShape(.dragPreview, .rect(cornerRadius: 22))
            .onDrag {
                editing.carried = card
                let p = Carried(object: card.rawValue as NSString)
                p.dropped = { Task { @MainActor in if editing.carried == card { withAnimation(.quick) { editing.carried = nil } } } }
                return p
            }
            .onDrop(of: [.text], delegate: Place(card: card) { from in withAnimation(.move) { order.put(from, at: card) } })
            .overlay(alignment: .topLeading) {
                Button { withAnimation(.move) { hidden.set(card, hidden: true) } } label: {
                    Image(systemName: "minus").font(.caption.weight(.heavy)).frame(width: 26, height: 26).background(.thickMaterial, in: .circle).overlay { Circle().strokeBorder(Color.primary.opacity(0.1)) }.frame(width: 44, height: 44).contentShape(.rect)
                }
                .buttonStyle(.plain).offset(x: -17, y: -17).accessibilityLabel(Text("Remove") + Text(verbatim: " ") + Text(card.name))
            }
            .phaseAnimator([-1.0, 1.0]) { view, side in view.rotationEffect(.degrees(side * turn)) } animation: { _ in .easeInOut(duration: isSmall ? 0.14 : 0.17) }
            .haptic(.selection, trigger: order.rawValue)
            .accessibilityAction(named: "Move up") { step(-1) }.accessibilityAction(named: "Move down") { step(1) }
    }

    private func step(_ by: Int) {
        let shown = order.all.filter { !hidden.contains($0) }
        if let i = shown.firstIndex(of: card), shown.indices.contains(i + by) { withAnimation(.move) { order.put(card, at: shown[i + by]) } }
    }

    /// Says when it was let go, wherever that was. SwiftUI only tells about places that take it.
    private final class Carried: NSItemProvider, @unchecked Sendable { var dropped: (() -> Void)?; deinit { dropped?() } }

    /// Makes room as soon as another card is carried over this one.
    private struct Place: DropDelegate {
        let card: HomeCard, take: (HomeCard) -> Void
        func dropEntered(info: DropInfo) {
            let e = HomeEditing.shared
            // While the cards glide, others pass below the finger. Those don't count.
            guard let from = e.carried, from != card, Date.now.timeIntervalSince(e.movedAt) > 0.35 else { return }
            e.movedAt = .now; take(from)
        }
        func dropUpdated(info: DropInfo) -> DropProposal? { DropProposal(operation: .move) }
        func performDrop(info: DropInfo) -> Bool { withAnimation(.quick) { HomeEditing.shared.carried = nil }; return true }
    }
}

/// The cards that aren't on Home, as they would look there. A tap puts one on it.
struct AddCards: View {
    let cards: DayCards
    @AppStorage(HiddenCards.key) private var hidden = HiddenCards()
    @AppStorage(CardOrder.key) private var order = CardOrder()
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        let open = order.all.filter(hidden.contains)
        NavigationStack {
            SettingsForm(Text("Add cards")) {
                if open.isEmpty { Empty(icon: "square.grid.2x2", title: "All cards are on Home", text: "Tap the minus on a card to take it away.") }
                CardFlow {
                    ForEach(open) { card in
                        Button { withAnimation(.move) { hidden.set(card, hidden: false); order.append(card) } } label: {
                            CardFace(card: card, cards: cards).allowsHitTesting(false)
                                .overlay(alignment: .topTrailing) { Image(systemName: "plus").font(.caption.weight(.heavy)).foregroundStyle(Color(.systemBackground)).frame(width: 26, height: 26).background(Color.primary, in: .circle).offset(x: 6, y: -6).accessibilityHidden(true) }
                        }
                        .buttonStyle(CardPress()).isSmallCard(HomeCard.small.contains(card)).accessibilityElement(children: .ignore).accessibilityLabel(Text(card.name)).accessibilityAddTraits(.isButton)
                    }
                }
            }
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Reset") { withAnimation(.move) { hidden = HiddenCards(); order = CardOrder() } }.disabled(hidden.rawValue.isEmpty && order.rawValue.isEmpty) }
                ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } }
            }
        }
        .haptic(.selection, trigger: hidden.rawValue)
    }
}
