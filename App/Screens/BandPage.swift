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
    @State private var isRestarting = false
    @State private var isNaming = false
    @State private var name = ""
    @FocusState private var isTyping: Bool
    /// Stays on the page that finds a band until the new one is connected.
    @State private var isFinding = false

    var body: some View {
        let strap = model.strap
        SettingsForm(Text("Band")) {
            if let trouble = strap.trouble, strap.paired != nil { SettingsSection {
                if strap.state == .refused, let band = strap.paired { BandPicture(isPairing: true, family: band.family, height: 170).frame(maxWidth: .infinity).padding(.vertical, 6) }
                if strap.needsPairing {
                    VStack(alignment: .leading, spacing: 6) {
                        Text("Your band needs to be paired again").font(.headline).lineLimit(1).minimumScaleFactor(0.7)
                        Text("It no longer accepts this iPhone, so nothing can sync. What it has recorded is still on it.").font(.subheadline).foregroundStyle(Color.soft).fixedSize(horizontal: false, vertical: true)
                    }
                    PairingSteps()
                } else { Text(trouble) }
                if strap.state == .refused { ShareLink(item: strap.report) { Text("Share the connection log") }.choiceRow() }
            } }
            else if let warning = strap.paired?.facts.warning { SettingsSection { Text(warning) } }
            if let o = model.older { OlderRows(older: o) }
            if let band = strap.paired, !isFinding { known(band) } else { BandFinder() }
        }
        .onChange(of: phase, initial: true) { strap.setLive(phase == .active) }
        .onChange(of: strap.paired == nil, initial: true) { if strap.paired == nil { isFinding = true } }
        // Ends with the page, so that the pulse can't be switched on again after somebody has left.
        .task(id: strap.state) {
            guard strap.state == .connected else { return }
            if isFinding {
                do { try await Task.sleep(for: .seconds(1.5)) } catch { return }
                withAnimation(.fade) { isFinding = false }
                // The part that finds a band switches the pulse off when it has faded away.
                do { try await Task.sleep(for: .seconds(0.8)) } catch { return }
            }
            if phase == .active, !Task.isCancelled { strap.setLive(true) }
        }
        .onAppear { strap.setPatient(true) }
        .onDisappear { strap.forgetNaming(); strap.setPatient(false); strap.setLive(false); strap.stopSearching() }
    }

    static func kind(_ family: String) -> String { family == DeviceFamily.whoop4.rawValue ? "WHOOP 4.0" : "WHOOP 5.0 / MG" }
    static func kind(_ band: Paired) -> String { band.model.map { "WHOOP \($0)" } ?? kind(band.family) }

    // MARK: The paired one

    @ViewBuilder private func known(_ band: Paired) -> some View {
        let strap = model.strap, facts = band.facts, isNear = strap.state == .connected
        VStack(spacing: 14) {
            if strap.state != .refused { BandPicture(hasPack: isNear && facts.hasPack(), family: band.family, height: 170).frame(maxWidth: .infinity) }
            VStack(spacing: 3) {
                title(band, isNear: isNear)
                HStack(spacing: 6) {
                    Circle().fill(isNear ? Color.green : Color(.systemGray)).frame(width: 7, height: 7).accessibilityHidden(true)
                    Text(verbatim: status)
                    Text(verbatim: "·").accessibilityHidden(true)
                    SyncLine(isShort: true)
                }
                .font(.subheadline).foregroundStyle(Color.soft)
                let small = [model.showsSample ? tr("Made-up band") : nil, facts.firmware.map { tr("Firmware") + " " + $0 }].compactMap { $0 }.joined(separator: " · ")
                if isNaming { Text(isFour(band) ? "The band also shows it in Bluetooth. It restarts for that." : "Loop also asks the band to show it in Bluetooth, with up to 15 letters. That is an experiment.").font(.footnote).foregroundStyle(Color.soft).lineLimit(2).multilineTextAlignment(.center) }
                else if let n = strap.naming { Text(n == .waiting ? "Telling the band the new name" : n == .done ? "The band took the new name." : "The band keeps its own name in Bluetooth. Only Loop shows the new one.").font(.footnote).foregroundStyle(Color.soft).lineLimit(2).multilineTextAlignment(.center) }
                else if !small.isEmpty { Text(verbatim: small).font(.footnote).foregroundStyle(Color.soft).monospacedDigit() }
            }
            .lineLimit(1).minimumScaleFactor(0.75).frame(maxWidth: .infinity)
            let hasPack = isNear && facts.hasPack()
            HStack(spacing: 10) {
                charge("Battery", facts.charging == true ? "bolt.fill" : "battery.75percent", facts.battery, facts.charging == true ? tr("Charging") : model.batteryEnds.map { tr("until \($0.formatted(.inApp.weekday(.abbreviated).day().month(.abbreviated)))") } ?? "")
                if hasPack { charge("Battery pack", "battery.100percent.bolt", facts.pack, tr("Attached")).transition(.scale(scale: 0.9).combined(with: .opacity)) }
            }
            .fixedSize(horizontal: false, vertical: true).animation(.move, value: hasPack)
            HeartTile()
            HStack(spacing: 10) {
                if strap.state == .refused { action("Try again", "arrow.clockwise") { strap.retry() } }
                else {
                    action("Sync now", "arrow.triangle.2.circlepath") { strap.syncNow() }.disabled(!isNear)
                    // The clock ends a rhythm, so somebody has to look at it.
                    TimelineView(.periodic(from: .now, by: 1)) { _ in
                        if strap.isBuzzing { action("Stop", "stop.fill") { if strap.isAlarmOn { model.stopAlarm() } else { strap.stopBuzz() } }.disabled(!isNear) }
                        else { action("Vibrate", "iphone.radiowaves.left.and.right") { strap.buzz() }.disabled(!isNear) }
                    }
                }
            }
        }
        SettingsSection {
            PageLink { BandHealthPage() } label: { HStack(spacing: 14) { RowIcon("stethoscope", .heart); Text("How is my band doing?") } }
            HStack(spacing: 14) { RowIcon("hand.tap", .sleep); RowPicker("Double tap", selection: $doubleTap) { ForEach(DoubleTap.allCases) { Text($0.name).tag($0) } } }
            HStack(spacing: 14) { RowIcon("phone", .steps); Toggle("Vibrate when the iPhone rings", isOn: $calls).lineLimit(1).minimumScaleFactor(0.75).switchTint() }
            PageLink { VibrationsPage() } label: { HStack(spacing: 14) { RowIcon("iphone.radiowaves.left.and.right", .stress); Text("Vibrations") } }
            PageLink { PowerPage() } label: { HStack(spacing: 14) { RowIcon("leaf", .health); LabeledContent("Power saving") { Text(rhythm.name) } } }
            if !isFour(band) {
                Button { isRestarting = true } label: { HStack(spacing: 14) { RowIcon("arrow.clockwise", .stress); Text("Restart the band"); Spacer(minLength: 0); if strap.restarting == .waiting || strap.restarting == .away { ProgressView() } } }
                    .disabled(!isNear || strap.restarting == .waiting)
                    .confirmationDialog("Restart the band?", isPresented: $isRestarting, titleVisibility: .visible) { Button("Restart") { strap.restart() } } message: { Text("Its recordings stay. It is gone for a moment and connects again by itself.") }
            }
            PageLink { AbilitiesPage() } label: { HStack(spacing: 14) { RowIcon("checklist", .strain); Text("What the band can do") } }
        } footer: { if strap.restarting == .ignored { Text("The band did not react. Put it on the charger for a moment and try again.") } else { Text("The band syncs by itself whenever it is near, also while the app is closed. Don't swipe the app away, or iOS stops that.") } }
        VStack(spacing: 10) {
            Button("Disconnect this band") { leaving = true }.buttonStyle(.plain).font(.subheadline.weight(.medium)).foregroundStyle(.red)
                .confirmationDialog("Disconnect this band?", isPresented: $leaving, titleVisibility: .visible) { Button("Disconnect", role: .destructive) { strap.unpair() } } message: { Text("Everything it has recorded so far stays in the app.") }
        }
        .frame(maxWidth: .infinity)
    }

    private func isFour(_ band: Paired) -> Bool { band.family == DeviceFamily.whoop4.rawValue }

    /// The name of the band. The pencil beside it turns it into a field right where it stands.
    private func title(_ band: Paired, isNear: Bool) -> some View {
        // As wide on both sides, so that the name itself stays in the middle.
        HStack(spacing: 2) {
            Color.clear.frame(width: 40, height: 1)
            if isNaming {
                TextField(Self.kind(band), text: $name).focused($isTyping).multilineTextAlignment(.center).submitLabel(.done).autocorrectionDisabled().onSubmit { keep() }.fixedSize(horizontal: name.count < 18, vertical: false)
            } else { Text(verbatim: band.nickname ?? Self.kind(band)).accessibilityAddTraits(.isHeader) }
            Button { if isNaming { keep() } else { name = band.nickname ?? ""; withAnimation(.quick) { isNaming = true }; isTyping = true } } label: {
                Image(systemName: isNaming ? "checkmark" : "pencil").font(.body.weight(.semibold)).foregroundStyle(isNaming ? AnyShapeStyle(.primary) : AnyShapeStyle(Color.soft)).contentTransition(.symbolEffect(.replace)).frame(width: 40, height: 40).contentShape(.rect)
            }
            .buttonStyle(.plain).disabled(isFour(band) && !isNear && !isNaming).opacity(isFour(band) && !isNear && !isNaming ? 0.35 : 1).accessibilityLabel(isNaming ? "Save" : "Name of the band")
        }
        .font(.title2.weight(.bold)).padding(.vertical, -6)
        .onChange(of: isTyping) { if !isTyping, isNaming { keep() } }
    }
    private func keep() {
        guard isNaming else { return }
        if Band.clean(name) != (model.strap.paired?.nickname ?? "") { model.strap.rename(name) }
        isTyping = false; withAnimation(.quick) { isNaming = false }
    }

    private func charge(_ name: LocalizedStringKey, _ icon: String, _ level: Double?, _ caption: String) -> some View {
        let n = level.map { Int($0.rounded()) }
        return Tile(name, icon) {
            Headline(value: n.map { "\($0) %" } ?? "–", caption: caption.isEmpty ? " " : caption, font: .title2)
            Gauge(part: Double(n ?? 0) / 100, color: (n ?? 100) > 20 ? Tones.good : Tones.bad, height: 6).padding(.top, 4)
        }
    }

    private func action(_ name: LocalizedStringKey, _ icon: String, _ work: @escaping () -> Void) -> some View { Button(action: work) { BandAction(name: name, icon: icon) }.buttonStyle(CardPress()) }

    private var status: String {
        switch model.strap.state {
        case .connected: tr("Connected"); case .connecting: tr("Out of reach"); case .searching: tr("Searching"); case .refused: model.strap.needsPairing ? tr("Pair it again") : tr("Turned down"); case .off: tr("Bluetooth is off"); case .denied: tr("No Bluetooth"); case .none: tr("Not connected")
        }
    }
}

/// The heart as it beats now, with a line of the last beats.
private struct HeartTile: View {
    @Environment(Model.self) private var model
    @Environment(\.tones) private var tones
    @State private var last: [Double] = []

    var body: some View {
        let strap = model.strap, color = tones(.heart), caption = strap.paired?.facts.worn.map { $0 ? tr("On the wrist") : tr("Not worn") } ?? ""
        Tile("Heart rate", "heart.fill", detail: caption) {
            let number = Figure(strap.beat.map { "\($0) bpm" } ?? "–", font: .title2).contentTransition(.numericText())
            let line = WeekLine(values: last, color: color).opacity(last.count > 1 ? 1 : 0).environment(\.layoutDirection, .leftToRight).accessibilityHidden(true)
            HStack(spacing: 18) { number.layoutPriority(1); line.frame(height: 30) }
        }
        .onChange(of: strap.beat, initial: true) { if let b = strap.beat { withAnimation(.fade) { last = (last + [Double(b)]).suffix(24) } } else { last = [] } }
    }
}

private struct BandAction: View {
    let name: LocalizedStringKey, icon: String
    @Environment(\.isEnabled) private var isEnabled
    var body: some View {
        HStack(spacing: 8) { Image(systemName: icon).foregroundStyle(Color.soft).accessibilityHidden(true); Text(name) }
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
        case .running(let at?): return tr("Synced up to \(at.formatted(.inApp.day().month(.abbreviated).hour().minute()))")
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
                Text(verbatim: band.model.map { "WHOOP \($0)" } ?? BandPage.kind(band.family.rawValue)).foregroundStyle(Color.soft)
            }
            .lineLimit(1).minimumScaleFactor(0.8)
        }
        .choiceRow()
    }
}
