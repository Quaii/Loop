#if DEBUG
import SwiftUI
import UIKit

/// Measures how long the app needs for each frame.
@MainActor final class Frames: NSObject {
    private var link: CADisplayLink?, last: CFTimeInterval = 0, all: [Double] = [], slow: [String] = []
    /// When something was last done, to see how long after it the slow frames come.
    var acted = CACurrentMediaTime()
    var each: (Int) -> Void = { _ in }
    override init() { super.init(); link = CADisplayLink(target: self, selector: #selector(tick)); link?.preferredFrameRateRange = .init(minimum: 60, maximum: 120, preferred: 120); link?.add(to: .main, forMode: .common) }
    @objc private func tick(_ l: CADisplayLink) { let now = CACurrentMediaTime(); if last > 0 { all.append((now - last) * 1000); if now - last > 0.025 { slow.append("\(Int((now - acted) * 1000)):\(Int((now - last) * 1000))") } }; last = now; each(all.count) }
    func end(_ name: String = "") { link?.invalidate(); let s = all.sorted(); guard !s.isEmpty else { return }; print("FRAMES", name, s.count, "median", Int(s[s.count / 2]), "p95", Int(s[s.count * 95 / 100]), "longest", Int(s.last ?? 0), "over 25 ms", s.filter { $0 > 25 }.count, "at", slow.joined(separator: " ")) }
}

/// Moves a page by itself and says how evenly that went: -smooth scroll|days|charts|touch
@MainActor enum Smooth {
    static let what = UserDefaults.standard.string(forKey: "smooth")
    static func scroll() async {
        guard what == "scroll" else { return }
        try? await Task.sleep(for: .seconds(6))
        guard let window = UIApplication.shared.connectedScenes.compactMap({ ($0 as? UIWindowScene)?.keyWindow }).first else { return }
        var found: UIScrollView?
        func look(_ v: UIView) { if v.isHidden || v.alpha == 0 { return }; if let s = v as? UIScrollView, s.contentSize.height > s.bounds.height + 20, s.convert(s.bounds, to: window).midX > 0, s.convert(s.bounds, to: window).midX < window.bounds.width { found = s }; v.subviews.forEach(look) }
        look(window)
        guard let s = found else { print("FRAMES nothing to scroll"); return }
        let top = -s.adjustedContentInset.top, height = s.contentSize.height + s.adjustedContentInset.bottom
        let way = height - s.bounds.height - top, f = Frames(), start = CACurrentMediaTime()
        // Down and up twice, slow at the ends, as with a finger.
        f.each = { _ in
            let turn = (CACurrentMediaTime() - start) * 2 * Double.pi / 2.4
            s.contentOffset.y = top + way * CGFloat((1 - cos(turn)) / 2)
        }
        try? await Task.sleep(for: .seconds(4.8))
        f.end("scroll \(Int(way))pt")
    }
    static func steps(_ name: String, count: Int, every: Double, _ act: (Int) -> Void) async {
        guard what == name else { return }
        try? await Task.sleep(for: .seconds(6))
        let f = Frames()
        for i in 0..<count { f.acted = CACurrentMediaTime(); act(i); try? await Task.sleep(for: .seconds(every)) }
        f.end(name)
    }
}
#endif
