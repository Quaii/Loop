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
    @AppStorage(CardSizes.key) private var sizes = CardSizes()
    @Environment(\.accessibilityReduceMotion) private var isStill
    private let editing = HomeEditing.shared

    var body: some View {
        let isSmall = sizes[card] == .small, turn = isStill ? 0 : isSmall ? 0.8 : 0.35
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
            .overlay(alignment: .bottomTrailing) { if card.sizes.count > 1 { ResizeHandle(card: card, sizes: $sizes) } }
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

/// The curve in the lower corner of a card. Pulled outwards the card grows, pulled inwards it shrinks, and a tap takes the next size.
private struct ResizeHandle: View {
    let card: HomeCard
    @Binding var sizes: CardSizes
    @Environment(\.layoutDirection) private var direction
    /// The size the card had when the finger came down.
    @State private var from: Int?
    @GestureState private var isHeld = false

    var body: some View {
        let all = card.sizes, now = all.firstIndex(of: sizes[card]) ?? 0
        Corner().stroke(Color.primary.opacity(isHeld ? 1 : 0.75), style: StrokeStyle(lineWidth: isHeld ? 6 : 5, lineCap: .round))
            .frame(width: 22, height: 22).flipsForRightToLeftLayoutDirection(true).padding([.top, .leading], 26).contentShape(.rect)
            .highPriorityGesture(DragGesture(minimumDistance: 0, coordinateSpace: .global).updating($isHeld) { _, held, _ in held = true }
                .onChanged { g in
                    let start = from ?? now
                    if from == nil { from = now }
                    let way = g.translation.width * (direction == .rightToLeft ? -1 : 1) + g.translation.height
                    take(all[min(max(start + Int((way / 90).rounded()), 0), all.count - 1)])
                }
                .onEnded { g in
                    if hypot(g.translation.width, g.translation.height) < 8 { take(all[(now + 1) % all.count]) }
                    from = nil
                })
            .onChange(of: isHeld) { if !isHeld { from = nil } }
            .animation(.quick, value: isHeld).haptic(.impact(weight: .light), trigger: sizes[card])
            .accessibilityElement().accessibilityLabel(Text("Size") + Text(verbatim: " ") + Text(card.name)).accessibilityValue(Text(sizes[card].name)).accessibilityAddTraits(.isButton)
            .accessibilityAction { take(all[(now + 1) % all.count]) }
    }

    private func take(_ size: CardSize) { if sizes[card] != size { withAnimation(.move) { sizes[card] = size } } }

    /// Follows the round corner of the card.
    private struct Corner: Shape {
        func path(in r: CGRect) -> Path { Path { $0.addArc(center: r.origin, radius: r.width, startAngle: .degrees(12), endAngle: .degrees(78), clockwise: false) } }
    }
}

/// The cards that aren't on Home, as they would look there. A tap puts one on it.
struct AddCards: View {
    let cards: DayCards
    @AppStorage(HiddenCards.key) private var hidden = HiddenCards()
    @AppStorage(CardOrder.key) private var order = CardOrder()
    @AppStorage(CardSizes.key) private var sizes = CardSizes()
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        let open = order.all.filter(hidden.contains)
        NavigationStack {
            SettingsForm(Text("Add cards")) {
                if open.isEmpty { Empty(icon: "square.grid.2x2", title: "All cards are on Home", text: "Tap the minus on a card to take it away.") }
                CardFlow(keepsSizes: true) {
                    ForEach(open) { card in
                        Button { withAnimation(.move) { hidden.set(card, hidden: false); order.append(card) } } label: {
                            CardFace(card: card, cards: cards, size: sizes[card]).allowsHitTesting(false)
                                .overlay(alignment: .topTrailing) { Image(systemName: "plus").font(.caption.weight(.heavy)).foregroundStyle(Color(.systemBackground)).frame(width: 26, height: 26).background(Color.primary, in: .circle).offset(x: 6, y: -6).accessibilityHidden(true) }
                        }
                        .buttonStyle(CardPress()).isSmallCard(sizes[card] == .small).accessibilityElement(children: .ignore).accessibilityLabel(Text(card.name)).accessibilityAddTraits(.isButton)
                    }
                }
            }
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Reset") { withAnimation(.move) { hidden = .standard; order = CardOrder(); sizes = CardSizes() } }.disabled(hidden == .standard && order.rawValue.isEmpty && sizes.rawValue.isEmpty) }
                ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } }
            }
        }
        .haptic(.selection, trigger: hidden.rawValue)
    }
}
