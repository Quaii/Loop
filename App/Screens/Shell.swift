import SwiftUI
import Vault

/// The five parts of the app, with the coach in the middle, in Apple's own bar at the bottom. From iOS 26 on it is Liquid Glass.
struct Shell: View {
    private enum Part { case today, trends, coach, training, health }

    @Environment(Model.self) private var model
    @State private var part = Part.today

    var body: some View {
        TabView(selection: $part) {
            HomeView().tabItem { Label("Today", systemImage: "house") }.tag(Part.today)
            NavigationStack { OverviewPage() }.tabItem { Label("Overview", systemImage: "chart.bar") }.tag(Part.trends)
            NavigationStack { CoachPage() }.tabItem { Label("Coach", systemImage: "sparkles") }.tag(Part.coach)
            NavigationStack { TrainingPage() }.tabItem { Label("Training", systemImage: "figure.run") }.tag(Part.training)
            NavigationStack { HealthPage(day: lastNight) }.tabItem { Label("Health", systemImage: "heart") }.tag(Part.health)
        }
        #if DEBUG
        .fullScreenCover(isPresented: .constant(UserDefaults.standard.string(forKey: "page") != nil && model.source == .sample)) { NavigationStack { Self.page(UserDefaults.standard.string(forKey: "page") ?? "") }.environment(model) }
        #endif
        .fullScreenCover(isPresented: Binding { model.training.isPresented } set: { model.training.isPresented = $0 }) { LiveWorkoutPage().environment(model) }
        .haptic(.selection, trigger: part)
        .environment(\.lastMood, Score.recovery.mood(model.days[lastNight].flatMap(Score.recovery.value)))
    }

    /// The latest day with values of a night that is over.
    private var lastNight: Date { model.days.filter { !$0.value.isRunning() && $0.value.daily.restingHr != nil }.keys.max() ?? Calendar.current.startOfDay(for: .now) }

    #if DEBUG
    /// Opens a page straight away, to look at it.
    @ViewBuilder private static func page(_ name: String) -> some View {
        let today = Calendar.current.startOfDay(for: .now), day = Model.shared.days[today].map({ $0.isRunning() || $0.daily.recovery == nil }) ?? true ? Calendar.current.date(byAdding: .day, value: -1, to: today) ?? today : today
        switch name {
        case "age": BodyAgePage(); case "fitness": FitnessPage(); case "hrv": VariabilityPage(); case "ecg": HeartTracePage(); case "journal": JournalPage(); case "cycle": CyclePage(); case "weight": WeightPage(); case "drinks": DrinksPage(); case "blood": BloodPage()
        case "week": WeekPage(); case "goals": GoalsPage(); case "compare": ComparePage(); case "coach": CoachSettings(); case "backup": BackupPage(); case "alarm": AlarmPage(); case "profile": ProfilePage(); case "zones": ZonesPage(); case "steps": StepsPage(); case "power": PowerPage(); case "abilities": AbilitiesPage(); case "timeline": TimelinePage(); case "month": MonthPage(month: day); case "homeset": OwnHomePage(); case "city": CityPage(); case "start": StartWorkoutPage(); case "overview": OverviewPage(); case "health": HealthPage(day: day); case "settings": SettingsPage(); case "band": BandPage()
        case "training": TrainingPage(); case "sleep": ScorePage(score: .sleep, day: day); case "recovery": ScorePage(score: .recovery, day: day); case "strain": ScorePage(score: .strain, day: day); case "need": NeedPage(); case "clock": ClockPage(); case "trial": TrialPage(); case "pause": PausePage(); case "typed": TypedLog(); case "day": TimeOfDayPage(day: day); case "chat": CoachPage(); case "talk": CoachPage().onAppear { Model.shared.coach.open(.init(lines: [.init(isMine: true, text: "Why is my recovery low?"), .init(isMine: false, text: "Your HRV was 48 ms, a bit under your usual 54. You also slept 40 minutes less than you needed."), .init(isMine: false, text: "Here is how it went lately.", charts: [CoachChart(value: "hrv", days: 60)]), .init(isMine: true, text: "And today?"), .init(isMine: false, text: "")])) }; case "sports": SportChoice(sport: .constant("running"))
        case "route": Opened(back: 2); case "lift": Opened(back: 3)
        default: LiveOpened()
        }
    }
    private struct Opened: View { let back: Int; @Environment(Model.self) private var model; var body: some View { if let w = model.workouts(on: Calendar.current.date(byAdding: .day, value: -back, to: Calendar.current.startOfDay(for: .now)) ?? .now).first(where: { model.session(of: $0) != nil }) { WorkoutPage(workout: w) } else { Text(verbatim: "none") } } }
    private struct LiveOpened: View { @Environment(Model.self) private var model; var body: some View { LiveWorkoutPage().onAppear { model.startWorkout("strength", intervals: Intervals(isOn: true)) } } }
    #endif
}
