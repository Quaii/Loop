import Handoff
import SwiftUI

@main struct PulseApp: App {
    /// First of all, before anything reads what is to be deleted.
    private let wiped: Void = Wipe.finish()
    @UIApplicationDelegateAdaptor(AppDelegate.self) private var delegate
    @State private var model = Model.shared
    @AppStorage(Color.colorfulKey) private var colorful = true
    @AppStorage(AppLanguage.key) private var language = AppLanguage.system

    @AppStorage(Theme.key) private var theme = Theme.system
    @AppStorage("introduced") private var introduced = false
    @Environment(\.scenePhase) private var phase

    init() { HiddenCards.begin() }

    var body: some Scene {
        WindowGroup {
            Group { if model.isErased { ErasedView().transition(.opacity) } else if introduced { Shell().transition(.opacity) } else { OnboardingView { UserDefaults.standard.set(Release.current, forKey: Release.seenKey); withAnimation(.fade) { introduced = true } }.transition(.opacity) } }
                .environment(model)
                .environment(\.isColorful, colorful)
                .environment(\.locale, language.locale).environment(\.layoutDirection, language.layoutDirection)
                .tint(.plain).scrollIndicators(.hidden)
                .background { ThemeSetter(theme: LateNight.shared.isOn ? .late : theme) }
                .onChange(of: theme, initial: true) { LateNight.shared.look() }
                .task {
                    #if DEBUG
                    // A workout that begins before anything is loaded, as from Control Center.
                    if UserDefaults.standard.bool(forKey: "early") { model.startWorkout("running") }
                    if let c = UserDefaults.standard.string(forKey: "card") { Cards.trial(c) }
                    #endif
                    await model.start()
                }
                .onReceive(NotificationCenter.default.publisher(for: .NSSystemTimeZoneDidChange)) { _ in Task { await model.noteZone() } }
                .onOpenURL { model.keeper.offered = Pairing(link: $0) }
                .onChange(of: phase) {
                    if phase == .active { Task { await model.noteZone() }; model.wake(); LateNight.shared.look(); Task { await HomeIcon.tidy(); await Updates.shared.ask() } }
                    if phase == .background { Model.planBackground() }
                }
        }
        .backgroundTask(.appRefresh(Model.refresh)) { await model.background() }
    }
}
