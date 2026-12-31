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
            .scenicPage(isFirst: true, pull: .today) { header }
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
            if editing.isHome {
                EditingButtons()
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

/// The band in the corner of Home: its charge as a ring, the same as in Settings. Pulling the page down closes the ring, it turns while the band sends, and then it fills up to the charge again. Without a connected band it shows the band itself.
private struct BandCircle: View {
    let open: () -> Void
    @Environment(Model.self) private var model
    @Environment(\.accessibilityReduceMotion) private var isStill
    /// Set once it has been without a connection for a moment, so that it doesn't flash each time the app opens.
    @State private var isAway = false
    private let pull = PullToSync.Pull.today
    private static let line = StrokeStyle(lineWidth: 3.2, lineCap: .round)

    var body: some View {
        let strap = model.strap, level = strap.paired?.facts.battery.map { min(max($0, 0), 100) }, isSending = if case .running = strap.sync { true } else { false }
        let isBusy = pull.isRunning || isSending, pulled = isBusy ? 0 : pull.part, isAsked = isBusy || pulled > 0.02
        BandButton(open: open) { refuses in
            let isMissing = refuses || strap.paired == nil || isAway
            ZStack {
                // Only the tap that can't lead anywhere turns it red.
                if refuses { Circle().fill(RadialGradient(colors: [Color.deepRed.opacity(0.5), Color.deepRed.opacity(0.12)], center: .center, startRadius: 0, endRadius: 18)) }
                Group {
                    Circle().stroke(Color.primary.opacity(0.14), style: Self.line)
                    Circle().trim(from: 0, to: isAsked || isMissing ? 0 : max(level ?? 0, 2) / 100).stroke(level ?? 100 > 20 ? Tones.good : Tones.bad, style: Self.line).rotationEffect(.degrees(-90))
                        .opacity(isAsked || isMissing || level == nil ? 0 : 1).animation(.smooth(duration: 0.6), value: isAsked)
                    if pulled > 0.02 { Circle().trim(from: 0, to: pulled).stroke(Color.primary, style: Self.line).rotationEffect(.degrees(-90)) }
                    if isBusy {
                        TimelineView(.animation(paused: isStill)) { t in
                            Circle().trim(from: 0, to: 0.72).stroke(Color.primary, style: Self.line).rotationEffect(.degrees(t.date.timeIntervalSinceReferenceDate.remainder(dividingBy: 0.9) / 0.9 * 360 - 90))
                        }
                        .transition(.opacity)
                    }
                }
                .padding(1.6)
                if isAsked { Image(systemName: "arrow.triangle.2.circlepath").font(.caption2.weight(.bold)).rotationEffect(.degrees(pulled * 180)).transition(.opacity) }
                else if isMissing { BandIcon(size: 17) }
                else if strap.state == .refused { Image(systemName: "exclamationmark").font(.caption.weight(.bold)) }
                else { Text(verbatim: level?.digits(0) ?? "–").font(.caption2.weight(.bold)).monospacedDigit().minimumScaleFactor(0.7).padding(.horizontal, 6) }
            }
            .lineLimit(1).frame(width: 34, height: 34).contentShape(.circle)
        }
        .buttonStyle(.plain).animation(.fade, value: isBusy)
        .task(id: strap.state) { if strap.state == .connected { withAnimation(.fade) { isAway = false } } else { try? await Task.sleep(for: .seconds(4)); if !Task.isCancelled { withAnimation(.fade) { isAway = true } } } }
        .accessibilityLabel(strap.paired == nil ? "Connect a band" : "Band").accessibilityValue(isBusy ? tr("Syncing") : level.map { "\($0.digits(0)) %" } ?? "")
    }
}
