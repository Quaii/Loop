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
                        Group { if t == .system { ZStack { Small().environment(\.colorScheme, .light); Small().environment(\.colorScheme, .dark).mask { Half() } } } else { Small().environment(\.colorScheme, t == .dark ? .dark : .light) } }
                            .frame(height: 128).clipShape(.rect(cornerRadius: 18))
                            .overlay { RoundedRectangle(cornerRadius: 18).strokeBorder(theme == t ? Color.primary : Color.primary.opacity(0.12), lineWidth: theme == t ? 2.5 : 1) }
                        Text(t.name).font(.subheadline.weight(theme == t ? .semibold : .regular)).foregroundStyle(theme == t ? .primary : .secondary).lineLimit(1).minimumScaleFactor(0.7)
                    }
                    .frame(maxWidth: .infinity).contentShape(.rect)
                }
                .buttonStyle(CardPress()).accessibilityAddTraits(theme == t ? .isSelected : [])
            }
        }
        .padding(.vertical, 6).haptic(.selection, trigger: theme)
    }

    private struct Half: Shape { func path(in r: CGRect) -> Path { Path { $0.move(to: CGPoint(x: r.maxX, y: r.minY)); $0.addLine(to: CGPoint(x: r.maxX, y: r.maxY)); $0.addLine(to: CGPoint(x: r.minX, y: r.maxY)); $0.closeSubpath() } } }

    private struct Small: View {
        @AppStorage(HomeScene.key) private var scene = HomeScene.recovery
        @Environment(\.lastMood) private var lastMood
        var body: some View {
            let c = scene.mood(lastMood)?.colors
            VStack(spacing: 7) {
                HStack(spacing: 6) { ForEach([Tone.sleep, .health, .strain], id: \.self) { t in Circle().stroke(Tones()(t), lineWidth: 2.5).frame(width: 17, height: 17) } }.padding(.top, 20).padding(.bottom, 3)
                RoundedRectangle(cornerRadius: 6).fill(LinearGradient(colors: Blend.dawn.colors, startPoint: .top, endPoint: .bottom)).frame(height: 24)
                RoundedRectangle(cornerRadius: 6).fill(Color.homeCard).frame(height: 18)
                RoundedRectangle(cornerRadius: 6).fill(Color.homeCard).frame(height: 18)
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 10).frame(maxWidth: .infinity, maxHeight: .infinity)
            .background { if let c { LinearGradient(stops: [.init(color: c.high, location: 0), .init(color: c.low, location: 0.45), .init(color: c.hill, location: 0.8)], startPoint: .top, endPoint: .bottom) } else { Color.homePage } }
        }
    }
}
