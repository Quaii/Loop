import SwiftUI
import WhoopProtocol

/// The band as it looks. WHOOP 5.0 and MG have the same shape and announce themselves the same way, so they share a picture.
struct BandPicture: View {
    static let families = [DeviceFamily.whoop4.rawValue, DeviceFamily.whoop5.rawValue]
    /// With the clasp open and the blue light on, as it has to be for connecting.
    var isPairing = false
    /// With the battery pack pushed over the sensor.
    var hasPack = false
    let family: String, height: CGFloat
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        Image("\(isPairing ? "Pairing" : "Band")\(family == DeviceFamily.whoop4.rawValue ? 4 : 5)").resizable().scaledToFit().frame(height: height)
            .overlay { if hasPack, !isPairing { PackPicture().transition(.offset(x: height * 0.16, y: -height * 0.12).combined(with: .opacity)) } }
            // The black band would get lost on a dark card.
            .brightness(scheme == .dark ? 0.1 : 0).accessibilityHidden(true).animation(.move, value: hasPack)
    }
}

/// The battery pack, a smooth black holder that is pushed over the sensor. Drawn, in the same view from the side as the photo of the band.
private struct PackPicture: View {
    var body: some View {
        Canvas { c, size in
            c.scaleBy(x: size.width / 800, y: size.height / 800)
            func shape(_ p: [CGPoint], _ r: CGFloat) -> Path {
                Path { path in
                    path.move(to: CGPoint(x: (p[0].x + p[p.count - 1].x) / 2, y: (p[0].y + p[p.count - 1].y) / 2))
                    for i in p.indices { path.addArc(tangent1End: p[i], tangent2End: p[(i + 1) % p.count], radius: r) }
                    path.closeSubpath()
                }
            }
            func grey(_ v: Double) -> Color { Color(white: v) }
            // The side that faces the wrist, the body, and the face on top of it.
            let side = shape([.init(x: 372, y: 52), .init(x: 500, y: 40), .init(x: 640, y: 548), .init(x: 512, y: 574)], 46)
            let body = shape([.init(x: 404, y: 34), .init(x: 652, y: 58), .init(x: 794, y: 532), .init(x: 540, y: 566)], 50)
            let face = shape([.init(x: 434, y: 50), .init(x: 645, y: 72), .init(x: 778, y: 522), .init(x: 560, y: 550)], 40)
            var shadow = c; shadow.addFilter(.shadow(color: .black.opacity(0.45), radius: 16, x: -4, y: 10)); shadow.fill(side, with: .color(grey(0.07)))
            c.fill(side, with: .linearGradient(Gradient(colors: [grey(0.2), grey(0.05)]), startPoint: .init(x: 400, y: 60), endPoint: .init(x: 560, y: 560)))
            c.fill(body, with: .linearGradient(Gradient(colors: [grey(0.4), grey(0.13), grey(0.2)]), startPoint: .init(x: 410, y: 80), endPoint: .init(x: 780, y: 520)))
            c.fill(face, with: .linearGradient(Gradient(stops: [.init(color: grey(0.23), location: 0), .init(color: grey(0.12), location: 0.45), .init(color: grey(0.08), location: 1)]), startPoint: .init(x: 480, y: 50), endPoint: .init(x: 700, y: 560)))
            c.stroke(face, with: .linearGradient(Gradient(colors: [.white.opacity(0.28), .white.opacity(0.04)]), startPoint: .init(x: 440, y: 60), endPoint: .init(x: 760, y: 520)), lineWidth: 2)
            // A light runs over it from the upper corner.
            var light = c; light.clip(to: face); light.addFilter(.blur(radius: 26))
            light.fill(Path { $0.move(to: .init(x: 500, y: 20)); $0.addLine(to: .init(x: 580, y: 20)); $0.addLine(to: .init(x: 690, y: 570)); $0.addLine(to: .init(x: 625, y: 570)); $0.closeSubpath() }, with: .color(.white.opacity(0.13)))
            // The small lamp that shows that it charges.
            let lamp = Path(ellipseIn: CGRect(x: 640, y: 478, width: 15, height: 15))
            var glow = c; glow.addFilter(.shadow(color: Tones.good, radius: 14)); glow.fill(lamp, with: .color(Tones.good))
        }
        .aspectRatio(1, contentMode: .fit)
    }
}
