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
