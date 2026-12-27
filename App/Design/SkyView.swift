import SwiftUI

/// The sky of the picked city in the place where the pages otherwise have a plain one: calm, out of focus, and slowly moving.
struct SkyView: View {
    let sky: Sky, moves: Bool
    @Environment(\.accessibilityReduceMotion) private var isStill
    @Environment(\.colorScheme) private var scheme
    @Environment(\.scenePhase) private var phase

    /// The sky at the top, the sky at the horizon, and the ground.
    static func colors(_ s: Sky) -> (high: Color, low: Color, hill: Color) {
        let grey = s.fall != .none || s.clouds > 0.75 || s.isFoggy
        switch (s.light, grey) {
        case (.night, false): return (Color(dark: 0x131A36, light: 0x98A3D3), Color(dark: 0x323B63, light: 0xD0D5EC), Color(dark: 0x0B0E1B, light: 0xE9EBF3))
        case (.night, true): return (Color(dark: 0x1D222F, light: 0xBCC1CF), Color(dark: 0x363D4D, light: 0xDDE0E8), Color(dark: 0x0E1016, light: 0xF1F2F5))
        case (.low, false): return (Color(dark: 0x454468, light: 0xABA8DB), Color(dark: 0xA2705D, light: 0xF9CDAE), Color(dark: 0x1B1416, light: 0xF2EBE6))
        case (.low, true): return (Color(dark: 0x40434F, light: 0xC4C6D2), Color(dark: 0x786460, light: 0xEBDDD7), Color(dark: 0x161416, light: 0xF5F2F1))
        case (.day, false): return (Color(dark: 0x2C5779, light: 0x86BCE4), Color(dark: 0x5F8AA3, light: 0xCCE4F2), Color(dark: 0x0D171F, light: 0xE8F0F4))
        case (.day, true): return s.fall == .snow ? (Color(dark: 0x54616F, light: 0xCBD7E2), Color(dark: 0x7D8B98, light: 0xEDF2F6), Color(dark: 0x14191E, light: 0xF6F8FA))
            : s.isFoggy ? (Color(dark: 0x55595D, light: 0xD1D5D8), Color(dark: 0x767B7F, light: 0xEAECED), Color(dark: 0x151718, light: 0xF5F6F6))
            : s.fall == .none ? (Color(dark: 0x4A5966, light: 0xC0CCD6), Color(dark: 0x6C7B87, light: 0xE3E9ED), Color(dark: 0x12171B, light: 0xF3F5F7))
            : (Color(dark: 0x37444F, light: 0x9DB0C0), Color(dark: 0x576673, light: 0xCBD7E0), Color(dark: 0x0F1418, light: 0xE8EDF0))
        }
    }

    var body: some View {
        let rests = !moves || isStill || phase != .active || ProcessInfo.processInfo.isLowPowerModeEnabled
        // Rain and snow need every frame. For clouds and stars half of them are plenty.
        TimelineView(.animation(minimumInterval: sky.fall == .none ? 1 / 30 : 1 / 60, paused: rests)) { time in
            Canvas { c, size in draw(&c, size, time.date.timeIntervalSinceReferenceDate) }
        }
        .allowsHitTesting(false).accessibilityHidden(true)
    }

    // MARK: Drawing

    /// The same made-up numbers every time, so that everything stays where it is.
    private static func chance(_ i: Int, _ n: Int) -> Double { let v = sin(Double(i * 127 + n * 311) + 0.5) * 43_758.5453; return v - v.rounded(.down) }

    private func draw(_ c: inout GraphicsContext, _ size: CGSize, _ t: Double) {
        let isDark = scheme == .dark, w = size.width, h = size.height, r = Self.chance
        func glow(_ at: CGPoint, _ radius: Double, _ color: Color, _ strength: Double) {
            c.fill(Path(ellipseIn: CGRect(x: at.x - radius, y: at.y - radius, width: radius * 2, height: radius * 2)),
                   with: .radialGradient(Gradient(stops: [.init(color: color.opacity(strength), location: 0), .init(color: color.opacity(strength * 0.4), location: 0.4), .init(color: color.opacity(0), location: 1)]), center: at, startRadius: 0, endRadius: radius))
        }
        let open = 1 - min(sky.clouds, 1) * 0.85

        if sky.light == .night {
            for i in 0..<70 where !sky.isFoggy {
                let blink = 0.65 + 0.35 * sin(t * (0.35 + r(i, 3) * 0.6) + r(i, 4) * 6.3), d = 1 + r(i, 2) * 1.7
                c.fill(Path(ellipseIn: CGRect(x: r(i, 0) * w, y: pow(r(i, 1), 1.3) * h * 0.46, width: d, height: d)), with: .color(.white.opacity(blink * open * (isDark ? 0.75 : 0.95))))
            }
            let moon = CGPoint(x: w * 0.56, y: h * 0.095)
            glow(moon, w * 0.34, isDark ? Color(red: 0.72, green: 0.78, blue: 1) : .white, (isDark ? 0.26 : 0.7) * (0.35 + 0.65 * open) * (0.94 + 0.06 * sin(t * 0.3)))
            if sky.clouds < 0.85 { moonFace(&c, moon, 13, 0.3 + 0.6 * open) }
        } else {
            let low = sky.light == .low, x = 0.14 + 0.72 * sky.course, y = low ? 0.3 : 0.24 - 0.15 * sin(.pi * sky.course), at = CGPoint(x: w * x, y: h * y)
            let breath = 1 + 0.035 * sin(t * 0.32), color = low ? Color(red: 1, green: 0.72, blue: 0.48) : Color(red: 1, green: 0.9, blue: 0.66), full = 0.2 + 0.8 * open
            glow(at, w * 0.85 * breath, color, (isDark ? 0.34 : 0.6) * full)
            glow(at, w * 0.22 * breath, isDark ? color : .white, (isDark ? 0.5 : 0.95) * full)
        }

        // Clouds: soft puffs side by side, the far ones slower.
        let count = Int((sky.clouds * 9).rounded()), white = sky.light == .night ? 0.10 : sky.fall == .none ? 0.17 : 0.12
        for i in 0..<max(count, sky.clouds > 0.1 ? 1 : 0) {
            let far = r(i, 11), wide = w * (0.42 + 0.4 * r(i, 12)), way = w + wide * 2
            let x = (r(i, 13) * way + t * (2.2 + 3.4 * (1 - far))).truncatingRemainder(dividingBy: way) - wide, y = h * (0.03 + 0.3 * r(i, 14))
            for p in 0..<5 {
                let q = Double(p) / 4 - 0.5, big = wide * (0.34 - 0.3 * q * q) * (0.8 + 0.4 * r(i * 7 + p, 15))
                var puff = c
                puff.translateBy(x: x + q * wide, y: y + (r(i * 7 + p, 16) - 0.5) * wide * 0.12); puff.scaleBy(x: 1, y: 0.55)
                puff.fill(Path(ellipseIn: CGRect(x: -big, y: -big, width: big * 2, height: big * 2)),
                          with: .radialGradient(Gradient(colors: [.white.opacity(isDark ? white : 0.42), .white.opacity(0)]), center: .zero, startRadius: 0, endRadius: big))
            }
        }

        if sky.isFoggy {
            for i in 0..<5 {
                let y = h * (0.06 + 0.075 * Double(i)), x = w * (0.5 + 0.22 * sin(t * 0.05 * (1 + r(i, 21)) + Double(i) * 1.9))
                var band = c
                band.translateBy(x: x, y: y); band.scaleBy(x: 1, y: 0.13)
                band.fill(Path(ellipseIn: CGRect(x: -w, y: -w, width: w * 2, height: w * 2)), with: .radialGradient(Gradient(colors: [.white.opacity(isDark ? 0.15 : 0.55), .white.opacity(0)]), center: .zero, startRadius: 0, endRadius: w))
            }
        }

        switch sky.fall {
        case .none: break
        case .snow:
            for i in 0..<70 {
                let near = r(i, 31), d = 2 + near * 3.2, y = (r(i, 32) + t * (0.018 + 0.03 * near)).truncatingRemainder(dividingBy: 1), x = r(i, 33) * w + sin(t * (0.3 + r(i, 34) * 0.4) + Double(i)) * 14
                c.fill(Path(ellipseIn: CGRect(x: x, y: y * h * 0.62, width: d, height: d)), with: .color(.white.opacity((isDark ? 0.5 : 0.95) * (0.35 + 0.65 * near) * fade(y))))
            }
        case .drizzle, .rain, .storm:
            let drops = sky.fall == .drizzle ? 40 : 85, color = isDark ? Color.white : Color(red: 0.32, green: 0.43, blue: 0.54)
            for i in 0..<drops {
                let near = r(i, 41), y = (r(i, 42) + t * (0.32 + 0.3 * near) * (sky.fall == .drizzle ? 0.6 : 1)).truncatingRemainder(dividingBy: 1), long = (sky.fall == .drizzle ? 7 : 13) * (0.6 + near)
                let from = CGPoint(x: r(i, 43) * w * 1.1 - y * 26, y: y * h * 0.62)
                var line = Path(); line.move(to: from); line.addLine(to: CGPoint(x: from.x - long * 0.13, y: from.y + long))
                c.stroke(line, with: .color(color.opacity((isDark ? 0.24 : 0.3) * (0.4 + 0.6 * near) * fade(y))), style: StrokeStyle(lineWidth: 1 + near * 0.5, lineCap: .round))
            }
            if sky.fall == .storm {
                // A far light behind the clouds that swells and goes, never a flash.
                let round = t / 11, part = round - round.rounded(.down), swell = part < 0.16 ? sin(part / 0.16 * .pi) : 0
                glow(CGPoint(x: w * (0.2 + 0.6 * r(Int(round.rounded(.down)) % 997, 51)), y: h * 0.12), w * 0.7, Color(red: 0.82, green: 0.86, blue: 1), 0.3 * swell)
            }
        }
    }

    private func fade(_ y: Double) -> Double { min(1, (1 - y) * 3) }

    /// The moon as it is lit tonight.
    private func moonFace(_ c: inout GraphicsContext, _ at: CGPoint, _ radius: Double, _ strength: Double) {
        let month = 29.530588, age = (Date.now.timeIntervalSince1970 / 86_400 - 10_962.76).truncatingRemainder(dividingBy: month) / month, waxes = age < 0.5, width = cos(age * 2 * .pi) * radius
        c.fill(Path(ellipseIn: CGRect(x: at.x - radius, y: at.y - radius, width: radius * 2, height: radius * 2)), with: .color(.white.opacity(0.08 * strength)))
        var lit = Path()
        // One edge is the round one, the other goes through the middle.
        for i in 0...24 { let a = -Double.pi / 2 + .pi * Double(i) / 24, p = CGPoint(x: at.x + (waxes ? 1 : -1) * cos(a) * radius, y: at.y + sin(a) * radius); if i == 0 { lit.move(to: p) } else { lit.addLine(to: p) } }
        for i in (0...24).reversed() { let a = -Double.pi / 2 + .pi * Double(i) / 24; lit.addLine(to: CGPoint(x: at.x + (waxes ? 1 : -1) * cos(a) * width, y: at.y + sin(a) * radius)) }
        lit.closeSubpath()
        c.fill(lit, with: .color(Color(red: 0.97, green: 0.96, blue: 0.92).opacity(strength)))
    }
}
