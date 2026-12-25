import AppIntents
import Engine
import Vault

struct RecoveryIntent: AppIntent {
    static var title: LocalizedStringResource = "Recovery"
    @MainActor func perform() async throws -> some IntentResult & ProvidesDialog & ReturnsValue<Int?> {
        await Model.shared.start()
        let v = Model.shared.days[Calendar.current.startOfDay(for: .now)].flatMap(Score.recovery.value).map { Int($0.rounded()) }
        return .result(value: v, dialog: IntentDialog(stringLiteral: v.map { tr("Recovery \($0) %") } ?? tr("No night yet")))
    }
}
struct WaterIntent: AppIntent {
    static var title: LocalizedStringResource = "Glass of water"
    @Parameter(title: "ml", default: 250, controlStyle: .field, inclusiveRange: (10, 3_000)) var ml: Int
    @MainActor func perform() async throws -> some IntentResult & ProvidesDialog {
        await Model.shared.start(); await Model.shared.put(.water(ml: Double(ml)))
        return .result(dialog: IntentDialog(stringLiteral: tr("Saved")))
    }
}
struct CoffeeIntent: AppIntent {
    static var title: LocalizedStringResource = "Coffee"
    @Parameter(title: "mg", default: 95, controlStyle: .field, inclusiveRange: (5, 1_000)) var mg: Int
    @MainActor func perform() async throws -> some IntentResult & ProvidesDialog {
        await Model.shared.start(); await Model.shared.put(.caffeine(mg: Double(mg)))
        return .result(dialog: IntentDialog(stringLiteral: tr("Saved")))
    }
}
struct WorkoutIntent: AppIntent {
    static var title: LocalizedStringResource = "Start a workout"
    static var openAppWhenRun = true
    @MainActor func perform() async throws -> some IntentResult {
        await Model.shared.start()
        let sport = UserDefaults.standard.string(forKey: "lastSport") ?? "running"
        Model.shared.startWorkout(sport, route: Sports.isOutside(sport) && UserDefaults.standard.object(forKey: "recordsRoute") as? Bool ?? true)
        return .result()
    }
}
struct SyncIntent: AppIntent {
    static var title: LocalizedStringResource = "Sync now"
    @MainActor func perform() async throws -> some IntentResult { Model.shared.strap.syncNow(); return .result() }
}

struct PulseShortcuts: AppShortcutsProvider {
    static var appShortcuts: [AppShortcut] {
        AppShortcut(intent: RecoveryIntent(), phrases: ["Recovery in \(.applicationName)", "What is my \(.applicationName) recovery"], shortTitle: "Recovery", systemImageName: "arrow.clockwise.heart.fill")
        AppShortcut(intent: WorkoutIntent(), phrases: ["Start a workout in \(.applicationName)"], shortTitle: "Start a workout", systemImageName: "figure.run")
        AppShortcut(intent: WaterIntent(), phrases: ["Log water in \(.applicationName)"], shortTitle: "Glass of water", systemImageName: "drop.fill")
        AppShortcut(intent: CoffeeIntent(), phrases: ["Log coffee in \(.applicationName)"], shortTitle: "Coffee", systemImageName: "cup.and.saucer.fill")
    }
}
