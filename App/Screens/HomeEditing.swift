import Engine
import SwiftUI
import UIKit
import Vault

/// Whether Home is being arranged, the way the Home Screen of an iPhone is. Meanwhile no swipe changes the page.
@MainActor @Observable final class HomeEditing {
    static let shared = HomeEditing()
    var isOn = false { didSet { if !isOn { lift = nil } } }
    var isAdding = false
    /// The card a finger is carrying or resizing.
    fileprivate(set) var lift: Lift?
    /// The day that is seen. The finished pages beside it don't listen to the finger.
    @ObservationIgnored var front: Date?

    func begin() { guard !isOn else { return }; withAnimation(.quick) { isOn = true } }
    func end() { withAnimation(.quick) { isOn = false } }
}

/// A card in the air. Only the picture of it below the finger watches this, so the page isn't worked out again for every step of the finger.
@MainActor @Observable final class Lift {
    let card: HomeCard, isResizing: Bool
    var origin: CGPoint
    var size: CGSize
    var isUp = false
    /// How large the card is in each of its sizes.
    @ObservationIgnored var known: [CardSize: CGSize] = [:]
    @ObservationIgnored fileprivate var start: CGRect
    @ObservationIgnored fileprivate var grab: CGPoint
    @ObservationIgnored fileprivate var last: HomeCard?
    /// The side that stays where it is while the card is resized.
    @ObservationIgnored fileprivate var keepsRight = false
    /// The small card before it in its row, and the order from before. A wider card takes the whole row, so the other one has to go below it.
    @ObservationIgnored fileprivate var partner: HomeCard?
    @ObservationIgnored fileprivate var order: CardOrder?

    fileprivate init(_ card: HomeCard, at frame: CGRect, finger: CGPoint, isResizing: Bool) {
        self.card = card; self.isResizing = isResizing; origin = frame.origin; size = frame.size; start = frame; grab = finger
    }
}

/// Home's cards, which stay the same views while they are arranged. Nothing moves when that begins: they only start to tremble.
/// A finger is followed by UIKit, because SwiftUI's own dragging waits before it lifts something and doesn't say where the finger is.
struct CardBoard: View {
    let cards: DayCards, limit: Int, stage: DayStage
    @AppStorage(HiddenCards.key) private var hidden = HiddenCards()
    @AppStorage(CardOrder.key) private var order = CardOrder()
    @AppStorage(CardSizes.key) private var sizes = CardSizes()
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.layoutDirection) private var direction
    @State private var slots = CardSlots()
    /// Cards without a value today that were given a new place. Those that weren't stand below the others.
    @State private var placed: Set<HomeCard> = []
    private let editing = HomeEditing.shared

    private var columns: Int { typeSize.isAccessibilitySize ? 1 : 2 }

    private var shown: [HomeCard] {
        let all = order.all.filter { !hidden.contains($0) }
        var out: [HomeCard] = []
        for c in all where cards.has(c) || editing.isOn && placed.contains(c) { if out.count == limit { return out }; out.append(c) }
        stage.total = out.count
        return editing.isOn ? out + all.filter { !out.contains($0) } : out
    }

    /// The small cards that stand at the end of their row. Their handle is on the other side, where there is room to pull.
    private func atEnd(_ shown: [HomeCard]) -> Set<HomeCard> {
        guard columns > 1 else { return [] }
        var isOpen = false, out: Set<HomeCard> = []
        for c in shown where sizes[c] == .small { if isOpen { out.insert(c) }; isOpen.toggle() }
        return out
    }

    var body: some View {
        let shown = shown, atEnd = editing.isOn ? atEnd(shown) : []
        CardFlow(columns: columns, keepsSizes: true, slots: slots) {
            ForEach(shown) { card in
                HomeSlot(card: card, cards: cards, size: sizes[card], isOn: editing.isOn, isLifted: editing.lift?.card == card, isAtEnd: atEnd.contains(card),
                         remove: { withAnimation(.move) { hidden.set(card, hidden: true) } }, step: { step(card, $0) }, resize: { next(card) })
                    .equatable().isSmallCard(sizes[card] == .small)
            }
        }
        .background { HandTouch(began: began, moved: moved, ended: ended, resizes: { handle(at: $0, atEnd) != nil }, carries: { canCarry($0) }).accessibilityHidden(true) }
        .overlay(alignment: .topLeading) {
            if let lift = editing.lift { LiftedCard(lift: lift, cards: cards, size: sizes[lift.card], width: slots.width, spacing: 10, columns: columns, isAtEnd: atEnd.contains(lift.card)).id(ObjectIdentifier(lift)) }
        }
        .zIndex(1)
        .haptic(.impact(weight: .medium), trigger: editing.isOn).haptic(.selection, trigger: order.rawValue).haptic(.impact(weight: .light), trigger: sizes.rawValue)
        .onAppear { slots.ids = shown }.onChange(of: shown) { slots.ids = shown }
        .onChange(of: editing.isOn) { placed = [] }
    }

    // MARK: The finger

    /// Where a card lies on the screen's own axis. The layout counts from the right in Arabic.
    private func frame(_ card: HomeCard) -> CGRect? {
        guard let i = slots.ids.firstIndex(of: card), slots.frames.indices.contains(i) else { return nil }
        let f = slots.frames[i]
        return direction == .rightToLeft ? CGRect(x: slots.width - f.maxX, y: f.minY, width: f.width, height: f.height) : f
    }
    private func card(at p: CGPoint) -> HomeCard? { slots.ids.first { frame($0)?.contains(p) ?? false } }
    private func isHandleRight(_ isAtEnd: Bool) -> Bool { isAtEnd == (direction == .rightToLeft) }

    private func handle(at p: CGPoint, _ atEnd: Set<HomeCard>) -> HomeCard? {
        guard editing.isOn, editing.lift == nil else { return nil }
        return slots.ids.first { c in
            guard c.sizes.count > 1, let f = frame(c) else { return false }
            return CGRect(x: isHandleRight(atEnd.contains(c)) ? f.maxX - 38 : f.minX - 8, y: f.maxY - 38, width: 46, height: 46).contains(p)
        }
    }
    /// Not where the minus is.
    private func canCarry(_ p: CGPoint) -> Bool {
        guard editing.front == cards.day, editing.lift == nil, let c = card(at: p), let f = frame(c) else { return false }
        return !editing.isOn || !CGRect(x: direction == .rightToLeft ? f.maxX - 28 : f.minX, y: f.minY, width: 28, height: 28).contains(p)
    }

    private func began(_ p: CGPoint, _ isResizing: Bool) {
        let ends = atEnd(shown)
        guard let c = isResizing ? handle(at: p, ends) : card(at: p), let f = frame(c) else { return }
        editing.begin()
        let lift = Lift(c, at: f, finger: p, isResizing: isResizing)
        lift.keepsRight = !isHandleRight(ends.contains(c))
        if isResizing, ends.contains(c), let i = shown.firstIndex(of: c) { lift.partner = shown[..<i].last { sizes[$0] == .small }; lift.order = order }
        editing.lift = lift
        withAnimation(.quick) { lift.isUp = true }
    }

    private func moved(_ p: CGPoint) {
        guard let lift = editing.lift else { return }
        if lift.isResizing { stretch(lift, to: p); return }
        lift.origin = CGPoint(x: lift.start.minX + p.x - lift.grab.x, y: lift.start.minY + p.y - lift.grab.y)
        var over = card(at: p)
        // Below everything is the last place.
        if over == nil, let last = slots.ids.last(where: { cards.has($0) || placed.contains($0) }), let f = frame(last), p.y > f.maxY { over = last }
        guard let over, over != lift.card else { lift.last = nil; return }
        // Cards of different sizes can still lie below the finger after they made room. They count again once it has left them.
        guard over != lift.last, cards.has(over) || placed.contains(over) else { return }
        lift.last = over
        withAnimation(.move) { if !cards.has(lift.card) { placed.insert(lift.card) }; order.put(lift.card, at: over) }
    }

    /// The card follows the finger exactly. As soon as another of its sizes is nearer, the page makes room for that one.
    private func stretch(_ lift: Lift, to p: CGPoint) {
        let dx = (p.x - lift.grab.x) * (lift.keepsRight ? -1 : 1), dy = p.y - lift.grab.y, all = lift.known
        func soft(_ v: CGFloat, _ low: CGFloat, _ high: CGFloat) -> CGFloat { v < low ? low - (low - v) * 0.2 : v > high ? high + (v - high) * 0.2 : v }
        let w = all.values.map(\.width), h = all.values.map(\.height)
        guard let w0 = w.min(), let w1 = w.max(), let h0 = h.min(), let h1 = h.max() else { return }
        let size = CGSize(width: soft(lift.start.width + dx, w0, w1), height: soft(lift.start.height + dy, h0, h1))
        lift.size = size
        if lift.keepsRight { lift.origin.x = lift.start.maxX - size.width }
        let near = all.min { a, b in
            func far(_ s: CGSize) -> CGFloat { hypot((s.width - size.width) / max(w1 - w0, 1) * 1.2, (s.height - size.height) / max(h1 - h0, 1)) }
            return far(a.value) < far(b.value)
        }
        if let near = near?.key, near != sizes[lift.card] { take(near, lift) }
    }

    private func take(_ size: CardSize, _ lift: Lift) {
        withAnimation(.move) {
            sizes[lift.card] = size
            if let partner = lift.partner, var before = lift.order { if size != .small { before.put(lift.card, at: partner) }; order = before }
        }
        // Its row may have changed. Only the layout knows where it is now.
        DispatchQueue.main.async {
            guard editing.lift === lift, let f = frame(lift.card), f.minY != lift.origin.y else { return }
            withAnimation(.move) { lift.origin.y = f.minY }
        }
    }

    private func ended(_ p: CGPoint) {
        guard let lift = editing.lift else { return }
        if lift.isResizing, hypot(p.x - lift.grab.x, p.y - lift.grab.y) < 8 { next(lift.card) }
        DispatchQueue.main.async {
            guard editing.lift === lift else { return }
            withAnimation(.move, completionCriteria: .logicallyComplete) {
                if let f = frame(lift.card) { lift.origin = f.origin; lift.size = f.size }
                lift.isUp = false
            } completion: { if editing.lift === lift { editing.lift = nil } }
        }
    }

    // MARK: Without dragging

    private func next(_ card: HomeCard) {
        let all = card.sizes
        let next = all[((all.firstIndex(of: sizes[card]) ?? 0) + 1) % all.count], shown = shown
        withAnimation(.move) {
            if next != .small, atEnd(shown).contains(card), let i = shown.firstIndex(of: card), let partner = shown[..<i].last(where: { sizes[$0] == .small }) { order.put(card, at: partner) }
            sizes[card] = next
        }
    }
    private func step(_ card: HomeCard, _ by: Int) {
        let shown = shown
        if let i = shown.firstIndex(of: card), shown.indices.contains(i + by) { withAnimation(.move) { order.put(card, at: shown[i + by]) } }
    }
}

/// One card in its place. While another one is moved it has nothing new to work out.
private struct HomeSlot: View, Equatable {
    let card: HomeCard, cards: DayCards, size: CardSize, isOn: Bool, isLifted: Bool, isAtEnd: Bool
    let remove: () -> Void, step: (Int) -> Void, resize: () -> Void
    var language = AppLanguage.current
    @Environment(\.accessibilityReduceMotion) private var isStill

    nonisolated static func == (a: Self, b: Self) -> Bool {
        MainActor.assumeIsolated {
            a.card == b.card && a.size == b.size && a.isOn == b.isOn && a.isLifted == b.isLifted && a.isAtEnd == b.isAtEnd && a.language == b.language
                && a.cards.day == b.cards.day && a.cards.isEmpty == b.cards.isEmpty && a.cards.isLoading == b.cards.isLoading && a.cards.pulse == b.cards.pulse && a.cards.record == b.cards.record
        }
    }

    var body: some View {
        CardLink(card: card, cards: cards, size: size).allowsHitTesting(!isOn)
            .overlay(alignment: .topLeading) { if isOn { minus.transition(.scale(scale: 0.4).combined(with: .opacity)) } }
            .overlay(alignment: isAtEnd ? .bottomLeading : .bottomTrailing) { if isOn, card.sizes.count > 1 { handle.transition(.opacity) } }
            .modifier(Trembling(isOn: isOn && !isLifted && !isStill, turn: size == .small ? 0.8 : 0.35))
            .opacity(isLifted ? 0 : 1)
            .accessibilityActions { if isOn { Button("Move up") { step(-1) }; Button("Move down") { step(1) } } }
    }

    private var minus: some View {
        Button(action: remove) {
            Image(systemName: "minus").font(.caption.weight(.heavy)).frame(width: 26, height: 26).background(.thickMaterial, in: .circle).overlay { Circle().strokeBorder(Color.primary.opacity(0.1)) }.frame(width: 44, height: 44).contentShape(.rect)
        }
        .buttonStyle(.plain).offset(x: -17, y: -17).accessibilityLabel(Text("Remove") + Text(verbatim: " ") + Text(card.name))
    }
    private var handle: some View {
        ResizeCorner(isAtEnd: isAtEnd).allowsHitTesting(false)
            .accessibilityElement().accessibilityLabel(Text("Size") + Text(verbatim: " ") + Text(card.name)).accessibilityValue(Text(size.name)).accessibilityAddTraits(.isButton).accessibilityAction { resize() }
    }
}

/// Only the turning repeats. Where the card stands moves with its own animation.
private struct Trembling: ViewModifier {
    let isOn: Bool, turn: Double
    @State private var side = false
    func body(content: Content) -> some View {
        content
            .animation(isOn ? .easeInOut(duration: turn > 0.5 ? 0.14 : 0.17).repeatForever(autoreverses: true) : .easeOut(duration: 0.12)) { $0.rotationEffect(.degrees(isOn ? side ? turn : -turn : 0)) }
            .onChange(of: isOn, initial: true) { side = isOn }
    }
}

/// The curve in the lower corner of a card. Pulled outwards the card grows, pulled inwards it shrinks, and a tap takes the next size.
private struct ResizeCorner: View {
    let isAtEnd: Bool
    var isHeld = false
    var body: some View {
        Corner().stroke(Color.primary.opacity(isHeld ? 1 : 0.75), style: StrokeStyle(lineWidth: isHeld ? 6 : 5, lineCap: .round))
            .frame(width: 22, height: 22).flipsForRightToLeftLayoutDirection(true).scaleEffect(x: isAtEnd ? -1 : 1)
    }
    private struct Corner: Shape {
        func path(in r: CGRect) -> Path { Path { $0.addArc(center: r.origin, radius: r.width, startAngle: .degrees(12), endAngle: .degrees(78), clockwise: false) } }
    }
}

/// The card under the finger. It lies above the page, which arranges itself below.
private struct LiftedCard: View {
    let lift: Lift, cards: DayCards, size: CardSize, width: CGFloat, spacing: CGFloat, columns: Int, isAtEnd: Bool
    @Environment(\.layoutDirection) private var direction

    var body: some View {
        ZStack(alignment: .topLeading) { CardFace(card: lift.card, cards: cards, size: size).id(size).transition(.opacity) }
            .frame(width: max(lift.size.width, 1), height: max(lift.size.height, 1), alignment: .topLeading).clipShape(.rect(cornerRadius: 22))
            .background { RoundedRectangle(cornerRadius: 22).fill(.ultraThinMaterial).opacity(lift.isUp ? 1 : 0) }
            .overlay(alignment: isAtEnd ? .bottomLeading : .bottomTrailing) { if lift.isResizing { ResizeCorner(isAtEnd: isAtEnd, isHeld: lift.isUp) } }
            .environment(\.layoutDirection, direction)
            .scaleEffect(lift.isUp && !lift.isResizing ? 1.04 : 1).shadow(color: .black.opacity(lift.isUp ? 0.25 : 0), radius: 16, y: 8)
            .offset(x: lift.origin.x, y: lift.origin.y)
            .background(alignment: .topLeading) { if lift.isResizing { measures } }
            .frame(maxWidth: .infinity, alignment: .topLeading).environment(\.layoutDirection, .leftToRight)
            .allowsHitTesting(false).accessibilityHidden(true)
    }

    /// The card once in each size, unseen, to know how high it will be.
    private var measures: some View {
        ZStack {
            ForEach(lift.card.sizes, id: \.self) { s in
                CardFace(card: lift.card, cards: cards, size: s).frame(width: max(s == .small ? (width - spacing * CGFloat(columns - 1)) / CGFloat(columns) : width, 1)).fixedSize()
                    .onGeometryChange(for: CGSize.self) { $0.size } action: { lift.known[s] = $0 }
            }
        }
        .hidden()
    }
}

/// Hears the finger on the cards. Holding a card lifts it, and the corner of a card reacts at once. A quick movement still scrolls the page.
private struct HandTouch: UIViewRepresentable {
    let began: (CGPoint, _ isResizing: Bool) -> Void, moved: (CGPoint) -> Void, ended: (CGPoint) -> Void
    let resizes: (CGPoint) -> Bool, carries: (CGPoint) -> Bool

    func makeCoordinator() -> Coordinator { Coordinator(self) }
    func makeUIView(context: Context) -> Area {
        let view = Area()
        view.isUserInteractionEnabled = false
        view.entered = { [weak coordinator = context.coordinator, weak view] in coordinator?.listen(for: view?.window == nil ? nil : view) }
        return view
    }
    func updateUIView(_ view: Area, context: Context) { context.coordinator.hand = self }
    static func dismantleUIView(_ view: Area, coordinator: Coordinator) { coordinator.listen(for: nil) }

    final class Area: UIView {
        var entered: () -> Void = {}
        override func didMoveToWindow() { super.didMoveToWindow(); entered() }
    }

    @MainActor final class Coordinator: NSObject, UIGestureRecognizerDelegate {
        var hand: HandTouch
        private let hold = UILongPressGestureRecognizer(), corner = UILongPressGestureRecognizer()
        private weak var area: Area?
        private weak var page: UIScrollView?
        private var link: CADisplayLink?

        init(_ hand: HandTouch) {
            self.hand = hand
            super.init()
            corner.minimumPressDuration = 0
            for g in [hold, corner] { g.addTarget(self, action: #selector(change)); g.delegate = self }
        }

        func listen(for area: Area?) {
            for g in [hold, corner] { g.view?.removeGestureRecognizer(g) }
            stop()
            self.area = area
            page = sequence(first: area as UIView?, next: { $0?.superview }).compactMap { $0 as? UIScrollView }.first
            for g in [hold, corner] { page?.addGestureRecognizer(g) }
        }

        @objc private func change(_ g: UILongPressGestureRecognizer) {
            guard let area else { return }
            let p = g.location(in: area)
            switch g.state {
            case .began:
                FingerWatch.claim()
                hand.began(p, g === corner)
                if g === hold { let l = CADisplayLink(target: self, selector: #selector(roll)); l.add(to: .main, forMode: .common); link = l }
            case .changed: hand.moved(p)
            case .ended, .cancelled, .failed: stop(); hand.ended(p)
            default: break
            }
        }
        private func stop() { link?.invalidate(); link = nil }

        /// Near the upper or lower edge the page moves along, faster the closer the finger is.
        @objc private func roll(_ link: CADisplayLink) {
            guard let page, let area, let window = page.window else { return }
            let y = hold.location(in: window).y, top = page.convert(page.bounds, to: window).minY + page.adjustedContentInset.top + 50, bottom = page.convert(page.bounds, to: window).maxY - page.adjustedContentInset.bottom - 110
            let pull = y < top ? max((y - top) / 90, -1) : y > bottom ? min((y - bottom) / 90, 1) : 0
            guard pull != 0 else { return }
            let low = -page.adjustedContentInset.top, high = max(page.contentSize.height + page.adjustedContentInset.bottom - page.bounds.height, low)
            let next = min(max(page.contentOffset.y + pull * 640 * (link.targetTimestamp - link.timestamp), low), high)
            guard next != page.contentOffset.y else { return }
            page.contentOffset.y = next
            hand.moved(hold.location(in: area))
        }

        func gestureRecognizer(_ g: UIGestureRecognizer, shouldReceive touch: UITouch) -> Bool {
            guard let area else { return false }
            let p = touch.location(in: area), isCorner = hand.resizes(p)
            if g === corner { return isCorner }
            hold.minimumPressDuration = HomeEditing.shared.isOn ? 0.12 : 0.45
            return !isCorner && hand.carries(p)
        }
        /// The card below is a button and hears the finger first. It must not keep it for itself; what it would open is stopped by the claim above.
        func gestureRecognizer(_ g: UIGestureRecognizer, shouldRecognizeSimultaneouslyWith other: UIGestureRecognizer) -> Bool { !(other is UIPanGestureRecognizer) && other !== hold && other !== corner }
        /// The page only scrolls when the corner of a card isn't meant.
        func gestureRecognizer(_ g: UIGestureRecognizer, shouldBeRequiredToFailBy other: UIGestureRecognizer) -> Bool { g === corner && other === page?.panGestureRecognizer }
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
                if open.isEmpty { Empty(icon: "square.grid.2x2", title: "All cards are on Today", text: "Tap the minus on a card to take it away.") }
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
