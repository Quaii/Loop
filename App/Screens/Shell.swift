import SwiftUI
import Vault

/// The four parts of the app. The page is a panel with round corners on a quiet frame that also holds the bar below it.
/// All of it slides aside together to uncover the sidebar, where the other pages are.
struct Shell: View {
    private enum Part: CaseIterable {
        case today, trends, coach, training
        var name: LocalizedStringKey { switch self { case .today: "Today"; case .trends: "Overview"; case .coach: "Coach"; case .training: "Training" } }
        var place: Int { Self.allCases.firstIndex(of: self) ?? 0 }
        var icon: String { switch self { case .today: "house"; case .trends: "chart.bar"; case .coach: "sparkles"; case .training: "figure.run" } }
    }

    @Environment(Model.self) private var model
    @Environment(\.layoutDirection) private var direction
    @Environment(\.scenePhase) private var phase
    @State private var part = Part.today
    @State private var seen: Set<Part> = [.today]
    /// The part that was in front before. It stays whole below the new one until that covers it, so that nothing shines through while they change.
    @State private var leaving: Part?
    @State private var goID = UUID()
    @Namespace private var space
    @State private var isOpen = false
    /// How far a finger has pulled the panel from where it rests.
    @State private var pulled: CGFloat = 0
    @State private var screen: CGFloat = 390
    /// The room the phone needs at the top and bottom. Asking the window for it while drawing would make SwiftUI wait for itself and stop.
    @State private var edges = EdgeInsets()
    /// A page picked in the sidebar opens on top of the part that is in front.
    @State private var sidePages: [Part: SidePage] = [:]
    /// All parts lie side by side on one strip.
    @State private var strip = Strip()
    /// Where the strip was when a finger took hold of it. Nil while none does.
    @State private var heldAt: CGFloat?
    /// The part the bar shows.
    @State private var shown = Part.today
    /// How far a part that was tapped in the bar has come in over the one before.
    @State private var fade = 1.0
    /// The panel with everything that can be added, and how far a finger has pulled it from where it rests.
    @State private var isAdding = false
    @State private var lifted: CGFloat = 0
    /// Goes back by itself, also when iOS takes the finger away without a word, as it does for a call or Control Center.
    @GestureState private var isLifting = false
    /// What the app is showing about itself right now, and where the finger is that shows it.
    @AppStorage(TourView.key) private var toured = false
    @State private var tour: TourStep?
    @State private var finger: CGFloat = 0
    @State private var isTouching = false
    @Environment(\.accessibilityReduceMotion) private var isStill
    @AppStorage(QuickAdds.key) private var quickAdds = QuickAdds()
    private var panelHeight: CGFloat { AddPanel.height(quickAdds.all.count) }
    private var added: CGFloat { min(max((isAdding ? 1 : 0) + lifted, 0), 1) }

    private var width: CGFloat { min(320, screen * 0.8) }
    private var shift: CGFloat { min(max((isOpen ? width : 0) + pulled, 0), width) }
    private var opened: CGFloat { shift / width }
    private var corner: CGFloat { 38 * min(opened * 4, 1) }
    private var side: CGFloat { direction == .rightToLeft ? -1 : 1 }

    var body: some View {
        ZStack(alignment: .leading) {
            Color.frame.ignoresSafeArea()
            Sidebar { sidePages[part] = $0; move(open: false) }.frame(width: width).offset(x: (opened - 1) * 60).accessibilityHidden(!isOpen)
            VStack(spacing: 0) {
                panel.zIndex(1)
                bar
            }
            .background(Color.frame.ignoresSafeArea())
            .overlay { if opened > 0 { Color.clear.contentShape(.rect).onTapGesture { move(open: false) } } }
            .offset(x: shift).accessibilityHidden(isOpen)
        }
        // Pages with a text field make room for the keyboard themselves.
        .ignoresSafeArea(.keyboard, edges: .bottom)
        .background {
            SidebarSwipe(isOpen: isOpen, isFirst: part == .today, isLast: part == Part.allCases.last, isAdding: isAdding, isTouring: tour != nil, side: side) { pulled = $0 } ended: { distance, speed in
                move(open: (isOpen ? width : 0) + distance + speed * 0.15 > width / 2)
            } turned: { turn($0) } landed: { land($0, speed: $1) } lifted: { lift(-$0) } dropped: { drop(-$0, speed: -$1) }
        }
        .overlay { if let tour { TourView(step: tour, finger: finger, isTouching: isTouching) { tourOn(to: tour.next) } skip: { tourOn(to: nil) }.transition(.opacity) } }
        .task { await beginTour() }
        #if DEBUG
        // Swipes quickly back and forth by itself, each time before the last page has come to rest: -swipes YES
        .task { if UserDefaults.standard.bool(forKey: "swipes") { guard await wait(3) else { return }; for way in [-1, -1, -1, 1, 1, 1, -1, 1, -1, -1, 1, 1, -1, -1, -1, 1, 1, 1] as [CGFloat] { for i in 1...4 { turn(way * CGFloat(i) * 32); guard await wait(0.016) else { return } }; land(way * 128, speed: way * 1_600); guard await wait(0.07) else { return } } } }
        // Goes through the parts by itself, to look at how one turns into the next: -goes YES
        .task { if UserDefaults.standard.bool(forKey: "goes") { for p in [Part.trends, .training, .coach, .today, .trends, .training] { guard await wait(p == .trends ? 5 : 1.5) else { return }; go(p) } } }
        #endif
        .task(id: tour) { if let tour { await show(tour) } }
        .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { screen = $0 }
        .onGeometryChange(for: EdgeInsets.self) { $0.safeAreaInsets } action: { edges = $0 }
        .haptic(.impact(weight: .light), trigger: isOpen).haptic(.impact(weight: .light), trigger: isAdding)
        #if DEBUG
        .onAppear { if UserDefaults.standard.bool(forKey: "side") { isOpen = true }; if UserDefaults.standard.bool(forKey: "adding") { isAdding = true }; lifted = UserDefaults.standard.double(forKey: "lifted"); if UserDefaults.standard.bool(forKey: "arranging") { HomeEditing.shared.isOn = true }; if let p = UserDefaults.standard.string(forKey: "sidePage").flatMap(SidePage.init) { DispatchQueue.main.asyncAfter(deadline: .now() + 1) { sidePages[part] = p } }; let t = UserDefaults.standard.string(forKey: "tab"); DispatchQueue.main.asyncAfter(deadline: .now() + 1) { switch t { case "trends": go(.trends); case "coach": go(.coach); case "training": go(.training); default: break } } }
        #endif
        #if DEBUG
        .fullScreenCover(isPresented: .constant(UserDefaults.standard.string(forKey: "page") != nil && model.source == .sample)) { NavigationStack { Self.page(UserDefaults.standard.string(forKey: "page") ?? "") }.environment(model) }
        #endif
        .fullScreenCover(isPresented: Binding { model.training.isPresented } set: { model.training.isPresented = $0 }) { LiveWorkoutPage().environment(model) }
        .haptic(.selection, trigger: part)
        // After a pull that ended as it should there is nothing left to do here.
        .onChange(of: isLifting) { if !isLifting, lifted != 0, tour == nil { add(added > 0.5) } }
        .onChange(of: phase) { if phase != .active, lifted != 0, tour == nil { add(isAdding) } }
        .onChange(of: model.opensCoach, initial: true) { if model.opensCoach { model.opensCoach = false; move(open: false); go(.coach) } }
        .modifier(OlderQuestion())
        .environment(\.lastMood, Score.recovery.mood(model.days[lastNight].flatMap(Score.recovery.value)))
    }

    private var panel: some View {
        ZStack {
            held(.today) { HomeView(sidePage: side(.today)) { move(open: true) } }
            held(.trends) { NavigationStack { OverviewPage().navigationDestination(item: side(.trends)) { $0.page } } }
            held(.coach) { NavigationStack { CoachPage().navigationDestination(item: side(.coach)) { $0.page } } }
            held(.training) { NavigationStack { TrainingPage().navigationDestination(item: side(.training)) { $0.page } } }
        }
        // The page goes along a little while the frame below it opens.
        .offset(y: added * -36)
        .overlay { if added > 0 { Color.black.opacity(0.28 * added).ignoresSafeArea().contentShape(.rect).onTapGesture { add(false) }.gesture(pulling).accessibilityLabel("Close").accessibilityAddTraits(.isButton) } }
        .clipShape(PanelShape(up: edges.top, top: corner, cut: panelHeight * added))
        .overlay(alignment: .bottom) { AddPanel(part: added) { add(false) }.allowsHitTesting(isAdding).accessibilityHidden(!isAdding).opacity(added > 0 ? 1 : 0)
            // Only what the page has uncovered so far. Otherwise it would lie on top of the page.
            .mask(alignment: .bottom) { Rectangle().frame(height: panelHeight * added + 200).padding(.horizontal, -40).offset(y: 200) } }
        .overlay(alignment: .bottom) { grabber.offset(y: 15 - panelHeight * added) }
    }

    /// The handle lies right on the lower edge of the page and goes with it, so what a finger takes hold of is what moves.
    private var grabber: some View {
        Button { add(!isAdding) } label: { Capsule().fill(Color.grabber).frame(width: 38, height: 5).frame(width: 120, height: 30).contentShape(.rect) }
            .buttonStyle(.plain).highPriorityGesture(pulling).accessibilityLabel(isAdding ? "Close" : "Add")
    }
    /// Pulls the lower edge of the page up and down.
    private var pulling: some Gesture {
        DragGesture(minimumDistance: 6, coordinateSpace: .global).updating($isLifting) { _, on, _ in on = true }.onChanged { lift(-$0.translation.height) }.onEnded { drop(-$0.translation.height, speed: -$0.velocity.height) }
    }

    /// The bar in the frame below the page. A swipe up on it, or sideways, pulls up everything that can be added. The handle on the edge above says so.
    private var bar: some View {
        VStack(spacing: 0) {
            HStack(spacing: 0) {
                ForEach(Part.allCases, id: \.self) { p in
                    Button { go(p) } label: {
                        VStack(spacing: 6) {
                            Image(systemName: p.icon).symbolVariant(shown == p ? .fill : .none).font(.system(size: 20, weight: .medium)).frame(height: 24)
                            ZStack { if shown == p { Capsule().fill(Color.primary).matchedGeometryEffect(id: "line", in: space) } }.frame(width: 18, height: 2.5)
                        }
                        .foregroundStyle(shown == p ? AnyShapeStyle(.primary) : AnyShapeStyle(Color.soft)).frame(maxWidth: .infinity).frame(height: 46).contentShape(.rect)
                    }
                    .buttonStyle(.plain).accessibilityLabel(p.name).accessibilityAddTraits(shown == p ? .isSelected : [])
                }
                // Only while a workout goes on: the way back to it.
                if let sport = model.training.session?.sport {
                    Button { model.training.isPresented = true } label: { Image(systemName: Sports.icon(sport)).font(.system(size: 20, weight: .medium)).foregroundStyle(Tones.good).frame(height: 24).padding(.bottom, 8.5).frame(maxWidth: .infinity).frame(height: 46).contentShape(.rect) }
                        .buttonStyle(CardPress()).accessibilityLabel("Back to the workout")
                }
            }
            .padding(.horizontal, 16)
        }
        .padding(.top, 14).padding(.bottom, UIDevice.current.userInterfaceIdiom == .phone && hasIndicator ? -14 : 8).dynamicTypeSize(...DynamicTypeSize.xxLarge)
        .contentShape(.rect)
        .highPriorityGesture(DragGesture(minimumDistance: 14, coordinateSpace: .global).updating($isLifting) { _, on, _ in on = true }.onChanged { lift(way($0.translation)) }.onEnded { drop(way($0.translation), speed: way($0.velocity)) })
    }
    /// How far a finger on the bar pulls the panel. Closed it follows a swipe up and one to either side, open only up and down.
    private func way(_ s: CGSize) -> CGFloat { isAdding || abs(s.height) > abs(s.width) ? -s.height : abs(s.width) }

    private func add(_ open: Bool) { withAnimation(.move) { isAdding = open; lifted = 0 } }
    private func lift(_ distance: CGFloat) { lifted = distance / panelHeight }
    private func drop(_ distance: CGFloat, speed: CGFloat) { add((isAdding ? 1 : 0) + (distance + speed * 0.15) / panelHeight > 0.5) }
    /// The line at the bottom of phones without a home button leaves more room than the bar needs.
    private var hasIndicator: Bool { edges.bottom > 20 }

    /// Each part is made when it is first needed and then stays as it was left.
    @ViewBuilder private func held(_ p: Part, @ViewBuilder _ page: () -> some View) -> some View {
        if seen.contains(p) || part == p { page().environment(\.isInFront, part == p).opacity(part == p ? fade : 1).zIndex(part == p ? 1 : 0).modifier(OnStrip(strip: strip, place: p.place, width: screen, isStill: p == leaving)).allowsHitTesting(part == p).accessibilityHidden(part != p) }
    }
    private func side(_ p: Part) -> Binding<SidePage?> { Binding { sidePages[p] } set: { sidePages[p] = $0 } }

    // MARK: The tour

    private func wait(_ seconds: Double) async -> Bool { (try? await Task.sleep(for: .seconds(seconds))) != nil }

    private func beginTour() async {
        guard !toured, await wait(0.9) else { return }
        while model.source == .opening { guard await wait(0.3) else { return } }
        guard !model.training.isPresented, model.keeper.offered == nil else { return }
        move(open: false); go(.today); sidePages[.today] = nil
        var first = TourStep.menu
        #if DEBUG
        first = TourStep(rawValue: UserDefaults.standard.integer(forKey: "tourStep")) ?? .menu
        #endif
        withAnimation(.move) { tour = first }
    }

    private func tourOn(to next: TourStep?) {
        if let tour { withAnimation(.move) { pose(tour, false) } }
        withAnimation(.move) { isTouching = false; tour = next }
        if next == nil { toured = true }
    }

    /// Does over and over what the words say, until the next step.
    private func show(_ step: TourStep) async {
        finger = 0
        // The part that comes in has to be there before it can slide.
        if step == .parts { seen.insert(.trends) }
        guard await wait(0.7) else { return }
        if isStill { pose(step, true); return }
        while !Task.isCancelled {
            withAnimation(.easeOut(duration: 0.25)) { isTouching = true }
            guard await wait(step == .cards ? 0.9 : 0.4) else { return }
            withAnimation(.smooth(duration: 0.95)) { finger = 1; pose(step, true) }
            guard await wait(1) else { return }
            withAnimation(.easeOut(duration: 0.3)) { isTouching = false }
            guard await wait(1.7) else { return }
            withAnimation(.smooth(duration: 0.7)) { pose(step, false) }
            guard await wait(1) else { return }
            finger = 0
        }
    }

    /// Moves the real app, not a picture of it.
    private func pose(_ step: TourStep, _ isShown: Bool) {
        switch step {
        case .menu: pulled = isShown ? width : 0
        case .parts: shown = isShown ? .trends : .today; strip.slide(to: isShown ? 1 : 0, duration: isShown ? 0.95 : 0.7)
        case .add: lifted = isShown ? 1 : 0
        case .cards: HomeEditing.shared.isOn = isShown
        }
    }

    // MARK: Swiping between the parts

    /// Moves the strip with the finger, from wherever it just was. The parts beside each other never come apart, however fast one swipe follows the other.
    private func turn(_ distance: CGFloat) {
        if heldAt == nil {
            heldAt = strip.place
            // A part that was just tapped is there at once.
            without { leaving = nil; fade = 1 }
            UIApplication.shared.sendAction(#selector(UIResponder.resignFirstResponder), to: nil, from: nil, for: nil)
        }
        let here = CGFloat(part.place), held = heldAt ?? here, last = CGFloat(Part.allCases.count - 1)
        let to = min(max(held - distance / screen, min(here - 1, held), 0), max(here + 1, held), last)
        for p in Part.allCases where abs(CGFloat(p.place) - to) < 1 { seen.insert(p) }
        strip.hold(at: to)
    }
    private func land(_ distance: CGFloat, speed: CGFloat) {
        guard heldAt != nil else { return }
        heldAt = nil
        let far = distance + speed * 0.2, goes = abs(far) > screen / 2.5 && far * distance > 0, place = part.place + (goes ? (far < 0 ? 1 : -1) : 0)
        let next = Part.allCases.indices.contains(place) ? Part.allCases[place] : part
        seen.insert(next)
        withAnimation(.move) { part = next; shown = next }
        strip.slide(to: CGFloat(next.place), speed: -speed / screen)
    }
    private func without(_ change: () -> Void) {
        var still = Transaction()
        still.disablesAnimations = true
        withTransaction(still, change)
    }

    private func go(_ p: Part) {
        if isAdding { add(false) }
        UIApplication.shared.sendAction(#selector(UIResponder.resignFirstResponder), to: nil, from: nil, for: nil)
        guard p != part else { return }
        let id = UUID()
        without { goID = id; heldAt = nil; seen.insert(p); leaving = part; part = p; strip.hold(at: CGFloat(p.place)); fade = 0 }
        withAnimation(.quick) { shown = p }
        // One step later, or the new part would be there at once.
        DispatchQueue.main.async { withAnimation(.quick, completionCriteria: .removed) { fade = 1 } completion: { if goID == id { leaving = nil } } }
    }

    private func move(open: Bool) { withAnimation(.move) { isOpen = open; pulled = 0 } }

    /// The latest day with values of a night that is over.
    private var lastNight: Date { model.days.filter { !$0.value.isRunning() && $0.value.daily.restingHr != nil }.keys.max() ?? Calendar.current.startOfDay(for: .now) }

    #if DEBUG
    /// Opens a page straight away, to look at it.
    @ViewBuilder private static func page(_ name: String) -> some View {
        let today = Calendar.current.startOfDay(for: .now), day = Model.shared.days[today].map({ $0.isRunning() || $0.daily.recovery == nil }) ?? true ? Calendar.current.date(byAdding: .day, value: -1, to: today) ?? today : today
        switch name {
        case "age": BodyAgePage(); case "fitness": FitnessPage(); case "hrv": VariabilityPage(); case "ecg": HeartTracePage(); case "journal": JournalPage(); case "cycle": CyclePage(); case "weight": WeightPage(); case "drinks": DrinksPage(); case "blood": BloodPage()
        case "week": WeekPage(); case "goals": GoalsPage(); case "compare": ComparePage(); case "coach": CoachSettings(); case "backup": BackupPage(); case "alarm": AlarmPage(); case "bandhealth": BandHealthPage(); case "import": HistoryPage(); case "credits": CreditsPage(); case "profile": ProfilePage(); case "zones": ZonesPage(); case "steps": StepsPage(); case "power": PowerPage(); case "abilities": AbilitiesPage(); case "timeline": TimelinePage(); case "month": MonthPage(month: day); case "homeset": LookPage(); case "city": CityPage(); case "notices": NoticesPage(); case "start": StartWorkoutPage(); case "overview": OverviewPage(); case "vital": VitalPage(vital: .resting, day: day); case "health": HealthPage(day: day); case "settings": SettingsPage(); case "band": BandPage()
        case "training": TrainingPage(); case "sleep": ScorePage(score: .sleep, day: day); case "recovery": ScorePage(score: .recovery, day: day); case "strain": ScorePage(score: .strain, day: day); case "need": NeedPage(); case "clock": ClockPage(); case "trial": TrialPage(); case "pause": PausePage(); case "typed": TypedLog(); case "day": TimeOfDayPage(day: day); case "chat": CoachPage(); case "talk": CoachPage().onAppear { Model.shared.coach.open(.init(lines: [.init(isMine: true, text: "Why is my recovery low?"), .init(isMine: false, text: "Your HRV was 48 ms, a bit under your usual 54. You also slept 40 minutes less than you needed."), .init(isMine: false, text: "Here is how it went lately.", charts: [CoachChart(value: "hrv", days: 60)]), .init(isMine: true, text: "And today?"), .init(isMine: false, text: "")])) }; case "sports": SportChoice(sport: .constant("running"))
        case "route": Opened(back: 2); case "lift": Opened(back: 3)
        default: LiveOpened()
        }
    }
    private struct Opened: View { let back: Int; @Environment(Model.self) private var model; var body: some View { if let w = model.workouts(on: Calendar.current.date(byAdding: .day, value: -back, to: Calendar.current.startOfDay(for: .now)) ?? .now).first(where: { model.session(of: $0) != nil }) { WorkoutPage(workout: w) } else { Text(verbatim: "none") } } }
    private struct LiveOpened: View { @Environment(Model.self) private var model; var body: some View { LiveWorkoutPage().onAppear { model.startWorkout("strength", intervals: Intervals(isOn: true)) } } }
    #endif
}

/// The page with its round corners. The upper ones appear when it is pulled aside. It reaches up behind the clock, past the view's own frame.
private struct PanelShape: Shape {
    /// The status bar, which the panel lies behind.
    var up: CGFloat = 0
    var top: CGFloat
    /// How much of it the frame covers from below.
    var cut: CGFloat = 0
    var animatableData: AnimatablePair<CGFloat, CGFloat> { get { .init(top, cut) } set { top = newValue.first; cut = newValue.second } }
    func path(in rect: CGRect) -> Path {
        UnevenRoundedRectangle(topLeadingRadius: top, bottomLeadingRadius: 38, bottomTrailingRadius: 38, topTrailingRadius: top, style: .continuous)
            .path(in: CGRect(x: rect.minX, y: rect.minY - up, width: rect.width, height: rect.height + up - cut))
    }
}

