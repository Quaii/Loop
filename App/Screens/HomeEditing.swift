import Engine
import SwiftUI
import UIKit
import Vault

/// The cards that one page can be made of. Each page keeps its own order and what is hidden.
protocol BoardCard: RawRepresentable, CaseIterable, Identifiable, Hashable where RawValue == String, AllCases == [Self] {
    /// Added to the names under which it is saved. Home has none.
    static var board: String { get }
    var name: LocalizedStringKey { get }
    var icon: String { get }
    var sizes: [CardSize] { get }
    var usualSize: CardSize { get }
    /// A finger resting on it reads its chart, so holding it doesn't begin the arranging.
    var readsFinger: Bool { get }
    /// Has its name above the card and needs a little more room there.
    var hasHeading: Bool { get }
    static var hiddenAtFirst: HiddenCards { get }
}
extension BoardCard {
    var id: Self { self }
    var sizes: [CardSize] { [usualSize] }
    var usualSize: CardSize { .medium }
    var readsFinger: Bool { false }
    var hasHeading: Bool { false }
    static var hiddenAtFirst: HiddenCards { HiddenCards() }
}
extension HomeCard: BoardCard {
    static let board = ""
    static var hiddenAtFirst: HiddenCards { .standard }
}

/// What the cards of a page show, for one day.
@MainActor protocol BoardCards {
    associatedtype Card: BoardCard
    associatedtype Face: View
    associatedtype Link: View
    /// Whether there is anything to show.
    func has(_ card: Card) -> Bool
    /// Whether nothing has to be drawn anew.
    func isSame(as other: Self) -> Bool
    /// The page that is seen, when others lie beside it.
    var isFront: Bool { get }
    /// Whether holding a card begins the arranging.
    var canBegin: Bool { get }
    /// The order as long as the person has none of their own.
    var natural: [Card] { get }
    /// How the card looks, and the same with the page behind it.
    @ViewBuilder func face(_ card: Card, _ size: CardSize) -> Face
    @ViewBuilder func link(_ card: Card, _ size: CardSize) -> Link
}
extension BoardCards {
    var isFront: Bool { true }
    var canBegin: Bool { true }
    var natural: [Card] { Card.allCases }
}
extension DayCards: BoardCards {
    var isFront: Bool { HomeEditing.shared.front == day }
    func isSame(as b: DayCards) -> Bool { day == b.day && isEmpty == b.isEmpty && isLoading == b.isLoading && pulse == b.pulse && record == b.record }
    func face(_ card: HomeCard, _ size: CardSize) -> CardFace { CardFace(card: card, cards: self, size: size) }
    func link(_ card: HomeCard, _ size: CardSize) -> CardLink { CardLink(card: card, cards: self, size: size) }
}

/// Whether a page is being arranged, the way the Home Screen of an iPhone is. Meanwhile no swipe changes the page.
@MainActor @Observable final class HomeEditing {
    static let shared = HomeEditing()
    /// The page that is arranged, by the name of its cards.
    private(set) var on: String? { didSet { if on == nil { lift = nil } } }
    var isOn: Bool { on != nil }
    var isHome: Bool { on == HomeCard.board }
    var isAdding = false
    /// The card a finger is carrying or resizing.
    fileprivate(set) var lift: Lift?
    /// The day that is seen. The finished pages beside it don't listen to the finger.
    @ObservationIgnored var front: Date?

    func begin(_ board: String = HomeCard.board) { guard on != board else { return }; withAnimation(.quick) { on = board } }
    func end() { guard on != nil else { return }; withAnimation(.quick) { on = nil } }
}

/// A card in the air. Only the picture of it below the finger watches this, so the page isn't worked out again for every step of the finger.
@MainActor @Observable final class Lift {
    let id: String, isResizing: Bool
    var origin: CGPoint
    var size: CGSize
    var isUp = false
    /// How large the card is in each of its sizes.
    @ObservationIgnored var known: [CardSize: CGSize] = [:]
    @ObservationIgnored fileprivate var start: CGRect
    @ObservationIgnored fileprivate var grab: CGPoint
    @ObservationIgnored fileprivate var last: String?
    /// The side that stays where it is while the card is resized.
    @ObservationIgnored fileprivate var keepsRight = false
    /// It stands at the end of its row and grows towards the front, though its handle is at the end.
    @ObservationIgnored fileprivate var isAtEnd = false
    /// The small card before it in its row, and the order from before. A wider card takes the whole row, so the other one has to go below it.
    @ObservationIgnored fileprivate var partner: String?
    @ObservationIgnored fileprivate var order: CardOrder?

    fileprivate init(_ id: String, at frame: CGRect, finger: CGPoint, isResizing: Bool) {
        self.id = id; self.isResizing = isResizing; origin = frame.origin; size = frame.size; start = frame; grab = finger
    }
}

/// The cards of a page, which stay the same views while they are arranged. Nothing moves when that begins: they only start to tremble.
/// A finger is followed by UIKit, because SwiftUI's own dragging waits before it lifts something and doesn't say where the finger is.
struct CardBoard<Cards: BoardCards>: View {
    typealias Card = Cards.Card
    let cards: Cards, limit: Int, stage: DayStage?
    @AppStorage private var hidden: HiddenCards
    @AppStorage private var order: CardOrder
    @AppStorage private var sizes: CardSizes
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.layoutDirection) private var direction
    @State private var slots = CardSlots()
    /// Cards without a value today that were given a new place. Those that weren't stand below the others.
    @State private var placed: Set<Card> = []
    private let editing = HomeEditing.shared

    init(cards: Cards, limit: Int = .max, stage: DayStage? = nil) {
        self.cards = cards; self.limit = limit; self.stage = stage
        _hidden = AppStorage(wrappedValue: HiddenCards(), HiddenCards.key + Card.board); _order = AppStorage(wrappedValue: CardOrder(), CardOrder.key + Card.board); _sizes = AppStorage(wrappedValue: CardSizes(), CardSizes.key + Card.board)
    }

    private var columns: Int { typeSize.isAccessibilitySize ? 1 : 2 }
    private var isOn: Bool { editing.on == Card.board }
    /// The order that is seen, also before the person has made one.
    private var current: CardOrder { order.rawValue.isEmpty ? CardOrder(cards.natural) : order }
    private func put(_ card: Card, at other: Card) { var o = current; o.put(card, at: other); order = o }
    private var lifted: Card? { isOn ? editing.lift.flatMap { Card(rawValue: $0.id) } : nil }

    private var shown: [Card] {
        let all = current.all(Card.self).filter { !hidden.contains($0) }
        var out: [Card] = []
        for c in all where cards.has(c) || isOn && placed.contains(c) { if out.count == limit { return out }; out.append(c) }
        stage?.total = out.count
        return isOn ? out + all.filter { !out.contains($0) } : out
    }

    /// The small cards that stand at the end of their row. There is no room to pull beyond them, so they grow towards the front.
    private func atEnd(_ shown: [Card]) -> Set<Card> {
        guard columns > 1 else { return [] }
        var isOpen = false, out: Set<Card> = []
        for c in shown where sizes[c] == .small { if isOpen { out.insert(c) }; isOpen.toggle() }
        return out
    }

    var body: some View {
        let shown = shown, lifted = lifted
        // On Home every card has a size of its own. Elsewhere a small one that is left over takes the whole row.
        CardFlow(columns: columns, keepsSizes: Card.board.isEmpty, slots: slots) {
            ForEach(shown) { card in
                HomeSlot(card: card, cards: cards, size: sizes[card], isOn: isOn, isLifted: lifted == card,
                         remove: { withAnimation(.move) { hidden.set(card, hidden: true) } }, step: { step(card, $0) }, resize: { next(card) })
                    .equatable().isSmallCard(sizes[card] == .small)
            }
        }
        .background { HandTouch(board: Card.board, began: began, moved: moved, ended: ended, resizes: { handle(at: $0) != nil }, carries: { canCarry($0) }).accessibilityHidden(true) }
        .overlay(alignment: .topLeading) {
            if let lift = editing.lift, let lifted { LiftedCard(lift: lift, card: lifted, cards: cards, size: sizes[lifted], width: slots.width, spacing: 10, columns: columns).id(ObjectIdentifier(lift)) }
        }
        .zIndex(1)
        .haptic(.impact(weight: .medium), trigger: isOn).haptic(.selection, trigger: order.rawValue).haptic(.impact(weight: .light), trigger: sizes.rawValue)
        .onAppear { slots.ids = shown.map(\.rawValue) }.onChange(of: shown) { slots.ids = shown.map(\.rawValue) }
        .onChange(of: isOn) { placed = [] }
    }

    // MARK: The finger

    /// Where a card lies on the screen's own axis. The layout counts from the right in Arabic.
    private func frame(_ card: Card) -> CGRect? {
        guard let i = slots.ids.firstIndex(of: card.rawValue), slots.frames.indices.contains(i) else { return nil }
        let f = slots.frames[i]
        return direction == .rightToLeft ? CGRect(x: slots.width - f.maxX, y: f.minY, width: f.width, height: f.height) : f
    }
    private var there: [Card] { slots.ids.compactMap { Card(rawValue: $0) } }
    private func card(at p: CGPoint) -> Card? { there.first { frame($0)?.contains(p) ?? false } }

    /// The handle is in the same corner of every card: at the lower right, or the lower left in Arabic.
    private func handle(at p: CGPoint) -> Card? {
        guard isOn, editing.lift == nil else { return nil }
        return there.first { c in
            guard c.sizes.count > 1, let f = frame(c) else { return false }
            return CGRect(x: direction == .rightToLeft ? f.minX - 8 : f.maxX - 38, y: f.maxY - 38, width: 46, height: 46).contains(p)
        }
    }
    /// Not where the minus is.
    private func canCarry(_ p: CGPoint) -> Bool {
        guard cards.isFront, editing.lift == nil, let c = card(at: p), let f = frame(c) else { return false }
        if !isOn { return !editing.isOn && cards.canBegin && !c.readsFinger }
        let top = f.minY + (c.hasHeading ? BoardRoom.heading + (cards.has(c) ? BoardRoom.title : 0) : 0)
        return !CGRect(x: direction == .rightToLeft ? f.maxX - 28 : f.minX, y: top, width: 28, height: 28).contains(p)
    }

    private func began(_ p: CGPoint, _ isResizing: Bool) {
        let shown = shown, ends = atEnd(shown)
        guard let c = isResizing ? handle(at: p) : card(at: p), let f = frame(c) else { return }
        editing.begin(Card.board)
        let lift = Lift(c.rawValue, at: f, finger: p, isResizing: isResizing)
        lift.isAtEnd = ends.contains(c)
        lift.keepsRight = lift.isAtEnd != (direction == .rightToLeft)
        if isResizing, lift.isAtEnd, let i = shown.firstIndex(of: c) { lift.partner = shown[..<i].last { sizes[$0] == .small }?.rawValue; lift.order = current }
        editing.lift = lift
        withAnimation(.quick) { lift.isUp = true }
    }

    private func moved(_ p: CGPoint) {
        guard let lift = editing.lift, let card = Card(rawValue: lift.id) else { return }
        if lift.isResizing { stretch(lift, card, to: p); return }
        lift.origin = CGPoint(x: lift.start.minX + p.x - lift.grab.x, y: lift.start.minY + p.y - lift.grab.y)
        var over = self.card(at: p)
        // Below everything is the last place.
        if over == nil, let last = there.last(where: { cards.has($0) || placed.contains($0) }), let f = frame(last), p.y > f.maxY { over = last }
        guard let over, over != card else { lift.last = nil; return }
        // Cards of different sizes can still lie below the finger after they made room. They count again once it has left them.
        guard over.rawValue != lift.last, cards.has(over) || placed.contains(over) else { return }
        lift.last = over.rawValue
        withAnimation(.move) { if !cards.has(card) { placed.insert(card) }; put(card, at: over) }
    }

    /// The card follows the finger. As soon as another of its sizes is nearer, the page makes room for that one.
    private func stretch(_ lift: Lift, _ card: Card, to p: CGPoint) {
        let out = (p.x - lift.grab.x) * (direction == .rightToLeft ? -1 : 1), dy = p.y - lift.grab.y, all = lift.known
        // At the edge of the screen a short pull outwards, or one downwards, has to be enough.
        let dx = lift.isAtEnd ? out * (out > 0 ? 5 : 1) + max(dy, 0) * 1.6 : out
        func soft(_ v: CGFloat, _ low: CGFloat, _ high: CGFloat) -> CGFloat { v < low ? low - (low - v) * 0.2 : v > high ? high + (v - high) * (lift.isAtEnd ? 0.02 : 0.2) : v }
        let w = all.values.map(\.width), h = all.values.map(\.height)
        guard let w0 = w.min(), let w1 = w.max(), let h0 = h.min(), let h1 = h.max() else { return }
        let size = CGSize(width: soft(lift.start.width + dx, w0, w1), height: soft(lift.start.height + dy, h0, h1))
        lift.size = size
        if lift.keepsRight { lift.origin.x = lift.start.maxX - size.width }
        let near = all.min { a, b in
            func far(_ s: CGSize) -> CGFloat { hypot((s.width - size.width) / max(w1 - w0, 1) * 1.2, (s.height - size.height) / max(h1 - h0, 1)) }
            return far(a.value) < far(b.value)
        }
        if let near = near?.key, near != sizes[card] { take(near, lift, card) }
    }

    private func take(_ size: CardSize, _ lift: Lift, _ card: Card) {
        withAnimation(.move) {
            sizes[card] = size
            if let partner = lift.partner.flatMap({ Card(rawValue: $0) }), var before = lift.order { if size != .small { before.put(card, at: partner) }; order = before }
        }
        // Its row may have changed. Only the layout knows where it is now.
        DispatchQueue.main.async {
            guard editing.lift === lift, let f = frame(card), f.minY != lift.origin.y else { return }
            withAnimation(.move) { lift.origin.y = f.minY }
        }
    }

    private func ended(_ p: CGPoint) {
        guard let lift = editing.lift, let card = Card(rawValue: lift.id) else { return }
        if lift.isResizing, hypot(p.x - lift.grab.x, p.y - lift.grab.y) < 8 { next(card) }
        DispatchQueue.main.async {
            guard editing.lift === lift else { return }
            withAnimation(.move, completionCriteria: .logicallyComplete) {
                if let f = frame(card) { lift.origin = f.origin; lift.size = f.size }
                lift.isUp = false
            } completion: { if editing.lift === lift { editing.lift = nil } }
        }
    }

    // MARK: Without dragging

    private func next(_ card: Card) {
        let all = card.sizes
        let next = all[((all.firstIndex(of: sizes[card]) ?? 0) + 1) % all.count], shown = shown
        withAnimation(.move) {
            if next != .small, atEnd(shown).contains(card), let i = shown.firstIndex(of: card), let partner = shown[..<i].last(where: { sizes[$0] == .small }) { put(card, at: partner) }
            sizes[card] = next
        }
    }
    private func step(_ card: Card, _ by: Int) {
        let shown = shown
        if let i = shown.firstIndex(of: card), shown.indices.contains(i + by) { withAnimation(.move) { put(card, at: shown[i + by]) } }
    }
}

enum BoardRoom {
    static let heading: CGFloat = 16
    /// How far below its heading a card begins. The minus stands at the corner of the card, never on the heading.
    @MainActor static var title: CGFloat { UIFontMetrics(forTextStyle: .title3).scaledValue(for: 30) }
}

/// Below the cards of a page: begins the arranging, and then holds what could be added.
struct ArrangeButton: View {
    let board: String
    var title: LocalizedStringKey = "Edit page"
    var body: some View {
        let editing = HomeEditing.shared, isOn = editing.on == board
        Button { if isOn { editing.isAdding = true } else { editing.begin(board) } } label: {
            Text(isOn ? "Add cards" : title).font(.subheadline.weight(.medium)).foregroundStyle(Color.soft).padding(.horizontal, 16).frame(height: 44).contentShape(.capsule)
        }
        .buttonStyle(SureTap())
    }
}

/// One card in its place. While another one is moved it has nothing new to work out.
private struct HomeSlot<Cards: BoardCards>: View, Equatable {
    let card: Cards.Card, cards: Cards, size: CardSize, isOn: Bool, isLifted: Bool
    let remove: () -> Void, step: (Int) -> Void, resize: () -> Void
    var language = AppLanguage.current
    @Environment(\.accessibilityReduceMotion) private var isStill

    nonisolated static func == (a: Self, b: Self) -> Bool {
        MainActor.assumeIsolated { a.card == b.card && a.size == b.size && a.isOn == b.isOn && a.isLifted == b.isLifted && a.language == b.language && a.cards.isSame(as: b.cards) }
    }

    var body: some View {
        cards.link(card, size).allowsHitTesting(!isOn)
            .overlay(alignment: .topLeading) { if isOn { minus.transition(.scale(scale: 0.4).combined(with: .opacity)) } }
            .overlay(alignment: .bottomTrailing) { if isOn, card.sizes.count > 1 { handle.transition(.opacity) } }
            .modifier(Trembling(isOn: isOn && !isLifted && !isStill, reach: size == .small ? 0.8 : 0.36, number: Cards.Card.allCases.firstIndex(of: card) ?? 0))
            .opacity(isLifted ? 0 : 1)
            .padding(.top, card.hasHeading ? BoardRoom.heading : 0)
            .accessibilityActions { if isOn { Button("Move up") { step(-1) }; Button("Move down") { step(1) } } }
    }

    private var minus: some View {
        Button(action: remove) {
            Image(systemName: "minus").font(.caption.weight(.heavy)).frame(width: 26, height: 26).background(.thickMaterial, in: .circle).overlay { Circle().strokeBorder(Color.primary.opacity(0.1)) }.frame(width: 44, height: 44).contentShape(.rect)
        }
        .buttonStyle(.plain).offset(x: -17, y: -17 + (card.hasHeading && cards.has(card) ? BoardRoom.title : 0)).accessibilityLabel(Text("Remove") + Text(verbatim: " ") + Text(card.name))
    }
    private var handle: some View {
        ResizeCorner().allowsHitTesting(false)
            .accessibilityElement().accessibilityLabel(Text("Size") + Text(verbatim: " ") + Text(card.name)).accessibilityValue(Text(size.name)).accessibilityAddTraits(.isButton).accessibilityAction { resize() }
    }
}

/// Each card trembles in its own way: it turns and bobs at speeds of its own, begins at another moment and leans to another side first, so no two of them ever move alike.
private struct Trembling: ViewModifier {
    let isOn: Bool, reach: Double, number: Int
    @State private var side = false
    /// A number from 0 to 1 that is far from that of the cards beside it.
    private func own(_ n: Double) -> Double { (Double(number + 1) * n).truncatingRemainder(dividingBy: 1) }
    private func swing(_ time: Double, _ wait: Double) -> Animation { isOn ? .easeInOut(duration: time).repeatForever(autoreverses: true).delay(wait) : .easeOut(duration: 0.14) }
    func body(content: Content) -> some View {
        let turn = reach * (0.82 + 0.36 * own(0.7548)) * (number % 2 == 0 ? 1 : -1), bob = 0.45 + 0.45 * own(0.5698)
        content
            .animation(swing(0.118 + 0.044 * own(0.618), 0.16 * own(0.3247))) { $0.rotationEffect(.degrees(isOn ? side ? turn : -turn : 0)) }
            .animation(swing(0.137 + 0.05 * own(0.4142), 0.2 * own(0.8191))) { $0.offset(x: isOn ? (side ? bob : -bob) * 0.5 : 0, y: isOn ? side ? -bob : bob : 0) }
            .onChange(of: isOn, initial: true) { side = isOn }
    }
}

/// The curve in the lower corner of a card. Pulled outwards the card grows, pulled inwards it shrinks, and a tap takes the next size.
private struct ResizeCorner: View {
    var isHeld = false
    var body: some View {
        Corner().stroke(Color.primary.opacity(isHeld ? 1 : 0.75), style: StrokeStyle(lineWidth: isHeld ? 6 : 5, lineCap: .round))
            .frame(width: 22, height: 22).flipsForRightToLeftLayoutDirection(true)
    }
    private struct Corner: Shape {
        func path(in r: CGRect) -> Path { Path { $0.addArc(center: r.origin, radius: r.width, startAngle: .degrees(12), endAngle: .degrees(78), clockwise: false) } }
    }
}

/// The card under the finger. It lies above the page, which arranges itself below.
private struct LiftedCard<Cards: BoardCards>: View {
    let lift: Lift, card: Cards.Card, cards: Cards, size: CardSize, width: CGFloat, spacing: CGFloat, columns: Int
    @Environment(\.layoutDirection) private var direction

    var body: some View {
        ZStack(alignment: .topLeading) { cards.face(card, size).padding(.top, card.hasHeading ? BoardRoom.heading : 0).id(size).transition(.opacity) }
            .frame(width: max(lift.size.width, 1), height: max(lift.size.height, 1), alignment: .topLeading).clipShape(.rect(cornerRadius: 22))
            .background { RoundedRectangle(cornerRadius: 22).fill(.ultraThinMaterial).opacity(lift.isUp ? 1 : 0) }
            .overlay(alignment: .bottomTrailing) { if lift.isResizing { ResizeCorner(isHeld: lift.isUp) } }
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
            ForEach(card.sizes, id: \.self) { s in
                cards.face(card, s).frame(width: max(s == .small ? (width - spacing * CGFloat(columns - 1)) / CGFloat(columns) : width, 1)).fixedSize()
                    .onGeometryChange(for: CGSize.self) { $0.size } action: { lift.known[s] = $0 }
            }
        }
        .hidden()
    }
}

/// Hears the finger on the cards. Holding a card lifts it, and the corner of a card reacts at once. A quick movement still scrolls the page.
private struct HandTouch: UIViewRepresentable {
    let board: String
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
            hold.minimumPressDuration = HomeEditing.shared.on == hand.board ? 0.12 : 0.45
            return !isCorner && hand.carries(p)
        }
        /// The card below is a button and hears the finger first. It must not keep it for itself; what it would open is stopped by the claim above.
        func gestureRecognizer(_ g: UIGestureRecognizer, shouldRecognizeSimultaneouslyWith other: UIGestureRecognizer) -> Bool { !(other is UIPanGestureRecognizer) && other !== hold && other !== corner }
        /// The page only scrolls when the corner of a card isn't meant.
        func gestureRecognizer(_ g: UIGestureRecognizer, shouldBeRequiredToFailBy other: UIGestureRecognizer) -> Bool { g === corner && other === page?.panGestureRecognizer }
    }
}

/// The cards that aren't on the page, as they would look there. A tap puts one on it.
struct AddCards<Cards: BoardCards>: View {
    let cards: Cards
    @AppStorage private var hidden: HiddenCards
    @AppStorage private var order: CardOrder
    @AppStorage private var sizes: CardSizes
    @Environment(\.dismiss) private var dismiss

    init(cards: Cards) {
        self.cards = cards; let board = Cards.Card.board
        _hidden = AppStorage(wrappedValue: HiddenCards(), HiddenCards.key + board); _order = AppStorage(wrappedValue: CardOrder(), CardOrder.key + board); _sizes = AppStorage(wrappedValue: CardSizes(), CardSizes.key + board)
    }

    var body: some View {
        let open = order.all(Cards.Card.self).filter { hidden.contains($0) }, first = Cards.Card.hiddenAtFirst
        NavigationStack {
            SettingsForm(Text("Add cards")) {
                if open.isEmpty { Empty(icon: "square.grid.2x2", title: Cards.Card.board.isEmpty ? "All cards are on Today" : "All cards are on the page", text: "Tap the minus on a card to take it away.") }
                CardFlow(keepsSizes: true) {
                    ForEach(open) { card in
                        Button { withAnimation(.move) { hidden.set(card, hidden: false); if !order.rawValue.isEmpty || Cards.Card.board.isEmpty { order.append(card) } } } label: {
                            cards.face(card, sizes[card]).allowsHitTesting(false)
                                .overlay(alignment: .topTrailing) { Image(systemName: "plus").font(.caption.weight(.heavy)).foregroundStyle(Color(.systemBackground)).frame(width: 26, height: 26).background(Color.primary, in: .circle).offset(x: 6, y: -6).accessibilityHidden(true) }
                        }
                        .buttonStyle(CardPress()).isSmallCard(sizes[card] == .small).accessibilityElement(children: .ignore).accessibilityLabel(Text(card.name)).accessibilityAddTraits(.isButton)
                    }
                }
            }
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Reset") { withAnimation(.move) { hidden = first; order = CardOrder(); sizes = CardSizes() } }.disabled(hidden == first && order.rawValue.isEmpty && sizes.rawValue.isEmpty) }
                ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } }
            }
        }
        .haptic(.selection, trigger: hidden.rawValue)
    }
}

/// The cards of a page with all that belongs to arranging them.
struct Arranged<Cards: BoardCards>: View {
    let cards: Cards
    @Environment(Model.self) private var model
    @Environment(\.isInFront) private var isInFront
    var body: some View {
        let editing = HomeEditing.shared
        CardBoard(cards: cards)
            .sheet(isPresented: Binding { cards.canBegin && isInFront && editing.on == Cards.Card.board && editing.isAdding } set: { editing.isAdding = $0 }) { AddCards(cards: cards).environment(model) }
            // Another page on top of it ends it.
            .onDisappear { if cards.canBegin, editing.on == Cards.Card.board { editing.end() } }
    }
}
