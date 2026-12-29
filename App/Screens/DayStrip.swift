import SwiftUI

/// How far the calendar below the title is open: 0 not at all, 1 the month, 2 the year. The strip in the title and the calendar itself both pull it.
@MainActor @Observable final class CalendarPull {
    var level: CGFloat = 0
    @ObservationIgnored var began: (CGPoint) -> Void = { _ in }
    @ObservationIgnored var moved: (CGPoint) -> Void = { _ in }
    @ObservationIgnored var ended: (CGPoint, CGPoint) -> Void = { _, _ in }
    @ObservationIgnored var toggle: () -> Void = {}
}

/// The first page of a part with its days in the line of the title. They stand in the same place on every page and in every language.
struct DayForm<End: View, Content: View>: View {
    let title: String, used: Set<Date>
    @Binding var day: Date
    let end: End, content: Content
    @State private var pull = CalendarPull()

    init(_ title: String, day: Binding<Date>, used: Set<Date>, @ViewBuilder end: () -> End = { EmptyView() }, @ViewBuilder content: () -> Content) {
        self.title = title; _day = day; self.used = used; self.end = end(); self.content = content()
    }
    var body: some View {
        ScrollViewReader { page in
            SettingsForm(title, middle: DayStrip(day: $day, used: used, pull: pull), top: HomeCalendar(used: used, selection: $day, strip: pull)) { end } content: { content }
                // The month opens at the top of the page, which may have been scrolled away.
                .onChange(of: pull.level > 0) { _, isOpen in if isOpen { withAnimation(.fade) { page.scrollTo("page", anchor: .top) } } }
        }
    }
}

extension Color {
    /// The number of the current day in every calendar, whichever day is picked.
    static let today = Color(dark: 0xFFD24D, light: 0xC93400)
}

/// The days beside the title. The picked one is always in the middle, and those beside it fade out. They roll under the finger, and a pull down opens the month.
struct DayStrip: View {
    @Binding var day: Date
    let used: Set<Date>
    let pull: CalendarPull
    /// The day in the middle, counted from today. Between two days while they roll.
    @State private var place: CGFloat = 0
    @State private var isSideways = false
    @State private var start: CGFloat = 0
    @State private var width: CGFloat = 1
    @State private var seen = Seen()
    @Environment(\.layoutDirection) private var direction

    /// Where the days are drawn right now, also in the middle of an animation, so a finger can catch them there.
    final class Seen { var place: CGFloat = 0 }
    /// As large as in the calendar itself.
    private static let cell: CGFloat = 53, height: CGFloat = 60
    static let size = CGSize(width: 188, height: 76)

    private var today: Date { Calendar.current.startOfDay(for: .now) }
    private var side: CGFloat { direction == .rightToLeft ? -1 : 1 }
    private func index(_ d: Date) -> Int { Calendar.current.dateComponents([.day], from: today, to: d).day ?? 0 }
    private var first: Int { min(used.min().map(index) ?? 0, 0) }
    private var last: Int { max(used.max().map(index) ?? 0, 0) }

    var body: some View {
        RollingDays(place: place, width: width, cell: Self.cell, side: side, today: today, used: used, seen: seen)
            .frame(maxWidth: .infinity).frame(height: Self.height)
            .background { RoundedRectangle(cornerRadius: 10).fill(Color.primary.opacity(0.14)).frame(width: Self.cell, height: Self.height) }
            .mask { LinearGradient(stops: [.init(color: .clear, location: 0), .init(color: .black, location: 0.34), .init(color: .black, location: 0.66), .init(color: .clear, location: 1)], startPoint: .leading, endPoint: .trailing) }
            // The handle is below the days. Once the month is open it is at the end of that.
            .overlay(alignment: .bottom) { Capsule().fill(Color.primary.opacity(0.22)).frame(width: 36, height: 5).offset(y: 12).opacity(1 - Double(min(pull.level * 3, 1))) }
            .padding(.bottom, 16)
            .contentShape(.rect)
            .onTapGesture { p in
                let to = Int((place + (p.x - width / 2) * side / Self.cell).rounded())
                if to == index(day) { pull.toggle() } else { roll(to: to) }
            }
            .background {
                CalendarPan { offset, _ in abs(offset.x) > abs(offset.y) || (offset.y > 0 ? pull.level < 2 : pull.level > 0.01) } began: { offset, _ in
                    isSideways = abs(offset.x) > abs(offset.y)
                    if isSideways { start = seen.place; still { place = start } } else { pull.began(offset) }
                } moved: { offset in
                    if isSideways { still { place = soft(start - offset.x * side / Self.cell) } } else { pull.moved(offset) }
                } ended: { offset, speed in
                    if isSideways { roll(to: Int((start - (offset.x + speed.x * 0.22) * side / Self.cell).rounded())) } else { pull.ended(offset, speed) }
                }
            }
            .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width = max($0, 1) }
            .onChange(of: day, initial: true) { old, new in
                let to = CGFloat(index(new))
                if old == new { place = to } else if place != to { withAnimation(.fade) { place = to } }
            }
            .keepsSwipes().haptic(.selection, trigger: Int(place.rounded()))
            .accessibilityElement(children: .ignore).accessibilityLabel("Calendar").accessibilityAddTraits(.isButton)
            .accessibilityValue(Text(verbatim: day.formatted(.inApp.weekday(.wide).day().month(.wide))))
            .accessibilityAdjustableAction { roll(to: index(day) + ($0 == .increment ? 1 : -1)) }
            .accessibilityAction { pull.toggle() }
    }

    private func still(_ change: () -> Void) { var t = Transaction(); t.disablesAnimations = true; withTransaction(t, change) }
    /// Beyond the first and the last day the strip gives way less and less.
    private func soft(_ p: CGFloat) -> CGFloat { p > CGFloat(last) ? CGFloat(last) + (p - CGFloat(last)) * 0.3 : p < CGFloat(first) ? CGFloat(first) + (p - CGFloat(first)) * 0.3 : p }

    private func roll(to wanted: Int) {
        let to = min(max(wanted, first), last)
        withAnimation(.fade, completionCriteria: .logicallyComplete) { place = CGFloat(to) } completion: {
            // The page is only made anew once the days have come to rest, so they never stutter.
            guard place == CGFloat(to), let d = Calendar.current.date(byAdding: .day, value: to, to: today).map(Calendar.current.startOfDay), d != day else { return }
            withAnimation(.quick) { day = d }
        }
    }
}

/// The days that can be seen, drawn for every step of the movement.
private struct RollingDays: View, Animatable {
    var place: CGFloat
    let width: CGFloat, cell: CGFloat, side: CGFloat, today: Date, used: Set<Date>, seen: DayStrip.Seen
    @AppStorage(WeekdayNames.key) private var names = WeekdayNames.letter
    var animatableData: CGFloat { get { place } set { place = newValue } }

    var body: some View {
        let _ = seen.place = place
        let reach = Int((width / 2 / cell).rounded(.up)), middle = Int(place.rounded())
        ZStack {
            ForEach(Array(middle - reach...middle + reach), id: \.self) { i in
                let d = Calendar.current.date(byAdding: .day, value: i, to: today) ?? today
                VStack(spacing: 0) {
                    Text(verbatim: names.name(of: d)).font(.caption.weight(.medium)).foregroundStyle(i == 0 ? AnyShapeStyle(Color.today) : AnyShapeStyle(Color.soft)).frame(height: 22)
                    Text(verbatim: d.formatted(.inApp.day()).filter(\.isNumber)).font(.subheadline.weight(i == 0 || i == middle ? .bold : .medium)).monospacedDigit()
                        .foregroundStyle(i == 0 ? AnyShapeStyle(Color.today) : i == middle || used.contains(d) ? AnyShapeStyle(.primary) : AnyShapeStyle(Color.soft)).frame(height: 38)
                }
                .lineLimit(1).minimumScaleFactor(0.6).frame(width: cell).opacity(i > 0 ? 0.55 : 1)
                .offset(x: (CGFloat(i) - place) * cell)
            }
        }
        .dynamicTypeSize(...DynamicTypeSize.xLarge).frame(width: width, height: 60).clipped()
    }
}
