import SwiftUI

/// The app icon in its different drawings. Each is an Icon Composer document in AppIcons, written by tools/make_icons.py together with its small picture.
/// iOS makes the light, dark, clear and tinted looks from it.
enum HomeIcon: String, CaseIterable {
    case loop, fine, close, beads, lines, pulse, dawn, night, fire, stitch

    /// The name iOS knows it by. The first one is the app's own icon and has none.
    var file: String? { self == .loop ? nil : "Icon" + rawValue.capitalized }
    var name: String {
        switch self {
        case .loop: "Loop"; case .fine: tr("Fine line"); case .close: tr("Close-up"); case .beads: tr("Beads"); case .lines: tr("Three lines")
        case .pulse: tr("Heartbeat"); case .dawn: tr("Sunrise"); case .night: tr("Night"); case .fire: tr("Fire"); case .stitch: tr("Stitched")
        }
    }

    @MainActor static var current: HomeIcon { allCases.first { $0.file == UIApplication.shared.alternateIconName } ?? .loop }
    /// Puts it on the Home Screen. iOS then shows a short message of its own.
    @MainActor func use() async {
        guard UIApplication.shared.supportsAlternateIcons, UIApplication.shared.alternateIconName != file else { return }
        try? await UIApplication.shared.setAlternateIconName(file)
    }
}

/// Which icon the app has on the Home Screen.
struct HomeIconPicker: View {
    @State private var current = HomeIcon.current

    var body: some View {
        SettingsSection {
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 6), count: 5), spacing: 14) {
                ForEach(HomeIcon.allCases, id: \.self) { icon in
                    Button { current = icon; Task { await icon.use(); current = .current } } label: {
                        VStack(spacing: 5) {
                        Text(verbatim: icon.name).font(.caption2.weight(icon == current ? .semibold : .medium)).foregroundStyle(icon == current ? .primary : Color.soft).lineLimit(1).minimumScaleFactor(0.65)
                        Image("Picture" + (icon.file ?? "AppIcon")).resizable().frame(width: 52, height: 52).clipShape(.rect(cornerRadius: 12.2, style: .continuous))
                            .overlay { RoundedRectangle(cornerRadius: 12.2, style: .continuous).strokeBorder(Color.primary.opacity(0.12), lineWidth: 0.5) }
                            .padding(4).overlay { if icon == current { RoundedRectangle(cornerRadius: 16, style: .continuous).strokeBorder(.primary, lineWidth: 2) } }
                        }
                        .frame(maxWidth: .infinity).contentShape(.rect)
                    }
                    .buttonStyle(CardPress()).accessibilityLabel(Text(verbatim: icon.name)).accessibilityAddTraits(icon == current ? .isSelected : [])
                }
            }
            .padding(.vertical, 6)
        } header: { Text("App icon") } footer: { Text("On the Home Screen iOS makes it light, dark, clear or tinted, just like your other icons.") }
        .haptic(.selection, trigger: current)
    }
}
