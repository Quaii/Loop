import Engine
import SwiftUI

/// What the person wants on Home, and what it looks like.
enum HomeCard: String, CaseIterable, Identifiable {
    case plan, coach, log, sleep, variability, resting, breathing, warmth, oxygen, regularity, missing, heart, battery, stress, steps, energy, zones, pace, timeline, week, workouts, tonight
    /// Half as wide as the page. Two that follow each other lie side by side.
    static let small: Set<HomeCard> = [.variability, .resting, .breathing, .warmth, .oxygen, .regularity, .missing, .stress, .steps, .energy, .zones]
    var id: Self { self }

    var name: LocalizedStringKey {
        switch self {
        case .sleep: "Sleep"; case .variability: "HRV"; case .resting: "Resting pulse"; case .breathing: "Breathing rate"; case .warmth: "Skin temperature"; case .oxygen: "Blood oxygen"
        case .regularity: "Regularity"; case .missing: "Missing sleep"; case .heart: "Heart rate"; case .stress: "Stress"; case .steps: "Steps"; case .energy: "Energy"
        case .plan: "Plan for today"; case .coach: "A line from the coach"; case .log: "Write down"; case .battery: "Energy left"; case .pace: "Steps against your usual day"; case .timeline: "The day so far"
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
    var vital: Vital? { switch self { case .variability: .variability; case .resting: .resting; case .breathing: .breathing; case .warmth: .warmth; case .oxygen: .oxygen; default: nil } }
}

/// The hidden cards as they are saved: their names, with commas between.
struct HiddenCards: RawRepresentable {
    static let key = "hiddenCards"
    var rawValue = ""
    func contains(_ card: HomeCard) -> Bool { rawValue.split(separator: ",").contains { $0 == card.rawValue } }
    mutating func set(_ card: HomeCard, hidden: Bool) {
        var all = rawValue.split(separator: ",").map(String.init).filter { $0 != card.rawValue }
        if hidden { all.append(card.rawValue) }
        rawValue = all.joined(separator: ",")
    }
}

/// The order of the cards as it is saved. Cards that came with a later version stand where they usually do.
struct CardOrder: RawRepresentable {
    static let key = "cardOrder"
    var rawValue = ""
    var all: [HomeCard] {
        var out = rawValue.split(separator: ",").compactMap { HomeCard(rawValue: String($0)) }
        for (i, card) in HomeCard.allCases.enumerated() where !out.contains(card) {
            let before = HomeCard.allCases[..<i].last { out.contains($0) }.flatMap(out.firstIndex)
            out.insert(card, at: before.map { $0 + 1 } ?? 0)
        }
        return out
    }
    mutating func move(_ from: IndexSet, _ to: Int) { var a = all; a.move(fromOffsets: from, toOffset: to); rawValue = a.map(\.rawValue).joined(separator: ",") }
}

/// Which cards stand on Home and in what order. Apple's own list, because it can be sorted with a finger.
struct CardsPage: View {
    @AppStorage(HiddenCards.key) private var hidden = HiddenCards()
    @AppStorage(CardOrder.key) private var order = CardOrder()

    var body: some View {
        List {
            Section {
                ForEach(order.all) { card in
                    HStack(spacing: 12) {
                        Button { hidden.set(card, hidden: !hidden.contains(card)) } label: { Image(systemName: hidden.contains(card) ? "circle" : "checkmark.circle.fill").font(.title3).foregroundStyle(hidden.contains(card) ? AnyShapeStyle(.tertiary) : AnyShapeStyle(.primary)) }
                            .buttonStyle(.plain).accessibilityLabel(card.name).accessibilityAddTraits(hidden.contains(card) ? [] : .isSelected)
                        Image(systemName: card.icon).foregroundStyle(.secondary).frame(width: 26).accessibilityHidden(true)
                        Text(card.name)
                    }
                    .lineLimit(1).minimumScaleFactor(0.75).listRowBackground(Color.homeCard)
                }
                .onMove { order.move($0, $1) }
            } footer: { Text("Hidden cards are still measured. You find them on the other pages.") }
        }
        .environment(\.editMode, .constant(.active)).scrollContentBackground(.hidden).background { Landscape(mood: nil, moves: false) }
        .toolbarBackground(.hidden, for: .navigationBar).modifier(PageTitle(title: Text("Cards")))
        .toolbar { if !order.rawValue.isEmpty { ToolbarItem(placement: .topBarTrailing) { Button("Reset") { withAnimation { order = CardOrder() } } } } }
    }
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

struct OwnHomePage: View {
    var body: some View {
        SettingsForm(Text("Your Home")) {
            SettingsSection {
                ScenePicker()
            }
            SettingsSection { PageLink { CardsPage() } label: { Text("Cards") } } footer: { Text("Choose which cards stand on Home, and in what order.") }
        }
    }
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
                Text(name(scene)).foregroundStyle(.secondary)
                Spacer(minLength: 8)
                if scene == .weather { Button { isPicking = true } label: { Text(verbatim: weather.city?.name ?? tr("Pick your city")).fontWeight(.medium).lineLimit(1) }.buttonStyle(.plain) }
            }
            .sheet(isPresented: $isPicking) { CityPage() }
        }
        .padding(.vertical, 6).haptic(.selection, trigger: scene)
    }

    /// The scenes as they are, only small. The one for the recovery shows its three colors.
    private func picture(_ choice: HomeScene) -> some View {
        HStack(spacing: 0) {
            switch choice {
            case .recovery: ForEach([Mood.sage, .sand, .clay], id: \.self, content: field)
            case .always(let mood): field(mood)
            case .weather: field(SkyView.colors(Landscape.sky)).overlay(alignment: .top) { Image(systemName: "cloud.sun.fill").font(.title3).foregroundStyle(.white.opacity(0.85)).padding(.top, 14) }
            case .plain: Color.homePage
            }
        }
        .frame(height: 84).clipShape(.rect(cornerRadius: 16))
        .overlay { RoundedRectangle(cornerRadius: 16).strokeBorder(scene == choice ? Color.primary : Color.primary.opacity(0.12), lineWidth: scene == choice ? 2.5 : 1) }
        .contentShape(.rect(cornerRadius: 16))
    }

    private func field(_ mood: Mood) -> some View {
        field(mood.colors)
    }
    private func field(_ c: (high: Color, low: Color, hill: Color)) -> some View {
        LinearGradient(stops: [.init(color: c.high, location: 0), .init(color: c.low, location: 0.48), .init(color: c.hill, location: 0.72), .init(color: c.hill, location: 1)], startPoint: .top, endPoint: .bottom)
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
                    TextField("City", text: $typed, prompt: Text("City")).focused($isTyping).autocorrectionDisabled().submitLabel(.search)
                } footer: { Text(hasFailed ? "The weather service can't be reached right now." : "The weather comes from Open-Meteo.com. It only learns roughly where this city is, and nothing about you or your body.") }
                SettingsSection {
                    ForEach(found) { c in
                        Button { Weather.shared.pick(c); dismiss() } label: {
                            HStack(spacing: 8) { Text(verbatim: c.name); Spacer(minLength: 6); Text(verbatim: c.place).foregroundStyle(.secondary) }.lineLimit(1).minimumScaleFactor(0.75)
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

/// The name, and a hello by the time of day below it. Without a name a tap asks for it.
struct Greeting: View {
    @AppStorage(OwnName.key) private var name = ""
    @State private var isAsking = false
    @State private var typed = ""

    private var hello: String {
        switch Calendar.current.component(.hour, from: .now) { case 5..<12: tr("Good morning"); case 12..<18: tr("Good afternoon"); case 18..<23: tr("Good evening"); default: tr("Hello") }
    }

    var body: some View {
        if name.isEmpty {
            Button { typed = ""; isAsking = true } label: { HeaderWords(small: tr("Add your name"), large: hello, weather: true).contentShape(.rect) }.buttonStyle(.plain)
                .alert("What's your name?", isPresented: $isAsking) {
                    TextField("Name", text: $typed).textContentType(.givenName)
                    Button("Done") { name = OwnName.tidy(typed) }
                    Button("Cancel", role: .cancel) {}
                }
        } else { HeaderWords(small: hello, large: name, weather: true) }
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
            HStack(spacing: 5) {
                Text(verbatim: small)
                if weather, scene == .weather, let now = Weather.shared.current {
                    Text(verbatim: "·"); Image(systemName: Landscape.sky.icon).imageScale(.small); Text(verbatim: Units.warmth(now.celsius))
                }
            }
            .font(.subheadline.weight(.medium)).foregroundStyle(Color.primary.opacity(0.7))
        }
        .lineLimit(1).minimumScaleFactor(0.6).accessibilityElement(children: .combine).accessibilityAddTraits(.isHeader)
    }
}

struct NameField: View {
    @AppStorage(OwnName.key) private var name = ""

    var body: some View {
        HStack(spacing: 12) {
            Text("Name")
            TextField("Name", text: $name, prompt: Text("No answer")).multilineTextAlignment(.trailing).textContentType(.givenName).submitLabel(.done)
                .onSubmit { name = OwnName.tidy(name) }
        }
    }
}
