import SwiftUI

/// The pages that open from the sidebar.
enum SidePage: String, Identifiable, Hashable {
    case health, profile, journal, drinks, weight, goals, alarm, band, settings
    var id: Self { self }

    @MainActor @ViewBuilder var page: some View {
        switch self {
        case .health: LastHealth(); case .profile: ProfilePage(); case .journal: JournalPage(); case .drinks: DrinksPage(); case .weight: WeightPage()
        case .goals: GoalsPage(); case .alarm: AlarmPage(); case .band: BandPage(); case .settings: SettingsPage()
        }
    }
}

/// Health on the latest day with values of a night that is over.
private struct LastHealth: View {
    @Environment(Model.self) private var model
    var body: some View { HealthPage(day: model.days.filter { !$0.value.isRunning() && $0.value.daily.restingHr != nil }.keys.max() ?? Calendar.current.startOfDay(for: .now)) }
}

/// The person on top, a few pages, and at the bottom the band and the settings.
struct Sidebar: View {
    let go: (SidePage) -> Void
    @Environment(Model.self) private var model
    @AppStorage(OwnName.key) private var name = ""
    @Environment(\.tones) private var tones
    private let photo = OwnPhoto.shared

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Button { go(.profile) } label: {
                HStack(spacing: 12) {
                    Group {
                        if let image = photo.image { Image(uiImage: image).resizable().scaledToFill() }
                        else { Image(systemName: "person.fill").font(.system(size: 19)).foregroundStyle(Color.soft).frame(maxWidth: .infinity, maxHeight: .infinity).background(Color.primary.opacity(0.08)) }
                    }
                    .frame(width: 44, height: 44).clipShape(.circle)
                    VStack(alignment: .leading, spacing: 1) {
                        Text(verbatim: name.isEmpty ? tr("Profile") : name).font(.title3.weight(.semibold))
                        if !name.isEmpty { Text("Profile").font(.footnote).foregroundStyle(Color.soft) }
                    }
                    Spacer(minLength: 0)
                }
                .padding(.horizontal, 20).padding(.vertical, 8).contentShape(.rect)
            }
            ScrollView {
                VStack(spacing: 0) {
                    line
                    row("Health", "heart.fill", .health, .heart); row("Goals", "target", .goals, .health)
                    line
                    row("Journal", "book.closed.fill", .journal, .sleep); row("Drinks", "drop.fill", .drinks, .strain); row("Weight", "scalemass.fill", .weight, .steps)
                    line
                    row("Alarm", "alarm.fill", .alarm, .stress)
                }
            }
            .scrollBounceBehavior(.basedOnSize).padding(.top, 6)
            line
            band
            row("Settings", "gearshape.fill", .settings, nil)
        }
        .buttonStyle(.plain).lineLimit(1).minimumScaleFactor(0.75).padding(.top, 6)
    }

    private var line: some View { Rectangle().fill(Color.primary.opacity(0.1)).frame(height: 1).padding(.horizontal, 20).padding(.vertical, 8).accessibilityHidden(true) }

    private var band: some View {
        let strap = model.strap
        return BandButton { go(.band) } label: { isRed in
            HStack(spacing: 14) {
                if let band = strap.paired {
                    BandPicture(hasPack: strap.state == .connected && band.facts.hasPack(), family: band.family, height: 30).frame(width: 28)
                    Text("Band")
                    Spacer(minLength: 8)
                    Group {
                        if case .running = strap.sync { Text("Syncing") }
                        else if strap.state == .refused { Text("Turned down") }
                        else if strap.state == .connecting { Text("Connecting") }
                        else {
                            HStack(spacing: 14) {
                                if let level = band.facts.battery { HStack(spacing: 6) { BatteryBar(level: Int(level.rounded()), height: 16); BatteryLevel(level: Int(level.rounded())) } }
                                if strap.state == .connected, band.facts.hasPack() {
                                    HStack(spacing: 5) { Image(systemName: "battery.100percent.bolt").font(.footnote); if let pack = band.facts.pack { BatteryLevel(level: Int(pack.rounded())) } }.accessibilityElement(children: .combine).accessibilityLabel("Battery pack")
                                }
                            }
                        }
                    }
                    .font(.subheadline).foregroundStyle(Color.soft)
                } else {
                    Image(systemName: "sensor.tag.radiowaves.forward").font(.title3).frame(width: 28).accessibilityHidden(true)
                    Text(isRed ? "Bluetooth is off" : "Connect a band").contentTransition(.opacity)
                    Spacer(minLength: 0)
                }
            }
            .foregroundStyle(isRed ? AnyShapeStyle(Color.softRed) : AnyShapeStyle(.primary)).padding(.horizontal, 20).frame(minHeight: 50).contentShape(.rect)
        }
    }

    private func row(_ name: LocalizedStringKey, _ icon: String, _ page: SidePage, _ tone: Tone?) -> some View {
        Button { go(page) } label: {
            HStack(spacing: 14) {
                Image(systemName: icon).font(.system(size: 18)).foregroundStyle(tone.map { AnyShapeStyle(tones($0)) } ?? AnyShapeStyle(Color.soft)).frame(width: 28).accessibilityHidden(true)
                Text(name).fontWeight(.medium)
                Spacer(minLength: 8)
                SideDetail(page: page)
            }
            .padding(.horizontal, 20).frame(minHeight: 50).contentShape(.rect)
        }
    }
}

/// How things stand, at the end of a row. A view of its own, so that it isn't worked out again while the sidebar moves.
private struct SideDetail: View {
    let page: SidePage
    @Environment(Model.self) private var model

    var body: some View { if let words { Text(verbatim: words).font(.subheadline).monospacedDigit().foregroundStyle(Color.soft) } }

    private var words: String? {
        switch page {
        case .health:
            guard let day = model.days.filter({ !$0.value.isRunning() && $0.value.daily.restingHr != nil }).keys.max(), let r = model.days[day] else { return nil }
            let health = HealthSummary(r, day: day, model: model)
            return !health.isKnown ? nil : health.outside.isEmpty ? tr("As usual") : tr("\(health.outside.count) unusual")
        case .goals:
            let goals = model.wishes.goals.filter { $0.kind != .protein && $0.kind != .weight }, today = Calendar.current.startOfDay(for: .now)
            return goals.isEmpty ? nil : "\(goals.count { (model.reached($0.kind, on: today) ?? 0) >= $0.target }) / \(goals.count)"
        case .drinks: let water = model.water(on: .now); return water == 0 ? nil : "\((Double(water) / 1_000).digits(2)) l"
        case .weight: return model.entries.compactMap { e -> (Int, Double)? in if case .weight(let kg, _) = e.content { (e.at, kg) } else { nil } }.max { $0.0 < $1.0 }.map { Mass.short($0.1) }
        case .alarm: return model.alarm.next()?.formatted(.inApp.hour().minute()) ?? tr("Off")
        default: return nil
        }
    }
}

private extension View {
    /// Marks something that is swiped sideways itself, so that a swipe on it doesn't change the page.
    func marked(_ isOn: Bool) -> some View { background { if isOn { SwipeMark().accessibilityHidden(true) } } }
}
extension View { func keepsSwipes() -> some View { modifier(KeepsSwipes()) } }
private struct KeepsSwipes: ViewModifier {
    @Environment(\.isInFront) private var isInFront
    func body(content: Content) -> some View { content.marked(isInFront) }
}
private struct SwipeMark: UIViewRepresentable {
    @MainActor static let all = NSHashTable<UIView>.weakObjects()
    func makeUIView(context: Context) -> UIView { let v = UIView(); v.isUserInteractionEnabled = false; Self.all.add(v); return v }
    func updateUIView(_ view: UIView, context: Context) {}
    @MainActor static func covers(_ point: CGPoint, in window: UIWindow) -> Bool { all.allObjects.contains { $0.window === window && $0.convert($0.bounds, to: window).contains(point) } }
}

/// Listens for the swipes of the whole app. From the edge of the screen, and on Home from anywhere, a swipe opens the sidebar, and one back closes it.
/// The other way, from the opposite edge or past the last part, it pulls up the panel with everything that can be added.
/// Any other sideways swipe goes to the part beside this one. On a page further in, the swipe belongs to iOS and goes back.
/// A UIKit gesture is used because it wins over scrolling and over the swipes of the calendar. iOS's own edge gesture
/// only hears swipes from the outermost few points, which is too little for the only way into the sidebar.
struct SidebarSwipe: UIViewRepresentable {
    let isOpen: Bool, isFirst: Bool, isLast: Bool, isAdding: Bool, isTouring: Bool, side: CGFloat
    let moved: (CGFloat) -> Void
    let ended: (_ distance: CGFloat, _ speed: CGFloat) -> Void
    let turned: (CGFloat) -> Void
    let landed: (_ distance: CGFloat, _ speed: CGFloat) -> Void
    /// The same for the panel of the plus. It goes further than the finger, because it is lower than the screen is wide.
    let lifted: (CGFloat) -> Void
    let dropped: (_ distance: CGFloat, _ speed: CGFloat) -> Void

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    func makeUIView(context: Context) -> Anchor {
        let view = Anchor()
        view.isUserInteractionEnabled = false
        view.entered = { [weak coordinator = context.coordinator] in coordinator?.listen(in: $0) }
        return view
    }

    func updateUIView(_ view: Anchor, context: Context) { context.coordinator.swipe = self; context.coordinator.update() }
    static func dismantleUIView(_ view: Anchor, coordinator: Coordinator) { coordinator.listen(in: nil) }

    final class Anchor: UIView {
        var entered: (UIWindow?) -> Void = { _ in }
        override func didMoveToWindow() { super.didMoveToWindow(); entered(window) }
    }

    @MainActor final class Coordinator: NSObject, UIGestureRecognizerDelegate {
        var swipe: SidebarSwipe
        private static let strip: CGFloat = 28
        private var down = CGPoint.zero
        private let opening = UIPanGestureRecognizer(), closing = UIPanGestureRecognizer(), turning = UIPanGestureRecognizer(), lifting = UIPanGestureRecognizer()

        init(_ swipe: SidebarSwipe) {
            self.swipe = swipe
            super.init()
            for gesture in [opening, closing, turning, lifting] { gesture.addTarget(self, action: #selector(pan)); gesture.delegate = self; gesture.maximumNumberOfTouches = 1 }
            update()
        }

        func listen(in window: UIWindow?) {
            for gesture in [opening, closing, turning, lifting] { gesture.view?.removeGestureRecognizer(gesture); window?.addGestureRecognizer(gesture) }
        }

        func update() {
            // Changing this during a swipe would cancel it, and the sidebar only changes when a swipe is over.
            if opening.isEnabled != !swipe.isOpen { opening.isEnabled.toggle(); turning.isEnabled = opening.isEnabled; lifting.isEnabled = opening.isEnabled }
            if closing.isEnabled != swipe.isOpen { closing.isEnabled.toggle() }
        }

        @objc private func pan(_ gesture: UIPanGestureRecognizer) {
            let distance = gesture.translation(in: gesture.view).x * swipe.side
            if gesture === lifting {
                switch gesture.state {
                case .changed: swipe.lifted(distance * 1.3)
                case .ended: swipe.dropped(distance * 1.3, gesture.velocity(in: gesture.view).x * swipe.side)
                case .cancelled, .failed: swipe.dropped(0, 0)
                default: break
                }
                return
            }
            if gesture === turning {
                switch gesture.state {
                case .changed: swipe.turned(distance)
                case .ended: swipe.landed(distance, gesture.velocity(in: gesture.view).x * swipe.side)
                case .cancelled, .failed: swipe.landed(0, 0)
                default: break
                }
                return
            }
            switch gesture.state {
            case .changed: swipe.moved(distance)
            case .ended: swipe.ended(distance, gesture.velocity(in: gesture.view).x * swipe.side)
            case .cancelled, .failed: swipe.ended(0, 0)
            default: break
            }
        }

        func gestureRecognizerShouldBegin(_ gesture: UIGestureRecognizer) -> Bool {
            // A sheet lies in the same window.
            guard let pan = gesture as? UIPanGestureRecognizer, let window = pan.view as? UIWindow, window.rootViewController?.presentedViewController == nil else { return false }
            let speed = pan.velocity(in: window)
            guard abs(speed.x) > abs(speed.y), speed.x != 0 else { return false }
            let isBack = speed.x * swipe.side > 0
            if pan === closing { return !isBack }
            if swipe.isAdding { return pan === lifting && isBack }
            let start = down
            guard isAtRoot(start, in: window) else { return false }
            let lifts = !isBack && (isAtEnd(start, in: window) || swipe.isLast)
            if pan === lifting { return lifts }
            if lifts { return false }
            let opens = isBack && (isAtEdge(start, in: window) || swipe.isFirst)
            return pan === opening ? opens : !opens && (isBack ? !swipe.isFirst : !swipe.isLast)
        }

        func gestureRecognizer(_ gesture: UIGestureRecognizer, shouldReceive touch: UITouch) -> Bool {
            guard !swipe.isTouring, !HomeEditing.shared.isOn || gesture === closing else { return false }
            guard gesture !== closing, let window = gesture.view as? UIWindow else { return true }
            let point = touch.location(in: window)
            down = point
            if swipe.isAdding { return gesture === lifting }
            if isAtEdge(point, in: window) { return gesture === opening }
            if isAtEnd(point, in: window) { return gesture === lifting }
            return !SwipeMark.covers(point, in: window)
        }

        private func isAtEdge(_ point: CGPoint, in window: UIWindow) -> Bool { (swipe.side > 0 ? point.x : window.bounds.width - point.x) <= Self.strip }

        private func isAtEnd(_ point: CGPoint, in window: UIWindow) -> Bool { (swipe.side > 0 ? window.bounds.width - point.x : point.x) <= Self.strip }

        /// Whether the page under the finger is the first of its part.
        private func isAtRoot(_ point: CGPoint, in window: UIWindow) -> Bool {
            var one: UIResponder? = window.hitTest(point, with: nil)
            while let here = one {
                if let pages = here as? UINavigationController { return pages.viewControllers.count < 2 }
                one = here.next
            }
            return true
        }

        func gestureRecognizer(_ gesture: UIGestureRecognizer, shouldBeRequiredToFailBy other: UIGestureRecognizer) -> Bool { other is UIPanGestureRecognizer }
    }
}
