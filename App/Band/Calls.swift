import CallKit
import Foundation

/// Lets the band vibrate while the iPhone rings. iOS only says that there is a call, not who it is, and only while it keeps the app running,
/// which it does for as long as the band is connected.
@MainActor final class Calls: NSObject, CXCallObserverDelegate {
    static let key = "buzzOnCall"
    private let observer = CXCallObserver()
    private var ringing: UUID?, task: Task<Void, Never>?
    private let buzz: () -> Void, quiet: () -> Void

    init(buzz: @escaping () -> Void, quiet: @escaping () -> Void) {
        self.buzz = buzz; self.quiet = quiet
        super.init()
        observer.setDelegate(self, queue: .main)
    }

    nonisolated func callObserver(_ o: CXCallObserver, callChanged c: CXCall) {
        let id = c.uuid, rings = !c.isOutgoing && !c.hasConnected && !c.hasEnded
        Task { @MainActor in changed(id, rings) }
    }
    private func changed(_ id: UUID, _ rings: Bool) {
        if !rings { if ringing == id { ringing = nil; task?.cancel(); task = nil; quiet() }; return }
        guard ringing == nil, UserDefaults.standard.bool(forKey: Self.key) else { return }
        ringing = id
        task = Task { for _ in 0..<6 where !Task.isCancelled { buzz(); try? await Task.sleep(for: .seconds(4)) } }
    }
}
