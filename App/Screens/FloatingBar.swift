import SwiftUI

/// Where the four parts are picked: in the frame below the page, or on a card that floats over it.
enum BarStyle: String, CaseIterable, Identifiable {
    case integrated, floating
    static let key = "barStyle"
    /// Of the floating one while it is closed.
    static let height: CGFloat = 64
    /// Round enough to run along the corner of the screen at this distance from its edges.
    static let corner: CGFloat = 32, side: CGFloat = 21
    var id: Self { self }
    var name: LocalizedStringKey { switch self { case .integrated: "Integrated"; case .floating: "Floating" } }
}

/// The bar as a card over the page. Pulled up it grows, and what can be added comes to light above the parts. That itself stands still, only the edge of the card moves.
struct FloatingBar<Parts: View, Panel: View, Handle: View>: View {
    let lift: Glide, panelHeight: CGFloat
    let parts: Parts, panel: Panel, handle: Handle

    init(lift: Glide, panelHeight: CGFloat, @ViewBuilder parts: () -> Parts, @ViewBuilder panel: () -> Panel, @ViewBuilder handle: () -> Handle) {
        self.lift = lift; self.panelHeight = panelHeight; self.parts = parts(); self.panel = panel(); self.handle = handle()
    }
    var body: some View {
        ZStack(alignment: .bottom) {
            panel.padding(.bottom, BarStyle.height)
            // The bar keeps its shape when the card grows out of it, so its upper edge stays there.
            Dock(lift: lift)
            parts.padding(.horizontal, 10).frame(height: BarStyle.height)
        }
        .frame(maxWidth: 560).frame(height: BarStyle.height + panelHeight, alignment: .bottom)
        .modifier(Growing(lift: lift, base: BarStyle.height, more: panelHeight))
        // Snow lies on it as on every card, and the handle goes with its edge.
        .overlay(alignment: .bottom) { Color.clear.frame(height: BarStyle.height).modifier(Catching(corner: Rising.corner)).environment(\.ground, .open).allowsHitTesting(false).modifier(Moved(by: lift, y: -panelHeight)) }
        .overlay(alignment: .bottom) { handle.offset(y: 20 - BarStyle.height).modifier(Moved(by: lift, y: -panelHeight)) }
    }

    private struct Dock: View {
        let lift: Glide
        var body: some View {
            let shape = RoundedRectangle(cornerRadius: BarStyle.corner, style: .continuous)
            shape.fill(Color.homeCard).overlay { shape.strokeBorder(Color.primary.opacity(0.12), lineWidth: 1) }.frame(height: BarStyle.height).opacity(min(max(lift.place, 0) * 5, 1)).allowsHitTesting(false)
        }
    }

    private struct Growing: ViewModifier {
        let lift: Glide, base: CGFloat, more: CGFloat
        func body(content: Content) -> some View {
            let shape = Rising(height: base + more * lift.place)
            content.clipShape(shape).contentShape(shape)
                .background { shape.fill(.ultraThinMaterial).shadow(color: .black.opacity(0.18), radius: 16, y: 6) }
                .background { shape.fill(Color.homeCard) }
        }
    }
}

/// A card of any height that stands on the lower edge of its place.
private struct Rising: Shape {
    static let corner = BarStyle.corner
    let height: CGFloat
    func path(in r: CGRect) -> Path { RoundedRectangle(cornerRadius: Self.corner, style: .continuous).path(in: CGRect(x: r.minX, y: r.maxY - height, width: r.width, height: height)) }
}

/// Tells the pages how much room the floating bar takes at the bottom, so that all of them can be scrolled past it and a text field stays above it.
/// SwiftUI doesn't hand such room on to what lies inside a navigation, so its controllers are told themselves.
struct BarRoom: UIViewRepresentable {
    /// Changes whenever there is a new part to tell.
    let height: CGFloat, pages: String
    func makeUIView(context: Context) -> UIView { UIView() }
    func updateUIView(_ v: UIView, context: Context) {
        let height = height
        // A new part needs a moment until its controller is there.
        for wait in [0, 0.15, 0.6, 1.5] { DispatchQueue.main.asyncAfter(deadline: .now() + wait) { [weak v] in
            guard let v else { return }
            func tell(_ c: UIViewController) {
                if c is UINavigationController { if c.additionalSafeAreaInsets.bottom != height { c.additionalSafeAreaInsets.bottom = height } } else { c.children.forEach(tell) }
            }
            if let root = v.window?.rootViewController { tell(root) }
        } }
    }
}

/// Both bars as small pictures.
struct BarPicker: View {
    @AppStorage(BarStyle.key) private var style = BarStyle.integrated
    var body: some View {
        HStack(spacing: 12) {
            ForEach(BarStyle.allCases) { s in
                Button { withAnimation(.fade) { style = s } } label: {
                    VStack(spacing: 8) { picture(s); Text(s.name).font(.footnote.weight(style == s ? .semibold : .regular)).foregroundStyle(style == s ? AnyShapeStyle(.primary) : AnyShapeStyle(Color.soft)).lineLimit(1).minimumScaleFactor(0.7) }.contentShape(.rect)
                }
                .buttonStyle(CardPress()).accessibilityElement(children: .ignore).accessibilityLabel(s.name).accessibilityAddTraits(style == s ? [.isButton, .isSelected] : .isButton)
            }
        }
        .padding(.vertical, 6).haptic(.selection, trigger: style)
    }

    /// The lower part of a page.
    private func picture(_ s: BarStyle) -> some View {
        let isFloating = s == .floating
        return VStack(spacing: 6) {
            ForEach(0..<2) { _ in HStack(spacing: 6) { ForEach(0..<2) { _ in RoundedRectangle(cornerRadius: 7).fill(Color.homeCard) } } }
        }
        .padding(10).padding(.bottom, isFloating ? 0 : 4).frame(maxWidth: .infinity).frame(height: isFloating ? 118 : 86)
        .background(Color.homePage)
        .clipShape(UnevenRoundedRectangle(bottomLeadingRadius: isFloating ? 0 : 14, bottomTrailingRadius: isFloating ? 0 : 14))
        .overlay(alignment: .bottom) { if !isFloating { Capsule().fill(Color.grabber).frame(width: 16, height: 2.5).offset(y: 1) } }
        .frame(height: 118, alignment: .top).background(Color.frame)
        .overlay(alignment: .bottom) {
            HStack(spacing: 0) { ForEach(["house.fill", "moon", "figure.run", "heart"], id: \.self) { Image(systemName: $0).font(.system(size: 9, weight: .medium)).frame(maxWidth: .infinity) } }
                .frame(height: 26)
                .background { if isFloating { RoundedRectangle(cornerRadius: 10).fill(.ultraThinMaterial).overlay { RoundedRectangle(cornerRadius: 10).fill(Color.homeCard) } } }
                .overlay(alignment: .top) { if isFloating { Capsule().fill(Color.grabber).frame(width: 14, height: 2).padding(.top, 3) } }
                .padding(.horizontal, isFloating ? 9 : 4).padding(.bottom, isFloating ? 8 : 2)
        }
        .clipShape(.rect(cornerRadius: 16)).overlay { RoundedRectangle(cornerRadius: 16).strokeBorder(style == s ? Color.primary : Color.primary.opacity(0.12), lineWidth: style == s ? 2.5 : 1) }
        .accessibilityHidden(true)
    }
}
