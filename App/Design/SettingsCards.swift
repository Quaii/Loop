import SwiftUI

// The look of the settings: white cards on the page colour of Home. The Mac app keeps the look of a Mac settings window.

/// A settings page. Its title is large at the top and moves into the bar once it has been scrolled away.
struct SettingsForm<Content: View>: View {
    var title: Text?
    /// The first page of a part has a large header like Home, in place of the bar.
    var header: AnyView?
    /// What unfolds between the header and the content.
    var top: AnyView?
    let content: Content

    init(_ title: Text? = nil, @ViewBuilder content: () -> Content) { self.title = title; self.content = content() }

    var body: some View {
        #if os(iOS)
        ScrollView {
            VStack(spacing: 0) {
                if let top { top }
                VStack(alignment: .leading, spacing: 30) {
                    content
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .padding(.horizontal, 16).padding(.top, header == nil ? 12 : 8).padding(.bottom, 32).id("page")
        }
        .scrollDismissesKeyboard(.interactively)
        #if DEBUG
        // To look at a page that has been scrolled: -atEnd YES
        .defaultScrollAnchor(UserDefaults.standard.bool(forKey: "atEnd") ? .bottom : .top)
        #endif
        // Rows fade into the page below the bar, as they do on Home.
        .scenicPage(isFirst: header != nil) { if let header { header } else { Color.clear.frame(height: 0) } }
        .cardRows()
        .modifier(PageBar(title: title, isHidden: header != nil))
        #else
        Form { content }.formStyle(.grouped).navigationTitle(title ?? Text(verbatim: ""))
        #endif
    }
}

#if os(iOS)
extension SettingsForm {
    /// With the large words at the top left and something small at the right, in the same places as on Home.
    init(_ large: String, small: String = "", @ViewBuilder end: () -> some View = { EmptyView() }, @ViewBuilder content: () -> Content) {
        self.init(nil, content: content)
        header = AnyView(HStack(spacing: 8) { HeaderWords(small: small, large: large).accessibilityAddTraits(.isHeader); Spacer(minLength: 8); end() }
            .frame(minHeight: 52).padding(.leading, 20).padding(.trailing, 16).padding(.vertical, 4))
    }
    /// With the days beside the title. Their place never depends on the title or on what is at the end, so nothing jumps between two pages.
    init(_ large: String, middle: some View, top: some View, @ViewBuilder end: () -> some View, @ViewBuilder content: () -> Content) {
        self.init(nil, content: content)
        self.top = AnyView(top)
        header = AnyView(HStack(spacing: 8) { HeaderWords(small: "", large: large).frame(maxWidth: .infinity, alignment: .leading).padding(.bottom, 16); middle.frame(width: DayStrip.size.width, height: DayStrip.size.height); end().frame(width: 62, alignment: .trailing).padding(.bottom, 16) }
            .padding(.leading, 20).padding(.trailing, 14).padding(.top, 2))
    }
}

private struct PageBar: ViewModifier {
    let title: Text?, isHidden: Bool
    func body(content: Content) -> some View {
        if isHidden { content.withoutNavigationBar() } else { content.toolbarBackground(.hidden, for: .navigationBar).modifier(PageTitle(title: title)) }
    }
}

/// The title in the bar, on the same line as the back button.
struct PageTitle: ViewModifier {
    let title: Text?
    func body(content: Content) -> some View {
        if let title {
            content.navigationTitle(title).navigationBarTitleDisplayMode(.inline)
                .toolbar { ToolbarItem(placement: .principal) { title.font(.headline).lineLimit(1).minimumScaleFactor(0.7).accessibilityAddTraits(.isHeader) } }
        } else { content }
    }
}
#endif

/// Rows on one card, with a name above and an explanation below.
struct SettingsSection<Header: View, Content: View, Footer: View>: View {
    let content: Content, header: Header, footer: Footer

    init(@ViewBuilder content: () -> Content, @ViewBuilder header: () -> Header, @ViewBuilder footer: () -> Footer) { self.content = content(); self.header = header(); self.footer = footer() }

    var body: some View {
        #if os(iOS)
        VStack(alignment: .leading, spacing: 9) {
            SectionTitle { header }.padding(.bottom, 2)
            _VariadicView.Tree(CardRows()) { content }
            footer.font(.footnote).foregroundStyle(Color.soft).padding(.horizontal, 6).fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        #else
        Section { content } header: { header } footer: { footer }
        #endif
    }
}

extension SettingsSection where Header == EmptyView {
    init(@ViewBuilder content: () -> Content, @ViewBuilder footer: () -> Footer) { self.init(content: content, header: { EmptyView() }, footer: footer) }
}
extension SettingsSection where Footer == EmptyView {
    init(@ViewBuilder content: () -> Content, @ViewBuilder header: () -> Header) { self.init(content: content, header: header, footer: { EmptyView() }) }
}
extension SettingsSection where Header == EmptyView, Footer == EmptyView {
    init(@ViewBuilder content: () -> Content) { self.init(content: content, header: { EmptyView() }, footer: { EmptyView() }) }
}
extension SettingsSection where Header == Text, Footer == EmptyView {
    init(_ title: LocalizedStringKey, @ViewBuilder content: () -> Content) { self.init(content: content, header: { Text(title) }, footer: { EmptyView() }) }
}

#if os(iOS)
/// The name of a group. It is clearly larger than the rows below it, and its explanation clearly smaller.
struct SectionTitle<Words: View>: View {
    @ViewBuilder let words: Words
    var body: some View { words.font(.title3.weight(.bold)).foregroundStyle(.primary).lineLimit(1).minimumScaleFactor(0.75).padding(.horizontal, 6).accessibilityAddTraits(.isHeader) }
}

private enum RowSize { static let side: CGFloat = 18, top: CGFloat = 12 }

/// Puts each view on a row of its own, with a line between them. Without any there is no card.
private struct CardRows: _VariadicView_UnaryViewRoot {
    @ViewBuilder func body(children: _VariadicView.Children) -> some View {
        if !children.isEmpty {
            VStack(spacing: 0) {
                ForEach(children) { child in
                    child.frame(maxWidth: .infinity, minHeight: 30, alignment: .leading).padding(.horizontal, RowSize.side).padding(.vertical, RowSize.top)
                    if child.id != children.last?.id { Divider().opacity(0.6).padding(.horizontal, RowSize.side) }
                }
            }
            .cardSurface()
        }
    }
}

/// The one thing to do on a page. It is filled, so that nobody takes it for a row.
struct MainButton: View {
    let title: LocalizedStringKey, icon: String?, act: () -> Void
    @Environment(\.isEnabled) private var isEnabled
    init(_ title: LocalizedStringKey, _ icon: String? = nil, act: @escaping () -> Void) { self.title = title; self.icon = icon; self.act = act }

    var body: some View {
        Button(action: act) {
            HStack(spacing: 9) { if let icon { Image(systemName: icon).accessibilityHidden(true) }; Text(title) }
                .font(.headline).lineLimit(1).minimumScaleFactor(0.75).onAccent().padding(.horizontal, 20).frame(maxWidth: .infinity).frame(height: 54)
                .background(Color.plain, in: .capsule).contentShape(.capsule).opacity(isEnabled ? 1 : 0.35)
        }
        .buttonStyle(CardPress())
    }
}

/// Makes the whole row react, also its margins.
struct RowButtonStyle: ButtonStyle {
    enum Kind { case action, choice, page }
    let kind: Kind
    @Environment(\.isEnabled) private var isEnabled

    func makeBody(configuration: Configuration) -> some View {
        HStack(spacing: 10) {
            if kind == .action { configuration.label.fontWeight(.medium).foregroundStyle(configuration.role == .destructive ? AnyShapeStyle(.red) : AnyShapeStyle(.tint)).frame(maxWidth: .infinity, alignment: .leading) }
            else { configuration.label.frame(maxWidth: .infinity, alignment: .leading) }
            if kind == .page { Image(systemName: "chevron.forward").font(.footnote.weight(.semibold)).foregroundStyle(.tertiary).accessibilityHidden(true) }
        }
        .frame(minHeight: 30)
        .padding(.horizontal, RowSize.side).padding(.vertical, RowSize.top)
        .background(Color.primary.opacity(configuration.isPressed ? 0.06 : 0)).contentShape(.rect)
        .padding(.horizontal, -RowSize.side).padding(.vertical, -RowSize.top)
        .opacity(isEnabled ? 1 : 0.4)
    }
}

private struct RowContentStyle: LabeledContentStyle {
    func makeBody(configuration: Configuration) -> some View {
        HStack(spacing: 12) {
            configuration.label
            Spacer(minLength: 0)
            configuration.content.foregroundStyle(Color.soft).multilineTextAlignment(.trailing)
        }
    }
}

extension View {
    /// Buttons and values on cards look as they do in the settings.
    func cardRows() -> some View { buttonStyle(RowButtonStyle(kind: .action)).labeledContentStyle(RowContentStyle()) }

    /// The same surface as the cards on Home.
    func cardSurface() -> some View {
        background(Color.homeCard).clipShape(.rect(cornerRadius: 22)).contentShape(.rect(cornerRadius: 22)).modifier(Catching())
    }
    /// The same surface in another shape, for what lies in a header or a bar.
    func cardSurface(in shape: some Shape) -> some View { background(Color.homeCard, in: shape) }
}
#endif

extension View {
    /// For a row that picks something, which keeps the colour of its text.
    func choiceRow() -> some View {
        #if os(iOS)
        buttonStyle(RowButtonStyle(kind: .choice))
        #else
        buttonStyle(.plain)
        #endif
    }
}

/// A row that opens a page.
struct PageLink<Label: View, Destination: View>: View {
    private let link: NavigationLink<Label, Destination>

    init(@ViewBuilder destination: () -> Destination, @ViewBuilder label: () -> Label) { link = NavigationLink(destination: destination, label: label) }

    var body: some View {
        #if os(iOS)
        link.buttonStyle(RowButtonStyle(kind: .page))
        #else
        link
        #endif
    }
}

extension PageLink where Destination == Never {
    init(value: some Hashable, @ViewBuilder label: () -> Label) { link = NavigationLink(value: value, label: label) }
}

/// A row with a choice behind it. Pickers show their name only in Apple's own forms.
struct RowPicker<Value: Hashable, Options: View>: View {
    let title: LocalizedStringKey
    @Binding var selection: Value
    let options: Options

    init(_ title: LocalizedStringKey, selection: Binding<Value>, @ViewBuilder options: () -> Options) { self.title = title; _selection = selection; self.options = options() }

    var body: some View {
        #if os(iOS)
        // iOS breaks the chosen value into two lines as soon as it gets tight, so it keeps its full width if there is any way.
        ViewThatFits(in: .horizontal) {
            row(Text(title).fixedSize(), isWhole: true)
            row(Text(title).font(.subheadline).fixedSize(), isWhole: true)
            row(Text(title), isWhole: false)
        }
        #else
        Picker(title, selection: $selection) { options }
        #endif
    }

    #if os(iOS)
    private func row(_ name: some View, isWhole: Bool) -> some View {
        HStack(spacing: 4) {
            name.accessibilityHidden(true)
            Spacer(minLength: 0)
            Picker(title, selection: $selection) { options }.pickerStyle(.menu).labelsHidden().tint(Color.soft).buttonStyle(.borderless).fixedSize(horizontal: isWhole, vertical: false).padding(.vertical, -4).padding(.trailing, -12)
        }
    }
    #endif
}

/// One of several rows of which one is ticked.
struct ChoiceRow<Label: View>: View {
    let isPicked: Bool
    let pick: () -> Void
    @ViewBuilder let label: Label

    var body: some View {
        Button(action: pick) {
            HStack(spacing: 12) {
                label
                Spacer(minLength: 0)
                if isPicked { Image(systemName: "checkmark").fontWeight(.semibold).accessibilityHidden(true) }
            }
            .contentShape(.rect)
        }
        .choiceRow().accessibilityAddTraits(isPicked ? .isSelected : [])
    }
}
