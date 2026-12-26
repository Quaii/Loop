import Engine
import SwiftUI
import Vault

/// One day, and a bar on top to go to another.
struct HomeView: View {
    /// A page picked in the sidebar.
    @Binding var sidePage: SidePage?
    @Binding var isAtRoot: Bool
    let openSidebar: () -> Void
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
            .scenicPage(mood, isHome: true) { header }
            .withoutNavigationBar()
            .onAppear { isAtRoot = true }.onDisappear { isAtRoot = false }
            .navigationDestination(item: $sidePage) { $0.page }
            .task(id: phase) { if phase == .active, scene == .weather { await Weather.shared.refresh() } }
        }
        .alert("Connect this Mac?", isPresented: Binding { model.keeper.offered != nil } set: { if !$0 { model.keeper.offered = nil } }, presenting: model.keeper.offered) { mac in
            Button("Connect") { Task { do { try await model.keeper.pair(mac) } catch { trouble = error.localizedDescription } } }
            Button("Cancel", role: .cancel) {}
        } message: { Text("\($0.name) will keep a backup of your data.") }
        .alert(trouble ?? "", isPresented: Binding { trouble != nil } set: { if !$0 { trouble = nil } }) { Button("OK") {} }
    }

    private var header: some View {
        HStack(spacing: 8) {
            Greeting(open: openSidebar)
            Spacer(minLength: 8)
            if model.source != .opening { DayBar(day: $day, used: Set(model.days.keys)); BandCircle() }
        }
        .frame(minHeight: 52).padding(.leading, 20).padding(.trailing, 16).padding(.top, 4).padding(.bottom, 4)
    }

    @ViewBuilder private var content: some View {
        if let problem = model.problem { Card { Text(problem).font(.subheadline).foregroundStyle(.red) } }
        if model.source == .opening { ProgressView().frame(maxWidth: .infinity).padding(.top, 60) }
        else { DayPage(day: day, record: model.days[day] ?? .empty(Model.key(day)), isEmpty: model.days[day] == nil).id(day) }
    }
}

/// The band in the corner of Home: a small ring that shows how full it is.
private struct BandCircle: View {
    @Environment(Model.self) private var model

    var body: some View {
        let strap = model.strap, level = strap.paired?.facts.battery.map { min(max($0, 0), 100) }, isSyncing = if case .running = strap.sync { true } else { false }
        NavigationLink { BandPage() } label: {
            ZStack {
                if strap.paired == nil { Image(systemName: "sensor.tag.radiowaves.forward").font(.footnote.weight(.semibold)) }
                else {
                    Circle().stroke(Color.primary.opacity(0.15), lineWidth: 2.5)
                    if let level { Circle().trim(from: 0, to: level / 100).stroke(level > 20 ? Color.plain : .red, style: StrokeStyle(lineWidth: 2.5, lineCap: .round)).rotationEffect(.degrees(-90)) }
                    if isSyncing { Image(systemName: "arrow.triangle.2.circlepath").font(.system(size: 10, weight: .bold)) }
                    else if strap.state == .refused { Image(systemName: "exclamationmark").font(.system(size: 11, weight: .bold)) }
                    else { Text(verbatim: level?.digits(0) ?? "–").font(.system(size: 10, weight: .semibold)).monospacedDigit().minimumScaleFactor(0.7).padding(2) }
                }
            }
            .frame(width: 25, height: 25).frame(width: 34, height: 34).contentShape(.circle)
        }
        .buttonStyle(.plain).glass(in: .circle, interactive: true).animation(.fade, value: isSyncing)
        .accessibilityLabel(strap.paired == nil ? "Connect a band" : "Band").accessibilityValue(level.map { "\($0.digits(0)) %" } ?? "")
    }
}
