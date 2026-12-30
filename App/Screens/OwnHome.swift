import Engine
import SwiftUI

/// What the person wants on Home, and what it looks like.
enum HomeCard: String, CaseIterable, Identifiable {
    case sleep, plan, coach, log, variability, resting, breathing, warmth, oxygen, regularity, missing, heart, battery, stress, steps, energy, zones, pace, timeline, week, workouts, tonight
    /// One value of the day each. They start out half as wide as the page.
    static let values: Set<HomeCard> = [.variability, .resting, .breathing, .warmth, .oxygen, .regularity, .missing, .stress, .steps, .energy, .zones]
    var id: Self { self }

    var name: LocalizedStringKey {
        switch self {
        case .sleep: "Sleep"; case .variability: "HRV"; case .resting: "Resting pulse"; case .breathing: "Breathing rate"; case .warmth: "Skin temperature"; case .oxygen: "Blood oxygen"
        case .regularity: "Regularity"; case .missing: "Missing sleep"; case .heart: "Heart rate"; case .stress: "Stress"; case .steps: "Steps"; case .energy: "Energy"
        case .plan: "Strain goal"; case .coach: "A line from the coach"; case .log: "Quick log"; case .battery: "Energy left"; case .pace: "Steps compared to usual"; case .timeline: "The day so far"
        case .zones: "Heart rate zones"; case .week: "Recovery this week"; case .workouts: "Workouts"; case .tonight: "Tonight"
        }
    }
    var icon: String {
        switch self {
        case .sleep: "moon.fill"; case .variability: "waveform.path.ecg"; case .resting: "heart.fill"; case .breathing: "lungs.fill"; case .warmth: "thermometer.medium"; case .oxygen: "drop.fill"
        case .regularity: "clock.fill"; case .missing: "zzz"; case .heart: "heart.fill"; case .stress: "bolt.fill"; case .steps: "figure.walk"; case .energy: "flame.fill"
        case .plan: "target"; case .coach: "sparkles"; case .log: "square.and.pencil"; case .battery: "battery.75percent"; case .pace: "figure.walk"; case .timeline: "list.bullet"
        case .zones: "chart.bar.fill"; case .week: "calendar"; case .workouts: "figure.run"; case .tonight: "bed.double.fill"
        }
    }
    /// What a card can be made to. Where more room would show nothing more, there is no larger one.
    var sizes: [CardSize] { switch self { case .coach: [.medium]; case .plan, .log, .workouts, .tonight: [.small, .medium]; case .timeline: [.small, .medium, .large]; default: CardSize.allCases } }
    var usualSize: CardSize { Self.values.contains(self) ? .small : .medium }
    var vital: Vital? { switch self { case .variability: .variability; case .resting: .resting; case .breathing: .breathing; case .warmth: .warmth; case .oxygen: .oxygen; default: nil } }
}

/// As on the Home Screen: half as wide as the page, or as wide as the page and low, usual or tall.
enum CardSize: String, CaseIterable {
    case small, low, medium, large
    var name: LocalizedStringKey { switch self { case .small: "Small"; case .low: "Flat"; case .medium: "Medium"; case .large: "Large" } }
    /// The height for a chart that runs to the edges of its card.
    func chart(_ medium: CGFloat) -> CGFloat { switch self { case .small: 46; case .low: 40; case .medium: medium; case .large: 170 } }
}

/// The sizes that aren't the usual ones, as they are saved: "sleep:small,heart:large".
struct CardSizes: RawRepresentable, Equatable {
    static let key = "cardSizes"
    var rawValue = ""
    subscript(card: some BoardCard) -> CardSize {
        get {
            let own = rawValue.split(separator: ",").first { $0.hasPrefix(card.rawValue + ":") }.flatMap { CardSize(rawValue: String($0.dropFirst(card.rawValue.count + 1))) }
            return own.flatMap { card.sizes.contains($0) ? $0 : nil } ?? card.usualSize
        }
        set {
            var all = rawValue.split(separator: ",").map(String.init).filter { !$0.hasPrefix(card.rawValue + ":") }
            if newValue != card.usualSize { all.append("\(card.rawValue):\(newValue.rawValue)") }
            rawValue = all.joined(separator: ",")
        }
    }
}

/// The hidden cards as they are saved: their names, with commas between.
struct HiddenCards: RawRepresentable {
    static let key = "hiddenCards"
    var rawValue = ""
    func contains(_ card: some BoardCard) -> Bool { rawValue.split(separator: ",").contains { $0 == card.rawValue } }
    mutating func set(_ card: some BoardCard, hidden: Bool) {
        var all = rawValue.split(separator: ",").map(String.init).filter { $0 != card.rawValue }
        if hidden { all.append(card.rawValue) }
        rawValue = all.joined(separator: ",")
    }
}

extension HiddenCards: Equatable {
    /// What Home starts with: the night, the day and what comes next. Everything else waits under "Add cards".
    static let start: Set<HomeCard> = Focus.always.union([.steps, .stress, .workouts, .tonight])
    static let standard = HiddenCards(rawValue: HomeCard.allCases.filter { !start.contains($0) }.map(\.rawValue).joined(separator: ","))
    private static let known = "knownCards"

    /// Before anything is drawn. Whoever has used the app already keeps their Home and their menu as they are, and a card that comes with a later version waits until it is added.
    static func begin(_ store: UserDefaults = .standard) {
        let all = HomeCard.allCases.map(\.rawValue)
        if let seen = store.string(forKey: known).map({ Set($0.split(separator: ",").map(String.init)) }) {
            let new = HomeCard.allCases.filter { !seen.contains($0.rawValue) }
            if new.isEmpty { return }
            var hidden = HiddenCards(rawValue: store.string(forKey: key) ?? "")
            for card in new { hidden.set(card, hidden: true) }
            store.set(hidden.rawValue, forKey: key)
        } else if store.bool(forKey: "introduced") {
            if store.string(forKey: QuickAdds.key) == nil { store.set(QuickAdds.before, forKey: QuickAdds.key) }
        } else { store.set(standard.rawValue, forKey: key) }
        store.set(all.joined(separator: ","), forKey: known)
    }
}

/// The order of the cards as it is saved. Cards that came with a later version stand where they usually do.
struct CardOrder: RawRepresentable {
    static let key = "cardOrder"
    var rawValue = ""
    init(rawValue: String = "") { self.rawValue = rawValue }
    init<C: BoardCard>(_ cards: [C]) { rawValue = cards.map(\.rawValue).joined(separator: ",") }

    func all<C: BoardCard>(_: C.Type) -> [C] {
        let usual = C.allCases
        var out = rawValue.split(separator: ",").compactMap { C(rawValue: String($0)) }
        for (i, card) in usual.enumerated() where !out.contains(card) {
            let before = usual[..<i].last { out.contains($0) }.flatMap(out.firstIndex)
            out.insert(card, at: before.map { $0 + 1 } ?? 0)
        }
        return out
    }
    /// Takes the place of another card, which makes room towards where this one came from.
    mutating func put<C: BoardCard>(_ card: C, at other: C) {
        var a = all(C.self)
        guard let from = a.firstIndex(of: card), let to = a.firstIndex(of: other), from != to else { return }
        a.move(fromOffsets: [from], toOffset: to > from ? to + 1 : to)
        self = CardOrder(a)
    }
    mutating func append<C: BoardCard>(_ card: C) { self = CardOrder(all(C.self).filter { $0 != card } + [card]) }
}

/// What lies behind Home: a landscape in the color of the recovery, always the same one, or nothing.
enum HomeScene: RawRepresentable, Hashable {
    case recovery, weather, always(Mood), plain
    static let key = "homeScene"
    static let choices: [HomeScene] = [.recovery, .weather, .always(.sage), .always(.sand), .always(.dusk), .always(.sea), .always(.grey), .plain]

    init?(rawValue: String) {
        switch rawValue { case "recovery": self = .recovery; case "weather": self = .weather; case "plain": self = .plain; default: guard let mood = Mood(rawValue: rawValue) else { return nil }; self = .always(mood) }
    }
    /// - Parameter own: what the page takes while the background follows the scores.
    func mood(_ own: Mood) -> Mood? { switch self { case .plain: nil; case .always(let mood): mood; case .recovery, .weather: own } }
    var rawValue: String { switch self { case .recovery: "recovery"; case .weather: "weather"; case .plain: "plain"; case .always(let mood): mood.rawValue } }
}

/// What lies behind the pages.
struct ScenePicker: View {
    @State private var isPicking = false
    private let weather = Weather.shared
    @AppStorage(HomeScene.key) private var scene = HomeScene.recovery

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 10), count: 4), spacing: 10) {
                ForEach(HomeScene.choices, id: \.self) { choice in
                    Button { withAnimation(.fade) { scene = choice }; if choice == .weather, weather.city == nil { isPicking = true } } label: { picture(choice) }.buttonStyle(CardPress())
                        .accessibilityLabel(name(choice)).accessibilityAddTraits(scene == choice ? .isSelected : [])
                }
            }
            HStack {
                Text(name(scene)).foregroundStyle(Color.soft)
                Spacer(minLength: 8)
                if scene == .weather { Button { isPicking = true } label: { Text(verbatim: weather.city?.name ?? tr("Pick your city")).fontWeight(.medium).lineLimit(1) }.buttonStyle(.plain) }
            }
            .sheet(isPresented: $isPicking) { CityPage() }
        }
        .padding(.vertical, 6).haptic(.selection, trigger: scene)
    }

    /// The scenes as they are behind the pages, only small. The one for the recovery goes through its three colors.
    private func picture(_ choice: HomeScene) -> some View {
        Color.homePage.aspectRatio(0.6, contentMode: .fit)
            .overlay {
                switch choice {
                case .recovery:
                    small(Mood.sage.colors)
                    small(Mood.sand.colors).mask { LinearGradient(stops: [.init(color: .clear, location: 0.22), .init(color: .black, location: 0.44)], startPoint: .leading, endPoint: .trailing) }
                    small(Mood.clay.colors).mask { LinearGradient(stops: [.init(color: .clear, location: 0.56), .init(color: .black, location: 0.78)], startPoint: .leading, endPoint: .trailing) }
                case .always(let mood): small(mood.colors)
                case .weather: small(SkyView.colors(Landscape.sky), sky: Landscape.sky)
                case .plain: EmptyView()
                }
            }
            .clipShape(.rect(cornerRadius: 16))
            .overlay { RoundedRectangle(cornerRadius: 16).strokeBorder(scene == choice ? Color.primary : Color.primary.opacity(0.12), lineWidth: scene == choice ? 2.5 : 1) }
            .contentShape(.rect(cornerRadius: 16))
    }
    /// Laid out as wide as an iPhone and then made small, so that everything in it keeps its place and its softness.
    private func small(_ colors: (high: Color, low: Color, hill: Color), sky: Sky? = nil) -> some View {
        GeometryReader { s in
            let scale = s.size.width / 390
            Scenery(colors: colors, sky: sky).frame(width: 390, height: s.size.height / scale).clipped().scaleEffect(scale, anchor: .topLeading)
        }
        .allowsHitTesting(false)
    }

    private func name(_ choice: HomeScene) -> LocalizedStringKey {
        switch choice {
        case .recovery: "By recovery"; case .weather: "By weather"; case .plain: "None"
        case .always(let mood): switch mood { case .sage: "Sage"; case .sand: "Sand"; case .clay: "Clay"; case .dusk: "Dusk"; case .sea: "Sea"; case .grey: "Grey" }
        }
    }
}

/// Finds the city whose weather is shown.
struct CityPage: View {
    @Environment(\.dismiss) private var dismiss
    @State private var typed = ""
    @State private var found: [Weather.City] = []
    @State private var hasFailed = false
    @FocusState private var isTyping: Bool

    var body: some View {
        NavigationStack {
            SettingsForm(Text("Your city")) {
                SettingsSection {
                    TextField("City", text: $typed, prompt: Text("City").foregroundStyle(Color.soft)).focused($isTyping).autocorrectionDisabled().submitLabel(.search)
                } footer: { Text(hasFailed ? "The weather service can't be reached right now." : "The weather comes from Open-Meteo.com. It only learns roughly where this city is, and nothing about you or your body.") }
                SettingsSection {
                    ForEach(found) { c in
                        Button { Weather.shared.pick(c); dismiss() } label: {
                            HStack(spacing: 8) { Text(verbatim: c.name); Spacer(minLength: 6); Text(verbatim: c.place).foregroundStyle(Color.soft) }.lineLimit(1).minimumScaleFactor(0.75)
                        }
                        .choiceRow()
                    }
                }
                if Weather.shared.city != nil { SettingsSection { Button("Remove the city", role: .destructive) { Weather.shared.pick(nil); dismiss() } } }
            }
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } } }
            .onAppear { isTyping = true }
            .task(id: typed) {
                let name = typed.trimmingCharacters(in: .whitespaces)
                guard name.count > 1 else { found = []; return }
                try? await Task.sleep(for: .seconds(0.35))
                guard !Task.isCancelled else { return }
                do { found = try await Weather.search(name); hasFailed = false } catch { if !Task.isCancelled { hasFailed = true } }
            }
        }
    }
}

/// The name the app greets with. It stays on this iPhone.
enum OwnName {
    static let key = "ownName"
    static func tidy(_ name: String) -> String { String(name.trimmingCharacters(in: .whitespacesAndNewlines).prefix(24)) }
}

/// The name, and a hello by the time of day below it. Without a name the hello stands alone. A tap opens the sidebar.
struct Greeting: View {
    let open: () -> Void
    @AppStorage(OwnName.key) private var name = ""

    private var hello: String {
        switch Calendar.current.component(.hour, from: .now) { case 5..<12: tr("Good morning"); case 12..<18: tr("Good afternoon"); case 18..<23: tr("Good evening"); default: tr("Hello") }
    }

    var body: some View {
        Button(action: open) { HeaderWords(small: name.isEmpty ? "" : hello, large: name.isEmpty ? hello : name, weather: true).contentShape(.rect) }.buttonStyle(.plain).accessibilityHint("Menu")
    }
}

/// A large line and a small one below it, at the top left of Home.
struct HeaderWords: View {
    let small: String, large: String
    /// Whether the weather may stand behind the small line.
    var weather = false
    @AppStorage(HomeScene.key) private var scene = HomeScene.recovery
    var body: some View {
        VStack(alignment: .leading, spacing: 1) {
            Text(verbatim: large).font(.title.bold())
            if !small.isEmpty || weather && scene == .weather { HStack(spacing: 5) {
                if !small.isEmpty { Text(verbatim: small) }
                if weather, scene == .weather, let now = Weather.shared.current {
                    if !small.isEmpty { Text(verbatim: "·") }
                    Image(systemName: Landscape.sky.icon).imageScale(.small); Text(verbatim: Units.warmth(now.celsius))
                }
            }
            .font(.subheadline.weight(.medium)).foregroundStyle(Color.soft) }
        }
        .lineLimit(1).minimumScaleFactor(0.6).accessibilityElement(children: .combine).accessibilityAddTraits(.isHeader)
    }
}

struct NameField: View {
    @AppStorage(OwnName.key) private var name = ""

    var body: some View {
        HStack(spacing: 12) {
            Text("Name")
            TextField("Name", text: $name, prompt: Text("No answer").foregroundStyle(Color.soft)).multilineTextAlignment(.trailing).textContentType(.givenName).submitLabel(.done)
                .onSubmit { name = OwnName.tidy(name) }
        }
    }
}
