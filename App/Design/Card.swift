import SwiftUI

extension Color {
    /// A warm off-white page behind white cards, or black behind dark grey ones.
    static let homePage = Color(UIColor { $0.userInterfaceStyle == .dark ? .black : UIColor(red: 0.965, green: 0.957, blue: 0.949, alpha: 1) })
    /// Greys for parts of a chart. They cover what lies behind them, which see-through ones don't.
    static let quiet = Color(UIColor { UIColor(white: $0.userInterfaceStyle == .dark ? 0.42 : 0.72, alpha: 1) })
    static let middle = Color(UIColor { UIColor(white: $0.userInterfaceStyle == .dark ? 0.65 : 0.48, alpha: 1) })
    /// The grey of a card. It is the same as that of the picked day in the calendar: flat, without an edge.
    static let homeCard = Color(UIColor { $0.userInterfaceStyle == .dark ? UIColor(white: 1, alpha: 0.14) : UIColor(white: 1, alpha: 0.62) })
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
    var detail: String = ""
    @ViewBuilder let content: Content

    init(_ title: LocalizedStringKey, _ icon: String, detail: String = "", @ViewBuilder content: () -> Content) { self.init(Text(title), icon, detail: detail, content: content) }
    init(_ title: Text, _ icon: String, detail: String = "", @ViewBuilder content: () -> Content) { self.title = title; self.icon = icon; self.detail = detail; self.content = content() }

    var body: some View {
        VStack(alignment: .leading, spacing: 7) {
            HStack(spacing: 6) {
                Image(systemName: icon).foregroundStyle(.secondary).accessibilityHidden(true)
                title
                Spacer(minLength: 0)
                if !detail.isEmpty { Text(verbatim: detail).font(.footnote).fontWeight(.regular).foregroundStyle(.secondary).monospacedDigit() }
            }
            .font(.subheadline.weight(.semibold)).lineLimit(1).minimumScaleFactor(0.7)
            content
        }
        .padding(14).frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .cardSurface().accessibilityElement(children: .combine)
    }
}

extension View {
    /// Lets a chart run to the edges of its card.
    func bleeds() -> some View { padding(.horizontal, -14).padding(.bottom, -14) }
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
        return parts.reduce(Text(verbatim: "")) { $0 + ($1.isLarge ? Text(verbatim: $1.text).font(large) : Text(verbatim: $1.text).font(unit.weight(.medium)).foregroundStyle(.secondary)) }
    }
}

/// The value a card or a chart is about, with what it means in small letters.
struct Headline: View {
    let value: String, caption: String
    var isWide = false, font = Font.title

    var body: some View {
        let words = Text(verbatim: caption).font(.footnote).foregroundStyle(.secondary).monospacedDigit().lineLimit(1).minimumScaleFactor(0.7)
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
