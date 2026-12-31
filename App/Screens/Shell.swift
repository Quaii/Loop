import SwiftUI
import Vault

/// The four parts of the app. The page is a panel with round corners on a quiet frame that also holds the bar below it.
/// All of it slides aside together to uncover the sidebar, where the other pages are.
struct Shell: View {
    private enum Part: CaseIterable {
        case today, sleep, training, body
        var name: LocalizedStringKey { switch self { case .today: "Today"; case .sleep: "Sleep"; case .training: "Training"; case .body: "Body" } }
        var place: Int { Self.allCases.firstIndex(of: self) ?? 0 }
        var icon: String { switch self { case .today: "house"; case .sleep: "moon"; case .training: "figure.run"; case .body: "heart" } }
    }

    @Environment(Model.self) private var model
    @Environment(\.layoutDirection) private var direction
    @Environment(\.scenePhase) private var phase
    @State private var part = Part.today
    @State private var seen: Set<Part> = [.today]
    /// The part that was in front before. It goes as the new one comes, over the landscape that both share.
    @State private var leaving: Part?
    @State private var goID = UUID()
    @State private var sleepID = UUID()
    @State private var isSleepAtRoot = true
    @Namespace private var space
    @State private var isOpen = false
    /// How far everything is pulled aside, from 0 to 1, and where it was when a finger took hold of it.
    @State private var aside = Glide()
    @State private var asideFrom: CGFloat?
    @State private var screen: CGFloat = 390
    /// The room the phone needs at the top and bottom. Asking the window for it while drawing would make SwiftUI wait for itself and stop.
    @State private var edges = EdgeInsets()
    /// A page picked in the sidebar opens on top of the part that is in front.
    @State private var sidePages: [Part: SidePage] = [:]
    /// All parts lie side by side on one strip.
    @State private var strip = Glide()
    /// Where the strip was when a finger took hold of it. Nil while none does.
    @State private var heldAt: CGFloat?
    /// The part the bar shows.
    @State private var shown = Part.today
    /// How far a part that was tapped in the bar has come in over the one before.
    @State private var fade = 1.0
    /// The panel with everything that can be added, and how far the page is lifted off it, from 0 to 1.
    @State private var isAdding = false
    @State private var lift = Glide()
    @State private var liftFrom: CGFloat?
    /// Goes back by itself, also when iOS takes the finger away without a word, as it does for a call or Control Center.
    @GestureState private var isLifting = false
    /// Whether the finger on the lower edge went up or down first. One that went sideways has nothing to do with the panel. Nil until that is known.
    @State private var isPull: Bool?
    /// What the app is showing about itself right now, and where the finger is that shows it.
    @AppStorage(TourView.key) private var toured = false
    @State private var tour: TourStep?
    @State private var finger: CGFloat = 0
    @State private var isTouching = false
    @Environment(\.accessibilityReduceMotion) private var isStill
    @AppStorage(QuickAdds.key) private var quickAdds = QuickAdds()
    @AppStorage(BarStyle.key) private var barStyle = BarStyle.integrated
    private var isFloating: Bool { barStyle == .floating }
    private var panelHeight: CGFloat { AddPanel.height(quickAdds.all.count, isTight: isFloating) }

    private var width: CGFloat { min(320, screen * 0.8) }
    private var side: CGFloat { direction == .rightToLeft ? -1 : 1 }

    var body: some View {
        ZStack(alignment: .leading) {
            Color.frame.ignoresSafeArea()
            Sidebar { sidePages[part] = $0; move(open: false) }.frame(width: width).offset(x: -60).modifier(Moved(by: aside, x: 60)).accessibilityHidden(!isOpen)
            VStack(spacing: 0) {
                panel.zIndex(1)
                if !isFloating { bar }
            }
            .background(Color.frame.ignoresSafeArea())
            .overlay(alignment: .bottom) { if isFloating { floating } }
            .overlay { if isOpen { Color.clear.contentShape(.rect).onTapGesture { move(open: false) } } }
            .modifier(Moved(by: aside, x: width)).accessibilityHidden(isOpen)
        }
        // Pages with a text field make room for the keyboard themselves.
        .ignoresSafeArea(.keyboard, edges: .bottom)
        .background {
            SidebarSwipe(isOpen: isOpen, isFirst: part == .today, isLast: part == Part.allCases.last, isAdding: isAdding, isTouring: tour != nil, side: side) { pull($0) } ended: { move(open: aside.place + $1 * 0.15 / width > 0.5, speed: $1) } turned: { turn($0) } landed: { land($0, speed: $1) }
        }
        .overlay { if let tour { TourView(step: tour, finger: finger, isTouching: isTouching) { tourOn(to: tour.next) } skip: { tourOn(to: nil) }.transition(.opacity) } }
        .task { await beginTour() }
        .task { await prepare() }
        #if DEBUG
        .task { await Smooth.scroll() }
        // Pulls the panel up and down by itself and says how evenly it went: -lifts YES
        .task { if UserDefaults.standard.bool(forKey: "lifts") { guard await wait(6) else { return }; let f = Frames(); for n in 0..<8 { for i in 1...24 { raise(CGFloat(n % 2 == 0 ? i : -i) * 5); guard await wait(0.008) else { return } }; drop(speed: n % 2 == 0 ? 500 : -500); guard await wait(0.6) else { return } }; f.end() } }
        // Swipes quickly back and forth by itself, each time before the last page has come to rest: -swipes YES
        .task { if UserDefaults.standard.bool(forKey: "swipes") { guard await wait(5) else { return }; let f = Frames(); defer { f.end() }; for way in [-1, -1, -1, 1, 1, 1, -1, 1, -1, -1, 1, 1, -1, -1, -1, 1, 1, 1] as [CGFloat] { for i in 1...4 { turn(way * CGFloat(i) * 32); guard await wait(0.016) else { return } }; land(way * 128, speed: way * 1_600); guard await wait(0.07) else { return } } } }
        // Goes through the parts by itself, to look at how one turns into the next: -goes YES
        .task { if UserDefaults.standard.bool(forKey: "goes") { for p in [Part.sleep, .training, .body, .today, .sleep, .training] { guard await wait(p == .sleep ? 5 : 1.5) else { return }; go(p) } } }
        #endif
        .task(id: tour) { if let tour { await show(tour) } }
        .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { screen = $0 }
        .onGeometryChange(for: EdgeInsets.self) { $0.safeAreaInsets } action: { edges = $0 }
        .haptic(.impact(weight: .light), trigger: isOpen).haptic(.impact(weight: .light), trigger: isAdding)
        #if DEBUG
        .onAppear { if UserDefaults.standard.bool(forKey: "side") { isOpen = true; aside.hold(at: 1) }; if UserDefaults.standard.bool(forKey: "adding") { isAdding = true; lift.hold(at: 1) }; if let p = UserDefaults.standard.object(forKey: "lifted") as? String { lift.hold(at: CGFloat(Double(p) ?? 0)) }; if UserDefaults.standard.bool(forKey: "arranging") { HomeEditing.shared.begin(["sleep": SleepCard.board, "training": TrainingCard.board, "body": BodyCard.board][UserDefaults.standard.string(forKey: "tab") ?? ""] ?? HomeCard.board) }; if let p = UserDefaults.standard.string(forKey: "sidePage").flatMap(SidePage.init) { DispatchQueue.main.asyncAfter(deadline: .now() + 1) { sidePages[part] = p } }; let t = UserDefaults.standard.string(forKey: "tab"); DispatchQueue.main.asyncAfter(deadline: .now() + 1) { switch t { case "sleep": go(.sleep); case "body": go(.body); case "training": go(.training); default: break } } }
        #endif
        #if DEBUG
        .fullScreenCover(isPresented: .constant(UserDefaults.standard.string(forKey: "page") != nil && model.source == .sample)) { NavigationStack { Self.page(UserDefaults.standard.string(forKey: "page") ?? "") }.environment(model) }
        #endif
        .fullScreenCover(isPresented: Binding { model.training.isPresented } set: { model.training.isPresented = $0 }) { LiveWorkoutPage().environment(model) }
        .haptic(.selection, trigger: part)
        // After a pull that ended as it should there is nothing left to do here.
        .onChange(of: isLifting) { if !isLifting { if liftFrom != nil { drop(speed: 0) }; isPull = nil } }
        .onChange(of: phase) { if phase != .active, tour == nil { liftFrom = nil; asideFrom = nil; lift.hold(at: isAdding ? 1 : 0); aside.hold(at: isOpen ? 1 : 0) } }
        .onChange(of: model.opensCoach, initial: true) { if model.opensCoach { model.opensCoach = false; move(open: false); if isAdding { add(false) }; sidePages[part] = .coach } }
        .onChange(of: model.visit) {
            // Something opened there earlier would lie over the night.
            sidePages[.sleep] = nil
            if !isSleepAtRoot { sleepID = UUID(); isSleepAtRoot = true }
            go(.sleep)
        }
        .modifier(OlderQuestion())
        .modifier(NewsAfterUpdate(mayShow: tour == nil && !model.training.isPresented))
        .environment(\.lastMood, Score.recovery.mood(model.days[lastNight].flatMap(Score.recovery.value)))
    }

    private var panel: some View {
        ZStack {
            SharedLandscape().zIndex(-1)
            SeasonAir(isFront: false, rests: model.training.isPresented).zIndex(-0.5)
            SeasonAir(isFront: true, rests: false).zIndex(9)
            held(.today) { HomeView(sidePage: side(.today)) { move(open: true) } }
            held(.sleep) { NavigationStack { SleepPage(isAtRoot: $isSleepAtRoot).navigationDestination(item: side(.sleep)) { $0.page } }.id(sleepID) }
            held(.training) { NavigationStack { TrainingPage().navigationDestination(item: side(.training)) { $0.page } } }
            held(.body) { NavigationStack { BodyPage().navigationDestination(item: side(.body)) { $0.page } } }
        }
        .background { BarRoom(height: isFloating ? BarStyle.height + floatingGap + 6 : 0, pages: "\(seen.count) \(sleepID)").allowsHitTesting(false).accessibilityHidden(true) }
        // The page itself stands still while its edge goes up. Moving it as well would push it below the clock, and iOS would lay out every page anew for each frame.
        .overlay { Color.black.ignoresSafeArea().contentShape(.rect).onTapGesture { add(false) }.gesture(pulling).accessibilityLabel("Close").accessibilityAddTraits(.isButton).modifier(Dimming(by: lift)) }
        .overlay(alignment: .bottom) { if !isFloating { LowerFrame(height: panelHeight).modifier(Moved(by: lift, y: -panelHeight)) } }
        .modifier(PageTop(aside: aside, up: edges.top, down: isFloating ? edges.bottom : nil))
        .overlay(alignment: .bottom) { if !isFloating { adds.modifier(Uncovered(lift: lift, height: panelHeight)) } }
        .overlay(alignment: .bottom) { if !isFloating { grabber.offset(y: 15).modifier(Moved(by: lift, y: -panelHeight)) } }
    }
    private var adds: some View { AddPanel(isTight: isFloating) { add(false) }.contentShape(.rect).highPriorityGesture(pulling).allowsHitTesting(isAdding).accessibilityHidden(!isAdding) }

    /// The same bar as a card over the page. It does everything the one in the frame does.
    private var floating: some View {
        FloatingBar(lift: lift, panelHeight: panelHeight) { parts.contentShape(.rect).highPriorityGesture(barPull) } panel: { adds } handle: { grabber }
            .dynamicTypeSize(...DynamicTypeSize.xxLarge).padding(.horizontal, hasIndicator ? BarStyle.side : 14).padding(.bottom, floatingGap)
    }
    /// From the room the phone needs at the bottom to the card.
    private var floatingGap: CGFloat { UIDevice.current.userInterfaceIdiom == .phone && hasIndicator ? BarStyle.side - edges.bottom : 12 }

    /// The handle lies right on the lower edge of the page and goes with it, so what a finger takes hold of is what moves.
    private var grabber: some View {
        Button { add(!isAdding) } label: { Capsule().fill(Color.grabber).frame(width: 38, height: 5).frame(width: 120, height: 30).contentShape(.rect) }
            .buttonStyle(.plain).highPriorityGesture(pulling).accessibilityLabel(isAdding ? "Close" : "Add")
    }
    /// Pulls the lower edge of the page up and down.
    private var pulling: some Gesture {
        DragGesture(minimumDistance: 6, coordinateSpace: .global).updating($isLifting) { _, on, _ in on = true }.onChanged(pulled).onEnded(letGo)
    }
    private func pulled(_ g: DragGesture.Value) {
        let s = g.translation
        if isPull == nil { isPull = abs(s.height) > abs(s.width) && (isAdding || lift.place > 0 || s.height < 0) }
        if isPull == true { raise(-s.height) }
    }
    private func letGo(_ g: DragGesture.Value) {
        if isPull == true { drop(speed: -g.velocity.height) }
        isPull = nil
    }

    /// The bar in the frame below the page. A swipe up on it pulls up everything that can be added. The handle on the edge above says so.
    private var bar: some View {
        parts.padding(.horizontal, 16)
            .padding(.top, 14).padding(.bottom, UIDevice.current.userInterfaceIdiom == .phone && hasIndicator ? -14 : 8).dynamicTypeSize(...DynamicTypeSize.xxLarge)
            .contentShape(.rect).highPriorityGesture(barPull)
    }
    private var barPull: some Gesture { DragGesture(minimumDistance: 14, coordinateSpace: .global).updating($isLifting) { _, on, _ in on = true }.onChanged(pulled).onEnded(letGo) }

    private var parts: some View {
        HStack(spacing: 0) {
            ForEach(Part.allCases, id: \.self) { p in
                Button { go(p) } label: {
                    // On the card the sign itself is in the middle, and the line hangs below it.
                    Image(systemName: p.icon).symbolVariant(shown == p ? .fill : .none).font(.system(size: 20, weight: .medium)).frame(height: 24)
                        .overlay(alignment: .bottom) { ZStack { if shown == p { Capsule().fill(Color.primary).matchedGeometryEffect(id: "line", in: space) } }.frame(width: 18, height: 2.5).offset(y: 8.5) }
                        .padding(.bottom, isFloating ? 0 : 8.5)
                    .foregroundStyle(shown == p ? AnyShapeStyle(.primary) : AnyShapeStyle(Color.soft)).frame(maxWidth: .infinity).frame(height: 46).contentShape(.rect)
                }
                .buttonStyle(.plain).accessibilityLabel(p.name).accessibilityAddTraits(shown == p ? .isSelected : [])
            }
            // Only while a workout goes on: the way back to it.
            if let sport = model.training.session?.sport {
                Button { model.training.isPresented = true } label: { Image(systemName: Sports.icon(sport)).font(.system(size: 20, weight: .medium)).foregroundStyle(Tones.good).frame(height: 24).padding(.bottom, isFloating ? 0 : 8.5).frame(maxWidth: .infinity).frame(height: 46).contentShape(.rect) }
                    .buttonStyle(CardPress()).accessibilityLabel("Back to the workout")
            }
        }
    }

    private func add(_ open: Bool, speed: CGFloat = 0) { liftFrom = nil; isAdding = open; lift.slide(to: open ? 1 : 0, speed: speed / panelHeight) }
    /// Takes hold of the page wherever it is, also while it still moves. Past the end it follows less and less.
    private func raise(_ distance: CGFloat) {
        // The first few points only told that it is a swipe. Without them nothing jumps.
        if liftFrom == nil { liftFrom = lift.place - distance / panelHeight }
        lift.hold(at: Self.firm((liftFrom ?? 0) + distance / panelHeight))
    }
    private func drop(speed: CGFloat) { add(lift.place + speed * 0.15 / panelHeight > 0.5, speed: speed) }
    private static func firm(_ p: CGFloat) -> CGFloat { p > 1 ? 1 + 0.12 * (1 - exp(1 - p)) : max(p, 0) }
    /// The line at the bottom of phones without a home button leaves more room than the bar needs.
    private var hasIndicator: Bool { edges.bottom > 20 }

    /// Each part is made when it is first needed and then stays as it was left.
    @ViewBuilder private func held(_ p: Part, @ViewBuilder _ page: () -> some View) -> some View {
        if seen.contains(p) || part == p { page().environment(\.isInFront, part == p).opacity(part == p ? fade : p == leaving ? 1 - fade : 1).zIndex(part == p ? 1 : 0).modifier(OnStrip(strip: strip, place: p.place, width: screen, isStill: p == leaving)).allowsHitTesting(part == p).accessibilityHidden(part != p) }
    }
    private func side(_ p: Part) -> Binding<SidePage?> { Binding { sidePages[p] } set: { sidePages[p] = $0 } }

    /// Makes the other parts while nothing moves, so that the first swipe to them doesn't have to wait for it.
    private func prepare() async {
        while model.source == .opening { guard await wait(0.3) else { return } }
        for p in Part.allCases {
            guard await wait(0.6) else { return }
            while heldAt != nil || strip.isMoving || lift.isMoving || aside.isMoving { guard await wait(0.3) else { return } }
            seen.insert(p)
        }
    }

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
        if step == .parts { seen.insert(.sleep) }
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
        case .menu: aside.slide(to: isShown ? 1 : 0, duration: isShown ? 0.95 : 0.7)
        case .parts: shown = isShown ? .sleep : .today; strip.slide(to: isShown ? 1 : 0, duration: isShown ? 0.95 : 0.7)
        case .add: lift.slide(to: isShown ? 1 : 0, duration: isShown ? 0.95 : 0.7)
        case .cards: if isShown { HomeEditing.shared.begin() } else { HomeEditing.shared.end() }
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
        if p != part { HomeEditing.shared.end() }
        if isAdding { add(false) }
        UIApplication.shared.sendAction(#selector(UIResponder.resignFirstResponder), to: nil, from: nil, for: nil)
        guard p != part else { return }
        let id = UUID()
        without { goID = id; heldAt = nil; seen.insert(p); leaving = part; part = p; strip.hold(at: CGFloat(p.place)); fade = 0 }
        withAnimation(.quick) { shown = p }
        // One step later, or the new part would be there at once.
        DispatchQueue.main.async { withAnimation(.quick, completionCriteria: .removed) { fade = 1 } completion: { if goID == id { leaving = nil } } }
    }

    private func move(open: Bool, speed: CGFloat = 0) { asideFrom = nil; isOpen = open; aside.slide(to: open ? 1 : 0, speed: speed / width) }
    private func pull(_ distance: CGFloat) {
        if asideFrom == nil { asideFrom = aside.place }
        aside.hold(at: Self.firm((asideFrom ?? 0) + distance / width))
    }

    /// The latest day with values of a night that is over.
    private var lastNight: Date { model.days.filter { !$0.value.isRunning() && $0.value.daily.restingHr != nil }.keys.max() ?? Calendar.current.startOfDay(for: .now) }

    #if DEBUG
    /// Opens a page straight away, to look at it.
    @ViewBuilder private static func page(_ name: String) -> some View {
        let today = Calendar.current.startOfDay(for: .now), day = Model.shared.days[today].map({ $0.isRunning() || $0.daily.recovery == nil }) ?? true ? Calendar.current.date(byAdding: .day, value: -1, to: today) ?? today : today
        switch name {
        case "more": BodyMore(); case "age": BodyAgePage(); case "fitness": FitnessPage(); case "hrv": VariabilityPage(); case "ecg": HeartTracePage(); case "journal": JournalPage(); case "cycle": CyclePage(); case "weight": WeightPage(); case "drinks": DrinksPage(); case "strength": StrengthPage(); case "fastest": FastestPage(); case "costs": SportCostPage(); case "calendar": ScoreCalendar(); case "night": Edited(day: day)
        case "week": WeekPage(); case "goals": GoalsPage(); case "plan": WeekPlanPage(); case "questions": HabitChoice(); case "compare": ComparePage(); case "coach": CoachSettings(); case "backup": BackupPage(); case "alarm": AlarmPage(); case "bandhealth": BandHealthPage(); case "news": WhatsNewPage(); case "import": HistoryPage(); case "credits": CreditsPage(); case "licenses": LicensesPage(); case "bandhealth": BandHealthPage(); case "vibrations": VibrationsPage(); case "profile": ProfilePage(); case "zones": ZonesPage(); case "steps": StepsPage(); case "power": PowerPage(); case "abilities": AbilitiesPage(); case "timeline": TimelinePage(); case "month": MonthPage(month: day); case "homeset": LookPage(); case "city": CityPage(); case "notices": NoticesPage(); case "start": StartWorkoutPage(); case "overview": OverviewPage(); case "vital": VitalPage(vital: .resting, day: day); case "health": BodyPage(); case "load": LoadPage(); case "asked": AskedCoach(); case "trace": TraceTried(); case "report": WeekPage(isMonth: true); case "settings": SettingsPage(); case "band": BandPage()
        case "training": TrainingPage(); case "sleep": ScorePage(score: .sleep, day: day); case "recovery": ScorePage(score: .recovery, day: day); case "strain": ScorePage(score: .strain, day: day); case "need": NeedPage(); case "clock": ClockPage(); case "trial": TrialPage(); case "pause": PausePage(); case "typed": TypedLog(); case "day": TimeOfDayPage(day: day); case "chat": CoachPage(); case "talk": CoachPage().onAppear { Model.shared.coach.open(.init(lines: [.init(isMine: true, text: "Why is my recovery low?"), .init(isMine: false, text: "Your HRV was 48 ms, a bit under your usual 54. You also slept 40 minutes less than you needed."), .init(isMine: false, text: "Here is how it went lately.", charts: [CoachChart(value: "hrv", days: 60)]), .init(isMine: true, text: "And today?"), .init(isMine: false, text: "")])) }; case "sports": SportChoice(sport: .constant("running"))
        case "ride": LiveOpened(sport: "cycling"); case "edit": Edited(day: Calendar.current.date(byAdding: .day, value: -2, to: today) ?? day, part: .strain); case "route": Opened(back: 2); case "lift": Opened(back: 3); case "drop": DropOpened()
        default: LiveOpened()
        }
    }
    private struct Edited: View { let day: Date; var part = Score.sleep; @Environment(Model.self) private var model; var body: some View { if let r = model.days[day] { EditDay(day: day, record: r, part: part) } } }
    /// The last workout with a recording behind it.
    private struct DropOpened: View { @Environment(Model.self) private var model; var body: some View { if let w = model.days.values.flatMap(\.workouts).max(by: { $0.startTs < $1.startTs }) { WorkoutPage(workout: w) } } }
    private struct Opened: View { let back: Int; @Environment(Model.self) private var model; var body: some View { if let w = model.workouts(on: Calendar.current.date(byAdding: .day, value: -back, to: Calendar.current.startOfDay(for: .now)) ?? .now).first(where: { model.session(of: $0) != nil }) { WorkoutPage(workout: w) } else { Text(verbatim: "none") } } }
    private struct LiveOpened: View { var sport = "strength"; @Environment(Model.self) private var model; var body: some View { LiveWorkoutPage().onAppear { model.startWorkout(sport, route: sport != "strength", intervals: Intervals(isOn: sport == "strength")) } } }
    #endif
}
