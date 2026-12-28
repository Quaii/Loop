#if os(iOS)
import SwiftUI
import UIKit

/// Follows every finger without ever taking a touch away, and knows whether it only tapped. A button otherwise also counts a finger that has moved,
/// as long as it lets go near the button.
final class FingerWatch: UIGestureRecognizer {
    /// How far a finger may move for it to be a tap.
    private static let most: CGFloat = 9
    private(set) static var isTap = true
    /// Something else uses the finger, so no button below it may count it.
    static func claim() { isTap = false }
    private static weak var one: FingerWatch?
    private var down = CGPoint.zero

    static func listen(in window: UIWindow) {
        guard one?.view !== window else { return }
        let w = FingerWatch()
        w.cancelsTouchesInView = false; w.delaysTouchesBegan = false; w.delaysTouchesEnded = false
        window.addGestureRecognizer(w); one = w
    }

    override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent) {
        guard let t = touches.first else { return }
        down = t.location(in: nil); Self.isTap = true
        // A finger that stops a page still rolling on means the page and not what happens to be below it.
        var over = t.view
        while let v = over { if let s = v as? UIScrollView, s.isDecelerating { Self.isTap = false }; over = v.superview }
    }
    override func touchesMoved(_ touches: Set<UITouch>, with event: UIEvent) { follow(touches) }
    override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent) { follow(touches); end() }
    override func touchesCancelled(_ touches: Set<UITouch>, with event: UIEvent) { end() }
    override func canPrevent(_ other: UIGestureRecognizer) -> Bool { false }
    override func canBePrevented(by other: UIGestureRecognizer) -> Bool { false }

    private func follow(_ touches: Set<UITouch>) {
        guard let p = touches.first?.location(in: nil) else { return }
        if hypot(p.x - down.x, p.y - down.y) > Self.most { Self.isTap = false }
    }
    private func end() {
        state = .failed
        // VoiceOver presses buttons without a finger, so the last one must not count for long.
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) { [weak self] in if let self, numberOfTouches == 0 { Self.isTap = true } }
    }
}

/// A button without a look of its own that only answers a real tap.
struct SureTap: PrimitiveButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        Button(role: configuration.role) { if FingerWatch.isTap { configuration.trigger() } } label: { configuration.label }.buttonStyle(.plain)
    }
}
#endif
