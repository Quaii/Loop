import SwiftUI

/// The first page of a part: its name with the month below it, and the whole week under that. A pull on the week opens the month and the year.
struct DayForm<End: View, Content: View>: View {
    let title: String, used: Set<Date>
    @Binding var day: Date
    let end: End, content: Content
    /// The day whose month the title names.
    @State private var shown = Date.now

    init(_ title: String, day: Binding<Date>, used: Set<Date>, @ViewBuilder end: () -> End = { EmptyView() }, @ViewBuilder content: () -> Content) {
        self.title = title; _day = day; self.used = used; self.end = end(); self.content = content()
    }
    var body: some View {
        SettingsForm(title, small: shown.formatted(.inApp.month(.wide).year())) { end } content: {
            HomeCalendar(used: used, selection: $day, named: $shown).padding(.bottom, -18)
            content
        }
    }
}

extension Color {
    /// The number of the current day in every calendar, whichever day is picked.
    static let today = Color(dark: 0xFFD24D, light: 0xC93400)
}
