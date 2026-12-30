import SwiftUI
import Vault

/// What the app offers when its icon is held.
@MainActor enum IconActions {
    private enum Act: String, CaseIterable {
        case workout, water, coffee, sync
        var name: String { switch self { case .workout: tr("Start a workout"); case .water: tr("Glass of water"); case .coffee: tr("Coffee"); case .sync: tr("Sync now") } }
        var icon: String { switch self { case .workout: "figure.run"; case .water: "drop.fill"; case .coffee: "cup.and.saucer.fill"; case .sync: "arrow.triangle.2.circlepath" } }
    }
    /// In the language of the app, so it is told again whenever the app goes to the back.
    static func tell() { UIApplication.shared.shortcutItems = Act.allCases.map { UIApplicationShortcutItem(type: $0.rawValue, localizedTitle: $0.name, localizedSubtitle: nil, icon: UIApplicationShortcutIcon(systemImageName: $0.icon)) } }

    static func run(_ item: UIApplicationShortcutItem) {
        guard let act = Act(rawValue: item.type) else { return }
        Task {
            await Model.shared.start()
            switch act {
            case .workout: await WorkoutControl.begin(); return
            case .water: await Model.shared.put(.water(ml: 250))
            case .coffee: await Model.shared.put(.caffeine(mg: 95))
            case .sync: Model.shared.strap.syncNow()
            }
            if Haptics.isOn { UINotificationFeedbackGenerator().notificationOccurred(.success) }
        }
    }
}

final class AppDelegate: NSObject, UIApplicationDelegate {
    func application(_ application: UIApplication, configurationForConnecting session: UISceneSession, options: UIScene.ConnectionOptions) -> UISceneConfiguration {
        if let item = options.shortcutItem { IconActions.run(item) }
        let c = UISceneConfiguration(name: nil, sessionRole: session.role)
        c.delegateClass = SceneDelegate.self
        return c
    }
}
final class SceneDelegate: NSObject, UIWindowSceneDelegate {
    func windowScene(_ scene: UIWindowScene, performActionFor item: UIApplicationShortcutItem, completionHandler: @escaping (Bool) -> Void) { IconActions.run(item); completionHandler(true) }
}
