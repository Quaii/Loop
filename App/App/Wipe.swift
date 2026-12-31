import Foundation
import Security
import SwiftUI
import UserNotifications
import WidgetKit

/// Deleting everything on this iPhone. The files go right away. The rest goes for good when Loop starts the next time, before anything is read,
/// because what is still in memory would write some of it down again.
enum Wipe {
    private static let mark = URL.applicationSupportDirectory.appending(path: "delete-everything")

    static func ask() throws {
        try FileManager.default.createDirectory(at: .applicationSupportDirectory, withIntermediateDirectories: true)
        try Data().write(to: mark, options: .atomic)
    }

    /// Runs before anything else in the app.
    static func finish() {
        guard FileManager.default.fileExists(atPath: mark.path) else { return }
        clear()
        try? FileManager.default.removeItem(at: mark)
    }

    static func clear() {
        let fm = FileManager.default
        for folder in [URL.applicationSupportDirectory, .documentsDirectory, .cachesDirectory, fm.temporaryDirectory, SharedFolder.url].compactMap({ $0 }) {
            // The system's own folder in the shared one isn't the app's to delete, and the mark goes last.
            for f in (try? fm.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)) ?? [] where f.lastPathComponent != mark.lastPathComponent && f.lastPathComponent != "Library" { try? fm.removeItem(at: f) }
        }
        if let id = Bundle.main.bundleIdentifier { UserDefaults.standard.removePersistentDomain(forName: id) }
        Keychain.removeAll()
        let center = UNUserNotificationCenter.current()
        center.removeAllPendingNotificationRequests(); center.removeAllDeliveredNotifications()
        WidgetCenter.shared.reloadAllTimelines()
    }
}

/// All that is left after everything was deleted.
struct ErasedView: View {
    var body: some View {
        VStack(spacing: 10) {
            Spacer()
            Image(systemName: "checkmark").font(.system(size: 40, weight: .semibold)).padding(.bottom, 12).accessibilityHidden(true)
            Text("Everything is deleted").font(.title2.weight(.semibold)).lineLimit(1).minimumScaleFactor(0.7)
            Text("When you open Loop again, it starts from the beginning.").font(.subheadline).foregroundStyle(Color.soft).multilineTextAlignment(.center)
            Spacer()
            Button { exit(0) } label: { Text("Close Loop").font(.headline).frame(maxWidth: .infinity).frame(height: 52).cardSurface() }.buttonStyle(CardPress())
        }
        .padding(24).frame(maxWidth: .infinity, maxHeight: .infinity).background(Color(.systemBackground).ignoresSafeArea())
    }
}
