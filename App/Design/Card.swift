import SwiftUI

extension Color {
    /// A warm off-white page behind white cards, or black behind dark grey ones.
    static let homePage = Color(UIColor { $0.userInterfaceStyle == .dark ? .black : UIColor(red: 0.965, green: 0.957, blue: 0.949, alpha: 1) })
    /// Greys for parts of a chart. They cover what lies behind them, which see-through ones don't.
    static let quiet = Color(UIColor { UIColor(white: $0.userInterfaceStyle == .dark ? 0.42 : 0.72, alpha: 1) })
    static let middle = Color(UIColor { UIColor(white: $0.userInterfaceStyle == .dark ? 0.65 : 0.48, alpha: 1) })
    /// The grey of a card. It is the same as that of the picked day in the calendar: flat, without an edge.
    static let homeCard = Color(UIColor { $0.userInterfaceStyle == .dark ? UIColor(white: 1, alpha: 0.14) : UIColor(white: 1, alpha: 0.82) })
}

extension Color {
    /// What the pages lie on. The bar below them and the sidebar have the same color, so that they are one surface.
    static let frame = Color(UIColor { $0.userInterfaceStyle == .dark ? .black : .white })
    /// The handle on the edge between the page and the frame. Solid, because it lies on both.
    static let grabber = Color(UIColor { UIColor(white: $0.userInterfaceStyle == .dark ? 0.52 : 0.62, alpha: 1) })
}

/// The few cards that carry a sky of their own. Their text is always light.
enum Blend {
    case dawn, night, water

    /// From the top of the card to its bottom.
    var colors: [Color] {
        switch self {
        case .dawn: [0x3F4867, 0x525677, 0x75698A, 0x9C7F8C, 0xBF9685].map { Color(dark: $0, light: $0) }
        case .night: [0x1B2140, 0x272B53, 0x3A3868, 0x54497C, 0x6F5C8C].map { Color(dark: $0, light: $0) }
        case .water: [0x1C3A47, 0x264B59, 0x3A636D, 0x577D80, 0x7B9A92].map { Color(dark: $0, light: $0) }
        }
    }
    /// The light that comes up from behind the lower edge.
    var glow: Color {
        switch self { case .dawn: Color(dark: 0xF58A4B, light: 0xF58A4B); case .night: Color(dark: 0xB07BE0, light: 0xB07BE0); case .water: Color(dark: 0x9FE0C4, light: 0x9FE0C4) }
    }
}

/// A soft sky with a glow from below and a fine grain over all of it, like film.
struct BlendView: View {
    let blend: Blend

    var body: some View {
        GeometryReader { s in
            let w = s.size.width, h = s.size.height
            ZStack {
                LinearGradient(colors: blend.colors, startPoint: .top, endPoint: .bottom)
                Ellipse().fill(blend.glow.opacity(0.55)).frame(width: w * 0.8, height: h * 0.5).blur(radius: h * 0.2).position(x: w / 2, y: h * 1.06)
                Image(uiImage: Self.grain).resizable(resizingMode: .tile).blendMode(.overlay).opacity(0.09)
            }
        }
        // The page shines through a little, so that the card isn't heavier than those around it.
        .opacity(0.8).clipped().accessibilityHidden(true)
    }

    /// Made once. One pixel per speck, so that it is fine on every screen.
    private static let grain: UIImage = {
        let side = 256
        var seed: UInt64 = 0x9E3779B97F4A7C15, bytes = [UInt8](repeating: 0, count: side * side)
        for i in bytes.indices { seed ^= seed << 13; seed ^= seed >> 7; seed ^= seed << 17; bytes[i] = UInt8(64 + (seed >> 40) & 0x7F) }
        guard let data = CGDataProvider(data: Data(bytes) as CFData), let image = CGImage(width: side, height: side, bitsPerComponent: 8, bitsPerPixel: 8, bytesPerRow: side, space: CGColorSpaceCreateDeviceGray(), bitmapInfo: [], provider: data, decode: nil, shouldInterpolate: false, intent: .defaultIntent) else { return UIImage() }
        return UIImage(cgImage: image, scale: 3, orientation: .up)
    }()
}

/// Lays a sky or the plain surface behind a card.
private struct Behind: ViewModifier {
    let blend: Blend?
    func body(content: Content) -> some View {
        if let blend { content.environment(\.colorScheme, .dark).background { BlendView(blend: blend) }.clipShape(.rect(cornerRadius: 22)).contentShape(.rect(cornerRadius: 22)).modifier(Catching()) }
        // What runs to the edges follows the round corners.
        else { content.clipShape(.rect(cornerRadius: 22)).cardSurface() }
    }
}

struct Card<Content: View>: View {
    @ViewBuilder let content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: 10) { content }.padding(16).frame(maxWidth: .infinity, alignment: .leading).cardSurface()
    }
}

/// A card on Home: a small quiet icon, its name, and then what there is to know.
struct Tile<Content: View>: View {
    let title: Text, icon: String
    var detail: String = "", blend: Blend?
    @ViewBuilder let content: Content

    init(_ title: LocalizedStringKey, _ icon: String, detail: String = "", blend: Blend? = nil, @ViewBuilder content: () -> Content) { self.init(Text(title), icon, detail: detail, blend: blend, content: content) }
    init(_ title: Text, _ icon: String, detail: String = "", blend: Blend? = nil, @ViewBuilder content: () -> Content) { self.title = title; self.icon = icon; self.detail = detail; self.blend = blend; self.content = content() }

    var body: some View {
        VStack(alignment: .leading, spacing: 7) {
            HStack(spacing: 6) {
                Image(systemName: icon).foregroundStyle(Color.soft).accessibilityHidden(true)
                title
                Spacer(minLength: 0)
                if !detail.isEmpty { Text(verbatim: detail).font(.footnote).fontWeight(.regular).foregroundStyle(Color.soft).monospacedDigit() }
            }
            .font(.subheadline.weight(.semibold)).lineLimit(1).minimumScaleFactor(0.7)
            content
        }
        .padding(14).frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .modifier(Behind(blend: blend)).accessibilityElement(children: .combine)
    }
}

extension View {
    // One rule for all charts: what goes over time runs from one side of its card to the other, and one of today ends at the current time.
    /// Lets a chart run to the edges of its card.
    func bleeds() -> some View { padding(.horizontal, -14).padding(.bottom, -14) }
    /// The same only to the sides, for a chart with words below it.
    func bleedsAside(_ margin: CGFloat = 16) -> some View { padding(.horizontal, -margin) }
}

/// A value with large digits. Its units are small, as in 7 h 18 m or 54 ms. A word is large as a whole.
struct Figure: View {
    let text: String
    var font: Font = .title, unit: Font = .subheadline
    init(_ text: String, font: Font = .title, unit: Font = .subheadline) { self.text = text; self.font = font; self.unit = unit }

    var body: some View { words.lineLimit(1).minimumScaleFactor(0.6) }

    private var words: Text {
        let large = font.weight(.semibold).monospacedDigit()
        guard text.contains(where: \.isNumber) else { return Text(verbatim: text).font(large) }
        var parts: [(isLarge: Bool, text: String)] = []
        let all = Array(text)
        for (i, c) in all.enumerated() {
            // A space is as large as what follows it, so that a unit stands close to its number.
            let what = c.isWhitespace && i + 1 < all.count ? all[i + 1] : c, isLarge = what.isNumber || ".,:–-−٫٬".contains(what)
            if parts.last?.isLarge == isLarge { parts[parts.count - 1].text.append(c) } else { parts.append((isLarge, String(c))) }
        }
        return parts.reduce(Text(verbatim: "")) { $0 + ($1.isLarge ? Text(verbatim: $1.text).font(large) : Text(verbatim: $1.text).font(unit.weight(.medium)).foregroundStyle(Color.soft)) }
    }
}

/// The value a card or a chart is about, with what it means in small letters.
struct Headline: View {
    let value: String, caption: String
    var isWide = false, font = Font.title

    var body: some View {
        let words = Text(verbatim: caption).font(.footnote).foregroundStyle(Color.soft).monospacedDigit().lineLimit(1).minimumScaleFactor(0.7)
        if isWide { HStack(alignment: .firstTextBaseline, spacing: 8) { Figure(value, font: font); words; Spacer(minLength: 0) } }
        else { VStack(alignment: .leading, spacing: 1) { Figure(value, font: font); words } }
    }
}

/// Part of a page: its name, and the card below it.
struct Part<Content: View>: View {
    var title: LocalizedStringKey?
    @ViewBuilder let content: Content
    init(_ title: LocalizedStringKey? = nil, @ViewBuilder content: () -> Content) { self.title = title; self.content = content() }

    var body: some View {
        VStack(alignment: .leading, spacing: 11) {
            if let title { SectionTitle { Text(title) } }
            content
        }
    }
}
