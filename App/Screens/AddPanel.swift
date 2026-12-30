import SwiftUI
import Vault

/// Something that can be started or entered from the panel below the page.
enum QuickAdd: String, CaseIterable, Identifiable {
    case workout, water, coffee, journal, coach, tea, text, hrv, alarm, weight, cycle
    var id: Self { self }
    var name: String {
        switch self {
        case .workout: tr("Workout"); case .water: tr("Water"); case .coffee: tr("Coffee"); case .journal: tr("Journal"); case .coach: tr("Coach"); case .tea: tr("Tea"); case .text: tr("Text")
        case .hrv: tr("Measure HRV"); case .alarm: tr("Alarm"); case .weight: tr("Weight"); case .cycle: tr("Cycle")
        }
    }
    var icon: String {
        switch self {
        case .workout: "figure.run"; case .water: "drop.fill"; case .coffee: "cup.and.saucer.fill"; case .journal: "book.closed.fill"; case .coach: "sparkles"; case .tea: "mug.fill"; case .text: "text.cursor"
        case .hrv: "waveform.path.ecg"; case .alarm: "alarm.fill"; case .weight: "scalemass.fill"; case .cycle: "circle.dotted.circle"
        }
    }
    var tone: Tone {
        switch self { case .workout, .hrv: .health; case .water: .strain; case .coffee, .tea, .alarm: .stress; case .journal: .sleep; case .weight: .steps; case .cycle, .coach: .heart; case .text: .plain }
    }
    /// What a tap enters right away. The others open a page.
    var drink: (what: Entry.Content, amount: String)? {
        switch self { case .water: (.water(ml: 250), "250 ml"); case .coffee: (.caffeine(mg: 95), "95 mg"); case .tea: (.caffeine(mg: 45), "45 mg"); default: nil }
    }
}

/// What the person has put into the panel, in their order.
struct QuickAdds: RawRepresentable, Equatable {
    static let key = "quickAdds", most = 8
    /// What it began with up to version 0.22.
    static let before = "workout,water,coffee,journal,coach"
    var rawValue = "workout,journal,weight,alarm"
    var all: [QuickAdd] {
        get { rawValue.split(separator: ",").compactMap { QuickAdd(rawValue: String($0)) } }
        set { rawValue = newValue.map(\.rawValue).joined(separator: ",") }
    }
}

/// Everything that can be started or entered. It lies in the frame below the page and is uncovered when the page is pulled up, the way the sidebar is when it is pulled aside.
struct AddPanel: View {
    /// - Parameter isTight: in the floating bar it stands right on the parts, so there is nothing to spare below it.
    static func height(_ count: Int, isTight: Bool) -> CGFloat { (count > 5 ? 278 : 176) - (isTight ? 16 : 0) }
    var isTight = false
    let close: () -> Void
    @Environment(Model.self) private var model
    @AppStorage(QuickAdds.key) private var picked = QuickAdds()
    @State private var page: QuickAdd?
    @State private var isEditing = false
    @State private var count = 0
    @State private var last: Logged?

    var body: some View {
        // Five still fit beside each other.
        let all = picked.all, wide = all.count == 5 ? 5 : 4
        VStack(spacing: 14) {
            VStack(spacing: 16) {
                ForEach(Array(stride(from: 0, to: all.count, by: wide)), id: \.self) { from in
                    HStack(alignment: .top, spacing: 6) { ForEach(Array(all[from..<min(from + wide, all.count)])) { one in button(one) } }
                }
            }
            HStack(spacing: 18) {
                LogLine(last: $last)
                Button { isEditing = true } label: { Text("Edit").font(.subheadline.weight(.medium)).foregroundStyle(Color.soft).frame(minWidth: 44, minHeight: 34).contentShape(.rect) }.buttonStyle(SureTap())
            }
            .padding(.horizontal, 8)
        }
        .padding(.horizontal, 16).padding(.top, 20).frame(height: Self.height(all.count, isTight: isTight), alignment: .top).dynamicTypeSize(...DynamicTypeSize.xLarge)
        .haptic(.success, trigger: count)
        .sheet(isPresented: $isEditing) { AddEditor().environment(model) }
        .sheet(item: $page) { p in
            Group {
                switch p {
                case .workout: StartWorkoutPage()
                case .text: TypedLog()
                case .journal: closable { JournalPage() }
                case .coach: closable { CoachPage() }
                case .hrv: closable { VariabilityPage() }
                case .alarm: closable { AlarmPage() }
                case .weight: closable { WeightPage() }
                case .cycle: closable { CyclePage() }
                default: EmptyView()
                }
            }
            .environment(model)
        }
    }

    private func button(_ one: QuickAdd) -> some View {
        let session = one == .workout ? model.training.session : nil
        return AddItem(icon: session.map { Sports.icon($0.sport) } ?? one.icon, name: session == nil ? one.name : tr("Back to the workout"), tone: one.tone, answers: one.drink != nil) {
            if let drink = one.drink {
                let entry = Entry(drink.what, at: Int(Date.now.timeIntervalSince1970))
                count += 1; withAnimation(.quick) { last = Logged(id: entry.id, amount: drink.amount) }
                Task { await model.put([entry]) }
            } else { close(); if session == nil { page = one } else { model.training.isPresented = true } }
        }
    }

    private func closable(@ViewBuilder _ content: () -> some View) -> some View { NavigationStack { content().toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { page = nil } } } } }
}

/// A large round icon with its name.
private struct AddItem: View {
    let icon: String, name: String, tone: Tone
    /// Enters something right away and says so with a tick. The others open a page.
    var answers = false
    var badge: String?
    let act: () -> Void
    @Environment(\.tones) private var tones
    @State private var isTicked = false
    @State private var taps = 0

    var body: some View {
        let color = tones(tone)
        Button { act(); if answers { taps += 1; withAnimation(.quick) { isTicked = true } } } label: {
            VStack(spacing: 7) {
                Image(systemName: isTicked ? "checkmark" : icon).font(.system(size: 22, weight: isTicked ? .bold : .medium)).contentTransition(.symbolEffect(.replace))
                    .foregroundStyle(isTicked ? Color(.systemBackground) : color).frame(width: 60, height: 60)
                    .background { Circle().fill(isTicked ? color : Color.primary.opacity(0.07)) }
                    .overlay(alignment: .topTrailing) { if let badge { Image(systemName: badge).font(.caption2.weight(.heavy)).foregroundStyle(Color(.systemBackground)).frame(width: 22, height: 22).background(Color.primary, in: .circle).offset(x: 3, y: -3) } }
                Text(verbatim: name).font(.footnote.weight(.medium)).lineLimit(1).minimumScaleFactor(0.65)
            }
            .frame(maxWidth: .infinity).contentShape(.rect)
        }
        .buttonStyle(CardPress())
        .accessibilityElement(children: .ignore).accessibilityLabel(Text(verbatim: name)).accessibilityAddTraits(.isButton)
        .task(id: taps) { guard taps > 0 else { return }; try? await Task.sleep(for: .seconds(0.9)); if !Task.isCancelled { withAnimation(.quick) { isTicked = false } } }
    }
}

/// What stands in the panel: above what is in it, below what could be. A tap moves one to the other side.
private struct AddEditor: View {
    @AppStorage(QuickAdds.key) private var picked = QuickAdds()
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        let all = picked.all, open = QuickAdd.allCases.filter { !all.contains($0) }
        NavigationStack {
            SettingsForm(Text("Swipe-up menu")) {
                SettingsSection { grid(all, badge: "minus") { one in if all.count > 1 { picked.all.removeAll { $0 == one } } } } footer: { Text("Swipe up on the bar at the bottom to open it. It holds up to eight.") }
                if !open.isEmpty { SettingsSection("More") { grid(open, badge: "plus") { one in if all.count < QuickAdds.most { picked.all.append(one) } }.opacity(all.count < QuickAdds.most ? 1 : 0.45) } }
            }
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Reset") { withAnimation(.move) { picked = QuickAdds() } }.disabled(picked == QuickAdds()) }
                ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } }
            }
        }
        .haptic(.selection, trigger: picked.rawValue)
    }
    private func grid(_ all: [QuickAdd], badge: String, _ act: @escaping (QuickAdd) -> Void) -> some View {
        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 6), count: 4), spacing: 16) { ForEach(all) { one in AddItem(icon: one.icon, name: one.name, tone: one.tone, badge: badge) { withAnimation(.move) { act(one) } } } }.padding(.vertical, 6)
    }
}
