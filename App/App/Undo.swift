import Analytics
import Engine
import SwiftUI
import Vault

/// A small bar for a few seconds after something was deleted, to take it back. It lies above every page and sheet, in a window no larger than itself, so everything else can still be tapped.
@MainActor final class Undo {
    static let shared = Undo()
    private var window: UIWindow?, back: (() -> Void)?, end: Task<Void, Never>?

    func offer(_ back: @escaping () -> Void) {
        guard let scene = UIApplication.shared.connectedScenes.compactMap({ $0 as? UIWindowScene }).first(where: { $0.activationState == .foregroundActive }), let main = scene.windows.first(where: \.isKeyWindow) ?? scene.windows.first else { return }
        self.back = back
        let page = UIHostingController(rootView: Bar { [weak self] in self?.take() }.environment(\.layoutDirection, AppLanguage.current.layoutDirection))
        page.view.backgroundColor = .clear; page.sizingOptions = .intrinsicContentSize; page.safeAreaRegions = []
        let size = page.sizeThatFits(in: CGSize(width: main.bounds.width - 40, height: 60)), w = window ?? UIWindow(windowScene: scene)
        w.windowLevel = .normal + 1; w.overrideUserInterfaceStyle = main.traitCollection.userInterfaceStyle; w.backgroundColor = .clear; w.rootViewController = page
        w.frame = CGRect(x: (main.bounds.width - size.width) / 2, y: main.bounds.height - main.safeAreaInsets.bottom - 84 - size.height, width: size.width, height: size.height)
        if window == nil { w.alpha = 0; w.transform = CGAffineTransform(translationX: 0, y: 16) }
        window = w; w.isHidden = false
        UIView.animate(withDuration: 0.25) { w.alpha = 1; w.transform = .identity }
        UIAccessibility.post(notification: .announcement, argument: tr("Deleted") + ". " + tr("Undo"))
        end?.cancel()
        end = Task { [weak self] in try? await Task.sleep(for: .seconds(UIAccessibility.isVoiceOverRunning ? 15 : 6)); if !Task.isCancelled { self?.close() } }
    }
    private func take() { let b = back; close(); b?(); if Haptics.isOn { UIImpactFeedbackGenerator(style: .light).impactOccurred() } }
    private func close() {
        end?.cancel(); back = nil
        guard let w = window else { return }
        window = nil
        UIView.animate(withDuration: 0.2) { w.alpha = 0 } completion: { _ in w.isHidden = true; w.rootViewController = nil }
    }

    private struct Bar: View {
        let act: () -> Void
        var body: some View {
            HStack(spacing: 18) {
                Text(verbatim: tr("Deleted")).foregroundStyle(Color(.systemBackground).opacity(0.75))
                Button(action: act) { Text(verbatim: tr("Undo")).fontWeight(.semibold).foregroundStyle(Color(.systemBackground)).frame(minHeight: 46).contentShape(.rect) }.buttonStyle(.plain)
            }
            .font(.subheadline).lineLimit(1).fixedSize().padding(.horizontal, 20).background(Color.primary, in: .capsule)
        }
    }
}

extension Model {
    /// Deletes what was entered, and offers to bring it back.
    func delete(_ ids: Set<UUID>) async {
        let gone = entries.filter { ids.contains($0.id) }
        await remove(ids)
        Undo.shared.offer { [weak self] in Task { await self?.bring(gone) } }
    }
    private func bring(_ gone: [Entry]) async { await put(gone.map { var e = $0; e.changed = Int(Date.now.timeIntervalSince1970) + 1; return e }) }

    /// The same for a nap that is taken out of a day.
    func delete(from record: DayRecord, _ change: (inout Correction) -> Void) async {
        let before = await correction(record)
        await correct(record, change)
        Undo.shared.offer { [weak self] in Task { await self?.correct(record) { $0 = before } } }
    }

    /// A workout goes from the day and, when it was recorded in the app, from there too.
    func delete(_ w: WorkoutRow, from record: DayRecord) async {
        let time = w.startTs..<max(w.startTs + 1, w.endTs), before = await correction(record)
        let gone = entries.filter { e in if case .workout(let s) = e.content { s.start < time.upperBound && time.lowerBound < max(s.end, s.start + 1) } else { false } }
        if !gone.isEmpty { await remove(Set(gone.map(\.id))) }
        await correct(record) { c in c.added.removeAll { $0.time.overlaps(time) }; c.names.removeAll { $0.time.overlaps(time) }; c.removed.append(time) }
        Undo.shared.offer { [weak self] in Task { await self?.bring(gone); await self?.correct(record) { $0 = before } } }
    }

    /// Gives a workout other times. The recording in the app is cut to them, with its route.
    func move(_ w: WorkoutRow, in record: DayRecord, to time: Range<Int>) async {
        let old = w.startTs..<max(w.startTs + 1, w.endTs), own = session(of: w)
        if let own, let e = entries.first(where: { $0.content == .workout(own) }) {
            await put([Entry(.workout(own.cut(to: time)), at: time.lowerBound, id: e.id, source: e.source)])
        }
        await correct(record) { $0.moveWorkout(old, to: time, name: w.sport) }
    }

    /// Asks the band for what is new, as pulling down a page does. The circle turns until it is there, but never for long: a large transfer goes on by itself.
    func pullSync() async {
        guard strap.paired != nil, strap.state == .connected else { try? await Task.sleep(for: .seconds(0.6)); return }
        strap.syncNow()
        for i in 0..<60 {
            try? await Task.sleep(for: .milliseconds(200))
            if Task.isCancelled { return }
            if case .running = strap.sync { continue } else if i > 5 { return }
        }
    }
}
