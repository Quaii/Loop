import Engine
import SwiftUI
import Vault

/// One day, and a bar on top to go to another.
struct HomeView: View {
    @Environment(Model.self) private var model
    @Environment(\.scenePhase) private var phase
    @AppStorage(HomeScene.key) private var scene = HomeScene.recovery
    @State private var day = Calendar.current.startOfDay(for: .now)
    @State private var openedOn = Calendar.current.startOfDay(for: .now)
    @State private var trouble: String?

    private var mood: Mood? { scene.mood(Score.recovery.mood(model.days[day].flatMap(Score.recovery.value))) }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 14) {
                    DayBar(day: $day, used: Set(model.days.keys))
                    content
                }
                .padding(.horizontal, 16).padding(.bottom, 24)
            }
            .contentMargins(.top, 8, for: .scrollContent)
            // At night today has hardly begun, so the sample opens on a finished day.
            .onChange(of: model.source, initial: true) {
                let today = Calendar.current.startOfDay(for: .now)
                if model.source == .sample, model.days[today].map({ $0.isRunning() || Score.recovery.value($0) == nil }) ?? true { day = model.days.filter { !$0.value.isRunning() }.keys.max() ?? today }
                else if model.source == .own { day = today }
            }
            .onChange(of: phase) {
                // A new day has begun since the app was last looked at.
                let today = Calendar.current.startOfDay(for: .now)
                if phase == .active, today != openedOn { openedOn = today; day = today }
            }
            .scenicPage(mood, moves: true) {
                header { if model.source != .opening { PlusMenu(); BandPill() } }
            }
            .withoutNavigationBar()
            .task(id: phase) { if phase == .active, scene == .weather { await Weather.shared.refresh() } }
        }
        .alert("Connect this Mac?", isPresented: Binding { model.keeper.offered != nil } set: { if !$0 { model.keeper.offered = nil } }, presenting: model.keeper.offered) { mac in
            Button("Connect") { Task { do { try await model.keeper.pair(mac) } catch { trouble = error.localizedDescription } } }
            Button("Cancel", role: .cancel) {}
        } message: { Text("\($0.name) will keep a backup of your data.") }
        .alert(trouble ?? "", isPresented: Binding { trouble != nil } set: { if !$0 { trouble = nil } }) { Button("OK") {} }
    }

    private func header(@ViewBuilder _ trailing: () -> some View) -> some View {
        HStack(spacing: 10) {
            NavigationLink { SettingsPage() } label: { OwnFace() }.buttonStyle(CardPress()).accessibilityLabel("Settings")
            Greeting()
            Spacer(minLength: 0)
            trailing()
        }
        .frame(minHeight: 56).padding(.horizontal, 18).padding(.top, 6).padding(.bottom, 4)
    }

    @ViewBuilder private var content: some View {
        if let problem = model.problem { Card { Text(problem).font(.subheadline).foregroundStyle(.red) } }
        if model.source == .opening { ProgressView().frame(maxWidth: .infinity).padding(.top, 60) }
        else { DayPage(day: day, record: model.days[day] ?? .empty(Model.key(day)), isEmpty: model.days[day] == nil).id(day) }
    }
}

/// Everything that can be started or entered, in one of Apple's menus.
private struct PlusMenu: View {
    @Environment(Model.self) private var model
    private enum Page: String, Identifiable { case workout, log, journal, weight; var id: Self { self } }
    @State private var page: Page?

    var body: some View {
        if model.training.session != nil {
            Button { model.training.isPresented = true } label: { Image(systemName: Sports.icon(model.training.session?.sport ?? "")).font(.body.weight(.semibold)).frame(width: 44, height: 44).contentShape(.circle) }.buttonStyle(.plain).glass(in: .circle, interactive: true).accessibilityLabel("Back to the workout")
        } else {
            Menu {
                Button("Start a workout", systemImage: "figure.run") { page = .workout }
                Section {
                    Button("Glass of water", systemImage: "drop") { Task { await model.put(.water(ml: 250)) } }
                    Button("Coffee", systemImage: "cup.and.saucer") { Task { await model.put(.caffeine(mg: 95)) } }
                    Button("Write it down", systemImage: "text.cursor") { page = .log }
                }
                Section { Button("Journal", systemImage: "book.closed") { page = .journal }; Button("Weight", systemImage: "scalemass") { page = .weight } }
            } label: { Image(systemName: "plus").font(.body.weight(.semibold)).frame(width: 44, height: 44).contentShape(.circle) }
            .buttonStyle(.plain).glass(in: .circle, interactive: true).accessibilityLabel("Add")
            .sheet(item: $page) { p in
                switch p {
                case .workout: StartWorkoutPage()
                case .log: TypedLog()
                case .journal: closable { JournalPage() }
                case .weight: closable { WeightPage() }
                }
            }
        }
    }
    private func closable(@ViewBuilder _ content: () -> some View) -> some View { NavigationStack { content().toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { page = nil } } } } }
}

/// The band in the corner of Home: which one it is, how full it is and whether it is sending. Without a band it offers to connect one.
private struct BandPill: View {
    @Environment(Model.self) private var model

    var body: some View {
        let strap = model.strap
        NavigationLink { BandPage() } label: {
            HStack(spacing: 7) {
                if let band = strap.paired {
                    BandPicture(family: band.family, height: 28)
                    if case .running = strap.sync { Text("Syncing").transition(.opacity) }
                    else if strap.state == .refused { Text("Turned down").transition(.opacity) }
                    else if let level = band.facts.battery { BatteryBar(level: Int(level.rounded())).transition(.opacity) }
                    else if strap.state == .connecting { Text("Connecting").transition(.opacity) }
                } else {
                    Image(systemName: "sensor.tag.radiowaves.forward").accessibilityHidden(true); Text("Connect")
                }
            }
            .font(.subheadline.weight(.semibold)).lineLimit(1).fixedSize().padding(.horizontal, 12).frame(height: 44).contentShape(.capsule)
        }
        .buttonStyle(.plain).glass(in: .capsule, interactive: true).animation(.fade, value: strap.sync).animation(.fade, value: strap.state)
        .accessibilityLabel(strap.paired == nil ? "Connect a band" : "Band")
    }
}
