import SwiftUI

/// Which day Home shows, on one line: the day before, the name of the day, the day after. Pulling it sideways does the same, a tap on the name opens a calendar.
struct DayBar: View {
    @Binding var day: Date
    let used: Set<Date>
    @State private var isPicking = false
    @State private var pull: CGFloat = 0
    @Environment(\.layoutDirection) private var direction

    private var today: Date { Calendar.current.startOfDay(for: .now) }
    private var first: Date { used.min() ?? today }
    private var name: String {
        Calendar.current.isDateInToday(day) ? tr("Today") : Calendar.current.isDateInYesterday(day) ? tr("Yesterday") : day.formatted(.inApp.weekday(.abbreviated).day().month(.abbreviated))
    }

    var body: some View {
        HStack(spacing: 0) {
            arrow("chevron.backward", "Previous day", -1).disabled(day <= first)
            Button { isPicking = true } label: {
                Text(verbatim: name).font(.subheadline.weight(.semibold)).lineLimit(1).minimumScaleFactor(0.8).contentTransition(.numericText())
                    .frame(minWidth: 104).frame(height: 40).contentShape(.rect)
            }
            .accessibilityHint("Pick a day")
            .popover(isPresented: $isPicking) {
                DatePicker("Day", selection: Binding { day } set: { day = Calendar.current.startOfDay(for: $0); isPicking = false }, in: first...Date.now, displayedComponents: .date)
                    .datePickerStyle(.graphical).labelsHidden().frame(width: 320).padding(10).presentationCompactAdaptation(.popover)
            }
            arrow("chevron.forward", "Next day", 1).disabled(day >= today)
        }
        .buttonStyle(.plain).glass(in: .capsule, interactive: true).offset(x: pull)
        .gesture(DragGesture(minimumDistance: 14).onChanged { pull = $0.translation.width / 4 }.onEnded { g in
            withAnimation(.quick) { pull = 0 }
            let way = g.translation.width * (direction == .rightToLeft ? -1 : 1)
            if abs(way) > 40 { go(way > 0 ? -1 : 1) }
        })
        .frame(maxWidth: .infinity).haptic(.selection, trigger: day)
    }

    private func arrow(_ icon: String, _ name: LocalizedStringKey, _ by: Int) -> some View {
        Button { go(by) } label: { Image(systemName: icon).font(.footnote.weight(.bold)).frame(width: 46, height: 40).contentShape(.rect) }.accessibilityLabel(name)
    }
    private func go(_ by: Int) {
        guard let next = Calendar.current.date(byAdding: .day, value: by, to: day).map(Calendar.current.startOfDay), first...today ~= next else { return }
        withAnimation(.quick) { day = next }
    }
}

/// The person's picture in the corner of Home. It opens the settings.
struct OwnFace: View {
    private let photo = OwnPhoto.shared
    var body: some View {
        Group {
            if let image = photo.image { Image(uiImage: image).resizable().scaledToFill() }
            else { Image(systemName: "gearshape.fill").font(.system(size: 17)).foregroundStyle(.secondary).frame(maxWidth: .infinity, maxHeight: .infinity).background(Color.homeCard) }
        }
        .frame(width: 42, height: 42).clipShape(.circle).contentShape(.circle)
    }
}
