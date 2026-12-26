import SwiftUI

/// The app icon in all its colors. Each is an Icon Composer document in AppIcons, written by tools/make_icons.py.
/// iOS makes the light, dark, clear and tinted looks from it, so the app only picks the color.
enum HomeIcon: String, CaseIterable {
    case green, mono, blue, teal, purple, pink, red, orange, yellow

    static let matchesKey = "iconMatchesBackground"
    /// The name iOS knows it by. The first one is the app's own icon and has none.
    var file: String? { self == .green ? nil : "Icon" + rawValue.capitalized }
    var name: String {
        switch self { case .green: tr("Green"); case .mono: tr("Grey"); case .blue: tr("Blue"); case .teal: tr("Teal"); case .purple: tr("Purple"); case .pink: tr("Pink"); case .red: tr("Red"); case .orange: tr("Orange"); case .yellow: tr("Yellow") }
    }
    var color: Color {
        switch self {
        case .green: Color(dark: 0x3DDC6E, light: 0x22B455); case .mono: Color(dark: 0x8E8E93, light: 0x8E8E93); case .blue: Color(dark: 0x0A84FF, light: 0x007AFF); case .teal: Color(dark: 0x40C8E0, light: 0x1FA2B8)
        case .purple: Color(dark: 0xA78BFA, light: 0x8B5CF6); case .pink: Color(dark: 0xFF375F, light: 0xFF2D55); case .red: Color(dark: 0xFF6369, light: 0xE5484D); case .orange: Color(dark: 0xFF9F0A, light: 0xFF8A00); case .yellow: Color(dark: 0xFFD60A, light: 0xF5B800)
        }
    }
    /// The one that goes with what lies behind the pages. A background that changes by itself keeps the app's own icon.
    init(matching scene: HomeScene) {
        guard case .always(let mood) = scene else { self = .green; return }
        switch mood { case .sage: self = .green; case .sand: self = .orange; case .clay: self = .red; case .dusk: self = .purple; case .sea: self = .teal; case .grey: self = .mono }
    }

    @MainActor static var current: HomeIcon { allCases.first { $0.file == UIApplication.shared.alternateIconName } ?? .green }
    /// Puts it on the Home Screen. iOS then shows a short message of its own.
    @MainActor func use() async {
        guard UIApplication.shared.supportsAlternateIcons, UIApplication.shared.alternateIconName != file else { return }
        try? await UIApplication.shared.setAlternateIconName(file)
    }
}

/// The app icon drawn by the app itself: a line that runs in a loop to its dot.
struct AppMark: View {
    let icon: HomeIcon
    var size: CGFloat = 58
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        let ink = Color(red: 0.08, green: 0.08, blue: 0.094), paper = Color(red: 0.969, green: 0.969, blue: 0.98), isDark = scheme == .dark
        Canvas { c, area in
            // The same shapes as in make_icons.py.
            c.scaleBy(x: area.width / 1_024, y: area.width / 1_024); c.translateBy(x: -1, y: 20)
            let loop = Path { p in
                p.move(to: .init(x: 278, y: 640))
                p.addCurve(to: .init(x: 676, y: 286), control1: .init(x: 452, y: 606), control2: .init(x: 690, y: 432))
                p.addCurve(to: .init(x: 494, y: 284), control1: .init(x: 666, y: 178), control2: .init(x: 556, y: 174))
                p.addCurve(to: .init(x: 422, y: 678), control1: .init(x: 424, y: 408), control2: .init(x: 396, y: 560))
                p.addCurve(to: .init(x: 748, y: 660), control1: .init(x: 450, y: 804), control2: .init(x: 612, y: 806))
            }
            c.stroke(loop, with: .color(isDark ? paper : ink), style: StrokeStyle(lineWidth: 104, lineCap: .round, lineJoin: .round))
            c.fill(Path(ellipseIn: CGRect(x: 676, y: 588, width: 144, height: 144)), with: .color(icon.color))
        }
        .frame(width: size, height: size).background(isDark ? ink : paper).environment(\.layoutDirection, .leftToRight)
        .clipShape(.rect(cornerRadius: size * 0.235)).overlay { RoundedRectangle(cornerRadius: size * 0.235).strokeBorder(Color.primary.opacity(0.12), lineWidth: 0.5) }
        .accessibilityHidden(true)
    }
}

/// Which icon the app has on the Home Screen: the one that goes with the background, or any other.
struct HomeIconPicker: View {
    @AppStorage(HomeIcon.matchesKey) private var matches = false
    @AppStorage(HomeScene.key) private var scene = HomeScene.recovery
    @State private var current = HomeIcon.current

    var body: some View {
        SettingsSection {
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 8), count: 5), spacing: 10) {
                ForEach(HomeIcon.allCases, id: \.self) { icon in
                    Button { matches = false; use(icon) } label: {
                        AppMark(icon: icon, size: 50).padding(4).overlay { if icon == current { RoundedRectangle(cornerRadius: 16).strokeBorder(.primary, lineWidth: 2) } }.frame(maxWidth: .infinity).contentShape(.rect)
                    }
                    .buttonStyle(CardPress()).accessibilityLabel(Text(verbatim: icon.name)).accessibilityAddTraits(icon == current ? .isSelected : [])
                }
            }
            .padding(.vertical, 6)
            Toggle("Match the background", isOn: $matches).switchTint()
        } header: { Text("App icon") } footer: { Text("On the Home Screen iOS makes it light, dark, clear or tinted, just like your other icons.") }
        .haptic(.selection, trigger: current)
        .onChange(of: matches) { if matches { use(.init(matching: scene)) } }
        .onChange(of: scene) { if matches { use(.init(matching: scene)) } }
    }
    private func use(_ icon: HomeIcon) { current = icon; Task { await icon.use(); current = .current } }
}
