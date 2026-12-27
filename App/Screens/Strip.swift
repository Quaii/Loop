import SwiftUI

/// Where the strip with the parts of the app is. 0 is the first part, and in between two parts can be seen.
/// It moves by itself frame by frame instead of with SwiftUI's animations. Those add up when one swipe follows the other quickly, and push the pages apart.
@MainActor @Observable final class Strip {
    private(set) var place: CGFloat = 0
    @ObservationIgnored private var goal: CGFloat = 0
    @ObservationIgnored private var speed: CGFloat = 0
    @ObservationIgnored private var pace: CGFloat = 0
    @ObservationIgnored private var last: CFTimeInterval = 0
    @ObservationIgnored private var link: CADisplayLink?

    /// Puts it there at once and stops what was going on.
    func hold(at p: CGFloat) { stop(); place = p }

    /// Slides there without going past it, so that nothing beyond the pages in between ever shows.
    func slide(to p: CGFloat, speed s: CGFloat = 0, duration: Double = 0.4) {
        stop()
        guard !UIAccessibility.isReduceMotionEnabled, place != p else { place = p; return }
        goal = p; speed = s; pace = 2 * .pi / duration; last = 0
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
    let strip: Strip, place: Int, width: CGFloat, isStill: Bool
    func body(content: Content) -> some View { content.offset(x: isStill ? 0 : (CGFloat(place) - strip.place) * width) }
}
