import Link
import SwiftUI
import WhoopProtocol

struct BandPage: View {
    @Environment(Model.self) private var model
    @Environment(\.scenePhase) private var phase
    @AppStorage(Calls.key) private var calls = false
    @AppStorage(DoubleTap.key) private var doubleTap = DoubleTap.nothing
    @AppStorage(Rhythm.key) private var rhythm = Rhythm.automatic
    @State private var leaving = false
    /// Stays on the page that finds a band until the new one is connected.
    @State private var isFinding = false

    var body: some View {
        let strap = model.strap
        SettingsForm(Text("Band")) {
            if let trouble = strap.trouble, strap.paired != nil { SettingsSection {
                if strap.state == .refused, let band = strap.paired { BandPicture(isPairing: true, family: band.family, height: 170).frame(maxWidth: .infinity).padding(.vertical, 6) }
                Text(trouble)
            } }
            if let band = strap.paired, !isFinding { known(band) } else { BandFinder() }
        }
        .onChange(of: phase, initial: true) { strap.setLive(phase == .active) }
        .onChange(of: strap.paired == nil, initial: true) { if strap.paired == nil { isFinding = true } }
        .onChange(of: strap.state) { if strap.state == .connected { Task { try? await Task.sleep(for: .seconds(1.5)); withAnimation(.fade) { isFinding = false }; strap.setLive(true) } } }
        .onDisappear { strap.setLive(false); strap.stopSearching() }
    }

    static func kind(_ family: String) -> String { family == DeviceFamily.whoop4.rawValue ? "WHOOP 4.0" : "WHOOP 5.0 / MG" }
    static func kind(_ band: Paired) -> String { band.model.map { "WHOOP \($0)" } ?? kind(band.family) }

    // MARK: The paired one

    @ViewBuilder private func known(_ band: Paired) -> some View {
        let strap = model.strap, facts = band.facts
        if strap.state != .refused { BandPicture(family: band.family, height: 190).frame(maxWidth: .infinity) }
        SettingsSection {
            LabeledContent("Model") { Text(verbatim: Self.kind(band)) }
            LabeledContent("Status", value: status)
            if let level = facts.battery { LabeledContent("Battery") { HStack(spacing: 6) { if facts.charging == true { Image(systemName: "bolt.fill").font(.caption).accessibilityLabel("Charging") }; BatteryLevel(level: Int(level.rounded())) } } }
            if facts.charging != true, let end = model.batteryEnds { LabeledContent("Lasts until about") { Text(verbatim: end.formatted(.inApp.weekday(.abbreviated).day().month(.abbreviated))) } }
            if let beat = strap.beat { LabeledContent("Heart rate") { Text("\(beat) bpm").monospacedDigit().contentTransition(.numericText()) } }
            if let worn = facts.worn { LabeledContent("On the wrist", value: worn ? tr("Yes") : tr("No")) }
            if let firmware = facts.firmware { LabeledContent("Firmware") { Text(verbatim: firmware) } }
        }
        SettingsSection {
            SyncLine()
            if strap.state == .refused { Button("Try again") { strap.retry() } }
            else {
                Button("Sync now") { strap.syncNow() }.disabled(strap.state != .connected)
                Button("Vibrate") { strap.buzz() }.disabled(strap.state != .connected)
            }
        } header: { Text("Sync") } footer: { Text("The band sends what it recorded by itself whenever it is near, also while the app is closed. Don't swipe the app away, or iOS stops that.") }
        SettingsSection {
            RowPicker("Double tap", selection: $doubleTap) { ForEach(DoubleTap.allCases) { Text($0.name).tag($0) } }
        } footer: { Text("Tap the band twice with a finger. It only works while the band is near your iPhone.") }
        SettingsSection {
            Toggle("Vibrate when the iPhone rings", isOn: $calls).switchTint()
        } footer: { Text("Works while the band is connected and iOS keeps the app running. iOS doesn't say who is calling.") }
        SettingsSection {
            PageLink { PowerPage() } label: { LabeledContent("Power saving") { Text(rhythm.name) } }
            PageLink { AbilitiesPage() } label: { Text("What the band can do") }
        }
        if model.showsSample { Note("This band is made up. It shows what the page looks like with a real one.") }
        SettingsSection {
            Button("Disconnect this band", role: .destructive) { leaving = true }
                .confirmationDialog("Disconnect this band?", isPresented: $leaving, titleVisibility: .visible) { Button("Disconnect", role: .destructive) { strap.unpair() } } message: { Text("Everything it has recorded so far stays in the app.") }
        }
    }

    private var status: String {
        switch model.strap.state {
        case .connected: tr("Connected"); case .connecting: tr("Out of reach"); case .searching: tr("Searching"); case .refused: tr("Turned down"); case .off, .denied: tr("No Bluetooth"); case .none: tr("Not connected")
        }
    }
}

/// How the transfer stands, in one line.
struct SyncLine: View {
    /// Only how long ago it was, for a small card.
    var isShort = false
    @Environment(Model.self) private var model

    var body: some View {
        HStack(spacing: 10) {
            if isBusy { ProgressView() }
            Text(text).lineLimit(1).minimumScaleFactor(0.8)
        }
    }

    private var isBusy: Bool { if case .running = model.strap.sync { true } else { model.isCalculating } }
    private var text: String {
        switch model.strap.sync {
        case .running(let at?): return tr("Received up to \(at.formatted(.inApp.day().month(.abbreviated).hour().minute()))")
        case .running: return tr("Receiving")
        case .failed(.silent): return tr("The band didn't answer. It is asked again later.")
        case .failed(.notSaved): return tr("The data couldn't be saved. Is this iPhone full?")
        default:
            if model.isCalculating { return tr("Calculating") }
            return model.strap.lastSync.map { $0.formatted(.relative(presentation: .named).locale(AppLanguage.current.locale)) }.map { isShort ? $0 : tr("Last sync \($0)") } ?? tr("Not synced yet")
        }
    }
}

/// A band the search has found.
struct FoundRow: View {
    let band: Band.Found
    @Environment(Model.self) private var model

    var body: some View {
        Button { model.strap.pair(band) } label: {
            HStack(spacing: 12) {
                BandPicture(family: band.family.rawValue, height: 44)
                Text(verbatim: band.name)
                Spacer(minLength: 6)
                Text(verbatim: band.model.map { "WHOOP \($0)" } ?? BandPage.kind(band.family.rawValue)).foregroundStyle(.secondary)
            }
            .lineLimit(1).minimumScaleFactor(0.8)
        }
        .choiceRow()
    }
}
