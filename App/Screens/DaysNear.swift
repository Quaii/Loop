import Engine
import SwiftUI
import Vault

/// How far a page that nobody sees yet has been built.
@MainActor @Observable final class DayStage {
    /// How many of its cards are there.
    var cards = 0
    /// How many there will be. The page itself knows best and says so whenever it is drawn.
    @ObservationIgnored var total = Int.max
    static let all = 1_000
}

/// The day on Home, with the days beside it already built out of sight. Going to another day then only fades from one finished page to the next.
/// They are built after the fade, one card for each frame, so that this isn't felt either.
struct DaysNear: View {
    let day: Date
    @Environment(Model.self) private var model
    @State private var near: [Date] = []
    @State private var stages = Stages()
    private let editing = HomeEditing.shared

    @MainActor private final class Stages {
        private var all: [Date: DayStage] = [:]
        subscript(_ d: Date) -> DayStage { if let s = all[d] { return s }; let s = DayStage(); all[d] = s; return s }
        func keep(_ days: [Date]) { all = all.filter { days.contains($0.key) } }
    }

    var body: some View {
        // While cards are moved around only the page itself is there.
        let days = editing.isHome ? [day] : near.contains(day) ? near : near + [day]
        OnTop(day: day) {
            ForEach(days, id: \.self) { d in
                let isShown = d == day
                DayPage(day: d, record: model.days[d] ?? .empty(Model.key(d)), isEmpty: model.days[d] == nil, isShown: isShown, stage: stages[d])
                    .opacity(isShown ? 1 : 0).zIndex(isShown ? 1 : 0).allowsHitTesting(isShown).accessibilityHidden(!isShown).layoutValue(key: OnTop.Day.self, value: d).environment(\.ground, isShown ? .open : .hidden)
            }
        }
        .task(id: Turn(day: day, isEditing: editing.isHome)) { await prepare() }
    }
    private struct Turn: Equatable { let day: Date, isEditing: Bool }

    private func prepare() async {
        stages[day].cards = DayStage.all
        guard !editing.isHome else { near = []; stages.keep([day]); return }
        // Not before the fade is over.
        try? await Task.sleep(for: .milliseconds(300))
        guard !Task.isCancelled else { return }
        let calendar = Calendar.current, today = calendar.startOfDay(for: .now), first = model.days.keys.min() ?? today
        let beside = [-1, 1, -2, 2].compactMap { calendar.date(byAdding: .day, value: $0, to: day) }.filter { $0 >= first && $0 <= today }
        let wanted = beside + [day]
        near = near.filter(wanted.contains) + (near.contains(day) ? [] : [day])
        stages.keep(wanted)
        for d in beside {
            let stage = stages[d]
            if !near.contains(d) { near.append(d) }
            while stage.cards < DayStage.all {
                try? await Task.sleep(for: .milliseconds(16))
                guard !Task.isCancelled else { return }
                stage.cards = stage.cards >= stage.total ? DayStage.all : stage.cards + 1
            }
        }
    }
}

/// Pages on top of each other. Only the one that is seen says how high all of it is.
private struct OnTop: Layout {
    let day: Date
    struct Day: LayoutValueKey { static let defaultValue = Date.distantPast }

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let seen = subviews.first { $0[Day.self] == day } ?? subviews.last
        return seen?.sizeThatFits(.init(width: proposal.width, height: nil)) ?? .zero
    }
    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        for s in subviews { s.place(at: bounds.origin, proposal: .init(width: bounds.width, height: nil)) }
    }
}
