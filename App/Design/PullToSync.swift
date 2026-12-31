#if os(iOS)
import SwiftUI

/// Pulling a first page down asks the band for what is new. A ring closes while pulling and then turns until it is done.
/// Not the spinner of iOS: it stays invisible below a header of our own.
/// On Today the ring of the battery does that, on the other pages one that comes up below the header.
struct PullToSync: ViewModifier {
    let isOn: Bool
    /// Shown by the header itself.
    var shared: Pull?
    @State private var own = Pull()
    private var pull: Pull { shared ?? own }
    private static let room = 46.0

    func body(content: Content) -> some View {
        if isOn {
            content
                .background { Finder(pull: pull).allowsHitTesting(false).accessibilityHidden(true) }
                // The page itself steps aside. A larger inset would leave it there after the ring is gone.
                .offset(y: shared == nil && pull.isRunning ? Self.room : 0)
                .overlay(alignment: .top) { if shared == nil { Ring(pull: pull).padding(.top, 20) } }
                .accessibilityAction(named: Text("Sync now")) { pull.run() }
        } else { content }
    }

    @MainActor @Observable final class Pull {
        static let today = Pull()
        /// From nothing to 1, where letting go is no longer needed.
        var part = 0.0
        private(set) var isRunning = false
        func run() {
            guard !isRunning else { return }
            withAnimation(.snappy) { isRunning = true }
            if Haptics.isOn { UIImpactFeedbackGenerator(style: .medium).impactOccurred() }
            Task { await Model.shared.pullSync(); withAnimation(.snappy) { isRunning = false }; part = 0 }
        }
    }

    private struct Ring: View {
        let pull: Pull
        @State private var turns = false
        var body: some View {
            let part = pull.isRunning ? 0.72 : pull.part
            Circle().trim(from: 0, to: part).stroke(Color.primary, style: StrokeStyle(lineWidth: 3, lineCap: .round)).rotationEffect(.degrees(-90))
                .background { Circle().stroke(Color.primary.opacity(0.14), lineWidth: 3) }
                .frame(width: 22, height: 22)
                .rotationEffect(.degrees(turns ? 360 : 0)).animation(turns ? .linear(duration: 0.9).repeatForever(autoreverses: false) : .default, value: turns)
                .opacity(pull.isRunning ? 1 : min(1, max(0, pull.part * 1.6 - 0.3))).scaleEffect(pull.isRunning ? 1 : 0.7 + 0.3 * pull.part)
                .onChange(of: pull.isRunning) { turns = pull.isRunning }
                .allowsHitTesting(false).accessibilityHidden(true)
        }
    }

    /// Finds the scroll view of this page and follows how far it is pulled.
    private struct Finder: UIViewRepresentable {
        let pull: Pull
        func makeUIView(context: Context) -> Probe { let v = Probe(); v.pull = pull; v.isUserInteractionEnabled = false; return v }
        func updateUIView(_ v: Probe, context: Context) { v.look() }
    }
    private final class Probe: UIView {
        var pull: Pull?
        private weak var page: UIScrollView?
        private var watch: NSKeyValueObservation?
        override func didMoveToWindow() { super.didMoveToWindow(); look() }
        override func layoutSubviews() { super.layoutSubviews(); look() }

        func look() {
            guard window != nil else { return }
            if let page, page.window != nil { return }
            // The other pages can lie right beside this one, so the place decides.
            let mine = convert(bounds, to: nil)
            func find(_ v: UIView) -> UIScrollView? {
                if let s = v as? UIScrollView, abs(s.convert(s.bounds, to: nil).minX - mine.minX) < 2, abs(s.bounds.width - mine.width) < 2 { return s }
                for x in v.subviews { if let s = find(x) { return s } }
                return nil
            }
            var up = superview
            while let v = up { if let s = find(v) { follow(s); return }; up = v.superview }
        }
        private func follow(_ s: UIScrollView) {
            page = s
            watch = s.observe(\.contentOffset) { [weak self] s, _ in MainActor.assumeIsolated { self?.moved(s) } }
        }
        private func moved(_ s: UIScrollView) {
            guard let pull, !pull.isRunning else { return }
            let part = min(1, max(0, -(s.contentOffset.y + s.adjustedContentInset.top) - 12) / 92)
            if part != pull.part { pull.part = part }
            if part >= 1, s.isTracking { pull.run() }
        }
    }
}
#endif
