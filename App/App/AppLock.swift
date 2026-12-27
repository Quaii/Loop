import LocalAuthentication
import SwiftUI
import UIKit

/// Keeps the app closed until the person has shown their face, their finger or the code of the iPhone.
/// It lies in a window of its own, so it also covers sheets and what the app switcher shows.
@MainActor @Observable final class AppLock {
    static let shared = AppLock(), key = "appLock"
    static var isOn: Bool { UserDefaults.standard.bool(forKey: key) }

    private(set) var isAsking = false
    /// Only covered, because the app isn't in front. That needs nobody's face.
    private(set) var isResting = false
    @ObservationIgnored private var window: UIWindow?
    @ObservationIgnored private var watch: [any NSObjectProtocol] = []
    /// Closed as well when the app has just been started.
    @ObservationIgnored private var isClosed = AppLock.isOn

    /// The dialog itself makes the app active again. It must not ask a second time by that.
    @ObservationIgnored private var asks = true

    func start() {
        #if DEBUG
        // Starts without asking, to look at the cover: -appLock YES -rests YES
        if UserDefaults.standard.bool(forKey: "rests") { isClosed = false }
        #endif
        if isClosed { cover() }
        guard watch.isEmpty else { return }
        // Told by iOS directly and not by way of a view, which only hears of it with the next update. More than one sign, because any of them can be the first.
        let leaving = [UIScene.willDeactivateNotification, UIApplication.willResignActiveNotification, UIScene.didEnterBackgroundNotification]
        watch = leaving.map { NotificationCenter.default.addObserver(forName: $0, object: nil, queue: nil) { _ in MainActor.assumeIsolated { AppLock.shared.rest() } } }
    }
    func close() { guard Self.isOn else { return }; isClosed = true; asks = true; isResting = false; cover() }

    /// iOS tells this the moment the app switcher comes up, before the app is really left. The cover has to be there at once, or the content can be seen in it.
    /// The question for the face takes the app out of the front as well, also the one in the settings.
    func rest() {
        guard Self.isOn, !isAsking else { return }
        if !isClosed { isResting = true }
        cover()
    }

    /// Whether the app is really in front, asked of iOS itself.
    private var isInFront: Bool { UIApplication.shared.applicationState == .active }

    func open(byHand: Bool = false) {
        // Never really left: nothing to ask for.
        if isResting, !isClosed {
            // On the way to the app switcher the app can be active again for a moment. The cover only leaves when it stays in front.
            Task { try? await Task.sleep(for: .milliseconds(150)); if isResting, !isClosed, isInFront { uncover() } }
            return
        }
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
        w.overrideUserInterfaceStyle = .dark
        let page = UIHostingController(rootView: LockedView())
        // Black by itself, before anything has been drawn on it.
        w.backgroundColor = .black; page.view.backgroundColor = .black; w.isOpaque = true
        w.rootViewController = page
        w.isHidden = false
        // Drawn now and not with the next frame: iOS may take its picture before that.
        w.layoutIfNeeded(); CATransaction.flush()
        window = w
    }
    private func uncover() {
        isClosed = false; isResting = false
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
            if !AppLock.shared.isResting { Button { AppLock.shared.open(byHand: true) } label: { Text(verbatim: tr("Unlock")).font(.headline).onAccent().padding(.horizontal, 30).frame(height: 46).background(Color.plain, in: .capsule) }
                .buttonStyle(CardPress()).padding(.top, 10).opacity(AppLock.shared.isAsking ? 0 : 1) }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity).background(Color.black.ignoresSafeArea()).environment(\.colorScheme, .dark)
    }
}
