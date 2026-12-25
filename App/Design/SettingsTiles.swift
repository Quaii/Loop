import SwiftUI

// Cards of the settings that show at a glance what is set. 

/// An icon for a card or a row.
struct CardIcon: View {
    let name: String
    var width: CGFloat = 34
    init(_ name: String, width: CGFloat = 34) { self.name = name; self.width = width }
    var body: some View { Image(systemName: name).font(.title2).foregroundStyle(Color.plain).frame(width: width, height: 34).accessibilityHidden(true) }
}

/// A white icon on a small square in the shape of the logos.
struct SolidIcon: View {
    let name: String
    var size: CGFloat = 34
    var body: some View {
        Image(systemName: name).font(.system(size: size * 0.44, weight: .medium)).foregroundStyle(Color(.systemBackground))
            .frame(width: size, height: size).background(Color.plain, in: .rect(cornerRadius: size * 0.26)).accessibilityHidden(true)
    }
}

struct CardChevron: View {
    var body: some View { Image(systemName: "chevron.forward").font(.footnote.weight(.semibold)).foregroundStyle(.tertiary).accessibilityHidden(true) }
}

struct CardButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View { configuration.label.opacity(configuration.isPressed ? 0.6 : 1) }
}

/// The words on a card, each on one line. Long ones get a little smaller before they are cut.
struct CardWords: View {
    let title: Text, detail: Text
    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            title.font(.headline).lineLimit(1).minimumScaleFactor(0.7)
            detail.font(.subheadline).foregroundStyle(.secondary).lineLimit(1).minimumScaleFactor(0.75)
        }
    }
}

/// Half as wide as the page: an icon, a name and what is set now.
struct SettingsTile: View {
    let title: Text, icon: String, value: Text
    init(_ title: LocalizedStringKey, _ icon: String, _ value: Text) { self.title = Text(title); self.icon = icon; self.value = value }

    var body: some View {
        HStack(spacing: 10) {
            CardIcon(icon, width: 28)
            CardWords(title: title, detail: value)
        }
        .padding(.horizontal, 13).padding(.vertical, 12).frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
        .cardSurface()
    }
}

/// Two tiles of the same height beside each other, or below each other with very large text.
struct TilePair<One: View, Other: View>: View {
    @ViewBuilder let one: One
    @ViewBuilder let other: Other
    @Environment(\.dynamicTypeSize) private var typeSize
    var body: some View {
        if typeSize.isAccessibilitySize { VStack(spacing: 10) { one; other } } else { HStack(spacing: 10) { one; other }.fixedSize(horizontal: false, vertical: true) }
    }
}
