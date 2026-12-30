import SwiftUI

/// How far the calendar below the title is open: 0 not at all, 1 the month, 2 the year. The strip in the title and the calendar itself both pull it.
@MainActor @Observable final class CalendarPull {
    var level: CGFloat = 0
    @ObservationIgnored var began: (CGPoint) -> Void = { _ in }
    @ObservationIgnored var moved: (CGPoint) -> Void = { _ in }
    @ObservationIgnored var ended: (CGPoint, CGPoint) -> Void = { _, _ in }
    @ObservationIgnored var toggle: () -> Void = {}
}

/// The first page of a part with its days in the line of the title. The title lies over them, and as many days are hidden as its words need.
struct DayForm<End: View, Content: View>: View {
    let title: String, used: Set<Date>
    @Binding var day: Date
    let end: End, content: Content
    @State private var pull = CalendarPull()
    /// The day whose month the title names.
    @State private var shown = Date.now

    init(_ title: String, day: Binding<Date>, used: Set<Date>, @ViewBuilder end: () -> End = { EmptyView() }, @ViewBuilder content: () -> Content) {
        self.title = title; _day = day; self.used = used; self.end = end(); self.content = content()
    }
    var body: some View {
        ScrollViewReader { page in
            SettingsForm(line: DayLine(title: title, small: shown.formatted(.inApp.month(.wide).year()), day: $day, used: used, pull: pull, end: end),
                         top: HomeCalendar(used: used, selection: $day, named: $shown, strip: pull).padding(.bottom, 14 * min(pull.level, 1))) { content }
                .onChange(of: HomeEditing.shared.isOn) { if HomeEditing.shared.isOn, pull.level > 0 { withAnimation(.fade) { pull.level = 0 } } }
                // The month opens at the top of the page, which may have been scrolled away.
                .onChange(of: pull.level > 0) { _, isOpen in if isOpen { withAnimation(.fade) { page.scrollTo("page", anchor: .top) } } }
        }
    }
}

/// The title and the days behind it. While the cards are arranged, what that needs takes the place of the days.
private struct DayLine<End: View>: View {
    let title: String, small: String
    @Binding var day: Date
    let used: Set<Date>, pull: CalendarPull, end: End
    /// How wide the words really are, which is what the days make room for.
    @State private var words: CGFloat = 120
    @State private var tail: CGFloat = 0
    private let editing = HomeEditing.shared
    @Environment(\.isInFront) private var isInFront

    var body: some View {
        let isOn = editing.isOn && isInFront
        ZStack(alignment: .leading) {
            if !isOn {
                DayStrip(day: $day, used: used, pull: pull, hidden: words, tail: tail).transition(.opacity)
                HStack(spacing: 0) { Spacer(minLength: 0); end.onGeometryChange(for: CGFloat.self) { $0.size.width } action: { tail = $0 } }.frame(height: DayStrip.height).frame(height: DayStrip.whole, alignment: .top)
            }
            HeaderWords(small: small, large: title).onGeometryChange(for: CGFloat.self) { $0.size.width } action: { words = $0 }
                .frame(maxWidth: DayStrip.most, alignment: .leading).fixedSize(horizontal: false, vertical: true)
                .frame(height: DayStrip.height).frame(height: DayStrip.whole, alignment: .top).allowsHitTesting(false).accessibilityAddTraits(.isHeader)
            if isOn { HStack(spacing: 0) { Spacer(minLength: 0); EditingButtons() }.frame(height: DayStrip.height).frame(height: DayStrip.whole, alignment: .top).transition(.opacity) }
        }
        .padding(.leading, 20).padding(.trailing, 14).padding(.top, 2)
    }
}

/// What the title line holds while the cards are arranged.
struct EditingButtons: View {
    var body: some View {
        HStack(spacing: 8) {
            Button { HomeEditing.shared.isAdding = true } label: { Image(systemName: "plus").font(.body.weight(.semibold)).frame(width: 38, height: 34).contentShape(.capsule) }.buttonStyle(.plain).cardSurface(in: .capsule).accessibilityLabel("Add cards")
            Button { HomeEditing.shared.end() } label: { Text("Done").font(.subheadline.weight(.semibold)).lineLimit(1).padding(.horizontal, 16).frame(height: 34).contentShape(.capsule) }.buttonStyle(.plain).cardSurface(in: .capsule)
        }
    }
}

extension Color {
    /// The number of the current day in every calendar, whichever day is picked.
    static let today = Color(dark: 0xFFD24D, light: 0xC93400)
}

/// The days behind the title. The picked one always stands in the same place, far enough from the title for the longest word of any language. They roll under the finger, and a pull down opens the month.
struct DayStrip: View {
    @Binding var day: Date
    let used: Set<Date>
    let pull: CalendarPull
    /// How much the title covers at the front, and what stands at the end of the line.
    let hidden: CGFloat, tail: CGFloat
    /// The day in the middle, counted from today. Between two days while they roll.
    @State private var place: CGFloat = 0
    @State private var isSideways = false
    @State private var start: CGFloat = 0
    @State private var width: CGFloat = 1
    @State private var seen = Seen()
    @Environment(\.layoutDirection) private var direction

    /// Where the days are drawn right now, also in the middle of an animation, so a finger can catch them there.
    final class Seen { var place: CGFloat = 0 }
    static let cell: CGFloat = 46, height: CGFloat = 60, whole: CGFloat = 78
    /// The widest a title gets before it becomes smaller.
    static let most: CGFloat = 172
    /// Where the picked day stands: with two days after it and room for the flame, or a little more to the front on a narrow screen.
    private var spot: CGFloat { max(width - 64 - Self.cell * 1.5, Self.most + Self.cell * 0.5 + 14) }

    private var today: Date { Calendar.current.startOfDay(for: .now) }
    private var side: CGFloat { direction == .rightToLeft ? -1 : 1 }
    private func index(_ d: Date) -> Int { Calendar.current.dateComponents([.day], from: today, to: d).day ?? 0 }
    private var first: Int { min(used.min().map(index) ?? 0, 0) }
    private var last: Int { max(used.max().map(index) ?? 0, 0) }

    var body: some View {
        RollingDays(place: place, spot: spot, width: width, cell: Self.cell, side: side, today: today, used: used, seen: seen)
            .frame(maxWidth: .infinity).frame(height: Self.height)
            .background { RoundedRectangle(cornerRadius: 10).fill(Color.primary.opacity(0.14)).frame(width: Self.cell, height: Self.height).position(x: x(spot), y: Self.height / 2) }
            // The words of the title cut the days off, with a soft edge.
            .mask {
                HStack(spacing: 0) {
                    Color.clear.frame(width: min(hidden, Self.most) + 4)
                    LinearGradient(colors: [.clear, .black], startPoint: .leading, endPoint: .trailing).frame(width: 26)
                    Color.black
                    LinearGradient(colors: [.black, .clear], startPoint: .leading, endPoint: .trailing).frame(width: 18)
                    Color.clear.frame(width: tail > 0 ? max(tail - 4, 0) : 0)
                }
            }
            .opacity(1 - Double(min(pull.level * 2.5, 1)))
            // The handle is below the days. Once the month is open it is at the end of that.
            .overlay { Capsule().fill(Color.primary.opacity(0.22)).frame(width: 36, height: 5).position(x: x(spot), y: Self.height + 9).opacity(1 - Double(min(pull.level * 3, 1))) }
            .padding(.bottom, Self.whole - Self.height)
            .contentShape(.rect)
            .onTapGesture { p in
                guard isAcross(p) else { return }
                let to = Int((place + (p.x - x(spot)) * side / Self.cell).rounded())
                if to == index(day) { pull.toggle() } else { roll(to: to) }
            }
            .background {
                CalendarPan { offset, _ in abs(offset.x) > abs(offset.y) ? pull.level < 0.5 : (offset.y > 0 ? pull.level < 2 : pull.level > 0.01) } began: { offset, _ in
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

    /// Counted from the front of the line, which is at the right in Arabic.
    private func x(_ front: CGFloat) -> CGFloat { side > 0 ? front : width - front }
    /// Only days that can be seen take a tap.
    private func isAcross(_ p: CGPoint) -> Bool { let front = side > 0 ? p.x : width - p.x; return front > min(hidden, Self.most) + 8 && front < width - tail && pull.level < 0.5 }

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
    let spot: CGFloat, width: CGFloat, cell: CGFloat, side: CGFloat, today: Date, used: Set<Date>, seen: DayStrip.Seen
    @AppStorage(WeekdayNames.key) private var names = WeekdayNames.letter
    var animatableData: CGFloat { get { place } set { place = newValue } }

    var body: some View {
        let _ = seen.place = place
        let before = Int((spot / cell).rounded(.up)), after = Int(((width - spot) / cell).rounded(.up)), middle = Int(place.rounded())
        ZStack {
            ForEach(Array(middle - before...middle + after), id: \.self) { i in
                let d = Calendar.current.date(byAdding: .day, value: i, to: today) ?? today
                VStack(spacing: 0) {
                    Text(verbatim: names.name(of: d)).font(.caption.weight(.medium)).foregroundStyle(i == 0 ? AnyShapeStyle(Color.today) : AnyShapeStyle(Color.soft)).frame(height: 22)
                    Text(verbatim: d.formatted(.inApp.day()).filter(\.isNumber)).font(.subheadline.weight(i == 0 || i == middle ? .bold : .medium)).monospacedDigit()
                        .foregroundStyle(i == 0 ? AnyShapeStyle(Color.today) : i == middle || used.contains(d) ? AnyShapeStyle(.primary) : AnyShapeStyle(Color.soft)).frame(height: 38)
                }
                .lineLimit(1).minimumScaleFactor(0.6).frame(width: cell).opacity(i > 0 ? 0.55 : 1)
                .offset(x: (spot - width / 2 + (CGFloat(i) - place) * cell) * side)
            }
        }
        .dynamicTypeSize(...DynamicTypeSize.xLarge).frame(width: width, height: 60).clipped()
    }
}
