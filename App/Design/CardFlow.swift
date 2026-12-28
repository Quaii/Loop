import SwiftUI

/// Where the cards of a layout stand, for a finger that carries one of them.
final class CardSlots: @unchecked Sendable { var ids: [HomeCard] = [], frames: [CGRect] = [], width: CGFloat = 0 }

/// Cards below each other. Small ones that follow each other stand in pairs; one that is left over takes the whole width.
/// Where each card has a size of its own, a small one always stays small, and the next small one moves up beside it.
/// All of them are children of one layout, so that a card can glide to any other place.
struct CardFlow: Layout {
    var spacing: CGFloat = 10, columns = 2, keepsSizes = false
    var slots: CardSlots?

    private struct Small: LayoutValueKey { static let defaultValue = false }
    static func mark(_ view: some View, small: Bool) -> some View { view.layoutValue(key: Small.self, value: small) }

    private func rows(_ all: Subviews) -> [[Int]] {
        if keepsSizes {
            var open: Int?
            return all.indices.reduce(into: [[Int]]()) { out, i in
                guard all[i][Small.self], columns > 1 else { out.append([i]); return }
                if let row = open { out[row].append(i); if out[row].count == columns { open = nil } } else { out.append([i]); open = out.count - 1 }
            }
        }
        return all.indices.reduce(into: [[Int]]()) { out, i in
            if all[i][Small.self], let last = out.last, last.count < columns, all[last[0]][Small.self] { out[out.count - 1].append(i) } else { out.append([i]) }
        }
    }
    /// The heights of the rows by width. SwiftUI asks several times for each layout, and measuring a page full of cards is what costs the most when the day changes.
    struct Measured { var rows: [[Int]] = [], heights: [CGFloat: [CGFloat]] = [:] }
    func makeCache(subviews: Subviews) -> Measured { Measured(rows: rows(subviews)) }
    func updateCache(_ cache: inout Measured, subviews: Subviews) { cache = makeCache(subviews: subviews) }

    private func own(_ row: [Int], _ width: CGFloat, _ all: Subviews) -> CGFloat {
        let n = CGFloat(keepsSizes && all[row[0]][Small.self] ? columns : row.count)
        return (width - spacing * (n - 1)) / n
    }
    private func heights(_ width: CGFloat, _ all: Subviews, _ cache: inout Measured) -> [CGFloat] {
        if let known = cache.heights[width] { return known }
        let new = cache.rows.map { row in row.map { all[$0].sizeThatFits(.init(width: own(row, width, all), height: nil)).height }.max() ?? 0 }
        cache.heights[width] = new
        return new
    }
    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout Measured) -> CGSize {
        let width = proposal.width ?? 340, heights = heights(width, subviews, &cache)
        return CGSize(width: width, height: heights.reduce(0, +) + spacing * CGFloat(max(heights.count - 1, 0)))
    }
    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout Measured) {
        var y = bounds.minY, frames = [CGRect](repeating: .zero, count: subviews.count)
        for (row, height) in zip(cache.rows, heights(bounds.width, subviews, &cache)) {
            let s = CGSize(width: own(row, bounds.width, subviews), height: height)
            for (n, i) in row.enumerated() {
                let p = CGPoint(x: bounds.minX + CGFloat(n) * (s.width + spacing), y: y)
                subviews[i].place(at: p, proposal: .init(s))
                frames[i] = CGRect(x: p.x - bounds.minX, y: p.y - bounds.minY, width: s.width, height: s.height)
            }
            y += s.height + spacing
        }
        slots?.frames = frames; slots?.width = bounds.width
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
