import SwiftUI

extension View {
    /// For Home, which has a header of its own. iOS sometimes leaves the bar of the page before behind, with a back button that leads nowhere
    /// and an empty piece of glass. Hiding it in SwiftUI doesn't help then, because SwiftUI believes it is hidden already.
    func withoutNavigationBar() -> some View {
        toolbar(.hidden, for: .navigationBar).background { BarRemover().allowsHitTesting(false).accessibilityHidden(true) }
    }
}

/// While a page slides in, iOS rounds its corners and shows what lies behind all pages, which is plain white or black.
/// This gives it the color of the page, so that no light corner flashes up.
struct PageBacking: UIViewControllerRepresentable {
    let color: Color
    /// For the first page of a part: lets the landscape through that all parts share.
    var isClear = false
    func makeUIViewController(context: Context) -> Painter { let p = Painter(); p.isClear = isClear; return p }
    func updateUIViewController(_ painter: Painter, context: Context) { painter.color = UIColor(color) }

    final class Painter: UIViewController {
        /// The stacks whose first page is clear. What shows at the corners of a page that slides in is then the landscape itself.
        private static let clearOnes = NSHashTable<UINavigationController>.weakObjects()
        var isClear = false
        var color = UIColor.clear { didSet { paint() } }
        override func loadView() { view = UIView(); view.isUserInteractionEnabled = false; view.backgroundColor = .clear }
        override func didMove(toParent parent: UIViewController?) { super.didMove(toParent: parent); paint() }
        override func viewWillAppear(_ animated: Bool) { super.viewWillAppear(animated); paint() }
        private func paint() {
            guard let pages = navigationController else { return }
            if isClear { Self.clearOnes.add(pages) }
            pages.view.backgroundColor = Self.clearOnes.contains(pages) ? .clear : color
            var one = parent
            while let here = one, here !== pages { here.view.backgroundColor = color; one = here.parent }
        }
    }
}

private struct BarRemover: UIViewControllerRepresentable {
    func makeUIViewController(context: Context) -> Watcher { Watcher() }
    func updateUIViewController(_ watcher: Watcher, context: Context) { watcher.check() }

    final class Watcher: UIViewController {
        private var isWaiting = false

        override func loadView() { view = UIView(); view.isUserInteractionEnabled = false }
        override func viewDidAppear(_ animated: Bool) {
            super.viewDidAppear(animated)
            check()
        }
        /// A bar that appears takes its place from the page, so this is called for each one.
        override func viewSafeAreaInsetsDidChange() { super.viewSafeAreaInsetsDidChange(); check() }

        /// Looks a moment later, when iOS is done with what it is doing, and never while pages are moving.
        func check() {
            guard !isWaiting else { return }
            isWaiting = true
            DispatchQueue.main.async { [weak self] in
                guard let self else { return }
                isWaiting = false
                guard let bars = navigationController, !bars.isNavigationBarHidden || !bars.navigationBar.isHidden, isOnTop(of: bars) else { return }
                if let moving = bars.transitionCoordinator { moving.animate(alongsideTransition: nil) { [weak self] _ in self?.check() }; return }
                // Told twice, because iOS ignores it when it already counts the bar as hidden.
                if bars.isNavigationBarHidden { bars.setNavigationBarHidden(false, animated: false) }
                bars.setNavigationBarHidden(true, animated: false)
            }
        }

        private func isOnTop(of bars: UINavigationController) -> Bool {
            guard viewIfLoaded?.window != nil, let top = bars.topViewController else { return false }
            var one: UIViewController? = self
            while let here = one { if here === top { return true }; one = here.parent }
            return false
        }
    }
}
