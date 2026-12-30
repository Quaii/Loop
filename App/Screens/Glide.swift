import SwiftUI

/// A place that follows the finger and comes to rest by itself: the strip with the parts, the sidebar, and the panel below the page.
/// It moves frame by frame instead of with SwiftUI's animations. Those add up when one swipe follows the other quickly.
/// Only the few modifiers below read it, so the pages themselves are not worked out again while something moves.
@MainActor @Observable final class Glide {
    private(set) var place: CGFloat = 0
    @ObservationIgnored private var goal: CGFloat = 0
    @ObservationIgnored private var speed: CGFloat = 0
    @ObservationIgnored private var pace: CGFloat = 0
    @ObservationIgnored private var last: CFTimeInterval = 0
    @ObservationIgnored private var link: CADisplayLink?

    var isMoving: Bool { link != nil }

    /// Puts it there at once and stops what was going on.
    func hold(at p: CGFloat) { stop(); place = p }

    /// Slides there without going past it.
    func slide(to p: CGFloat, speed s: CGFloat = 0, duration: Double = 0.4) {
        stop()
        guard !UIAccessibility.isReduceMotionEnabled, place != p else { place = p; return }
        goal = p; pace = 2 * .pi / duration; last = 0
        // As fast as the finger let go, but never so fast that it would go past the goal.
        let away = place - p
        speed = away > 0 ? max(s, -pace * away) : min(s, -pace * away)
        let l = CADisplayLink(target: self, selector: #selector(step))
        l.preferredFrameRateRange = CAFrameRateRange(minimum: 60, maximum: 120, preferred: 120)
        l.add(to: .main, forMode: .common)
        link = l
    }

    private func stop() { link?.invalidate(); link = nil }

    @objc private func step(_ l: CADisplayLink) {
        let time = min(last == 0 ? l.targetTimestamp - l.timestamp : l.targetTimestamp - last, 0.05)
        last = l.targetTimestamp
        // A spring that comes to rest without swinging, worked out exactly for the time that went by.
        let away = place - goal, c = speed + pace * away, fall = exp(-pace * time), next = (away + c * time) * fall
        speed = (speed - pace * c * time) * fall
        if abs(next) < 0.0005 || next * away < 0 { place = goal; stop() } else { place = min(max(goal + next, min(place, goal)), max(place, goal)) }
    }
}

/// One page on the strip, beside the others.
struct OnStrip: ViewModifier {
    let strip: Glide, place: Int, width: CGFloat, isStill: Bool
    func body(content: Content) -> some View {
        let away = isStill ? 0 : CGFloat(place) - strip.place
        // What lies beside the screen isn't drawn. Otherwise it costs as much as what can be seen.
        content.offset(x: away * width).opacity(abs(away) < 1 ? 1 : 0)
    }
}

/// Goes along with a glide, this far when it is at 1.
struct Moved: ViewModifier {
    let by: Glide
    var x: CGFloat = 0, y: CGFloat = 0
    func body(content: Content) -> some View { content.offset(x: x * by.place, y: y * by.place) }
}

/// Darkens what lies below while something else is open.
struct Dimming: ViewModifier {
    let by: Glide
    func body(content: Content) -> some View { content.opacity(0.28 * by.place).allowsHitTesting(by.place > 0).accessibilityHidden(by.place == 0) }
}

/// The upper corners of the page, which appear when it is pulled aside. It reaches up behind the clock, past the view's own frame.
struct PageTop: ViewModifier {
    let aside: Glide, up: CGFloat
    /// How far the page goes on below when nothing is under it. Then its lower corners are round too.
    var down: CGFloat?
    func body(content: Content) -> some View { content.clipShape(TopShape(up: up, down: down, corner: 38 * min(aside.place * 4, 1))) }
}
private struct TopShape: Shape {
    let up: CGFloat, down: CGFloat?, corner: CGFloat
    func path(in rect: CGRect) -> Path {
        let all = CGRect(x: rect.minX, y: rect.minY - up, width: rect.width, height: rect.height + up + (down ?? 0)), low = down == nil ? 0 : corner
        return corner == 0 ? Path(all) : UnevenRoundedRectangle(topLeadingRadius: corner, bottomLeadingRadius: low, bottomTrailingRadius: low, topTrailingRadius: corner, style: .continuous).path(in: all)
    }
}

/// The frame below the page, with the two lower corners of the page cut out of its upper edge. It always looks the same and only slides up over the page,
/// which is far less work than cutting the page itself anew for every frame.
struct LowerFrame: View {
    static let corner: CGFloat = 38
    let height: CGFloat
    var body: some View { Edge().fill(Color.frame).frame(height: height + Self.corner + 40).offset(y: height + 40).allowsHitTesting(false).accessibilityHidden(true) }
    private struct Edge: Shape {
        func path(in rect: CGRect) -> Path {
            Path(rect).subtracting(UnevenRoundedRectangle(bottomLeadingRadius: LowerFrame.corner, bottomTrailingRadius: LowerFrame.corner, style: .continuous).path(in: CGRect(x: rect.minX, y: rect.minY - 100, width: rect.width, height: 100 + LowerFrame.corner)))
        }
    }
}

/// What lies in the frame stands still, and the edge of the page goes over it. Only what it has uncovered can be seen.
struct Uncovered: ViewModifier {
    let lift: Glide, height: CGFloat
    func body(content: Content) -> some View { content.clipShape(Rest(edge: height * (1 - lift.place)), style: FillStyle(eoFill: true)).opacity(lift.place > 0 ? 1 : 0) }
    private struct Rest: Shape {
        /// Where the lower edge of the page is, from the top of the panel.
        let edge: CGFloat
        func path(in rect: CGRect) -> Path {
            var all = Path(CGRect(x: rect.minX, y: rect.minY - 100, width: rect.width, height: rect.height + 160))
            all.addPath(UnevenRoundedRectangle(bottomLeadingRadius: LowerFrame.corner, bottomTrailingRadius: LowerFrame.corner, style: .continuous).path(in: CGRect(x: rect.minX, y: rect.minY - 100, width: rect.width, height: max(100 + edge, 0))))
            return all
        }
    }
}
