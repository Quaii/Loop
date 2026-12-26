import SwiftUI

/// Light or dark, or as the iPhone is set.
enum Theme: String, CaseIterable, Identifiable {
    case system, light, dark
    static let key = "theme"
    var id: Self { self }
    var name: LocalizedStringKey { switch self { case .system: "Automatic"; case .light: "Light"; case .dark: "Dark" } }
    var style: UIUserInterfaceStyle { switch self { case .system: .unspecified; case .light: .light; case .dark: .dark } }
}

/// Sets the look of the whole window, so that sheets, menus and alerts follow too, from the first picture on.
struct ThemeSetter: UIViewRepresentable {
    let theme: Theme
    func makeUIView(context: Context) -> Setter { let v = Setter(); v.isUserInteractionEnabled = false; return v }
    func updateUIView(_ view: Setter, context: Context) { view.style = theme.style }

    final class Setter: UIView {
        var style = UIUserInterfaceStyle.unspecified { didSet { window?.overrideUserInterfaceStyle = style } }
        override func didMoveToWindow() { super.didMoveToWindow(); window?.overrideUserInterfaceStyle = style }
    }
}

/// Three small pictures of Home to choose from.
struct ThemePicker: View {
    @AppStorage(Theme.key) private var theme = Theme.system

    var body: some View {
        HStack(spacing: 12) {
            ForEach(Theme.allCases) { t in
                Button { theme = t } label: {
                    VStack(spacing: 9) {
                        Group {
                            if t == .system { HStack(spacing: 0) { Small(half: .leading).environment(\.colorScheme, .light); Small(half: .trailing).environment(\.colorScheme, .dark) } }
                            else { Small().environment(\.colorScheme, t == .dark ? .dark : .light) }
                        }
                        .aspectRatio(0.62, contentMode: .fit).clipShape(.rect(cornerRadius: 20))
                        .overlay { RoundedRectangle(cornerRadius: 20).strokeBorder(Color.primary.opacity(0.12)) }
                        .padding(4).overlay { RoundedRectangle(cornerRadius: 24).strokeBorder(theme == t ? Color.primary : .clear, lineWidth: 2) }
                        Text(t.name).font(.subheadline.weight(theme == t ? .semibold : .regular)).foregroundStyle(theme == t ? .primary : .secondary).lineLimit(1).minimumScaleFactor(0.7)
                    }
                    .frame(maxWidth: .infinity).contentShape(.rect)
                }
                .buttonStyle(CardPress()).accessibilityAddTraits(theme == t ? .isSelected : [])
            }
        }
        .padding(.vertical, 6).haptic(.selection, trigger: theme)
    }

    /// Home as it is, only small. Half of it is enough where light and dark stand side by side.
    private struct Small: View {
        var half: HorizontalAlignment?
        @AppStorage(HomeScene.key) private var scene = HomeScene.recovery
        @Environment(\.lastMood) private var lastMood
        @Environment(\.tones) private var tones
        private static let width: CGFloat = 250

        var body: some View {
            GeometryReader { s in
                let whole = half == nil ? s.size.width : s.size.width * 2, scale = whole / Self.width
                home.frame(width: Self.width, height: s.size.height / scale, alignment: .top).background { Landscape(mood: scene.mood(lastMood)) }.clipped()
                    .scaleEffect(scale, anchor: .topLeading).frame(width: whole, height: s.size.height, alignment: .topLeading)
                    .offset(x: half == .trailing ? -s.size.width : 0)
            }
            .clipped().environment(\.isInFront, false).environment(\.layoutDirection, .leftToRight).allowsHitTesting(false).accessibilityHidden(true)
        }

        private var home: some View {
            VStack(spacing: 13) {
                HStack { Capsule().fill(Color.primary.opacity(0.85)).frame(width: 78, height: 13); Spacer(); Circle().fill(Color.homeCard).frame(width: 26, height: 26) }.padding(.top, 26)
                HStack(spacing: 14) { ring(.sleep, 0.86); ring(nil, 0.74); ring(.strain, 0.5) }.padding(.vertical, 6)
                RoundedRectangle(cornerRadius: 18).fill(LinearGradient(colors: Blend.dawn.colors, startPoint: .top, endPoint: .bottom)).frame(height: 66)
                    .overlay(alignment: .bottom) { Capsule().fill(.white.opacity(0.25)).frame(height: 7).overlay(alignment: .leading) { Capsule().fill(.white).frame(width: 92) }.padding(14) }
                HStack(spacing: 12) { card([3, 5, 4, 6, 5, 7], .health); card([6, 5, 6, 4, 4, 3], .heart) }
                card([2, 4, 3, 6, 4, 5, 7], .sleep)
            }
            .padding(.horizontal, 16)
        }
        private func ring(_ tone: Tone?, _ part: CGFloat) -> some View {
            let color = tone.map { tones($0) } ?? tones.recovery(74)
            return ZStack {
                Circle().stroke(Color.primary.opacity(0.12), lineWidth: 7)
                Circle().trim(from: 0, to: part).stroke(color, style: StrokeStyle(lineWidth: 7, lineCap: .round)).rotationEffect(.degrees(-90))
            }
            .frame(width: 56, height: 56)
        }
        private func card(_ values: [Double], _ tone: Tone) -> some View {
            VStack(alignment: .leading, spacing: 9) {
                Capsule().fill(Color.primary.opacity(0.3)).frame(width: 42, height: 8)
                WeekLine(values: values, color: tones(tone), end: tones(tone)).frame(height: 30)
            }
            .padding(12).background(Color.homeCard, in: .rect(cornerRadius: 18))
        }
    }
}
