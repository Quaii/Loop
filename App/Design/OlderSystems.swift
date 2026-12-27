import SwiftUI

extension View {
    /// A bar the page scrolls under.
    @ViewBuilder func bottomBar(over color: Color = Color(.systemBackground), @ViewBuilder _ bar: () -> some View) -> some View {
        if #available(iOS 26, *), !OlderSystem.isImitated { safeAreaBar(edge: .bottom, content: bar).scrollEdgeEffectStyle(.soft, for: .bottom) }
        else { safeAreaInset(edge: .bottom) { bar().padding(.top, 8).background { LinearGradient(colors: [color.opacity(0), color], startPoint: .top, endPoint: .center).ignoresSafeArea() } } }
    }

    /// iOS blurs what scrolls under the top, more and more towards the edge.
    @ViewBuilder func softTop() -> some View {
        if #available(iOS 26, *) { scrollEdgeEffectStyle(.soft, for: .top) } else { self }
    }

    @ViewBuilder func withoutTopEdgeEffect() -> some View {
        if #available(iOS 26, *) { scrollEdgeEffectHidden(true, for: .top) } else { self }
    }

    /// A header the page scrolls under.
    @ViewBuilder func topBar(@ViewBuilder _ bar: () -> some View) -> some View {
        if #available(iOS 26, *), !OlderSystem.isImitated { safeAreaBar(edge: .top, spacing: 0, content: bar) }
        else { safeAreaInset(edge: .top, spacing: 0) { bar().background { Rectangle().fill(.ultraThinMaterial).mask { LinearGradient(stops: [.init(color: .black, location: 0), .init(color: .black, location: 0.6), .init(color: .clear, location: 1)], startPoint: .top, endPoint: .bottom) }.padding(.bottom, -16).ignoresSafeArea() } } }
    }
}
