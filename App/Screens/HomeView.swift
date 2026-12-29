import Engine
import SwiftUI
import Vault

/// One day, and a bar on top to go to another.
struct HomeView: View {
    /// A page picked in the sidebar.
    @Binding var sidePage: SidePage?
    let openSidebar: () -> Void
    @Environment(Model.self) private var model
    @Environment(\.scenePhase) private var phase
    @AppStorage(HomeScene.key) private var scene = HomeScene.recovery
    @State private var day = Calendar.current.startOfDay(for: .now)
    @State private var openedOn = Calendar.current.startOfDay(for: .now)
    @State private var trouble: String?
    private let editing = HomeEditing.shared

    private var mood: Mood { Score.recovery.mood(model.days[day].flatMap(Score.recovery.value)) }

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
            .scenicPage(isFirst: true) { header }
            .onChange(of: mood, initial: true) { SharedScene.shared.mood = mood }
            .withoutNavigationBar()
            #if DEBUG
            .task { await Smooth.steps("days", count: 8, every: UserDefaults.standard.object(forKey: "pace") == nil ? 0.6 : UserDefaults.standard.double(forKey: "pace")) { i in withAnimation(.quick) { day = Calendar.current.date(byAdding: .day, value: i < 4 ? -1 : 1, to: day) ?? day } } }
            #endif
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
            if editing.isOn {
                Button { editing.isAdding = true } label: { Image(systemName: "plus").font(.body.weight(.semibold)).frame(width: 38, height: 34).contentShape(.capsule) }.buttonStyle(.plain).cardSurface(in: .capsule).accessibilityLabel("Add cards")
                Button { editing.end() } label: { Text("Done").font(.subheadline.weight(.semibold)).lineLimit(1).padding(.horizontal, 16).frame(height: 34).contentShape(.capsule) }.buttonStyle(.plain).cardSurface(in: .capsule)
            } else if model.source != .opening { DayBar(day: $day, used: Set(model.days.keys)); BandCircle { sidePage = .band } }
        }
        .frame(minHeight: 52).padding(.leading, 20).padding(.trailing, 16).padding(.top, 4).padding(.bottom, 4)
    }

    @ViewBuilder private var content: some View {
        if let problem = model.problem { Card { Text(problem).font(.subheadline).foregroundStyle(.red) } }
        if model.source == .opening { ProgressView().frame(maxWidth: .infinity).padding(.top, 60) }
        else { DaysNear(day: day) }
    }
}

/// The band in the corner of Home: a small vessel that is as full as the battery. Without a connected band it shows the band itself.
private struct BandCircle: View {
    let open: () -> Void
    @Environment(Model.self) private var model
    /// Set once it has been without a connection for a moment, so that it doesn't flash each time the app opens.
    @State private var isAway = false

    var body: some View {
        let strap = model.strap, level = strap.paired?.facts.battery.map { min(max($0, 0), 100) }, isSyncing = if case .running = strap.sync { true } else { false }
        BandButton(open: open) { refuses in
            let isMissing = refuses || strap.paired == nil || isAway
            ZStack {
                // Only the tap that can't lead anywhere turns it red.
                if refuses { RadialGradient(colors: [Color.deepRed.opacity(0.5), Color.deepRed.opacity(0.12)], center: .center, startRadius: 0, endRadius: 18) }
                if isMissing { BandIcon() }
                else {
                    if let level { Filling(part: level / 100).fill(level > 20 ? Color.primary.opacity(0.17) : .red.opacity(0.55)) }
                    if isSyncing { Image(systemName: "arrow.triangle.2.circlepath").font(.caption.weight(.semibold)) }
                    else if strap.state == .refused { Image(systemName: "exclamationmark").font(.caption.weight(.bold)) }
                    else { Text(verbatim: level?.digits(0) ?? "–").font(.caption.weight(.semibold)).monospacedDigit().minimumScaleFactor(0.7).padding(.horizontal, 5) }
                }
            }
            .lineLimit(1).frame(width: 34, height: 34).clipShape(.circle).contentShape(.circle)
        }
        .buttonStyle(.plain).cardSurface(in: .circle).animation(.fade, value: isSyncing)
        .task(id: strap.state) { if strap.state == .connected { withAnimation(.fade) { isAway = false } } else { try? await Task.sleep(for: .seconds(4)); if !Task.isCancelled { withAnimation(.fade) { isAway = true } } } }
        .accessibilityLabel(strap.paired == nil ? "Connect a band" : "Band").accessibilityValue(level.map { "\($0.digits(0)) %" } ?? "")
    }
}

/// Fills its place from below, with a soft wave on top.
private struct Filling: Shape {
    let part: Double
    func path(in r: CGRect) -> Path {
        let y = r.maxY - r.height * part, bow = part > 0.95 ? 0 : r.height * 0.07
        return Path { p in
            p.move(to: CGPoint(x: r.minX, y: y))
            p.addCurve(to: CGPoint(x: r.maxX, y: y), control1: CGPoint(x: r.minX + r.width * 0.35, y: y - bow * 2), control2: CGPoint(x: r.minX + r.width * 0.65, y: y + bow * 2))
            p.addLine(to: CGPoint(x: r.maxX, y: r.maxY)); p.addLine(to: CGPoint(x: r.minX, y: r.maxY)); p.closeSubpath()
        }
    }
}
