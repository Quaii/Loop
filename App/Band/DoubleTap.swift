import AudioToolbox
import SwiftUI

/// What two taps on the band do.
enum DoubleTap: String, CaseIterable, Identifiable {
    case nothing, workout, lap, water, caffeine, moment, phone
    static let key = "doubleTap"
    static var current: DoubleTap { UserDefaults.standard.string(forKey: key).flatMap(DoubleTap.init) ?? .nothing }
    var id: Self { self }
    var name: LocalizedStringKey {
        switch self { case .nothing: "Nothing"; case .workout: "Start or end a workout"; case .lap: "Lap"; case .water: "Glass of water"; case .caffeine: "Coffee"; case .moment: "Mark the moment"; case .phone: "Find iPhone" }
    }

    /// Rings a few times, so that the iPhone can be found.
    static func ring() {
        Task { for _ in 0..<6 { AudioServicesPlayAlertSound(1005); try? await Task.sleep(for: .seconds(1.5)) } }
    }
}
