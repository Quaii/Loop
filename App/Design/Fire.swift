import SwiftUI

/// The outline of a flame with one large and one small tongue. Both sway, and never together, so that it looks like fire.
struct FlameShape: Shape {
    var time: Double
    func path(in r: CGRect) -> Path {
        func p(_ x: Double, _ y: Double) -> CGPoint { CGPoint(x: r.minX + r.width * x, y: r.minY + r.height * y) }
        let sway = sin(time * 3.1) * 0.05 + sin(time * 5.3) * 0.035, lift = sin(time * 4.3) * 0.045 + sin(time * 7.1) * 0.025
        let side = sin(time * 3.9 + 2) * 0.045, rise = sin(time * 5.7 + 1) * 0.06, belly = sin(time * 2.7) * 0.015
        return Path { f in
            f.move(to: p(0.5, 1))
            f.addCurve(to: p(0.94 + belly, 0.64), control1: p(0.77, 1), control2: p(0.94 + belly, 0.85))
            f.addCurve(to: p(0.83 + side, 0.27 + rise), control1: p(0.94 + belly, 0.48), control2: p(0.87 + side, 0.40 + rise))
            f.addCurve(to: p(0.68, 0.40), control1: p(0.80 + side * 0.5, 0.35 + rise * 0.6), control2: p(0.75, 0.41))
            f.addCurve(to: p(0.45 + sway, 0.07 + lift), control1: p(0.70 + sway * 0.4, 0.25), control2: p(0.60 + sway, 0.13 + lift))
            f.addCurve(to: p(0.19, 0.42), control1: p(0.47 + sway * 0.6, 0.23), control2: p(0.30, 0.29))
            f.addCurve(to: p(0.06 - belly, 0.66), control1: p(0.10, 0.51), control2: p(0.06 - belly, 0.57))
            f.addCurve(to: p(0.5, 1), control1: p(0.06 - belly, 0.86), control2: p(0.23, 1))
            f.closeSubpath()
        }
    }
}

/// A burning flame: the body, a brighter heart that moves by itself, and sparks that rise from it.
struct Fire: View {
    /// So that flames beside each other don't move alike.
    var seed = 0.0
    var moves = true
    @Environment(\.accessibilityReduceMotion) private var isStill
    @Environment(\.isInFront) private var isInFront

    var body: some View {
        TimelineView(.animation(minimumInterval: 1 / 24, paused: isStill || !isInFront || !moves)) { t in
            let time = isStill || !moves ? seed : t.date.timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy: 10_000) + seed * 1.7
            Canvas { c, size in
                let all = CGRect(origin: .zero, size: size)
                c.fill(Path(all), with: .radialGradient(Gradient(colors: [Color(rgb: 0xFF7A2F).opacity(0.3 + sin(time * 4.3) * 0.05), .clear]), center: CGPoint(x: size.width / 2, y: size.height * 0.5), startRadius: 0, endRadius: min(size.width, size.height) * 0.5))
                let body = all.insetBy(dx: size.width * 0.12, dy: 0)
                c.fill(FlameShape(time: time).path(in: body), with: .linearGradient(Gradient(colors: [Color(rgb: 0xFF4B1F), Color(rgb: 0xFF7A26), Color(rgb: 0xFFA02E)]), startPoint: CGPoint(x: 0, y: 0), endPoint: CGPoint(x: 0, y: size.height)))
                let heart = CGRect(x: body.minX + body.width * 0.17, y: size.height * 0.36, width: body.width * 0.66, height: size.height * 0.62)
                c.fill(FlameShape(time: time * 1.15 + 4).path(in: heart), with: .linearGradient(Gradient(colors: [Color(rgb: 0xFFB338), Color(rgb: 0xFFDD70)]), startPoint: CGPoint(x: 0, y: heart.minY), endPoint: CGPoint(x: 0, y: heart.maxY)))
                guard moves, !isStill else { return }
                for n in 0..<2 {
                    let part = (time * 0.55 + Double(n) * 0.5 + seed * 0.3).truncatingRemainder(dividingBy: 1), r = size.width * 0.035 * (1 - part * 0.5)
                    let x = size.width * ((n == 0 ? 0.3 : 0.74) + sin(time * 2 + Double(n) * 3) * 0.04), y = size.height * (0.42 - part * 0.4)
                    c.fill(Path(ellipseIn: CGRect(x: x - r, y: y - r, width: r * 2, height: r * 2)), with: .color(Color(rgb: 0xFFB338).opacity(sin(part * .pi))))
                }
            }
        }
        .allowsHitTesting(false).accessibilityHidden(true)
    }
}

private extension Color {
    init(rgb: UInt32) { self.init(.sRGB, red: Double(rgb >> 16 & 255) / 255, green: Double(rgb >> 8 & 255) / 255, blue: Double(rgb & 255) / 255) }
}
