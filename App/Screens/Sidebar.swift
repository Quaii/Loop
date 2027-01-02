import SwiftUI

/// The pages that open from the sidebar. The profile, the band and the settings always stand there, the others as the person wants.
enum SidePage: String, Identifiable, Hashable, CaseIterable {
    case lookback, coach, calendar, report, journal, drinks, weight, cycle, habits, alarm, clock, vibrations, week, strength, fastest, age, fitness, hrv, ecg, profile, band, settings
    var id: Self { self }

    @MainActor @ViewBuilder var page: some View {
        switch self {
        case .lookback: OverviewPage(); case .coach: CoachPage(); case .profile: ProfilePage(); case .journal: JournalPage(); case .drinks: DrinksPage()
        case .alarm: AlarmPage(); case .band: BandPage(); case .settings: SettingsPage()
        case .calendar: ScoreCalendar(); case .report: WeekPage(); case .weight: WeightPage(); case .cycle: CyclePage(); case .habits: TrialPage(); case .clock: ClockPage(); case .vibrations: VibrationsPage()
        case .week: WeekPlanPage(); case .strength: StrengthPage(); case .fastest: FastestPage(); case .age: BodyAgePage(); case .fitness: FitnessPage(); case .hrv: VariabilityPage(); case .ecg: HeartTracePage()
        }
    }
    var name: LocalizedStringKey {
        switch self {
        case .lookback: "Look back"; case .coach: "Coach"; case .calendar: "Calendar"; case .report: "Report"; case .journal: "Journal"; case .drinks: "Drinks"; case .weight: "Weight"; case .cycle: "Cycle"
        case .habits: "Habits"; case .alarm: "Alarm"; case .clock: "Body clock"; case .vibrations: "Vibrations"; case .week: "Your week"; case .strength: "Strength"; case .fastest: "Fastest distances"
        case .age: "Body age"; case .fitness: "Fitness"; case .hrv: "Measure HRV"; case .ecg: "ECG"; case .profile: "Profile"; case .band: "Band"; case .settings: "Settings"
        }
    }
    var icon: String {
        switch self {
        case .lookback: "chart.bar.fill"; case .coach: "sparkles"; case .calendar: "square.grid.3x3.fill"; case .report: "doc.text.fill"; case .journal: "book.closed.fill"; case .drinks: "drop.fill"; case .weight: "scalemass.fill"
        case .cycle: "circle.dotted.circle"; case .habits: "checklist"; case .alarm: "alarm.fill"; case .clock: "clock.fill"; case .vibrations: "iphone.radiowaves.left.and.right"; case .week: "target"; case .strength: "dumbbell.fill"
        case .fastest: "stopwatch.fill"; case .age: "figure"; case .fitness: "lungs.fill"; case .hrv: "waveform.path.ecg"; case .ecg: "bolt.heart.fill"; case .profile: "person.fill"; case .band: "sensor.tag.radiowaves.forward"; case .settings: "gearshape.fill"
        }
    }
    var tone: Tone? {
        switch self {
        case .lookback, .calendar, .habits, .fastest, .age, .fitness, .hrv: .health; case .coach, .cycle, .ecg: .heart; case .journal: .sleep; case .drinks, .report, .clock, .week, .strength: .strain
        case .weight: .steps; case .alarm, .vibrations: .stress; case .profile, .band, .settings: nil
        }
    }
    /// What belongs together. A line stands between two rows that don't.
    var kind: Int {
        switch self { case .lookback, .coach, .calendar, .report: 0; case .journal, .drinks, .weight, .cycle, .habits: 1; case .alarm, .clock, .vibrations: 2; case .week, .strength, .fastest: 3; case .age, .fitness, .hrv, .ecg: 4; case .profile, .band, .settings: 5 }
    }
    /// Whether it is offered: not what always stands there, nothing the band can't do, and no cycle for a man who doesn't keep track of one.
    @MainActor func isOffered(_ model: Model) -> Bool {
        switch self {
        case .profile, .band, .settings: false
        case .ecg: HeartTracePage.isThere(model)
        case .cycle: model.wishes.tracksCycle || model.person.sex != "male"
        default: true
        }
    }
}

/// The links the person has put into the sidebar, in their order.
struct SideLinks: RawRepresentable, Equatable {
    static let key = "sideLinks"
    var rawValue = "lookback,coach,journal,drinks,alarm"
    var all: [SidePage] {
        get { rawValue.split(separator: ",").compactMap { SidePage(rawValue: String($0)) }.filter { $0.kind < 5 } }
        set { rawValue = newValue.map(\.rawValue).joined(separator: ",") }
    }
}

/// The person on top, the links they chose, and at the bottom the band and the settings.
struct Sidebar: View {
    let isOpen: Bool
    let go: (SidePage) -> Void
    @Environment(Model.self) private var model
    @State private var isEditing = false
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
            line.padding(.top, 6)
            ScrollView { SideList(isEditing: $isEditing, go: go) }.scrollBounceBehavior(.basedOnSize)
            line
            if Updates.shared.available != nil {
                Link(destination: Updates.page) {
                    HStack(spacing: 14) { Image(systemName: "arrow.down.circle.fill").font(.title3).foregroundStyle(tones(.health)).frame(width: 28).accessibilityHidden(true); Text("Update available"); Spacer(minLength: 0) }
                        .padding(.horizontal, 20).frame(minHeight: 50).contentShape(.rect)
                }
            }
            band
            Button { go(.settings) } label: { SideRow(page: .settings) }
        }
        .buttonStyle(.plain).lineLimit(1).minimumScaleFactor(0.75).padding(.top, 6)
        .onChange(of: isOpen) { if !isOpen { isEditing = false } }
        #if DEBUG
        .onAppear { isEditing = UserDefaults.standard.bool(forKey: "sideEdits") }
        #endif
    }

    private var line: some View { SideLine() }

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
                        else if strap.state == .refused { Text(strap.needsPairing ? "Pair it again" : "Turned down") }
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
}

private struct SideLine: View {
    var body: some View { Rectangle().fill(Color.primary.opacity(0.1)).frame(height: 1).padding(.horizontal, 20).padding(.vertical, 8).accessibilityHidden(true) }
}

/// A picture, a name, and how things stand.
private struct SideRow: View {
    let page: SidePage
    var hasDetail = true
    @Environment(\.tones) private var tones
    var body: some View {
        HStack(spacing: 14) {
            Image(systemName: page.icon).font(.system(size: 18)).foregroundStyle(page.tone.map { AnyShapeStyle(tones($0)) } ?? AnyShapeStyle(Color.soft)).frame(width: 28).accessibilityHidden(true)
            Text(page.name).fontWeight(.medium)
            Spacer(minLength: 8)
            if hasDetail { SideDetail(page: page) }
        }
        .padding(.horizontal, 20).frame(minHeight: 50).contentShape(.rect)
    }
}

/// The links in the middle. Holding one, or the word below them, lets the person arrange them, as on Home.
private struct SideList: View {
    @Binding var isEditing: Bool
    let go: (SidePage) -> Void
    @Environment(Model.self) private var model
    @AppStorage(SideLinks.key) private var links = SideLinks()
    @ScaledMetric(relativeTo: .body) private var height = 50.0
    @State private var isAdding = false
    /// The row under the finger, how far it was pulled, and the place it would take.
    @State private var lifted: SidePage?
    @State private var pulled: CGFloat = 0
    @State private var target = 0

    var body: some View {
        let all = links.all, from = lifted.flatMap(all.firstIndex)
        VStack(spacing: 0) {
            ForEach(Array(all.enumerated()), id: \.element) { i, page in
                VStack(spacing: 0) {
                    if i > 0, !isEditing, all[i - 1].kind != page.kind { SideLine() }
                    if isEditing { edited(page, i, all) } else {
                        // The finger that began the arranging is still down, and letting go must not open the page.
                        Button { if !isEditing { go(page) } } label: { SideRow(page: page) }
                            .simultaneousGesture(LongPressGesture(minimumDuration: 0.45).onEnded { _ in edit(true) })
                            .accessibilityAction(named: Text("Edit")) { edit(true) }
                    }
                }
                .offset(y: page == lifted ? pulled : from.map { i > $0 && i <= target ? -height : i < $0 && i >= target ? height : 0 } ?? 0)
                .zIndex(page == lifted ? 1 : 0)
                .transition(.opacity)
            }
            if isEditing {
                Button { isAdding = true } label: {
                    HStack(spacing: 14) { Image(systemName: "plus").font(.system(size: 18, weight: .semibold)).foregroundStyle(Color.soft).frame(width: 28).accessibilityHidden(true); Text("Add").fontWeight(.medium); Spacer(minLength: 0) }
                        .padding(.horizontal, 20).frame(minHeight: 50).contentShape(.rect)
                }
                .transition(.opacity)
            }
            HStack {
                Button { edit(!isEditing) } label: { Text(isEditing ? "Done" : "Edit").font(.subheadline.weight(.medium)).foregroundStyle(isEditing ? AnyShapeStyle(.primary) : AnyShapeStyle(Color.soft)).padding(.horizontal, 20).frame(minHeight: 44).contentShape(.rect) }
                Spacer(minLength: 0)
            }
        }
        .haptic(.impact(weight: .medium), trigger: isEditing).haptic(.selection, trigger: target).haptic(.selection, trigger: links.rawValue)
        .sheet(isPresented: $isAdding) { SideEditor().environment(model) }
        .onChange(of: isEditing) { if !isEditing { lifted = nil; pulled = 0 } }
    }

    private func edit(_ on: Bool) { withAnimation(.move) { isEditing = on } }

    private func edited(_ page: SidePage, _ i: Int, _ all: [SidePage]) -> some View {
        HStack(spacing: 0) {
            Button { withAnimation(.move) { links.all.removeAll { $0 == page } } } label: {
                Image(systemName: "minus").font(.caption.weight(.heavy)).frame(width: 24, height: 24).background(Color.primary.opacity(0.12), in: .circle).frame(width: 44, height: height).contentShape(.rect)
            }
            .padding(.leading, 10).accessibilityLabel(Text("Remove") + Text(verbatim: " ") + Text(page.name))
            SideRow(page: page, hasDetail: false).padding(.leading, -16)
            Image(systemName: "line.3.horizontal").font(.body.weight(.medium)).foregroundStyle(Color.soft).frame(width: 60, height: height).contentShape(.rect).highPriorityGesture(drag(page, i, all.count)).accessibilityHidden(true)
        }
        .frame(height: height)
        .background { RoundedRectangle(cornerRadius: 14, style: .continuous).fill(Color.frame).overlay { RoundedRectangle(cornerRadius: 14, style: .continuous).fill(Color.primary.opacity(0.08)) }.padding(.horizontal, 8).opacity(page == lifted ? 1 : 0) }
        .accessibilityElement(children: .contain)
        .accessibilityActions { Button("Move up") { move(page, to: i - 1) }; Button("Move down") { move(page, to: i + 1) } }
    }

    /// The others only make way while the finger is down. The new order is kept once the row has come to rest, so nothing is laid out twice.
    private func drag(_ page: SidePage, _ i: Int, _ count: Int) -> some Gesture {
        DragGesture(minimumDistance: 1, coordinateSpace: .global)
            .onChanged { v in
                if lifted == nil { target = i; withAnimation(.quick) { lifted = page } }
                guard lifted == page else { return }
                pulled = min(max(v.translation.height, -CGFloat(i) * height - 12), CGFloat(count - 1 - i) * height + 12)
                let to = min(max(i + Int((pulled / height).rounded()), 0), count - 1)
                if to != target { withAnimation(.move) { target = to } }
            }
            .onEnded { _ in
                guard lifted == page else { return }
                let to = target
                withAnimation(.quick, completionCriteria: .logicallyComplete) { pulled = CGFloat(to - i) * height } completion: {
                    guard lifted == page else { return }
                    var still = Transaction(); still.disablesAnimations = true
                    withTransaction(still) { move(page, to: to); lifted = nil; pulled = 0 }
                }
            }
    }

    private func move(_ page: SidePage, to: Int) {
        var all = links.all
        guard all.indices.contains(to), let i = all.firstIndex(of: page), i != to else { return }
        all.remove(at: i); all.insert(page, at: to); links.all = all
    }
}

/// The pages that aren't in the sidebar yet. A tap adds one.
private struct SideEditor: View {
    @Environment(Model.self) private var model
    @AppStorage(SideLinks.key) private var links = SideLinks()
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        let has = links.all, open = SidePage.allCases.filter { !has.contains($0) && $0.isOffered(model) }
        NavigationStack {
            SettingsForm(Text("Add")) {
                if open.isEmpty { Empty(icon: "sidebar.left", title: "Everything is in the sidebar", text: "Tap the minus on a link to take it away.") } else {
                    SettingsSection {
                        ForEach(open) { page in
                            Button { withAnimation(.move) { links.all.append(page) } } label: {
                                HStack(spacing: 14) { RowIcon(page.icon, page.tone ?? .plain); Text(page.name); Spacer(minLength: 8); Image(systemName: "plus").font(.subheadline.weight(.semibold)).foregroundStyle(Color.soft).accessibilityHidden(true) }.contentShape(.rect)
                            }
                        }
                    } footer: { Text("A tap puts a page into the sidebar.") }
                }
            }
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Reset") { withAnimation(.move) { links = SideLinks() } }.disabled(links == SideLinks()) }
                ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } }
            }
        }
        .haptic(.selection, trigger: links.rawValue)
    }
}

/// How things stand, at the end of a row. A view of its own, so that it isn't worked out again while the sidebar moves.
private struct SideDetail: View {
    let page: SidePage
    @Environment(Model.self) private var model

    var body: some View { if let words { Text(verbatim: words).font(.subheadline).monospacedDigit().foregroundStyle(Color.soft) } }

    private var words: String? {
        switch page {
        case .drinks: let water = model.water(on: .now); return water == 0 ? nil : "\((Double(water) / 1_000).digits(2)) l"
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
/// Any other sideways swipe goes to the part beside this one. On a page further in, the swipe belongs to iOS and goes back.
/// A UIKit gesture is used because it wins over scrolling and over the swipes of the calendar. iOS's own edge gesture
/// only hears swipes from the outermost few points, which is too little for the only way into the sidebar.
struct SidebarSwipe: UIViewRepresentable {
    let isOpen: Bool, isFirst: Bool, isLast: Bool, isAdding: Bool, isTouring: Bool, side: CGFloat
    let moved: (CGFloat) -> Void
    let ended: (_ distance: CGFloat, _ speed: CGFloat) -> Void
    let turned: (CGFloat) -> Void
    let landed: (_ distance: CGFloat, _ speed: CGFloat) -> Void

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
        override func didMoveToWindow() { super.didMoveToWindow(); entered(window); if let window { FingerWatch.listen(in: window) } }
    }

    @MainActor final class Coordinator: NSObject, UIGestureRecognizerDelegate {
        var swipe: SidebarSwipe
        private static let strip: CGFloat = 28
        private var down = CGPoint.zero
        private let opening = UIPanGestureRecognizer(), closing = UIPanGestureRecognizer(), turning = UIPanGestureRecognizer()

        init(_ swipe: SidebarSwipe) {
            self.swipe = swipe
            super.init()
            for gesture in [opening, closing, turning] { gesture.addTarget(self, action: #selector(pan)); gesture.delegate = self; gesture.maximumNumberOfTouches = 1 }
            update()
        }

        func listen(in window: UIWindow?) {
            for gesture in [opening, closing, turning] { gesture.view?.removeGestureRecognizer(gesture); window?.addGestureRecognizer(gesture) }
        }

        func update() {
            // Changing this during a swipe would cancel it, and the sidebar only changes when a swipe is over.
            if opening.isEnabled != !swipe.isOpen { opening.isEnabled.toggle(); turning.isEnabled = opening.isEnabled }
            if closing.isEnabled != swipe.isOpen { closing.isEnabled.toggle() }
        }

        @objc private func pan(_ gesture: UIPanGestureRecognizer) {
            let distance = gesture.translation(in: gesture.view).x * swipe.side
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
            let start = down
            guard isAtRoot(start, in: window) else { return false }
            let opens = isBack && (isAtEdge(start, in: window) || swipe.isFirst)
            return pan === opening ? opens : !opens && (isBack ? !swipe.isFirst : !swipe.isLast)
        }

        func gestureRecognizer(_ gesture: UIGestureRecognizer, shouldReceive touch: UITouch) -> Bool {
            guard !swipe.isTouring, !HomeEditing.shared.isOn || gesture === closing else { return false }
            guard gesture !== closing, let window = gesture.view as? UIWindow else { return true }
            let point = touch.location(in: window)
            down = point
            // The panel at the bottom only goes up and down.
            if swipe.isAdding { return false }
            if isAtEdge(point, in: window) { return gesture === opening }
            return !SwipeMark.covers(point, in: window)
        }

        private func isAtEdge(_ point: CGPoint, in window: UIWindow) -> Bool { (swipe.side > 0 ? point.x : window.bounds.width - point.x) <= Self.strip }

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
