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
    private let photo = OwnPhoto.shared

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Button { go(.profile) } label: {
                HStack(spacing: 12) {
                    Group {
                        if let image = photo.image { Image(uiImage: image).resizable().scaledToFill() }
                        else { Image(systemName: "person.fill").font(.system(size: 19)).foregroundStyle(.secondary).frame(maxWidth: .infinity, maxHeight: .infinity).background(Color.primary.opacity(0.08)) }
                    }
                    .frame(width: 44, height: 44).clipShape(.circle)
                    Text(verbatim: name.isEmpty ? tr("Profile") : name).font(.title3.weight(.semibold))
                    Spacer(minLength: 0)
                }
                .padding(.horizontal, 20).padding(.vertical, 8).contentShape(.rect)
            }
            ScrollView {
                VStack(spacing: 0) {
                    row("Health", "heart", .health)
                    Color.clear.frame(height: 14)
                    row("Journal", "book.closed", .journal); row("Drinks", "drop", .drinks); row("Weight", "scalemass", .weight); row("Goals", "target", .goals)
                    row("Alarm", "alarm", .alarm, detail: model.alarm.next()?.formatted(.inApp.hour().minute()))
                }
            }
            .scrollBounceBehavior(.basedOnSize).padding(.top, 14)
            band
            row("Settings", "gearshape", .settings)
        }
        .buttonStyle(.plain).lineLimit(1).minimumScaleFactor(0.75).padding(.top, 6)
    }

    private var band: some View {
        let strap = model.strap
        return Button { go(.band) } label: {
            HStack(spacing: 14) {
                if let band = strap.paired {
                    BandPicture(family: band.family, height: 30).frame(width: 28)
                    Text("Band")
                    Spacer(minLength: 8)
                    Group {
                        if case .running = strap.sync { Text("Syncing") }
                        else if strap.state == .refused { Text("Turned down") }
                        else if strap.state == .connecting { Text("Connecting") }
                        else if let level = band.facts.battery { HStack(spacing: 6) { BatteryBar(level: Int(level.rounded()), height: 16); BatteryLevel(level: Int(level.rounded())) } }
                    }
                    .font(.subheadline).foregroundStyle(.secondary)
                } else {
                    Image(systemName: "sensor.tag.radiowaves.forward").font(.title3).frame(width: 28).accessibilityHidden(true)
                    Text("Connect a band")
                    Spacer(minLength: 0)
                }
            }
            .padding(.horizontal, 20).frame(minHeight: 50).contentShape(.rect)
        }
    }

    private func row(_ name: LocalizedStringKey, _ icon: String, _ page: SidePage, detail: String? = nil) -> some View {
        Button { go(page) } label: {
            HStack(spacing: 14) {
                Image(systemName: icon).font(.title3).frame(width: 28).accessibilityHidden(true)
                Text(name)
                Spacer(minLength: 8)
                if let detail { Text(verbatim: detail).font(.subheadline).monospacedDigit().foregroundStyle(.secondary) }
            }
            .padding(.horizontal, 20).frame(minHeight: 50).contentShape(.rect)
        }
    }
}

/// Listens for a swipe from the edge of the screen, and for one that closes the sidebar again.
/// A UIKit gesture is used because it wins over scrolling and over the swipes of the calendar. iOS's own edge gesture
/// only hears swipes from the outermost few points, which is too little for the only way into the sidebar.
struct SidebarSwipe: UIViewRepresentable {
    let isOpen: Bool, isEnabled: Bool, side: CGFloat
    let moved: (CGFloat) -> Void
    let ended: (_ distance: CGFloat, _ speed: CGFloat) -> Void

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
        private let opening = UIPanGestureRecognizer(), closing = UIPanGestureRecognizer()

        init(_ swipe: SidebarSwipe) {
            self.swipe = swipe
            super.init()
            for gesture in [opening, closing] { gesture.addTarget(self, action: #selector(pan)); gesture.delegate = self; gesture.maximumNumberOfTouches = 1 }
            update()
        }

        func listen(in window: UIWindow?) {
            for gesture in [opening, closing] { gesture.view?.removeGestureRecognizer(gesture); window?.addGestureRecognizer(gesture) }
        }

        func update() {
            // Changing this during a swipe would cancel it, and the sidebar only changes when a swipe is over.
            if opening.isEnabled != (swipe.isEnabled && !swipe.isOpen) { opening.isEnabled.toggle() }
            if closing.isEnabled != swipe.isOpen { closing.isEnabled.toggle() }
        }

        @objc private func pan(_ gesture: UIPanGestureRecognizer) {
            let distance = gesture.translation(in: gesture.view).x * swipe.side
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
            return speed.x * swipe.side * (pan === closing ? -1 : 1) > 0 && abs(speed.x) > abs(speed.y)
        }

        func gestureRecognizer(_ gesture: UIGestureRecognizer, shouldReceive touch: UITouch) -> Bool {
            guard gesture === opening, let window = gesture.view else { return true }
            let x = touch.location(in: window).x
            return (swipe.side > 0 ? x : window.bounds.width - x) <= Self.strip
        }

        func gestureRecognizer(_ gesture: UIGestureRecognizer, shouldBeRequiredToFailBy other: UIGestureRecognizer) -> Bool { other is UIPanGestureRecognizer }
    }
}
