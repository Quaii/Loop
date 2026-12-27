import LocalAuthentication
import SwiftUI
import UIKit

/// Keeps the app closed until the person has shown their face, their finger or the code of the iPhone.
/// It lies in a window of its own, so it also covers sheets and what the app switcher shows.
@MainActor @Observable final class AppLock {
    static let shared = AppLock(), key = "appLock"
    static var isOn: Bool { UserDefaults.standard.bool(forKey: key) }

    private(set) var isAsking = false
    @ObservationIgnored private var window: UIWindow?
    /// Closed as well when the app has just been started.
    @ObservationIgnored private var isClosed = AppLock.isOn

    /// The dialog itself makes the app active again. It must not ask a second time by that.
    @ObservationIgnored private var asks = true

    func start() { if isClosed { cover() } }
    func close() { guard Self.isOn else { return }; isClosed = true; asks = true; cover() }

    func open(byHand: Bool = false) {
        guard isClosed, asks || byHand else { return }
        asks = false
        guard Self.isOn else { return uncover() }
        cover()
        Task { if await Self.ask(tr("Open Loop")) { uncover() } }
    }

    /// Nobody is locked out: an iPhone without a code has nothing to ask for, so the app opens.
    static func ask(_ reason: String) async -> Bool {
        guard !shared.isAsking else { return false }
        shared.isAsking = true
        defer { shared.isAsking = false }
        var trouble: NSError?
        let c = LAContext()
        guard c.canEvaluatePolicy(.deviceOwnerAuthentication, error: &trouble) else { return trouble?.code == LAError.passcodeNotSet.rawValue }
        return (try? await c.evaluatePolicy(.deviceOwnerAuthentication, localizedReason: reason)) ?? false
    }
    static var isPossible: Bool { LAContext().canEvaluatePolicy(.deviceOwnerAuthentication, error: nil) }

    private func cover() {
        guard window == nil, let scene = UIApplication.shared.connectedScenes.compactMap({ $0 as? UIWindowScene }).first else { return }
        let w = UIWindow(windowScene: scene)
        w.windowLevel = .alert + 1
        w.overrideUserInterfaceStyle = scene.windows.first?.overrideUserInterfaceStyle ?? .unspecified
        w.rootViewController = UIHostingController(rootView: LockedView())
        w.isHidden = false
        window = w
    }
    private func uncover() {
        isClosed = false
        guard let w = window else { return }
        window = nil
        UIView.animate(withDuration: 0.25) { w.alpha = 0 } completion: { _ in w.isHidden = true }
    }
}

private struct LockedView: View {
    var body: some View {
        VStack(spacing: 14) {
            Image(systemName: "lock.fill").font(.system(size: 34)).foregroundStyle(Color.soft).accessibilityHidden(true)
            Text(verbatim: tr("Loop is locked")).font(.title3.weight(.semibold))
            Button { AppLock.shared.open(byHand: true) } label: { Text(verbatim: tr("Unlock")).font(.headline).onAccent().padding(.horizontal, 30).frame(height: 46).background(Color.plain, in: .capsule) }
                .buttonStyle(CardPress()).padding(.top, 10).opacity(AppLock.shared.isAsking ? 0 : 1)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity).background(Color(.systemBackground).ignoresSafeArea())
    }
}
