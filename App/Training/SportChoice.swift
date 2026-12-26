import SwiftUI

extension Sports {
    /// Alike sports together, so that nobody has to read through all of them.
    static let groups: [(name: LocalizedStringKey, ids: [String])] = {
        let named: [(LocalizedStringKey, [String])] = [
            ("On the move", ["running", "walking", "hiking", "cycling", "trailRunning", "mountainBiking", "indoorCycling", "treadmill", "trackAndField", "handCycling", "climbing", "riding"]),
            ("Strength and cardio", ["strength", "hiit", "functional", "core", "crossTraining", "rowing", "elliptical", "stairStepper", "stairs", "stepTraining", "jumpRope"]),
            ("Calm and mobile", ["yoga", "pilates", "stretching", "mobility", "taiChi", "barre", "gymnastics", "dancing", "ballet", "couplesDance"]),
            ("Ball and racket", ["football", "basketball", "tennis", "volleyball", "handball", "badminton", "tableTennis", "padel", "squash", "pickleball", "americanFootball", "australianFootball", "rugby", "baseball", "softball", "cricket", "hockey", "lacrosse", "golf"]),
            ("In the water", ["swimming", "openWater", "aquaFitness", "waterPolo", "surfing", "paddling", "kayaking", "sailing"]),
            ("Winter", ["skiing", "snowboarding", "crossCountry", "skating", "iceHockey", "curling"]),
            ("Martial arts", ["boxing", "kickboxing", "martialArts", "wrestling", "fencing"]),
        ]
        let known = Set(named.flatMap(\.1))
        return named + [("More", all.map(\.id).filter { !known.contains($0) })]
    }()
}

extension Model {
    /// The sports used last, then the common ones.
    func usualSports(_ count: Int) -> [String] {
        let used = entries.compactMap { e in if case .workout(let s) = e.content, Sports.isKnown(s.sport) { s.sport } else { nil } }
        return (used + ["running", "strength", "cycling", "walking", "hiit", "yoga", "swimming", "hiking"]).reduce(into: [String]()) { if !$0.contains($1), $0.count < count { $0.append($1) } }
    }
}

/// A sport as a tile. The picked one is filled.
struct SportTile: View {
    let icon: String, name: String, isPicked: Bool
    let act: () -> Void
    var body: some View {
        Button(action: act) {
            VStack(spacing: 7) {
                Image(systemName: icon).font(.system(size: 21, weight: .medium)).frame(height: 26).accessibilityHidden(true)
                Text(verbatim: name).font(.caption.weight(.medium)).lineLimit(1).allowsTightening(true).minimumScaleFactor(0.62)
            }
            .foregroundStyle(isPicked ? AnyShapeStyle(Color(.systemBackground)) : AnyShapeStyle(.primary))
            .padding(.horizontal, 3).frame(maxWidth: .infinity).frame(height: 78)
            .background(isPicked ? AnyShapeStyle(Color.primary) : AnyShapeStyle(Color.homeCard), in: .rect(cornerRadius: 20)).contentShape(.rect(cornerRadius: 20))
        }
        .buttonStyle(CardPress()).accessibilityAddTraits(isPicked ? .isSelected : [])
    }
}

/// The grid all sports stand in.
struct SportGrid<Tiles: View>: View {
    @ViewBuilder let tiles: Tiles
    var body: some View { LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 8), count: 4), spacing: 8) { tiles }.dynamicTypeSize(...DynamicTypeSize.xxLarge) }
}

/// All sports in groups, and a search over all of them.
struct SportChoice: View {
    @Binding var sport: String
    @Environment(\.dismiss) private var dismiss
    @State private var search = ""

    var body: some View {
        let words = search.trimmingCharacters(in: .whitespaces)
        SettingsForm(Text("Sport"), mood: .sea) {
            if words.isEmpty { ForEach(Sports.groups.indices, id: \.self) { i in Part(Sports.groups[i].name) { grid(Sports.groups[i].ids) } } }
            else { grid(Sports.all.map(\.id).filter { Sports.name($0).localizedCaseInsensitiveContains(words) }) }
        }
        .searchable(text: $search, placement: .navigationBarDrawer(displayMode: .always))
    }
    private func grid(_ ids: [String]) -> some View {
        SportGrid { ForEach(ids, id: \.self) { id in SportTile(icon: Sports.icon(id), name: Sports.name(id), isPicked: sport == id) { sport = id; dismiss() } } }
    }
}
