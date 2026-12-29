import SwiftUI

/// Our own drawing of the band, seen from the side: the loop, and on it the sensor. Drawn on a field of 24 by 24.
struct BandIcon: View {
    var size: CGFloat = 20
    var body: some View { Outline().stroke(style: StrokeStyle(lineWidth: size * 0.079, lineCap: .round, lineJoin: .round)).frame(width: size, height: size).accessibilityHidden(true) }

    private struct Outline: Shape {
        func path(in r: CGRect) -> Path {
            let u = min(r.width, r.height) / 24
            func p(_ x: Double, _ y: Double) -> CGPoint { CGPoint(x: r.minX + x * u, y: r.minY + y * u) }
            return Path { f in
                f.addEllipse(in: CGRect(x: r.minX + 10.35 * u, y: r.minY + 2.8 * u, width: 9.4 * u, height: 18.4 * u))
                f.move(to: p(15.05, 2.8)); f.addLine(to: p(9.25, 2.8))
                f.addCurve(to: p(4.25, 12), control1: p(6.45, 2.8), control2: p(4.25, 6.9))
                f.addCurve(to: p(9.25, 21.2), control1: p(4.25, 17.1), control2: p(6.45, 21.2))
                f.addLine(to: p(15.05, 21.2))
                f.move(to: p(4.45, 9.2)); f.addLine(to: p(10.35, 9.2)); f.move(to: p(4.45, 14.8)); f.addLine(to: p(10.35, 14.8))
            }
        }
    }
}
