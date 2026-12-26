import SwiftUI

/// Cards below each other. Small ones that follow each other stand in pairs; one that is left over takes the whole width.
/// All of them are children of one layout, so that a card can glide to any other place.
struct CardFlow: Layout {
    var spacing: CGFloat = 10, columns = 2

    private struct Small: LayoutValueKey { static let defaultValue = false }
    static func mark(_ view: some View, small: Bool) -> some View { view.layoutValue(key: Small.self, value: small) }

    private func rows(_ all: Subviews) -> [[Int]] {
        all.indices.reduce(into: [[Int]]()) { out, i in
            if all[i][Small.self], let last = out.last, last.count < columns, all[last[0]][Small.self] { out[out.count - 1].append(i) } else { out.append([i]) }
        }
    }
    private func size(_ row: [Int], _ all: Subviews, _ width: CGFloat) -> CGSize {
        let own = (width - spacing * CGFloat(row.count - 1)) / CGFloat(row.count)
        return CGSize(width: own, height: row.map { all[$0].sizeThatFits(.init(width: own, height: nil)).height }.max() ?? 0)
    }
    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let width = proposal.width ?? 340, rows = rows(subviews)
        return CGSize(width: width, height: rows.map { size($0, subviews, width).height }.reduce(0, +) + spacing * CGFloat(max(rows.count - 1, 0)))
    }
    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var y = bounds.minY
        for row in rows(subviews) {
            let s = size(row, subviews, bounds.width)
            for (n, i) in row.enumerated() { subviews[i].place(at: CGPoint(x: bounds.minX + CGFloat(n) * (s.width + spacing), y: y), proposal: .init(s)) }
            y += s.height + spacing
        }
    }
}

extension View { func isSmallCard(_ small: Bool = true) -> some View { CardFlow.mark(self, small: small) } }

/// A square that opens a page. A few of them stand beside each other.
struct QuickTile<Page: View>: View {
    let name: LocalizedStringKey, icon: String, tone: Tone
    let page: () -> Page
    @Environment(\.tones) private var tones
    init(_ name: LocalizedStringKey, _ icon: String, _ tone: Tone, @ViewBuilder page: @escaping () -> Page) { self.name = name; self.icon = icon; self.tone = tone; self.page = page }

    var body: some View {
        NavigationLink(destination: page) {
            VStack(spacing: 8) {
                Image(systemName: icon).font(.system(size: 21, weight: .medium)).foregroundStyle(tones(tone)).frame(height: 26).accessibilityHidden(true)
                Text(name).font(.caption.weight(.semibold)).lineLimit(1).minimumScaleFactor(0.6)
            }
            .padding(.horizontal, 6).frame(maxWidth: .infinity).frame(height: 84).cardSurface()
        }
        .buttonStyle(CardPress())
    }
}
struct QuickRow<Content: View>: View {
    @ViewBuilder let content: Content
    var body: some View { HStack(spacing: 10) { content }.dynamicTypeSize(...DynamicTypeSize.xxLarge) }
}

/// One number with its name, half as wide as the page.
struct ValueTile: View {
    let name: LocalizedStringKey, icon: String, value: String
    var caption = ""
    var body: some View { Tile(name, icon) { Headline(value: value, caption: caption.isEmpty ? " " : caption, font: .title2) }.isSmallCard() }
}
