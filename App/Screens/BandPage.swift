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
                if strap.state == .refused { ShareLink(item: strap.report) { Text("Share the connection log") }.choiceRow() }
            } }
            if let band = strap.paired, !isFinding { known(band) } else { BandFinder() }
        }
        .onChange(of: phase, initial: true) { strap.setLive(phase == .active) }
        .onChange(of: strap.paired == nil, initial: true) { if strap.paired == nil { isFinding = true } }
        .onChange(of: strap.state) { if strap.state == .connected { Task { try? await Task.sleep(for: .seconds(1.5)); withAnimation(.fade) { isFinding = false }; strap.setLive(true) } } }
        .onAppear { strap.setPatient(true) }
        .onDisappear { strap.setPatient(false); strap.setLive(false); strap.stopSearching() }
    }

    static func kind(_ family: String) -> String { family == DeviceFamily.whoop4.rawValue ? "WHOOP 4.0" : "WHOOP 5.0 / MG" }
    static func kind(_ band: Paired) -> String { band.model.map { "WHOOP \($0)" } ?? kind(band.family) }

    // MARK: The paired one

    @ViewBuilder private func known(_ band: Paired) -> some View {
        let strap = model.strap, facts = band.facts, isNear = strap.state == .connected
        VStack(spacing: 14) {
            if strap.state != .refused { BandPicture(family: band.family, height: 170).frame(maxWidth: .infinity) }
            VStack(spacing: 3) {
                Text(verbatim: Self.kind(band)).font(.title2.weight(.bold))
                HStack(spacing: 6) {
                    Circle().fill(isNear ? Color.green : Color(.systemGray)).frame(width: 7, height: 7).accessibilityHidden(true)
                    Text(verbatim: status)
                    Text(verbatim: "·").accessibilityHidden(true)
                    SyncLine(isShort: true)
                }
                .font(.subheadline).foregroundStyle(.secondary)
            }
            .lineLimit(1).minimumScaleFactor(0.75).frame(maxWidth: .infinity)
            HStack(spacing: 10) {
                if let level = facts.battery {
                    let n = Int(level.rounded())
                    Tile("Battery", facts.charging == true ? "bolt.fill" : "battery.75percent") {
                        Headline(value: "\(n) %", caption: facts.charging == true ? tr("Charging") : model.batteryEnds.map { tr("until \($0.formatted(.inApp.weekday(.abbreviated).day().month(.abbreviated)))") } ?? "", font: .title2)
                        gauge(n).padding(.top, 4)
                    }
                }
                Tile("Heart rate", "heart.fill") {
                    Headline(value: strap.beat.map { "\($0) bpm" } ?? "–", caption: facts.worn.map { $0 ? tr("On the wrist") : tr("Not worn") } ?? "", font: .title2).contentTransition(.numericText())
                }
            }
            .fixedSize(horizontal: false, vertical: true)
            if let level = facts.pack, isNear { pack(Int(level.rounded())) }
            HStack(spacing: 10) {
                if strap.state == .refused { action("Try again", "arrow.clockwise") { strap.retry() } }
                else {
                    action("Sync now", "arrow.triangle.2.circlepath") { strap.syncNow() }.disabled(!isNear)
                    action("Vibrate", "iphone.radiowaves.left.and.right") { strap.buzz() }.disabled(!isNear)
                }
            }
        }
        SettingsSection {
            HStack(spacing: 14) { RowIcon("hand.tap", .sleep); RowPicker("Double tap", selection: $doubleTap) { ForEach(DoubleTap.allCases) { Text($0.name).tag($0) } } }
            HStack(spacing: 14) { RowIcon("phone", .steps); Toggle("Vibrate when the iPhone rings", isOn: $calls).lineLimit(1).minimumScaleFactor(0.75).switchTint() }
            PageLink { PowerPage() } label: { HStack(spacing: 14) { RowIcon("leaf", .health); LabeledContent("Power saving") { Text(rhythm.name) } } }
            PageLink { AbilitiesPage() } label: { HStack(spacing: 14) { RowIcon("checklist", .strain); Text("What the band can do") } }
        } footer: { Text("The band syncs by itself whenever it is near, also while the app is closed. Don't swipe the app away, or iOS stops that.") }
        VStack(spacing: 10) {
            Button("Disconnect this band") { leaving = true }.buttonStyle(.plain).font(.subheadline.weight(.medium)).foregroundStyle(.red)
                .confirmationDialog("Disconnect this band?", isPresented: $leaving, titleVisibility: .visible) { Button("Disconnect", role: .destructive) { strap.unpair() } } message: { Text("Everything it has recorded so far stays in the app.") }
            Text(verbatim: [model.showsSample ? tr("Made-up band") : nil, facts.firmware.map { tr("Firmware") + " " + $0 }].compactMap { $0 }.joined(separator: " · ")).font(.footnote).foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity)
    }

    private func pack(_ n: Int) -> some View {
        Tile("Battery pack", "battery.100percent.bolt") { Headline(value: "\(n) %", caption: "", font: .title2); gauge(n).padding(.top, 4) }
    }

    private func gauge(_ n: Int) -> some View {
        GeometryReader { s in
            ZStack(alignment: .leading) { Capsule().fill(Color.primary.opacity(0.1)); Capsule().fill(n > 20 ? Color.green : .red).frame(width: max(6, s.size.width * CGFloat(n) / 100)) }
        }
        .frame(height: 6).accessibilityHidden(true)
    }

    private func action(_ name: LocalizedStringKey, _ icon: String, _ work: @escaping () -> Void) -> some View { Button(action: work) { BandAction(name: name, icon: icon) }.buttonStyle(CardPress()) }

    private var status: String {
        switch model.strap.state {
        case .connected: tr("Connected"); case .connecting: tr("Out of reach"); case .searching: tr("Searching"); case .refused: tr("Turned down"); case .off, .denied: tr("No Bluetooth"); case .none: tr("Not connected")
        }
    }
}

private struct BandAction: View {
    let name: LocalizedStringKey, icon: String
    @Environment(\.isEnabled) private var isEnabled
    var body: some View {
        HStack(spacing: 8) { Image(systemName: icon).foregroundStyle(.secondary).accessibilityHidden(true); Text(name) }
            .font(.subheadline.weight(.semibold)).lineLimit(1).minimumScaleFactor(0.7).padding(.horizontal, 10).frame(maxWidth: .infinity).frame(height: 48).cardSurface().opacity(isEnabled ? 1 : 0.45)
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
