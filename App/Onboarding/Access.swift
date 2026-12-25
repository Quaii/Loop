import CoreBluetooth
import SwiftUI
import UserNotifications

/// What iOS asks the person about. Nothing here asks by itself.
@MainActor @Observable final class Access {
    enum Item: String, CaseIterable, Identifiable {
        case bluetooth, notifications
        var id: Self { self }
        var title: String { switch self { case .bluetooth: "Bluetooth"; case .notifications: tr("Notifications") } }
        var symbol: String { switch self { case .bluetooth: "dot.radiowaves.left.and.right"; case .notifications: "bell.fill" } }
        var reason: String { switch self { case .bluetooth: tr("Needed. Everything comes from your band."); case .notifications: tr("For the morning message and the alarm.") } }
    }
    enum Answer { case open, allowed, denied }

    private(set) var answers: [Item: Answer] = [:]
    private(set) var asking: Item?
    @ObservationIgnored private var manager: CBCentralManager?

    subscript(_ item: Item) -> Answer { answers[item] ?? .open }

    func read() async {
        answers[.bluetooth] = switch CBCentralManager.authorization { case .notDetermined: .open; case .allowedAlways: .allowed; default: .denied }
        answers[.notifications] = switch await UNUserNotificationCenter.current().notificationSettings().authorizationStatus { case .notDetermined: .open; case .denied: .denied; default: .allowed }
    }

    /// One question after the other.
    func askForAll() async {
        await read()
        guard asking == nil else { return }
        for item in Item.allCases where self[item] == .open {
            withAnimation(.fade) { asking = item }
            switch item {
            case .bluetooth:
                manager = CBCentralManager()
                while CBCentralManager.authorization == .notDetermined { do { try await Task.sleep(for: .milliseconds(200)) } catch { break } }
                manager = nil
            case .notifications: _ = await Notices.ask()
            }
            await read()
        }
        withAnimation(.fade) { asking = nil }
    }
}
