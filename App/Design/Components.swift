import SwiftUI

/// A screen header on the same line as its controls, which the large nav title did not line up.
struct ScreenHeader<Leading: View, Trailing: View>: View {
    let title: String
    @ViewBuilder var leading: Leading
    @ViewBuilder var trailing: Trailing

    var body: some View {
        HStack(alignment: .center, spacing: 10) {
            leading.font(.title3)
            Text(title).font(.largeTitle.bold()).lineLimit(1)
            Spacer()
            trailing.font(.title3)
        }
        .frame(minHeight: 44)
        .padding(.horizontal, 20)
        .padding(.top, 8)
        .padding(.bottom, 4)
    }
}

extension View {
    /// Keeps a header above scrolling content. Rows fade out below it instead of being cut off or showing through the title.
    func pinnedHeader<Header: View>(over color: Color = Color(.systemGroupedBackground), @ViewBuilder _ header: () -> Header) -> some View {
        let content = header()
        return withoutTopEdgeEffect()
            .safeAreaInset(edge: .top, spacing: 0) {
                content.padding(.bottom, 8).frame(maxWidth: .infinity)
                    .background {
                        VStack(spacing: 0) {
                            color
                            LinearGradient(colors: [color, color.opacity(0)], startPoint: .top, endPoint: .bottom).frame(height: 16)
                        }
                        .padding(.bottom, -16).ignoresSafeArea(edges: .top).allowsHitTesting(false)
                    }
            }
    }
}

extension View {
    /// The same fade for pages that use the navigation bar as their header.
    func fadesUnderNavigationBar() -> some View {
        pinnedHeader(over: Color(.systemBackground)) { Color.clear.frame(height: 0) }
    }
}

/// The band's charge as a small upright bar that fills from the bottom.
struct BatteryBar: View {
    let level: Int
    var height: CGFloat = 20

    var body: some View {
        let part = CGFloat(min(max(level, 0), 100)) / 100
        Rectangle().fill(Color.primary.opacity(0.2)).frame(width: 3, height: height)
            .overlay(alignment: .bottom) { Rectangle().fill(level > 20 ? .plain : .red).frame(height: height * part) }
            .clipShape(.rect(cornerRadius: 1))
            .accessibilityHidden(true)
    }
}

/// The charge as a ring with its number, the way the scores are shown.
struct BatteryRing: View {
    let level: Int
    var size: CGFloat = 44
    var body: some View {
        let part = CGFloat(min(max(level, 0), 100)) / 100, color = level > 20 ? Tones.good : Tones.bad
        ZStack {
            Circle().stroke(Color.primary.opacity(0.12), lineWidth: size * 0.09)
            Circle().trim(from: 0, to: max(part, 0.02)).stroke(color, style: StrokeStyle(lineWidth: size * 0.09, lineCap: .round)).rotationEffect(.degrees(-90))
            Text(verbatim: "\(level)").font(.system(size: size * 0.35, weight: .bold)).monospacedDigit().minimumScaleFactor(0.7).lineLimit(1).padding(size * 0.14)
        }
        .frame(width: size, height: size).accessibilityElement(children: .ignore).accessibilityLabel("Battery").accessibilityValue(Text(verbatim: "\(level) %"))
    }
}

/// The charge in words, in the same color as its bar.
struct BatteryLevel: View {
    let level: Int
    var body: some View { Text("\(level)%").monospacedDigit().foregroundStyle(level > 20 ? .plain : .red).contentTransition(.numericText()) }
}

