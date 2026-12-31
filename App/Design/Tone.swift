import SwiftUI

/// What a color stands for. Each kind of value has its own, on Home as well as on its page.
enum Tone { case plain, sleep, strain, stress, heart, health, steps, awake, rem, light, deep }

/// Gives each kind of value its color. Switched off, the values are black or white. What lies behind the pages keeps its color.
struct Tones {
    var isOn = true

    func callAsFunction(_ tone: Tone) -> Color {
        guard isOn, let color = Self.colors[tone] else { return .toneless }
        return color
    }

    /// Green, yellow or red as WHOOP has it. A word always stands beside it.
    func recovery(_ value: Double) -> Color {
        guard isOn else { return .toneless }
        return value >= 67 ? Self.good : value >= 34 ? Self.medium : Self.bad
    }
    static let good = Color(dark: 0x30D158, light: 0x30D158), medium = Color(dark: 0xFFCC1F, light: 0xFFCC1F), bad = Color(dark: 0xFF4F45, light: 0xFF4F45)

    /// The same in light and dark: they are what one knows the values by.
    private static let colors: [Tone: Color] = [
        .sleep: Color(dark: 0x8F7BFF, light: 0x8F7BFF), .strain: Color(dark: 0x3D9BFF, light: 0x3D9BFF), .stress: Color(dark: 0xFFA047, light: 0xFFA047),
        .heart: Color(dark: 0xFF5C6C, light: 0xFF5C6C), .health: Color(dark: 0x35CDB4, light: 0x35CDB4), .steps: Color(dark: 0xA8D93A, light: 0xA8D93A),
        // Tested for color blindness. Each stage also has its own row and its name.
        .awake: Color(dark: 0xE27E30, light: 0xE27E30), .rem: Color(dark: 0x14A2B2, light: 0x14A2B2), .light: Color(dark: 0xA680E8, light: 0xA680E8), .deep: Color(dark: 0x6E4AF2, light: 0x6E4AF2),
    ]
}

extension EnvironmentValues {
    @Entry var isColorful = true
    #if os(iOS)
    /// The color of the last recovery, for the pages that aren't about a day.
    @Entry var lastMood: Mood = .dusk
    /// False on the parts of the app that are kept behind the one being looked at.
    @Entry var isInFront = true
    #endif
    var tones: Tones { Tones(isOn: isColorful) }
}

extension Color {
    static let colorfulKey = "colorful"
    /// The second color of text. The system's own grey is too faint on cards that let a landscape through.
    static let soft = Color(UIColor { UIColor(white: $0.userInterfaceStyle == .dark ? 1 : 0, alpha: $0.userInterfaceStyle == .dark ? 0.84 : 0.66) })

    init(dark: Int, light: Int) {
        func parts(_ hex: Int) -> (CGFloat, CGFloat, CGFloat) { (CGFloat(hex >> 16 & 255) / 255, CGFloat(hex >> 8 & 255) / 255, CGFloat(hex & 255) / 255) }
        let d = parts(dark), l = parts(light)
        #if os(iOS)
        self.init(UIColor { $0.userInterfaceStyle == .dark ? UIColor(red: d.0, green: d.1, blue: d.2, alpha: 1) : UIColor(red: l.0, green: l.1, blue: l.2, alpha: 1) })
        #else
        self.init(nsColor: NSColor(name: nil) { let c = $0.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua ? d : l; return NSColor(red: c.0, green: c.1, blue: c.2, alpha: 1) })
        #endif
    }

    #if os(iOS)
    static var toneless: Color { .plain }
    #else
    static var toneless: Color { .primary }
    #endif
}

#if os(iOS)
/// The light of a landscape out of focus, which lies behind a page. The names say what it is like.
enum Mood: String, CaseIterable {
    case sage, sand, clay, dusk, sea, grey

    /// The sky at the top, the sky at the horizon, and the hill in front of it.
    var colors: (high: Color, low: Color, hill: Color) {
        switch self {
        case .sage: (Color(dark: 0x47605A, light: 0x93C2B1), Color(dark: 0x5F736A, light: 0xCFE4D8), Color(dark: 0x101B18, light: 0xE9EEE8))
        case .sand: (Color(dark: 0x5E4E43, light: 0xE2B78E), Color(dark: 0x7A6451, light: 0xF3DDC4), Color(dark: 0x1D1510, light: 0xF1EBE3))
        case .clay: (Color(dark: 0x5F413D, light: 0xE5A493), Color(dark: 0x7A5047, light: 0xF4D3C6), Color(dark: 0x1E110F, light: 0xF2EAE6))
        case .dusk: (Color(dark: 0x41435F, light: 0xA3A9DC), Color(dark: 0x625D74, light: 0xDAD7EF), Color(dark: 0x12121D, light: 0xECEBF2))
        case .sea: (Color(dark: 0x3A4F62, light: 0x8DBADB), Color(dark: 0x556A7A, light: 0xCDE2EF), Color(dark: 0x0E161D, light: 0xE8EEF1))
        case .grey: (Color(dark: 0x48484A, light: 0xC4C4C6), Color(dark: 0x626264, light: 0xDEDEE0), Color(dark: 0x141415, light: 0xECECED))
        }
    }
}

/// The picture itself: the sky, what goes on in it, and two hills. Also drawn small where a background is picked.
struct Scenery: View {
    let colors: (high: Color, low: Color, hill: Color)
    var sky: Sky?
    var moves = false

    var body: some View {
        let c = colors
        ZStack {
            LinearGradient(stops: [.init(color: c.high, location: 0), .init(color: c.low, location: 0.42), .init(color: c.low, location: 1)], startPoint: .top, endPoint: .bottom)
            if let sky { SkyView(sky: sky, moves: moves) }
            // A far hill still in the haze, and a near one in the shade. Drawn once as one picture: softening them anew for every frame is what costs the most while a page scrolls.
            ZStack {
                Hill(left: 0.34, middle: 0.4, right: 0.27).fill(c.high.mixed(with: c.hill, 0.45)).padding(-60).blur(radius: 34)
                Hill(left: 0.4, middle: 0.5, right: 0.62).fill(LinearGradient(colors: [c.high.mixed(with: c.hill, 0.6), c.hill, c.hill], startPoint: .top, endPoint: .bottom)).padding(-60).blur(radius: 26)
            }
            .drawingGroup()
        }
    }

    /// Everything below a soft line. The numbers say how far down it runs.
    private struct Hill: Shape {
        let left: CGFloat, middle: CGFloat, right: CGFloat
        func path(in r: CGRect) -> Path {
            func at(_ x: CGFloat, _ y: CGFloat) -> CGPoint { CGPoint(x: r.minX + r.width * x, y: r.minY + r.height * y) }
            return Path { p in
                p.move(to: at(0, left))
                p.addCurve(to: at(1, right), control1: at(0.35, left - 0.05), control2: at(0.6, middle + 0.08))
                p.addLine(to: at(1, 1)); p.addLine(to: at(0, 1)); p.closeSubpath()
            }
        }
    }
}

struct Landscape: View {
    let mood: Mood?
    /// Nil follows the app.
    var isLate: Bool?
    @State private var isShown = true
    @Environment(\.isInFront) private var isInFront
    @AppStorage(HomeScene.key) private var scene = HomeScene.recovery
    @AppStorage(Season.key) private var season = Season.automatic

    var body: some View {
        GeometryReader { space in
            if let mood {
                let sky = scene == .weather ? Self.sky : nil, day = sky.map(SkyView.colors) ?? season.look?.colors ?? mood.colors, isLate = isLate ?? LateNight.shared.isOn
                let c = isLate ? (high: day.high.mixed(with: .black, 0.74), low: day.low.mixed(with: .black, 0.8), hill: day.hill.mixed(with: .black, 0.75)) : day
                Scenery(colors: c, sky: sky, moves: isShown && isInFront)
                    .frame(width: space.size.width, height: space.size.height).clipped()
                    .background { PageBacking(color: c.high) }
            }
        }
        .background(Color.homePage)
        .ignoresSafeArea().allowsHitTesting(false).accessibilityHidden(true).animation(.smooth(duration: 0.6), value: mood).animation(.smooth(duration: 0.6), value: season)
        .onAppear { isShown = true }.onDisappear { isShown = false }
    }

    static var sky: Sky {
        #if DEBUG
        // To look at a weather: -sky "61,0.9,13" is the code, the clouds and the hour.
        if let p = UserDefaults.standard.string(forKey: "sky")?.split(separator: ",").compactMap({ Double($0) }), p.count == 3 {
            let start = Calendar.current.startOfDay(for: .now)
            return Sky(.init(celsius: 7, code: Int(p[0]), clouds: p[1], sunrise: start + 7 * 3_600, sunset: start + 19 * 3_600, at: .now), at: start + p[2] * 3_600)
        }
        #endif
        return Sky(Weather.shared.current)
    }
}

/// What lies behind a page further in: the same as everywhere, so that opening one changes nothing behind it.
struct PageLandscape: View {
    @AppStorage(HomeScene.key) private var scene = HomeScene.recovery
    var body: some View { Landscape(mood: scene.mood(SharedScene.shared.mood)) }
}

private extension Color {
    /// Part of the way to another color, in light and in dark.
    func mixed(with other: Color, _ part: CGFloat) -> Color {
        let one = UIColor(self), two = UIColor(other)
        return Color(UIColor { traits in
            func parts(_ color: UIColor) -> [CGFloat] { var r: CGFloat = 0, g: CGFloat = 0, b: CGFloat = 0; color.resolvedColor(with: traits).getRed(&r, green: &g, blue: &b, alpha: nil); return [r, g, b] }
            let m = zip(parts(one), parts(two)).map { $0 + ($1 - $0) * part }
            return UIColor(red: m[0], green: m[1], blue: m[2], alpha: 1)
        })
    }
}

extension [Gradient.Stop] {
    /// From full to nothing along a curve that begins and ends flat, so that the eye finds no edge anywhere on the way.
    static let eased: [Gradient.Stop] = (0...24).map { i in
        let x = Double(i) / 24, gone = x * x * x * (x * (x * 6 - 15) + 10)
        return .init(color: .black.opacity(1 - gone), location: x)
    }
}

extension View {
    /// The first pages of the four parts have nothing of their own behind them: the landscape there belongs to all four.
    /// Like `pinnedHeader`, for a page that isn't one plain color: what scrolls away fades out itself, so nothing has to be painted over it.
    func scenicPage<Header: View>(isFirst: Bool = false, pull: PullToSync.Pull? = nil, @ViewBuilder header: () -> Header) -> some View {
        let header = header()
        return softTop().scrollIndicators(.hidden).environment(\.ground, isFirst ? .open : .none)
            .modifier(PullToSync(isOn: isFirst, shared: pull))
            .mask {
                GeometryReader { space in
                    VStack(spacing: 0) {
                        // Under the title only a hint of what scrolls away is left, so that the words stay readable.
                        // The large headers have a small second line at their very end, so there the page only comes back below it.
                        LinearGradient(stops: isFirst ? [.init(color: .clear, location: 0.4), .init(color: .black.opacity(0.05), location: 0.7), .init(color: .black.opacity(0.12), location: 0.86), .init(color: .black.opacity(0.55), location: 0.94), .init(color: .black, location: 1)]
                                       : [.init(color: .clear, location: 0.3), .init(color: .black.opacity(0.16), location: 0.66), .init(color: .black.opacity(0.65), location: 0.88), .init(color: .black, location: 1)], startPoint: .top, endPoint: .bottom)
                            .frame(height: space.safeAreaInsets.top + (isFirst ? 14 : 0))
                        Color.black
                        // Cards also fade out softly before the bar below the page.
                        LinearGradient(stops: .eased, startPoint: .top, endPoint: .bottom).frame(height: 76)
                    }
                    .ignoresSafeArea()
                }
            }
            .topBar { header.frame(maxWidth: .infinity) }
            .background { if isFirst { SeeThrough() } else { PageLandscape() } }
    }
}
#endif
