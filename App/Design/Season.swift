#if os(iOS)
import SwiftUI

/// The theme of a season: what falls from the sky, lands on the cards and can be shaken off.
enum Season: String, CaseIterable, Identifiable {
    case off, automatic, winter, newYear, fall, halloween
    static let key = "season"
    var id: Self { self }
    var name: LocalizedStringKey { switch self { case .off: "Off"; case .automatic: "Automatic"; case .winter: "Winter"; case .newYear: "New Year"; case .fall: "Fall"; case .halloween: "Halloween" } }

    enum Look: String {
        case winter, newYear, fall, halloween
        var colors: (high: Color, low: Color, hill: Color) {
            switch self {
            case .winter: (Color(dark: 0x2B4260, light: 0x7FA9D0), Color(dark: 0x58728D, light: 0xB9D3E8), Color(dark: 0x101A26, light: 0xD5E3EF))
            case .newYear: (Color(dark: 0x141B3F, light: 0x8C9BD0), Color(dark: 0x4B3A66, light: 0xF1CDBE), Color(dark: 0x0B0C1A, light: 0xEEE5EA))
            case .fall: (Color(dark: 0x5A3A2B, light: 0xE0A46F), Color(dark: 0x8A5A35, light: 0xF4D2A4), Color(dark: 0x1C110B, light: 0xF1E4D3))
            case .halloween: (Color(dark: 0x2A1B40, light: 0x9A86C6), Color(dark: 0x8A4A2C, light: 0xF3BC8C), Color(dark: 0x120B16, light: 0xEFE3E2))
            }
        }
    }

    @MainActor var look: Look? {
        switch self {
        case .off: nil; case .winter: .winter; case .newYear: .newYear; case .fall: .fall; case .halloween: .halloween
        case .automatic: Self.look(on: .now, isSouth: (Weather.shared.city?.latitude ?? 0) < 0)
        }
    }
    /// New Year from 30 December to 2 January, winter from December to February, fall from 22 September, and Halloween in the last days of October. Half a year later south of the equator.
    static func look(on date: Date, isSouth: Bool) -> Look? {
        let c = Calendar(identifier: .gregorian).dateComponents([.month, .day], from: date), month = c.month ?? 1, day = c.day ?? 1
        if month == 12 && day >= 30 || month == 1 && day <= 2 { return .newYear }
        if month == 10 && day >= 20 || month == 11 && day == 1 { return .halloween }
        let m = isSouth ? (month + 5) % 12 + 1 : month
        if m == 12 || m <= 2 { return .winter }
        return m == 10 || m == 11 || m == 9 && day >= 22 ? .fall : nil
    }
}

/// Whether what falls can land on the cards of a page. Hidden pages keep what lies there.
enum Ground { case none, hidden, open }
extension EnvironmentValues { @Entry var ground: Ground = .none }

/// Lets a card catch what falls.
struct Catching: ViewModifier {
    var corner = 22.0
    @Environment(\.ground) private var ground
    @AppStorage(Season.key) private var season = Season.automatic
    func body(content: Content) -> some View {
        content.overlay { if ground != .none, let look = season.look { Catcher(look: look, isOpen: ground == .open, corner: corner).allowsHitTesting(false).accessibilityHidden(true) } }
    }
    private struct Catcher: UIViewRepresentable {
        let look: Season.Look, isOpen: Bool, corner: Double
        func makeUIView(context: Context) -> Ledge { Ledge() }
        func updateUIView(_ v: Ledge, context: Context) { v.isOpen = isOpen; v.corner = corner; v.look = look }
    }
}

/// The air behind the cards or in front of them.
struct SeasonAir: View {
    let isFront: Bool, rests: Bool
    @AppStorage(Season.key) private var season = Season.automatic
    @Environment(\.accessibilityReduceMotion) private var isStill
    @Environment(\.scenePhase) private var phase
    var body: some View {
        if let look = season.look {
            Air(look: look, isFront: isFront, runs: !rests && !isStill && phase == .active && SharedScene.shared.isSeen, isSeen: !isStill && SharedScene.shared.isSeen).ignoresSafeArea().allowsHitTesting(false).accessibilityHidden(true)
        }
    }
    private struct Air: UIViewRepresentable {
        let look: Season.Look, isFront: Bool, runs: Bool, isSeen: Bool
        func makeUIView(context: Context) -> UIView {
            let v = UIView(); v.isUserInteractionEnabled = false; v.clipsToBounds = true
            if isFront { SeasonStage.shared.front = v } else { SeasonStage.shared.back = v }
            return v
        }
        func updateUIView(_ v: UIView, context: Context) { if !isFront { SeasonStage.shared.set(look, runs: runs, isSeen: isSeen) } }
        static func dismantleUIView(_ v: UIView, coordinator: ()) { SeasonStage.shared.leave(v) }
    }
}

extension UIWindow {
    /// The Simulator, and iOS itself, say it this way when the phone is shaken.
    open override func motionEnded(_ motion: UIEvent.EventSubtype, with event: UIEvent?) {
        if motion == .motionShake { SeasonStage.shared.shake(CGVector(dx: Double.random(in: -1...1), dy: -0.6)) }
        super.motionEnded(motion, with: event)
    }
}

/// The pictures of the seasons in Settings.
struct SeasonPicker: View {
    @AppStorage(Season.key) private var season = Season.automatic

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 7) {
                ForEach(Season.allCases) { s in
                    Button { withAnimation(.fade) { season = s } } label: { picture(s) }.buttonStyle(CardPress())
                        .accessibilityLabel(s.name).accessibilityAddTraits(season == s ? .isSelected : [])
                }
            }
            Text(season.name).foregroundStyle(Color.soft)
        }
        .padding(.vertical, 6).haptic(.selection, trigger: season)
    }

    private func picture(_ s: Season) -> some View {
        Color.homePage.aspectRatio(0.6, contentMode: .fit)
            .overlay {
                switch s {
                case .off: Image(systemName: "circle.slash").font(.title3).foregroundStyle(Color.soft)
                case .automatic:
                    SmallSeason(look: .fall)
                    SmallSeason(look: .winter).mask { LinearGradient(stops: [.init(color: .black, location: 0.42), .init(color: .clear, location: 0.58)], startPoint: .leading, endPoint: .trailing) }
                case .winter: SmallSeason(look: .winter)
                case .newYear: SmallSeason(look: .newYear)
                case .fall: SmallSeason(look: .fall)
                case .halloween: SmallSeason(look: .halloween)
                }
            }
            .clipShape(.rect(cornerRadius: 14))
            .overlay { RoundedRectangle(cornerRadius: 14).strokeBorder(season == s ? Color.primary : Color.primary.opacity(0.12), lineWidth: season == s ? 2.5 : 1) }
            .contentShape(.rect(cornerRadius: 14))
    }

    /// Two cards with something on them, in the air of that season.
    private struct SmallSeason: View {
        let look: Season.Look
        var body: some View {
            GeometryReader { s in
                let w = s.size.width, h = s.size.height
                Scenery(colors: look.colors).frame(width: 390, height: h / (w / 390)).clipped().scaleEffect(w / 390, anchor: .topLeading)
                Canvas { c, _ in
                    for (i, y) in [0.46, 0.74].enumerated() {
                        let r = CGRect(x: w * 0.13, y: h * y, width: w * 0.74, height: h * 0.2)
                        c.fill(Path(roundedRect: r, cornerRadius: 5), with: .color(.homeCard))
                        switch look {
                        case .winter:
                            var p = Path(); p.move(to: CGPoint(x: r.minX + 1, y: r.minY + 2))
                            p.addCurve(to: CGPoint(x: r.maxX - 1, y: r.minY + 2), control1: CGPoint(x: r.minX + w * 0.2, y: r.minY - (i == 0 ? 8 : 4)), control2: CGPoint(x: r.maxX - w * 0.2, y: r.minY - (i == 0 ? 3 : 8))); p.closeSubpath()
                            c.fill(p, with: .color(.white))
                        case .newYear: for n in 0..<6 { put(SeasonArt.confetti[(n * 3 + i) % SeasonArt.confetti.count], CGPoint(x: r.minX + r.width * (0.12 + 0.15 * Double(n)), y: r.minY - 0.5), 5, Double(n * 47 - 60), c) }
                        case .fall: for n in 0..<3 { put(SeasonArt.leaves[(n + i) % SeasonArt.leaves.count], CGPoint(x: r.minX + r.width * (0.2 + 0.29 * Double(n)), y: r.minY - 1), 9, Double(n * 40 - 30), c) }
                        case .halloween: put(SeasonArt.pumpkins[i], CGPoint(x: r.minX + r.width * (i == 0 ? 0.7 : 0.28), y: r.minY - 5), 14, 0, c)
                        }
                    }
                    if look == .newYear {
                        for (at, long, color) in [(CGPoint(x: w * 0.36, y: h * 0.17), w * 0.25, 0), (CGPoint(x: w * 0.72, y: h * 0.31), w * 0.17, 1)] {
                            for k in 0..<14 {
                                let a = Double(k) / 14 * 2 * .pi, p = Path { $0.move(to: CGPoint(x: at.x + cos(a) * long * 0.4, y: at.y + sin(a) * long * 0.4)); $0.addLine(to: CGPoint(x: at.x + cos(a) * long, y: at.y + sin(a) * long)) }
                                c.stroke(p, with: .color(Color(uiColor: SeasonArt.sparks[color])), style: StrokeStyle(lineWidth: 1.4, lineCap: .round))
                            }
                        }
                    }
                    for n in 0..<9 {
                        let at = CGPoint(x: w * (Double(n * 37 % 100) / 100), y: h * (0.06 + 0.34 * Double(n * 53 % 100) / 100))
                        switch look {
                        case .winter: c.fill(Path(ellipseIn: CGRect(x: at.x, y: at.y, width: 2.4, height: 2.4)), with: .color(.white))
                        case .newYear: break
                        case .fall: if n < 4 { put(SeasonArt.leaves[n % SeasonArt.leaves.count], at, 8, Double(n * 70), c) }
                        case .halloween: if n < 2 { put(SeasonArt.bat, CGPoint(x: w * (0.3 + 0.4 * Double(n)), y: h * (0.16 + 0.14 * Double(n))), 17, n == 0 ? -8 : 10, c) }
                        }
                    }
                }
            }
        }
        private func put(_ image: UIImage, _ at: CGPoint, _ size: Double, _ angle: Double, _ c: GraphicsContext) {
            var c = c; c.translateBy(x: at.x, y: at.y); c.rotate(by: .degrees(angle))
            let high = size * image.size.height / image.size.width
            c.draw(Image(uiImage: image), in: CGRect(x: -size / 2, y: -high / 2, width: size, height: high))
        }
    }
}

/// Everything that falls, drawn once and then only moved.
@MainActor enum SeasonArt {
    static let flake = draw(CGSize(width: 16, height: 16)) { c in
        let g = CGGradient(colorsSpace: nil, colors: [UIColor.white.cgColor, UIColor.white.cgColor, UIColor.white.withAlphaComponent(0).cgColor] as CFArray, locations: [0, 0.45, 1])!
        c.drawRadialGradient(g, startCenter: CGPoint(x: 8, y: 8), startRadius: 0, endCenter: CGPoint(x: 8, y: 8), endRadius: 8, options: [])
    }
    static let leaves: [UIImage] = [(0xC8452B, true), (0xE08A2C, false), (0xE7B23C, true), (0x9C4A2A, false), (0xD9662B, true)].map { leaf($0.0, isMaple: $0.1) }
    /// Strips, stars and curls of paper.
    static let confetti: [UIImage] = [0xF2C14E, 0xE8567C, 0x5AA9E6, 0xF4F1E8, 0x7BD3A8, 0xB58BE8].flatMap { c in [paper(c, 0), paper(c, 1), paper(c, 2)] }
    /// What the fireworks are made of. By day they need stronger colors to be seen.
    static let sparks: [UIColor] = [(0xFFD27A, 0xD98A1F), (0xFF7FA2, 0xD43A6A), (0x8CC8FF, 0x2F74C9), (0xA6F0C6, 0x1F9A6B), (0xD3A8FF, 0x8246C9)].map { d, l in UIColor { color($0.userInterfaceStyle == .dark ? d : l) } }
    /// A spark with a light head and a tail that fades out, for dark and for light backgrounds.
    static let streaks: [[CGImage?]] = [UIUserInterfaceStyle.dark, .light].map { style in
        sparks.map { spark in
            let color = spark.resolvedColor(with: UITraitCollection(userInterfaceStyle: style)), head = style == .dark ? UIColor(white: 1, alpha: 0.95) : color
            return draw(CGSize(width: 32, height: 6)) { c in
                UIBezierPath(roundedRect: CGRect(x: 0, y: 1, width: 32, height: 4), cornerRadius: 2).addClip()
                c.drawLinearGradient(CGGradient(colorsSpace: nil, colors: [color.withAlphaComponent(0).cgColor, color.withAlphaComponent(0.75).cgColor, color.cgColor, head.cgColor] as CFArray, locations: [0, 0.55, 0.85, 1])!, start: .zero, end: CGPoint(x: 32, y: 0), options: [])
            }.cgImage
        }
    }
    static let flashes: [CGImage?] = [UIColor(red: 1, green: 0.9, blue: 0.75, alpha: 0.5), UIColor(white: 1, alpha: 0.75)].map { color in
        draw(CGSize(width: 40, height: 40)) { c in
            c.drawRadialGradient(CGGradient(colorsSpace: nil, colors: [color.cgColor, color.withAlphaComponent(0).cgColor] as CFArray, locations: [0, 1])!, startCenter: CGPoint(x: 20, y: 20), startRadius: 0, endCenter: CGPoint(x: 20, y: 20), endRadius: 20, options: [])
        }.cgImage
    }
    static let pumpkins = [pumpkin(hasFace: true), pumpkin(hasFace: false)]
    // The bat in pieces: the body, and a wing in two parts, each drawn from the joint it turns around.
    static let batColor = UIColor { $0.userInterfaceStyle == .dark ? UIColor(red: 0.05, green: 0.03, blue: 0.08, alpha: 1) : UIColor(red: 0.16, green: 0.10, blue: 0.22, alpha: 1) }
    static let shoulder = CGPoint(x: 1.2, y: -2), wrist = CGPoint(x: 11, y: -9)
    static let batBody: CGPath = {
        let p = UIBezierPath(ovalIn: CGRect(x: -2.7, y: -4.4, width: 5.4, height: 11)); p.append(UIBezierPath(ovalIn: CGRect(x: -3, y: -8, width: 6, height: 5.8)))
        for s in [1.0, -1] { p.move(to: CGPoint(x: 2.9 * s, y: -5.6)); p.addLine(to: CGPoint(x: 2.9 * s, y: -11)); p.addLine(to: CGPoint(x: 0.3 * s, y: -7.6)); p.close() }
        return p.cgPath
    }()
    static let batInner = wing(from: shoulder) { p, at in
        p.move(to: at(-0.6, -3)); p.addQuadCurve(to: at(11, -9.6), controlPoint: at(5.6, -4.6)); p.addLine(to: at(11.8, -8.6)); p.addLine(to: at(14.2, 4.6)); p.addQuadCurve(to: at(6.6, 5.4), controlPoint: at(10, 0.8)); p.addQuadCurve(to: at(-0.6, 4), controlPoint: at(3.2, 1.8))
    }
    static let batOuter = wing(from: wrist) { p, at in
        p.move(to: at(10.6, -9.6)); p.addQuadCurve(to: at(29, -2.4), controlPoint: at(22, -10.6)); p.addQuadCurve(to: at(22, 2.6), controlPoint: at(24.2, -2.4)); p.addQuadCurve(to: at(14.2, 4.6), controlPoint: at(17.4, -1)); p.addLine(to: at(10.4, 1.4))
    }
    private static func wing(from o: CGPoint, _ draw: (UIBezierPath, (Double, Double) -> CGPoint) -> Void) -> CGPath {
        let p = UIBezierPath(); draw(p) { CGPoint(x: $0 - o.x, y: $1 - o.y) }; p.close(); return p.cgPath
    }
    /// The whole bat, for the small pictures.
    static let bat = draw(CGSize(width: 60, height: 24)) { c in
        c.setFillColor(UIColor(red: 0.07, green: 0.04, blue: 0.1, alpha: 1).cgColor); c.translateBy(x: 30, y: 13); c.addPath(batBody); c.fillPath()
        for s in [1.0, -1] { for (p, o) in [(batInner, shoulder), (batOuter, wrist)] { c.saveGState(); c.scaleBy(x: s, y: 1); c.translateBy(x: o.x, y: o.y); c.addPath(p); c.fillPath(); c.restoreGState() } }
    }

    private static func draw(_ size: CGSize, _ body: (CGContext) -> Void) -> UIImage {
        let f = UIGraphicsImageRendererFormat(); f.scale = 4; f.opaque = false
        return UIGraphicsImageRenderer(size: size, format: f).image { body($0.cgContext) }
    }
    private static func color(_ hex: Int, _ light: Double = 1) -> UIColor {
        UIColor(red: min(1, Double(hex >> 16 & 255) / 255 * light), green: min(1, Double(hex >> 8 & 255) / 255 * light), blue: min(1, Double(hex & 255) / 255 * light), alpha: 1)
    }
    private static func paper(_ hex: Int, _ kind: Int) -> UIImage {
        draw(CGSize(width: 16, height: 16)) { c in
            color(hex).setFill(); color(hex).setStroke()
            switch kind {
            case 0: UIBezierPath(roundedRect: CGRect(x: 1.5, y: 5, width: 13, height: 6), cornerRadius: 1).fill()
            case 1:
                let p = UIBezierPath()
                for i in 0..<10 { let a = Double(i) / 10 * 2 * .pi - .pi / 2, r = i % 2 == 0 ? 7.2 : 3.2, q = CGPoint(x: 8 + cos(a) * r, y: 8 + sin(a) * r); if i == 0 { p.move(to: q) } else { p.addLine(to: q) } }
                p.close(); p.fill()
            default:
                let p = UIBezierPath(); p.lineWidth = 2.4; p.lineCapStyle = .round
                p.move(to: CGPoint(x: 1.6, y: 9.5)); p.addCurve(to: CGPoint(x: 14.4, y: 6.5), controlPoint1: CGPoint(x: 6, y: -1), controlPoint2: CGPoint(x: 9.5, y: 17)); p.stroke()
            }
        }
    }
    private static func leaf(_ hex: Int, isMaple: Bool) -> UIImage {
        draw(CGSize(width: 32, height: 32)) { c in
            let p = UIBezierPath()
            if isMaple {
                // One half of the leaf from its tip down to the stem, then the other one mirrored.
                let half: [(Double, Double)] = [(0, 1), (2.6, 6.5), (5.6, 5), (5, 11.5), (9, 8.6), (10, 11.2), (14.6, 10.6), (12.6, 14.6), (14, 16.4), (7.6, 20.4), (8.6, 23), (1.2, 22.4)]
                p.move(to: CGPoint(x: 16, y: 1))
                for (x, y) in half.dropFirst() { p.addLine(to: CGPoint(x: 16 + x, y: y)) }
                for (x, y) in half.dropFirst().reversed() { p.addLine(to: CGPoint(x: 16 - x, y: y)) }
            } else {
                p.move(to: CGPoint(x: 16, y: 1)); p.addCurve(to: CGPoint(x: 16, y: 25), controlPoint1: CGPoint(x: 27, y: 8), controlPoint2: CGPoint(x: 25, y: 22)); p.addCurve(to: CGPoint(x: 16, y: 1), controlPoint1: CGPoint(x: 7, y: 22), controlPoint2: CGPoint(x: 5, y: 8))
            }
            p.close(); p.lineJoinStyle = .round; p.lineWidth = 1.4
            c.saveGState(); p.addClip()
            let g = CGGradient(colorsSpace: nil, colors: [color(hex, 1.18).cgColor, color(hex, 0.8).cgColor] as CFArray, locations: [0, 1])!
            c.drawLinearGradient(g, start: CGPoint(x: 6, y: 2), end: CGPoint(x: 26, y: 25), options: [.drawsBeforeStartLocation, .drawsAfterEndLocation]); c.restoreGState()
            color(hex, 0.62).setStroke()
            let v = UIBezierPath(); v.lineCapStyle = .round; v.lineWidth = 1
            v.move(to: CGPoint(x: 16, y: 7)); v.addLine(to: CGPoint(x: 16, y: 31))
            for (y, x) in isMaple ? [(20.0, 8.5), (21, 5)] : [(12.0, 4.5), (17, 5.5)] { for s in [1.0, -1] { v.move(to: CGPoint(x: 16, y: y)); v.addLine(to: CGPoint(x: 16 + x * s, y: y - x * 0.8)) } }
            v.stroke()
        }
    }
    private static func pumpkin(hasFace: Bool) -> UIImage {
        draw(CGSize(width: 40, height: 36)) { c in
            let stem = UIBezierPath(); stem.move(to: CGPoint(x: 18, y: 10)); stem.addQuadCurve(to: CGPoint(x: 23, y: 1.5), controlPoint: CGPoint(x: 18, y: 4)); stem.addLine(to: CGPoint(x: 26, y: 3.5)); stem.addQuadCurve(to: CGPoint(x: 23, y: 10), controlPoint: CGPoint(x: 22.5, y: 6)); stem.close()
            color(0x5E7A35).setFill(); stem.fill()
            // Ribs from the outside in, each a little lighter.
            for (x, w, light) in [(1.0, 16.0, 0.8), (23, 16, 0.8), (6, 16, 0.92), (18, 16, 0.92), (12, 16, 1.06)] {
                c.saveGState(); UIBezierPath(ovalIn: CGRect(x: x, y: 7, width: w, height: 28)).addClip()
                let g = CGGradient(colorsSpace: nil, colors: [color(0xF58A2A, light * 1.1).cgColor, color(0xD9601A, light).cgColor] as CFArray, locations: [0, 1])!
                c.drawLinearGradient(g, start: CGPoint(x: 0, y: 7), end: CGPoint(x: 0, y: 35), options: []); c.restoreGState()
            }
            guard hasFace else { return }
            let f = UIBezierPath()
            for s in [1.0, -1] { f.move(to: CGPoint(x: 20 + 4 * s, y: 19)); f.addLine(to: CGPoint(x: 20 + 11 * s, y: 19)); f.addLine(to: CGPoint(x: 20 + 7 * s, y: 13.5)); f.close() }
            f.move(to: CGPoint(x: 8.5, y: 23)); f.addQuadCurve(to: CGPoint(x: 31.5, y: 23), controlPoint: CGPoint(x: 20, y: 27.5)); f.addQuadCurve(to: CGPoint(x: 8.5, y: 23), controlPoint: CGPoint(x: 20, y: 38)); f.close()
            c.setShadow(offset: .zero, blur: 5, color: color(0xFFD35A).cgColor); color(0xFFE08A).setFill(); f.fill()
        }
    }
}
#endif
